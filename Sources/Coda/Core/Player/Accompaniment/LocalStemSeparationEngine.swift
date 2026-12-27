import Accelerate
import AVFoundation
import CoreML
import Foundation
import os

struct SeparatedStemsResult: Codable, Equatable, Sendable {
    let trackKey: String
    let modelID: String
    let createdAt: Date
    let sampleRate: Double
    let duration: TimeInterval
    let vocalsFileName: String
    let accompanimentFileName: String
    let drumsFileName: String?
    let bassFileName: String?
    let otherFileName: String?

    func url(in directory: URL, fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }
}

/// Real on-device CoreML stem separation engine implementing overlapped 44.1 kHz
/// stereo chunking for HTDemucs CoreML (`audio: (1, 2, N)` -> `sources: (1, 4, 2, N)`
/// in `[vocals, drums, bass, other]` order), with disk caching and cancellation.
///
/// Never loads any model unless the user has explicitly enabled AI separation
/// and downloaded/imported a model. Releases the MLModel when idle to save RAM.
actor LocalStemSeparationEngine {
    static let shared = LocalStemSeparationEngine()

    enum SeparationError: LocalizedError {
        case modelNotInstalled
        case invalidAudioFile
        case incompatibleModelIO(String)
        case inferenceFailed(String)

        var errorDescription: String? {
            switch self {
            case .modelNotInstalled:
                return "尚未下载或启用本地 AI 分轨模型，请先在「AI 分轨模型」中下载开源模型，或改用「在线伴奏」"
            case .invalidAudioFile:
                return "无法读取当前歌曲的本地音频文件（请等待缓存完成或先下载该曲目）"
            case .incompatibleModelIO(let detail):
                return "当前 CoreML 模型输入输出格式不兼容：\(detail)"
            case .inferenceFailed(let detail):
                return "本地 AI 分轨处理失败：\(detail)"
            }
        }
    }

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "stem-engine")
    private static let targetSampleRate: Double = 44_100

    private var loadedModelID: String?
    private var loadedModel: MLModel?

    func unloadModel() {
        loadedModel = nil
        loadedModelID = nil
    }

    func cachedResult(for trackKey: String, cacheRoot: URL) -> (result: SeparatedStemsResult, directory: URL)? {
        let dir = cacheDirectory(for: trackKey, root: cacheRoot)
        let manifest = dir.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifest),
              let result = try? JSONDecoder().decode(SeparatedStemsResult.self, from: data) else {
            return nil
        }
        let vocalsURL = dir.appendingPathComponent(result.vocalsFileName)
        let accompURL = dir.appendingPathComponent(result.accompanimentFileName)
        guard FileManager.default.fileExists(atPath: vocalsURL.path),
              FileManager.default.fileExists(atPath: accompURL.path) else {
            return nil
        }
        return (result, dir)
    }

    func separate(
        audioURL: URL,
        trackKey: String,
        modelID: String,
        modelURL: URL,
        cacheRoot: URL,
        onProgress: @Sendable @escaping (Double, String) -> Void
    ) async throws -> (result: SeparatedStemsResult, directory: URL) {
        if let cached = cachedResult(for: trackKey, cacheRoot: cacheRoot) {
            onProgress(1.0, "已命中本地伴奏缓存")
            return cached
        }

        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw SeparationError.modelNotInstalled
        }

        onProgress(0.03, "正在加载本地 CoreML 模型…")
        let model = try loadOrReuseModel(id: modelID, url: modelURL)
        try Task.checkCancellation()

        // Inspect input/output tensor metadata dynamically so 7s / 7.8s / 10s variants all work.
        guard let inputDesc = model.modelDescription.inputDescriptionsByName["audio"]
                ?? model.modelDescription.inputDescriptionsByName.values.first(where: { $0.type == .multiArray }),
              let inputConstraint = inputDesc.multiArrayConstraint,
              inputConstraint.shape.count == 3 else {
            throw SeparationError.incompatibleModelIO("缺少 (1, 2, N) 立体声输入张量")
        }
        let inputName = inputDesc.name
        let segmentSamples = inputConstraint.shape[2].intValue
        guard segmentSamples >= 44_100 else {
            throw SeparationError.incompatibleModelIO("无效分段长度 \(segmentSamples)")
        }

        guard let outputDesc = model.modelDescription.outputDescriptionsByName["sources"]
                ?? model.modelDescription.outputDescriptionsByName.values.first(where: { $0.type == .multiArray }) else {
            throw SeparationError.incompatibleModelIO("缺少输出音轨张量")
        }
        let outputName = outputDesc.name

        onProgress(0.08, "正在解码立体声音频…")
        let (leftIn, rightIn) = try decodeStereo44k(url: audioURL)
        let totalSamples = leftIn.count
        guard totalSamples > 0 else { throw SeparationError.invalidAudioFile }
        try Task.checkCancellation()

        // Output buffers for 4 stems: [0]=vocals, [1]=drums, [2]=bass, [3]=other.
        var stemsL = Array(repeating: [Float](repeating: 0, count: totalSamples), count: 4)
        var stemsR = Array(repeating: [Float](repeating: 0, count: totalSamples), count: 4)
        var weightSum = [Float](repeating: 0, count: totalSamples)

        // Smooth cosine-tapered overlap-add window (Linwf2004 optimization: 1/8 overlap for faster ANE/GPU runs).
        let overlap = max(segmentSamples / 8, 11_025)
        let strideLen = max(segmentSamples - overlap, segmentSamples / 2)
        let window = makeOverlapWindow(length: segmentSamples, fade: overlap / 2)

        var chunkStarts: [Int] = []
        var cursor = 0
        while cursor < totalSamples {
            chunkStarts.append(cursor)
            if cursor + segmentSamples >= totalSamples { break }
            cursor += strideLen
        }

        let inputShape: [NSNumber] = [1, 2, NSNumber(value: segmentSamples)]
        let totalChunks = max(1, chunkStarts.count)

        for (chunkIdx, start) in chunkStarts.enumerated() {
            try Task.checkCancellation()
            let progress = 0.12 + 0.78 * (Double(chunkIdx) / Double(totalChunks))
            onProgress(progress, "正在 AI 分轨（\(chunkIdx + 1)/\(totalChunks) 段）…")

            try autoreleasepool {
                let inputArray = try MLMultiArray(shape: inputShape, dataType: .float32)
                let ptr = inputArray.dataPointer.assumingMemoryBound(to: Float.self)
                let valid = min(segmentSamples, totalSamples - start)
                // Channel 0 = Left, Channel 1 = Right (contiguous layout [1, 2, N]).
                leftIn.withUnsafeBufferPointer { lBuf in
                    ptr.update(from: lBuf.baseAddress! + start, count: valid)
                }
                if valid < segmentSamples {
                    (ptr + valid).initialize(repeating: 0, count: segmentSamples - valid)
                }
                let rDst = ptr + segmentSamples
                rightIn.withUnsafeBufferPointer { rBuf in
                    rDst.update(from: rBuf.baseAddress! + start, count: valid)
                }
                if valid < segmentSamples {
                    (rDst + valid).initialize(repeating: 0, count: segmentSamples - valid)
                }

                let provider = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(multiArray: inputArray)])
                let prediction = try model.prediction(from: provider)
                guard let outArray = prediction.featureValue(for: outputName)?.multiArrayValue else {
                    throw SeparationError.inferenceFailed("模型未返回有效音轨数组")
                }

                let outShape = outArray.shape.map(\.intValue)
                let stemCount = outShape.count == 4 ? min(4, outShape[1]) : 2
                let outStrides = outArray.strides.map(\.intValue)

                // Support Float32 or Float16 CoreML outputs cleanly.
                for s in 0..<stemCount {
                    for i in 0..<valid {
                        let w = window[i]
                        let valL: Float
                        let valR: Float
                        if outShape.count == 4 {
                            let idxL = s * outStrides[1] + 0 * outStrides[2] + i * outStrides[3]
                            let idxR = s * outStrides[1] + 1 * outStrides[2] + i * outStrides[3]
                            valL = readScalar(outArray, flatIndex: idxL)
                            valR = readScalar(outArray, flatIndex: idxR)
                        } else {
                            let idxL = s * outStrides[0] + i * outStrides[1]
                            valL = readScalar(outArray, flatIndex: idxL)
                            valR = valL
                        }
                        stemsL[s][start + i] += valL * w
                        stemsR[s][start + i] += valR * w
                    }
                }
                for i in 0..<valid {
                    weightSum[start + i] += window[i]
                }
            }
        }

        // Normalize overlap-add weights (check cancellation every ~1s chunk).
        try Task.checkCancellation()
        for i in 0..<totalSamples {
            if i & 0xFFFF == 0 { try Task.checkCancellation() }
            let inv = weightSum[i] > 1e-6 ? (1.0 / weightSum[i]) : 1.0
            for s in 0..<4 {
                stemsL[s][i] *= inv
                stemsR[s][i] *= inv
            }
        }
        weightSum.removeAll(keepingCapacity: false)

        onProgress(0.92, "正在合成伴奏与缓存音轨…")
        var accompL = [Float](repeating: 0, count: totalSamples)
        var accompR = [Float](repeating: 0, count: totalSamples)
        for i in 0..<totalSamples {
            if i & 0xFFFF == 0 { try Task.checkCancellation() }
            let al = stemsL[1][i] + stemsL[2][i] + stemsL[3][i]
            let ar = stemsR[1][i] + stemsR[2][i] + stemsR[3][i]
            accompL[i] = max(-0.99, min(0.99, al))
            accompR[i] = max(-0.99, min(0.99, ar))
        }

        try Task.checkCancellation()
        let outDir = cacheDirectory(for: trackKey, root: cacheRoot)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        try writeAudioM4A(left: stemsL[0], right: stemsR[0], to: outDir.appendingPathComponent("vocals.m4a"))
        try Task.checkCancellation()
        try writeAudioM4A(left: accompL, right: accompR, to: outDir.appendingPathComponent("accompaniment.m4a"))
        accompL.removeAll(keepingCapacity: false)
        accompR.removeAll(keepingCapacity: false)
        try Task.checkCancellation()
        try writeAudioM4A(left: stemsL[1], right: stemsR[1], to: outDir.appendingPathComponent("drums.m4a"))
        try Task.checkCancellation()
        try writeAudioM4A(left: stemsL[2], right: stemsR[2], to: outDir.appendingPathComponent("bass.m4a"))
        try Task.checkCancellation()
        try writeAudioM4A(left: stemsL[3], right: stemsR[3], to: outDir.appendingPathComponent("other.m4a"))

        let result = SeparatedStemsResult(
            trackKey: trackKey,
            modelID: modelID,
            createdAt: Date(),
            sampleRate: Self.targetSampleRate,
            duration: Double(totalSamples) / Self.targetSampleRate,
            vocalsFileName: "vocals.m4a",
            accompanimentFileName: "accompaniment.m4a",
            drumsFileName: "drums.m4a",
            bassFileName: "bass.m4a",
            otherFileName: "other.m4a"
        )
        let manifestData = try JSONEncoder().encode(result)
        try manifestData.write(to: outDir.appendingPathComponent("manifest.json"), options: .atomic)
        onProgress(1.0, "AI 分轨完成")
        return (result, outDir)
    }

    private func loadOrReuseModel(id: String, url: URL) throws -> MLModel {
        if loadedModelID == id, let loadedModel { return loadedModel }
        let config = MLModelConfiguration()
        // All compute units (ANE + GPU + CPU) for fastest local HTDemucs inference.
        config.computeUnits = .all
        let model = try MLModel(contentsOf: url, configuration: config)
        loadedModel = model
        loadedModelID = id
        return model
    }

    private func cacheDirectory(for trackKey: String, root: URL) -> URL {
        let safe = trackKey.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        return root.appendingPathComponent(safe.isEmpty ? "track" : safe, isDirectory: true)
    }

    private func makeOverlapWindow(length: Int, fade: Int) -> [Float] {
        var w = [Float](repeating: 1.0, count: length)
        let f = min(fade, length / 2)
        guard f > 1 else { return w }
        for i in 0..<f {
            let v = 0.5 * (1.0 - cosf(Float.pi * Float(i) / Float(f)))
            w[i] = v
            w[length - 1 - i] = v
        }
        return w
    }

    @inline(__always)
    private func readScalar(_ array: MLMultiArray, flatIndex: Int) -> Float {
        switch array.dataType {
        case .float32:
            return array.dataPointer.assumingMemoryBound(to: Float.self)[flatIndex]
        case .float16:
            #if arch(arm64)
            return Float(array.dataPointer.assumingMemoryBound(to: Float16.self)[flatIndex])
            #else
            return array[flatIndex].floatValue
            #endif
        default:
            return array[flatIndex].floatValue
        }
    }

    private func decodeStereo44k(url: URL) throws -> ([Float], [Float]) {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.targetSampleRate, channels: 2, interleaved: false),
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw SeparationError.invalidAudioFile
        }
        var left: [Float] = []
        var right: [Float] = []
        let estFrames = Int(Double(file.length) * Self.targetSampleRate / max(sourceFormat.sampleRate, 1)) + 4096
        left.reserveCapacity(estFrames)
        right.reserveCapacity(estFrames)

        guard let inBuf = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: 8192),
              let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 8192) else {
            throw SeparationError.invalidAudioFile
        }

        while true {
            var eof = false
            var error: NSError?
            let status = converter.convert(to: outBuf, error: &error) { _, outStatus in
                do {
                    try file.read(into: inBuf)
                    if inBuf.frameLength == 0 {
                        eof = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return inBuf
                } catch {
                    eof = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }
            if let ch = outBuf.floatChannelData, outBuf.frameLength > 0 {
                let n = Int(outBuf.frameLength)
                left.append(contentsOf: UnsafeBufferPointer(start: ch[0], count: n))
                right.append(contentsOf: UnsafeBufferPointer(start: ch[1], count: n))
            }
            if status == .endOfStream || status == .error || eof { break }
        }
        return (left, right)
    }

    private func writeAudioM4A(left: [Float], right: [Float], to url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        guard let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.targetSampleRate, channels: 2, interleaved: false) else {
            throw SeparationError.invalidAudioFile
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Self.targetSampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ]
        let outFile = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let total = min(left.count, right.count)
        let chunkFrames = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(chunkFrames)) else {
            throw SeparationError.invalidAudioFile
        }
        var offset = 0
        while offset < total {
            let count = min(chunkFrames, total - offset)
            buffer.frameLength = AVAudioFrameCount(count)
            if let ch = buffer.floatChannelData {
                left.withUnsafeBufferPointer { lBuf in
                    ch[0].update(from: lBuf.baseAddress! + offset, count: count)
                }
                right.withUnsafeBufferPointer { rBuf in
                    ch[1].update(from: rBuf.baseAddress! + offset, count: count)
                }
            }
            try outFile.write(from: buffer)
            offset += count
        }
    }
}
