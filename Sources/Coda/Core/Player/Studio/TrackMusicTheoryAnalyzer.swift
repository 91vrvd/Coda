import Accelerate
import AVFoundation
import Foundation

/// Cross-platform (iOS + macOS) lightweight BPM & musical key analyzer using
/// pure Accelerate/vDSP. Zero external dependencies, runs off-main-thread on demand.
enum TrackMusicTheoryAnalyzer {
    private static let majorProfile: [Float] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    private static let minorProfile: [Float] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
    private static let pitchNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    /// Analyzes up to the first 90 seconds of a local audio file at 22.05 kHz mono.
    static func analyze(fileURL: URL) -> TrackTheoryInfo? {
        guard let samples = decodeMonoExcerpt(url: fileURL, targetRate: 22_050, maxSeconds: 90),
              samples.count >= 22_050 * 4 else {
            return nil
        }
        return analyze(samples: samples, sampleRate: 22_050)
    }

    static func analyze(samples: [Float], sampleRate: Double) -> TrackTheoryInfo {
        let bpm = estimateBPM(samples: samples, sampleRate: sampleRate)
        let key = estimateKey(samples: samples, sampleRate: sampleRate)
        return TrackTheoryInfo(bpm: bpm.bpm, keyName: key.name, confidence: max(bpm.confidence, key.confidence))
    }

    private static func decodeMonoExcerpt(url: URL, targetRate: Double, maxSeconds: Double) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let sourceFormat = file.processingFormat
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: targetRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else { return nil }

        let maxTargetFrames = Int(targetRate * maxSeconds)
        var output: [Float] = []
        output.reserveCapacity(min(maxTargetFrames, Int(Double(file.length) * targetRate / max(sourceFormat.sampleRate, 1)) + 4096))

