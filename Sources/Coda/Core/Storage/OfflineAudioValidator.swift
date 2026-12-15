import AVFoundation
import CryptoKit
import Foundation

enum OfflineAudioValidator {
    /// Verify size, optional checksum, valid audio container header, and decodable audio
    /// frames without falsely rejecting valid compressed formats (MP3 VBR / FLAC padding /
    /// cross-platform custom-source cuts whose duration differs slightly from metadata).
    static func validate(url: URL, descriptor: OfflineAudioDescriptor) throws {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard size.map(Int64.init) == descriptor.byteCount else { throw OfflineAudioError.incomplete }

        // Read header magic bytes and compute optional MD5 in one pass when needed.
        let header: Data
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let firstChunk = try file.read(upToCount: 256 * 1024) ?? Data()
            header = Data(firstChunk.prefix(16))
            if !descriptor.identity.contentMD5.isEmpty {
                var digest = Insecure.MD5()
                if !firstChunk.isEmpty { digest.update(data: firstChunk) }
                while let data = try file.read(upToCount: 256 * 1024), !data.isEmpty {
                    digest.update(data: data)
                }
                let checksum = digest.finalize().map { String(format: "%02x", $0) }.joined()
                guard checksum == descriptor.identity.contentMD5.lowercased() else {
                    throw OfflineAudioError.checksumMismatch
                }
            }
        } catch let err as OfflineAudioError {
            throw err
        } catch {
            throw OfflineAudioError.invalidAudio
        }

        guard hasRecognizableAudioHeader(header) else {
            throw OfflineAudioError.invalidAudio
        }

        let measuredDuration = try decodeDuration(url: url)
        guard isDurationAcceptable(measured: measuredDuration, descriptor: descriptor) else {
            throw OfflineAudioError.invalidAudio
        }
    }

    static func hasRecognizableAudioHeader(_ header: Data) -> Bool {
        let bytes = Array(header.prefix(12))
        guard bytes.count >= 4 else { return false }
        if bytes.starts(with: Array("fLaC".utf8)) { return true }
        if bytes.count >= 8, bytes[4..<8].elementsEqual("ftyp".utf8) { return true }
        if bytes.starts(with: Array("ID3".utf8)) { return true }
        // MP1/2/3 frame sync (layer != 0) and ADTS AAC sync (0xff 0xf0/0xf1/0xf8/0xf9).
        if bytes[0] == 0xff, bytes[1] & 0xe0 == 0xe0, bytes[1] & 0x06 != 0 { return true }
        if bytes[0] == 0xff, (bytes[1] & 0xf6) == 0xf0 { return true }
        if bytes.starts(with: Array("OggS".utf8)) { return true }
        if bytes.starts(with: Array("RIFF".utf8)) { return true }
        return false
    }

    static func isDurationAcceptable(measured: TimeInterval, descriptor: OfflineAudioDescriptor) -> Bool {
        guard measured.isFinite, measured > 0 else { return false }
        if descriptor.identity.source == CustomSourceDownload.source {
            // Custom LX sources frequently cross-match live / studio / alternate versions
            // whose length differs by 5–45 seconds, while 15–30s VIP trials on full songs
            // must still be caught.
            if descriptor.duration >= 60 {
                let minAccepted = max(25.0, descriptor.duration * 0.45)
                let maxAccepted = descriptor.duration * 2.5 + 60.0
                return measured >= minAccepted && measured <= maxAccepted
            }
            return measured >= max(0.5, descriptor.duration * 0.4)
        }
        return abs(measured - descriptor.duration) <= max(3.0, descriptor.duration * 0.08)
    }

    private static func decodeDuration(url: URL) throws -> TimeInterval {
        // Primary path: decode via AVAudioFile, handling compressed-format estimated length
        // cleanly (EOF before `audio.length` is normal for MP3 VBR / FLAC trailing metadata).
        if let duration = tryAVAudioFileDecode(url: url), duration > 0 {
            return duration
        }
        // Fallback path: AVURLAsset + AVAssetReader for valid MP3/M4A/FLAC files whose
        // ID3 cover art, VBR headers, or 24-bit containers AVAudioFile cannot directly open.
        if let duration = tryAVAssetDecode(url: url), duration > 0 {
            return duration
        }
        throw OfflineAudioError.invalidAudio
    }

    private static func tryAVAudioFileDecode(url: URL) -> TimeInterval? {
        guard let audio = try? AVAudioFile(forReading: url) else { return nil }
        let sampleRate = audio.processingFormat.sampleRate
        guard sampleRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 32_768) else {
            return nil
        }

        // Decode the beginning of the file to verify real PCM audio frames exist.
        var decodedFrames: Int64 = 0
        let fullDecodeLimitFrames = Int64(sampleRate * 45)
        let targetLength = audio.length

        if targetLength > 0 && targetLength <= fullDecodeLimitFrames {
            // Short files: decode all frames cleanly, stopping on normal EOF (`frameLength == 0`).
            while audio.framePosition < targetLength {
                let remaining = targetLength - audio.framePosition
                let count = AVAudioFrameCount(min(Int64(buffer.frameCapacity), remaining))
                guard count > 0 else { break }
                do {
                    try audio.read(into: buffer, frameCount: count)
                } catch {
                    // Some compressed codecs signal EOF via error on trailing padding packets.
                    if decodedFrames > 0 { break }
                    return nil
                }
                guard buffer.frameLength > 0 else { break }
                decodedFrames += Int64(buffer.frameLength)
            }
            if decodedFrames > 0 {
                return Double(decodedFrames) / sampleRate
            }
            return nil
        } else {
            // Full-length songs (MP3 / FLAC / M4A): verify opening frames decode cleanly,
            // plus probe near the middle so truncated/corrupt payloads are still caught
            // without burning mobile CPU/battery decoding 50 MB of FLAC frame-by-frame.
            for _ in 0..<4 {
                do {
                    try audio.read(into: buffer, frameCount: buffer.frameCapacity)
                } catch {
                    if decodedFrames > 0 { break }
                    return nil
                }
                guard buffer.frameLength > 0 else { break }
                decodedFrames += Int64(buffer.frameLength)
            }
            guard decodedFrames > 0 else { return nil }
            if targetLength > Int64(buffer.frameCapacity) * 8 {
                audio.framePosition = targetLength / 2
                if (try? audio.read(into: buffer, frameCount: 4096)) != nil, buffer.frameLength == 0 {
                    // If midpoint returned 0 frames, fall back to AVAsset duration check.
                    return nil
                }
            }
            let reported = targetLength > 0 ? Double(targetLength) / sampleRate : Double(decodedFrames) / sampleRate
            return reported > 0 ? reported : nil
        }
    }

    private static func tryAVAssetDecode(url: URL) -> TimeInterval? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let audioTracks = asset.tracks(withMediaType: .audio)
        guard let track = audioTracks.first else { return nil }
        let seconds = CMTimeGetSeconds(asset.duration)
        guard seconds.isFinite, seconds > 0 else { return nil }
        guard let reader = try? AVAssetReader(asset: asset) else { return seconds }
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMBitDepthKey: 16
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        guard reader.canAdd(output) else { return seconds }
        reader.add(output)
        guard reader.startReading() else { return nil }
        defer { reader.cancelReading() }
        // Confirm at least one PCM sample buffer decodes cleanly.
        guard output.copyNextSampleBuffer() != nil else { return nil }
        return seconds
    }
}
