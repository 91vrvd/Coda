import Accelerate
import AVFoundation
import Foundation
import os

/// Offline audio preparation pipeline for Karaoke Studio:
/// 1. Decodes any compressed source (MP3 / M4A / FLAC / AAC / WAV) to canonical 48 kHz Stereo PCM `.caf`
///    so `AVAudioPlayerNode` never stalls, drops frames, or drifts under iOS `.playAndRecord`.
/// 2. Optionally generates a band-limited Mid-Side vocal-reduced accompaniment PCM track when only
///    an original track is available (so 原唱 / 纯伴奏 / 跟唱 ALWAYS run as two clean native PCM nodes
///    with zero custom AudioUnits inside the live recording graph).
/// 3. Computes fast `vDSP` energy-envelope cross-correlation to align mismatched intros between
///    online accompaniments and original vocal tracks.
enum KaraokeAudioPreparer {
    static let canonicalSampleRate: Double = 48_000
    static let canonicalChannels: AVAudioChannelCount = 2

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "karaoke-preparer")

    struct PreparedTrackInfo: Equatable, Sendable {
        let pcmURL: URL
        let duration: TimeInterval
    }

    struct AlignmentEstimate: Equatable, Sendable {
        /// Positive means the guide vocal starts LATER than accompaniment (skip into guide);
        /// negative means the guide vocal starts EARLIER than accompaniment (delay guide).
        let guideOffsetSeconds: TimeInterval
        /// Normalized correlation confidence in `0...1`.
        let confidence: Double
    }

    /// Decodes `sourceURL` to canonical 48 kHz Stereo Float32 PCM `.caf` in `Caches/KaraokePCM`.
    static func prepareCanonicalPCM(from sourceURL: URL, cacheKey: String) async throws -> PreparedTrackInfo {
        try await Task.detached(priority: .userInitiated) {
            let cacheDir = CodaDirectories.caches("KaraokePCM")
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            let safeKey = sanitizeKey(cacheKey)
            let destURL = cacheDir.appendingPathComponent("\(safeKey)_48k.caf")

            if let existing = readValidPCMInfo(at: destURL) {
                return existing
            }

            let tmpURL = cacheDir.appendingPathComponent("\(safeKey)_\(UUID().uuidString).caf")
            defer { try? FileManager.default.removeItem(at: tmpURL) }

            // Fast path: AVAssetReader handles MP3, M4A, AAC, FLAC, WAV, CAF reliably on iOS & macOS.
            do {
                try decodeWithAssetReader(sourceURL: sourceURL, destinationURL: tmpURL)
            } catch {
                // Fallback path: AVAudioFile + AVAudioConverter (handles edge containers AVURLAsset skips).
                try decodeWithAudioConverter(sourceURL: sourceURL, destinationURL: tmpURL)
            }

            if FileManager.default.fileExists(atPath: destURL.path) {
                try? FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: tmpURL, to: destURL)

            guard let info = readValidPCMInfo(at: destURL) else {
                throw NSError(domain: "KaraokeAudioPreparer", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "音频解码后的 PCM 文件无效或时长为 0"])
            }
            return info
        }.value
    }

    /// Generates a stereo band-limited Mid-Side vocal-attenuated accompaniment PCM `.caf`
    /// from an already-decoded canonical original PCM file:
    /// - Preserves sub-bass (< 170 Hz) intact so kick drums & bass stay punchy.
    /// - Cancels center-panned vocal band (170 Hz ... 5.5 kHz) smoothly via `(L - R)` side extraction
    ///   recombined with preserved low-end mono foundation and subtle stereo ambience.
    static func generateVocalReducedAccompaniment(fromOriginalPCM originalURL: URL, cacheKey: String) async throws -> PreparedTrackInfo {
        try await Task.detached(priority: .userInitiated) {
            let cacheDir = CodaDirectories.caches("KaraokePCM")
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            let safeKey = sanitizeKey(cacheKey)
            let destURL = cacheDir.appendingPathComponent("\(safeKey)_vred_48k.caf")

            if let existing = readValidPCMInfo(at: destURL) {
                return existing
            }

            let inFile = try AVAudioFile(forReading: originalURL)
            let sr = inFile.processingFormat.sampleRate
            let channels = Int(inFile.processingFormat.channelCount)
            guard sr > 0, inFile.length > 0 else {
                throw NSError(domain: "KaraokeAudioPreparer", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "原始音频不可读取"])
            }

            let outSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sr,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            let tmpURL = cacheDir.appendingPathComponent("\(safeKey)_vred_\(UUID().uuidString).caf")
            defer { try? FileManager.default.removeItem(at: tmpURL) }

            let outFile = try AVAudioFile(forWriting: tmpURL, settings: outSettings,
                                          commonFormat: .pcmFormatFloat32, interleaved: false)
            guard let outFormat = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else {
                throw NSError(domain: "KaraokeAudioPreparer", code: 3, userInfo: nil)
            }

            let chunkFrames: AVAudioFrameCount = 8192
            guard let inBuf = AVAudioPCMBuffer(pcmFormat: inFile.processingFormat, frameCapacity: chunkFrames),
                  let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: chunkFrames) else {
                throw NSError(domain: "KaraokeAudioPreparer", code: 4, userInfo: nil)
            }

            // Two-pole Butterworth-style low-pass at ~170 Hz to keep bass & kick drum intact,
            // plus gentle high-pass/shelf on side channel.
            let fcLow: Float = 170.0
            let alphaLow = Float(1.0 - exp(-2.0 * Double.pi * Double(fcLow) / sr))
            var lp1L: Float = 0, lp2L: Float = 0
            var lp1R: Float = 0, lp2R: Float = 0

            // High band (> 5.5 kHz) partial retention for hi-hats & cymbal sparkle
            let fcHigh: Float = 5500.0
            let alphaHigh = Float(1.0 - exp(-2.0 * Double.pi * Double(fcHigh) / sr))
            var hpStateL: Float = 0
            var hpStateR: Float = 0

            while inFile.framePosition < inFile.length {
                try inFile.read(into: inBuf, frameCount: chunkFrames)
                let count = Int(inBuf.frameLength)
                guard count > 0,
                      let inCh = inBuf.floatChannelData,
                      let outCh = outBuf.floatChannelData else { break }
                outBuf.frameLength = inBuf.frameLength

                let srcL = inCh[0]
                let srcR = channels >= 2 ? inCh[1] : inCh[0]
                let dstL = outCh[0]
                let dstR = outCh[1]

                for i in 0..<count {
                    let l = srcL[i]
                    let r = srcR[i]

                    // 2-stage low-pass (~170 Hz) preserves warm center bass & kick
                    lp1L += alphaLow * (l - lp1L)
                    lp2L += alphaLow * (lp1L - lp2L)
                    lp1R += alphaLow * (r - lp1R)
                    lp2R += alphaLow * (lp1R - lp2R)

                    // High-frequency sparkle (>5.5 kHz)
                    hpStateL += alphaHigh * (l - hpStateL)
                    hpStateR += alphaHigh * (r - hpStateR)
                    let highL = l - hpStateL
                    let highR = r - hpStateR

                    // Mid-band vocal cancellation: side = (L - R) * 0.5 eliminates center-panned vocal
                    let midBandL = l - lp2L - highL
                    let midBandR = r - lp2R - highR
                    let sideMid = (midBandL - midBandR) * 0.62

                    // Reconstruct balanced stereo instrumental: preserved bass + stereo side instruments + subtle highs
                    let outL = tanhf((lp2L * 0.92 + sideMid + highL * 0.45) * 1.12)
                    let outR = tanhf((lp2R * 0.92 - sideMid + highR * 0.45) * 1.12)
                    dstL[i] = outL
                    dstR[i] = outR
                }
                try outFile.write(from: outBuf)
            }

            if FileManager.default.fileExists(atPath: destURL.path) {
                try? FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: tmpURL, to: destURL)

            guard let info = readValidPCMInfo(at: destURL) else {
                throw NSError(domain: "KaraokeAudioPreparer", code: 5, userInfo: nil)
            }
            return info
        }.value
    }

    /// Estimates the intro time offset between an online accompaniment PCM and an original vocal PCM
    /// using normalized cross-correlation over 20 ms RMS energy envelopes (runs in ~15 ms via `vDSP`).
    static func estimateAlignment(accompanimentPCM: URL, guidePCM: URL) async -> AlignmentEstimate {
        await Task.detached(priority: .utility) {
            let hopSeconds = 0.02 // 50 Hz envelope -> 20 ms resolution
            let maxAnalyzeSeconds = 40.0
            guard let envA = computeEnergyEnvelope(url: accompanimentPCM, hopSeconds: hopSeconds, maxSeconds: maxAnalyzeSeconds),
                  let envG = computeEnergyEnvelope(url: guidePCM, hopSeconds: hopSeconds, maxSeconds: maxAnalyzeSeconds),
                  envA.count >= 150, envG.count >= 150 else {
                return AlignmentEstimate(guideOffsetSeconds: 0, confidence: 0)
            }

            // Search lags in [-8.0s, +8.0s]
            let maxLag = min(Int(8.0 / hopSeconds), min(envA.count, envG.count) / 3)
            var bestLag = 0
            var bestScore: Float = -1
            var zeroLagScore: Float = 0

            for lag in -maxLag...maxLag {
                // lag > 0: guide[i + lag] aligns with accomp[i] -> guide starts later by lag*hop
                let startA = lag < 0 ? -lag : 0
                let startG = lag > 0 ? lag : 0
                let length = min(envA.count - startA, envG.count - startG)
                guard length >= 120 else { continue }

                var dot: Float = 0
                var normA: Float = 0
                var normG: Float = 0
                envA.withUnsafeBufferPointer { ptrA in
                    envG.withUnsafeBufferPointer { ptrG in
                        let a = ptrA.baseAddress!.advanced(by: startA)
                        let g = ptrG.baseAddress!.advanced(by: startG)
                        vDSP_dotpr(a, 1, g, 1, &dot, vDSP_Length(length))
                        vDSP_svesq(a, 1, &normA, vDSP_Length(length))
                        vDSP_svesq(g, 1, &normG, vDSP_Length(length))
                    }
                }
                let denom = sqrtf(max(normA * normG, 1e-12))
                let corr = dot / denom
                if lag == 0 { zeroLagScore = corr }
                if corr > bestScore {
                    bestScore = corr
                    bestLag = lag
                }
            }

            // Only apply non-zero offset when the match is clearly better than 0-lag alignment.
            let confidence = Double(max(0, min(1, bestScore)))
            if bestLag != 0 && bestScore > max(0.55, zeroLagScore + 0.06) {
                return AlignmentEstimate(guideOffsetSeconds: Double(bestLag) * hopSeconds, confidence: confidence)
            }
            return AlignmentEstimate(guideOffsetSeconds: 0, confidence: confidence)
        }.value
    }

    // MARK: - Private Helpers

    private static func readValidPCMInfo(at url: URL) -> PreparedTrackInfo? {
        guard FileManager.default.fileExists(atPath: url.path),
              let file = try? AVAudioFile(forReading: url),
              file.length > 0,
              file.processingFormat.sampleRate > 0 else {
            return nil
        }
        let duration = Double(file.length) / file.processingFormat.sampleRate
        guard duration > 0.2 else { return nil }
        return PreparedTrackInfo(pcmURL: url, duration: duration)
    }

    private static func decodeWithAssetReader(sourceURL: URL, destinationURL: URL) throws {
        let asset = AVURLAsset(url: sourceURL)
        let audioTracks = asset.tracks(withMediaType: .audio)
        guard let track = audioTracks.first else {
            throw NSError(domain: "KaraokeAudioPreparer", code: 10,
                          userInfo: [NSLocalizedDescriptionKey: "音频文件中不包含音轨"])
        }

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: canonicalSampleRate,
            AVNumberOfChannelsKey: Int(canonicalChannels),
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: true
        ]
        let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else {
            throw NSError(domain: "KaraokeAudioPreparer", code: 11, userInfo: nil)
        }
        reader.add(trackOutput)
        guard reader.startReading() else {
            throw reader.error ?? NSError(domain: "KaraokeAudioPreparer", code: 12, userInfo: nil)
        }

        guard let pcmFormat = AVAudioFormat(standardFormatWithSampleRate: canonicalSampleRate, channels: canonicalChannels) else {
            throw NSError(domain: "KaraokeAudioPreparer", code: 13, userInfo: nil)
        }
        let outSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: canonicalSampleRate,
            AVNumberOfChannelsKey: Int(canonicalChannels),
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let outFile = try AVAudioFile(forWriting: destinationURL, settings: outSettings,
                                      commonFormat: .pcmFormatFloat32, interleaved: false)

        var wroteAny = false
        while let sampleBuffer = trackOutput.copyNextSampleBuffer() {
            let numFrames = CMSampleBufferGetNumSamples(sampleBuffer)
            guard numFrames > 0 else { continue }
            var neededSize = 0
            CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sampleBuffer,
                bufferListSizeNeededOut: &neededSize,
                bufferListOut: nil,
                bufferListSize: 0,
                blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil,
                flags: 0,
                blockBufferOut: nil
            )
            let rawMem = UnsafeMutableRawPointer.allocate(byteCount: max(neededSize, MemoryLayout<AudioBufferList>.size),
                                                          alignment: MemoryLayout<AudioBufferList>.alignment)
            defer { rawMem.deallocate() }
            let ablPtr = rawMem.assumingMemoryBound(to: AudioBufferList.self)
            var blockBuffer: CMBlockBuffer?
            let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sampleBuffer,
                bufferListSizeNeededOut: nil,
                bufferListOut: ablPtr,
                bufferListSize: max(neededSize, MemoryLayout<AudioBufferList>.size),
                blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil,
                flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
                blockBufferOut: &blockBuffer
            )
            guard status == noErr,
                  let pcmBuffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(numFrames)),
                  let dstCh = pcmBuffer.floatChannelData else { continue }
            pcmBuffer.frameLength = AVAudioFrameCount(numFrames)
            let list = UnsafeMutableAudioBufferListPointer(ablPtr)
            if list.count >= 2,
               let src0 = list[0].mData?.assumingMemoryBound(to: Float.self),
               let src1 = list[1].mData?.assumingMemoryBound(to: Float.self) {
                memcpy(dstCh[0], src0, numFrames * MemoryLayout<Float>.size)
                memcpy(dstCh[1], src1, numFrames * MemoryLayout<Float>.size)
                try outFile.write(from: pcmBuffer)
                wroteAny = true
            } else if list.count == 1,
                      let src0 = list[0].mData?.assumingMemoryBound(to: Float.self) {
                let bytes = Int(list[0].mDataByteSize)
                let floats = bytes / MemoryLayout<Float>.size
                if floats >= numFrames * 2 {
                    // Interleaved fallback
                    for i in 0..<numFrames {
                        dstCh[0][i] = src0[i * 2]
                        dstCh[1][i] = src0[i * 2 + 1]
                    }
                } else {
                    // Mono fallback -> duplicate to stereo
                    let n = min(numFrames, floats)
                    memcpy(dstCh[0], src0, n * MemoryLayout<Float>.size)
                    memcpy(dstCh[1], src0, n * MemoryLayout<Float>.size)
                }
                try outFile.write(from: pcmBuffer)
                wroteAny = true
            }
        }
        guard wroteAny else {
            throw NSError(domain: "KaraokeAudioPreparer", code: 14,
                          userInfo: [NSLocalizedDescriptionKey: "AVAssetReader 未读取到有效音频帧"])
        }
    }

    private static func decodeWithAudioConverter(sourceURL: URL, destinationURL: URL) throws {
        let inFile = try AVAudioFile(forReading: sourceURL)
        let inFormat = inFile.processingFormat
        guard let outFormat = AVAudioFormat(standardFormatWithSampleRate: canonicalSampleRate, channels: canonicalChannels),
              let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
            throw NSError(domain: "KaraokeAudioPreparer", code: 20, userInfo: nil)
        }
        let outSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: canonicalSampleRate,
            AVNumberOfChannelsKey: Int(canonicalChannels),
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let outFile = try AVAudioFile(forWriting: destinationURL, settings: outSettings,
                                      commonFormat: .pcmFormatFloat32, interleaved: false)
        let inChunk: AVAudioFrameCount = 8192
        let ratio = canonicalSampleRate / max(inFormat.sampleRate, 1)
        let outCap = AVAudioFrameCount(Double(inChunk) * max(1.0, ratio) + 1024)
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: inChunk),
              let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: outCap) else {
            throw NSError(domain: "KaraokeAudioPreparer", code: 21, userInfo: nil)
        }

        var reachedEOF = false
        while !reachedEOF {
            var error: NSError?
            let status = converter.convert(to: outBuf, error: &error) { _, outStatus in
                if inFile.framePosition >= inFile.length {
                    reachedEOF = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    try inFile.read(into: inBuf, frameCount: inChunk)
                    if inBuf.frameLength == 0 {
                        reachedEOF = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return inBuf
                } catch {
                    reachedEOF = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }
            if let error { throw error }
            if outBuf.frameLength > 0 {
                try outFile.write(from: outBuf)
            }
            if status == .endOfStream || status == .error { break }
        }
    }

    private static func computeEnergyEnvelope(url: URL, hopSeconds: Double, maxSeconds: Double) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        let sr = file.processingFormat.sampleRate
        let hopFrames = max(1, Int((sr * hopSeconds).rounded()))
        let maxFrames = min(Int(file.length), Int((sr * maxSeconds).rounded()))
        guard maxFrames > hopFrames * 20 else { return nil }

        let chunkFrames = AVAudioFrameCount(hopFrames * 16)
        guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkFrames) else { return nil }

        var envelope: [Float] = []
        envelope.reserveCapacity(maxFrames / hopFrames + 1)
        var processed = 0

        // Emphasize low-mid instrumental energy (1-pole LP at ~350Hz) so vocal differences don't fool alignment.
        let alpha = Float(1.0 - exp(-2.0 * Double.pi * 350.0 / sr))
        var lpState: Float = 0

        while processed < maxFrames {
            let toRead = AVAudioFrameCount(min(Int(chunkFrames), maxFrames - processed))
            do { try file.read(into: buf, frameCount: toRead) } catch { break }
            let n = Int(buf.frameLength)
            guard n > 0, let ch = buf.floatChannelData else { break }
            let ch0 = ch[0]
            let ch1 = buf.format.channelCount >= 2 ? ch[1] : ch[0]

            var offset = 0
            while offset + hopFrames <= n {
                var sumSq: Float = 0
                for i in 0..<hopFrames {
                    let mono = (ch0[offset + i] + ch1[offset + i]) * 0.5
                    lpState += alpha * (mono - lpState)
                    sumSq += lpState * lpState
                }
                envelope.append(sqrtf(sumSq / Float(hopFrames)))
                offset += hopFrames
            }
            processed += n
        }

        // Remove DC mean for cleaner normalized correlation
        guard !envelope.isEmpty else { return nil }
        var mean: Float = 0
        vDSP_meanv(envelope, 1, &mean, vDSP_Length(envelope.count))
        var negMean = -mean
        vDSP_vsadd(envelope, 1, &negMean, &envelope, 1, vDSP_Length(envelope.count))
        return envelope
    }

    private static func sanitizeKey(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        return String(cleaned.prefix(80))
    }
}