        let readCapacity: AVAudioFrameCount = 8192
        guard let inBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: readCapacity),
              let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 8192) else { return nil }

        while output.count < maxTargetFrames {
            var eof = false
            var error: NSError?
            let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
                do {
                    try file.read(into: inBuffer)
                    if inBuffer.frameLength == 0 {
                        eof = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return inBuffer
                } catch {
                    eof = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }
            if let ch = outBuffer.floatChannelData?[0], outBuffer.frameLength > 0 {
                let count = min(Int(outBuffer.frameLength), maxTargetFrames - output.count)
                output.append(contentsOf: UnsafeBufferPointer(start: ch, count: count))
            }
            if status == .endOfStream || status == .error || eof { break }
        }
        return output
    }

    // MARK: - Onset Flux Autocorrelation BPM

    private static func estimateBPM(samples: [Float], sampleRate: Double) -> (bpm: Double, confidence: Double) {
        let hop = 512
        let frameCount = samples.count / hop
        guard frameCount > 64 else { return (0, 0) }

        var energy = [Float](repeating: 0, count: frameCount)
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            for i in 0..<frameCount {
                var rms: Float = 0
                vDSP_rmsqv(base + i * hop, 1, &rms, vDSP_Length(hop))
                energy[i] = log1p(rms * 40.0)
            }
        }

        // Positive onset flux (half-wave rectified first difference).
        var flux = [Float](repeating: 0, count: frameCount)
        for i in 1..<frameCount {
            flux[i] = max(0, energy[i] - energy[i - 1])
        }

        // Subtract local mean to remove DC bias.
        var mean: Float = 0
        vDSP_meanv(flux, 1, &mean, vDSP_Length(frameCount))
        var negMean = -mean
        vDSP_vsadd(flux, 1, &negMean, &flux, 1, vDSP_Length(frameCount))

        let fps = sampleRate / Double(hop)
        let minLag = max(1, Int((fps * 60.0 / 190.0).rounded()))
        let maxLag = min(frameCount / 2, Int((fps * 60.0 / 60.0).rounded()))
        guard maxLag > minLag else { return (0, 0) }

        var scores = [Float](repeating: 0, count: maxLag + 1)
        var bestLag = minLag
        var bestScore: Float = -Float.greatestFiniteMagnitude
        var sumScores: Float = 0

        for lag in minLag...maxLag {
            var corr: Float = 0
            let len = frameCount - lag
            flux.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                vDSP_dotpr(base, 1, base + lag, 1, &corr, vDSP_Length(len))
            }
            let normalized = corr / Float(len)
            // Log-normal tempo prior centered at 120 BPM to resolve half/double-time octave ambiguity.
            let candidateBPM = fps * 60.0 / Double(lag)
            let prior = Float(exp(-0.5 * pow(log2(candidateBPM / 120.0) / 0.50, 2.0)))
            let score = normalized * (0.35 + 0.65 * prior)
            scores[lag] = score
            sumScores += max(0, score)
            if score > bestScore {
                bestScore = score
                bestLag = lag
            }
        }

        // If the chosen lag is a slow half-time octave (< 82 BPM) and double-time lag/2 is strong, prefer double-time.
        let initialBPM = fps * 60.0 / Double(bestLag)
        let halfLag = bestLag / 2
        if initialBPM < 82, halfLag >= minLag, scores[halfLag] >= bestScore * 0.72 {
            bestLag = halfLag
            bestScore = scores[halfLag]
        }

        let bpm = (fps * 60.0 / Double(bestLag)).rounded()
        let avg = sumScores / Float(max(1, maxLag - minLag + 1))
        let confidence = avg > 0 ? min(1.0, Double(bestScore / (avg * 2.5))) : 0
        return (bpm, confidence)
    }

    // MARK: - Chromagram + Krumhansl-Schmuckler Key Detection

    private static func estimateKey(samples: [Float], sampleRate: Double) -> (name: String?, confidence: Double) {
        let fftSize = 4096
        let log2n = vDSP_Length(12)
        guard samples.count >= fftSize, let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            return (nil, 0)
        }
        defer { vDSP_destroy_fftsetup(setup) }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        let halfN = fftSize / 2
        var realp = [Float](repeating: 0, count: halfN)
        var imagp = [Float](repeating: 0, count: halfN)
        var windowed = [Float](repeating: 0, count: fftSize)
        var mags = [Float](repeating: 0, count: halfN)
        var chroma = [Float](repeating: 0, count: 12)

        let step = fftSize * 2
        let minBin = max(1, Int(65.0 * Double(fftSize) / sampleRate))
        let maxBin = min(halfN - 1, Int(2200.0 * Double(fftSize) / sampleRate))

        var offset = 0
        while offset + fftSize <= samples.count {
            samples.withUnsafeBufferPointer { buf in
                vDSP_vmul(buf.baseAddress! + offset, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))
            }
            realp.withUnsafeMutableBufferPointer { rBuf in
                imagp.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    windowed.withUnsafeBufferPointer { wBuf in
                        wBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cPtr in
                            vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(halfN))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(halfN))
                }
            }
            for bin in minBin...maxBin {
                let mag = sqrtf(mags[bin])
                guard mag > 0 else { continue }
                let freq = Double(bin) * sampleRate / Double(fftSize)
                let midi = 69.0 + 12.0 * log2(freq / 440.0)
                let pc = ((Int(midi.rounded()) % 12) + 12) % 12
                chroma[pc] += mag
            }
            offset += step
        }

        let total = chroma.reduce(0, +)
        guard total > 0 else { return (nil, 0) }

        var bestName: String?
        var bestCorr: Double = -2
        for root in 0..<12 {
            let rotated = (0..<12).map { chroma[($0 + root) % 12] }
            let majorCorr = pearson(rotated, majorProfile)
            if majorCorr > bestCorr {
                bestCorr = majorCorr
                bestName = "\(pitchNames[root]) 大调"
            }
            let minorCorr = pearson(rotated, minorProfile)
            if minorCorr > bestCorr {
                bestCorr = minorCorr
                bestName = "\(pitchNames[root]) 小调"
            }
        }
        return (bestName, max(0, min(1, bestCorr)))
    }

    private static func pearson(_ a: [Float], _ b: [Float]) -> Double {
        let n = Double(a.count)
        let meanA = Double(a.reduce(0, +)) / n
        let meanB = Double(b.reduce(0, +)) / n
        var num = 0.0, denA = 0.0, denB = 0.0
        for i in 0..<a.count {
            let da = Double(a[i]) - meanA
            let db = Double(b[i]) - meanB
            num += da * db
            denA += da * da
            denB += db * db
        }
        let den = sqrt(denA * denB)
        return den > 1e-9 ? num / den : 0
    }
}
