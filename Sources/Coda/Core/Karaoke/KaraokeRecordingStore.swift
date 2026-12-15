import AVFoundation
import Foundation
import os

enum KaraokeVocalEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case dry = "清唱原声"
    case ktv = "KTV 现场"
    case studio = "录音棚"
    case bright = "清澈人声"
    case warm = "磁性温暖"
    case concert = "音乐厅"

    var id: String { rawValue }

    var reverbPreset: AVAudioUnitReverbPreset {
        switch self {
        case .dry: return .smallRoom
        case .ktv: return .mediumHall
        case .studio: return .smallRoom
        case .bright: return .mediumRoom
        case .warm: return .mediumChamber
        case .concert: return .largeHall
        }
    }

    var defaultReverbWet: Float {
        switch self {
        case .dry: return 0
        case .ktv: return 30
        case .studio: return 15
        case .bright: return 18
        case .warm: return 22
        case .concert: return 38
        }
    }

    /// 3-band vocal EQ: low-cut/warmth (160Hz), presence (2.8kHz), air (8.5kHz).
    var eqGains: (low: Float, presence: Float, air: Float) {
        switch self {
        case .dry: return (0, 0, 0)
        case .ktv: return (1.5, 3.0, 2.2)
        case .studio: return (0.8, 2.5, 1.8)
        case .bright: return (-1.0, 3.8, 3.5)
        case .warm: return (3.0, 1.2, -0.5)
        case .concert: return (1.2, 2.6, 2.8)
        }
    }
}

struct KaraokeMixSettings: Codable, Equatable, Sendable {
    var accompanimentVolume: Float = 0.65
    var vocalVolume: Float = 1.0
    var vocalEffect: KaraokeVocalEffect = .ktv
    var reverbWetMix: Float = 26
    var noiseReductionEnabled: Bool = true
    var lightPitchPolishEnabled: Bool = false
    /// Manual/auto sync alignment offset for recorded vocal in milliseconds (-200...+200).
    var vocalLatencyOffsetMS: Double = 0
}

struct KaraokeRecording: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var artist: String
    var coverURL: String?
    var createdAt: Date
    var duration: TimeInterval
    var vocalFileName: String
    var accompanimentFileName: String?
    var mix: KaraokeMixSettings
    /// Where in the accompaniment track recording started (supports chorus / partial-song takes).
    var accompanimentStartOffset: TimeInterval = 0

    init(
        id: String,
        title: String,
        artist: String,
        coverURL: String?,
        createdAt: Date,
        duration: TimeInterval,
        vocalFileName: String,
        accompanimentFileName: String?,
        mix: KaraokeMixSettings,
        accompanimentStartOffset: TimeInterval = 0
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.coverURL = coverURL
        self.createdAt = createdAt
        self.duration = duration
        self.vocalFileName = vocalFileName
        self.accompanimentFileName = accompanimentFileName
        self.mix = mix
        self.accompanimentStartOffset = accompanimentStartOffset
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        artist = try c.decode(String.self, forKey: .artist)
        coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        duration = try c.decode(TimeInterval.self, forKey: .duration)
        vocalFileName = try c.decode(String.self, forKey: .vocalFileName)
        accompanimentFileName = try c.decodeIfPresent(String.self, forKey: .accompanimentFileName)
        mix = try c.decode(KaraokeMixSettings.self, forKey: .mix)
        accompanimentStartOffset = try c.decodeIfPresent(TimeInterval.self, forKey: .accompanimentStartOffset) ?? 0
    }
}

/// Manages local K歌 recordings with separate dry vocal + accompaniment files
/// so users can re-mix volume, reverb, vocal effects, and sync latency anytime,
/// plus export clean M4A or WAV mixes.
@MainActor
final class KaraokeRecordingStore: ObservableObject {
    static let shared = KaraokeRecordingStore()

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "karaoke-store")

    @Published private(set) var recordings: [KaraokeRecording] = []

    let rootDirectory: URL
    private let indexURL: URL

    init(rootDirectory: URL = CodaDirectories.applicationSupport("KaraokeRecordings")) {
        self.rootDirectory = rootDirectory
        self.indexURL = rootDirectory.appendingPathComponent("recordings.json")
        load()
    }

    func folder(for id: String) -> URL {
        rootDirectory.appendingPathComponent(id, isDirectory: true)
    }

    func vocalURL(for recording: KaraokeRecording) -> URL {
        folder(for: recording.id).appendingPathComponent(recording.vocalFileName)
    }

    func accompanimentURL(for recording: KaraokeRecording) -> URL? {
        recording.accompanimentFileName.map { folder(for: recording.id).appendingPathComponent($0) }
    }

    func lyricsURL(for recordingID: String) -> URL {
        folder(for: recordingID).appendingPathComponent("lyrics.json")
    }

    /// Persists synced lyrics alongside the recording so offline audition/review
    /// ALWAYS displays the exact lyrics of the sung song (never leaking whatever
    /// track the main player happens to be playing).
    func saveLyrics(_ lyrics: ParsedLyrics, for recordingID: String) {
        guard !lyrics.lines.isEmpty else { return }
        let stored = StoredKaraokeLyrics(from: lyrics)
        let dir = folder(for: recordingID)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(stored)
            try data.write(to: lyricsURL(for: recordingID), options: .atomic)
        } catch {
            Self.log.error("Failed to save karaoke lyrics for \(recordingID, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    func loadLyrics(for recordingID: String) -> ParsedLyrics? {
        let url = lyricsURL(for: recordingID)
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(StoredKaraokeLyrics.self, from: data) else {
            return nil
        }
        let parsed = stored.toParsedLyrics()
        return parsed.lines.isEmpty ? nil : parsed
    }

    func saveRecording(_ recording: KaraokeRecording) {
        if let idx = recordings.firstIndex(where: { $0.id == recording.id }) {
            recordings[idx] = recording
        } else {
            recordings.insert(recording, at: 0)
        }
        persist()
    }

    func updateMix(_ id: String, mix: KaraokeMixSettings) {
        guard let idx = recordings.firstIndex(where: { $0.id == id }) else { return }
        recordings[idx].mix = mix
        persist()
    }

    func delete(_ id: String) {
        recordings.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: folder(for: id))
        persist()
    }

    func totalDiskBytes() -> Int64 {
        StemModelManager.directorySize(at: rootDirectory)
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([KaraokeRecording].self, from: data) else { return }
        recordings = saved.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(recordings)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            Self.log.error("Failed to persist karaoke recordings: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Lightweight Codable mirror of `ParsedLyrics` saved as `lyrics.json` inside each
/// Karaoke recording folder for 100% isolated, offline-ready review lyrics.
struct StoredKaraokeLyrics: Codable, Equatable, Sendable {
    struct Word: Codable, Equatable, Sendable {
        let text: String
        let start: TimeInterval
        let duration: TimeInterval
    }

    struct Line: Codable, Equatable, Sendable {
        let id: Int
        let time: TimeInterval
        let text: String
        let translation: String?
        let romaji: String?
        let words: [Word]?
    }

    let lines: [Line]
    let isInstrumental: Bool

    init(from parsed: ParsedLyrics) {
        self.lines = parsed.lines.map { line in
            Line(
                id: line.id,
                time: line.time,
                text: line.text,
                translation: line.translation,
                romaji: line.romaji,
                words: line.words?.map { Word(text: $0.text, start: $0.start, duration: $0.duration) }
            )
        }
        self.isInstrumental = parsed.isInstrumental
    }

    func toParsedLyrics() -> ParsedLyrics {
        ParsedLyrics(
            lines: lines.map { line in
                LyricLine(
                    id: line.id,
                    time: line.time,
                    text: line.text,
                    translation: line.translation,
                    romaji: line.romaji,
                    furigana: nil,
                    words: line.words?.map { LyricWord(text: $0.text, start: $0.start, duration: $0.duration) }
                )
            },
            isInstrumental: isInstrumental
        )
    }
}

/// Offline `AVAudioEngine` mixdown exporter combining separate accompaniment and
/// raw dry vocal tracks with real-time-identical EQ, reverb, latency alignment,
/// and anti-clipping limiter into a shareable M4A or WAV file.
enum KaraokeMixdownExporter {
    enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
        case m4a = "M4A (高音质 256kbps)"
        case wav = "WAV (无损)"
        var id: String { rawValue }
        var fileExtension: String { self == .m4a ? "m4a" : "wav" }
    }

    static func exportMix(
        recording: KaraokeRecording,
        vocalURL: URL,
        accompanimentURL: URL?,
        format: ExportFormat,
        destinationURL: URL
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let renderFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
            let engine = AVAudioEngine()
            let vocalPlayer = AVAudioPlayerNode()
            let vocalUpMixer = AVAudioMixerNode()
            let vocalEQ = makeVocalEQ(effect: recording.mix.vocalEffect, noiseReduction: recording.mix.noiseReductionEnabled)
            let vocalReverb = AVAudioUnitReverb()
            vocalReverb.loadFactoryPreset(recording.mix.vocalEffect.reverbPreset)
            vocalReverb.wetDryMix = recording.mix.reverbWetMix
            vocalReverb.bypass = recording.mix.reverbWetMix < 0.5

            let limiterDesc = AudioComponentDescription(
                componentType: kAudioUnitType_Effect,
                componentSubType: kAudioUnitSubType_PeakLimiter,
                componentManufacturer: kAudioUnitManufacturer_Apple,
                componentFlags: 0, componentFlagsMask: 0
            )
            let limiter = AVAudioUnitEffect(audioComponentDescription: limiterDesc)

            engine.attach(vocalPlayer)
            engine.attach(vocalUpMixer)
            engine.attach(vocalEQ)
            engine.attach(vocalReverb)
            engine.attach(limiter)

            let vocalFile = try AVAudioFile(forReading: vocalURL)
            let autoGainDB = recommendedAutoGainDB(for: vocalURL)
            let vocalCompressor = makeVocalCompressor()
            engine.attach(vocalCompressor)

            applyVocalGain(volume: recording.mix.vocalVolume, autoGainDB: autoGainDB, player: vocalPlayer, eq: vocalEQ)
            // Up-mix & sample-rate convert arbitrary mono/48kHz mic recordings to canonical stereo renderFormat.
            engine.connect(vocalPlayer, to: vocalUpMixer, format: vocalFile.processingFormat)
            engine.connect(vocalUpMixer, to: vocalEQ, format: renderFormat)
            engine.connect(vocalEQ, to: vocalCompressor, format: renderFormat)
            engine.connect(vocalCompressor, to: vocalReverb, format: renderFormat)
            engine.connect(vocalReverb, to: engine.mainMixerNode, format: renderFormat)

            var maxDuration = Double(vocalFile.length) / max(vocalFile.processingFormat.sampleRate, 1)
            let accompBaseOffset = max(0, recording.accompanimentStartOffset)
            var accompPlayer: AVAudioPlayerNode?
            var accompFile: AVAudioFile?

            if let accompanimentURL, FileManager.default.fileExists(atPath: accompanimentURL.path),
               let file = try? AVAudioFile(forReading: accompanimentURL) {
                let node = AVAudioPlayerNode()
                node.volume = recording.mix.accompanimentVolume
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
                accompPlayer = node
                accompFile = file
                let accompDur = max(0, Double(file.length) / max(file.processingFormat.sampleRate, 1) - accompBaseOffset)
                // Respect actual recorded duration when recording a partial slice (e.g. chorus take).
                let targetDur = recording.duration > 0.5 ? min(max(maxDuration, recording.duration), accompDur > 0 ? max(maxDuration, min(recording.duration + 1.0, accompDur)) : maxDuration) : max(maxDuration, accompDur)
                maxDuration = max(maxDuration, targetDur)
            }

            engine.connect(engine.mainMixerNode, to: limiter, format: renderFormat)
            engine.connect(limiter, to: engine.outputNode, format: renderFormat)

            let maxFrames: AVAudioFrameCount = 4096
            try engine.enableManualRenderingMode(.offline, format: renderFormat, maximumFrameCount: maxFrames)
            try engine.start()

            // Schedule vocal with latency alignment offset (negative skips into vocal, positive delays vocal).
            let offsetSeconds = recording.mix.vocalLatencyOffsetMS / 1000.0
            let vocalSR = vocalFile.processingFormat.sampleRate
            if offsetSeconds < 0 {
                let skipFrames = AVAudioFramePosition(min(Double(max(0, vocalFile.length - 1)), abs(offsetSeconds) * vocalSR))
                let rem = AVAudioFrameCount(max(0, vocalFile.length - skipFrames))
                if rem > 0 {
                    vocalPlayer.scheduleSegment(vocalFile, startingFrame: skipFrames, frameCount: rem, at: nil)
                }
            } else {
                let delaySample = AVAudioFramePosition(offsetSeconds * renderFormat.sampleRate)
                vocalPlayer.scheduleFile(vocalFile, at: AVAudioTime(sampleTime: delaySample, atRate: renderFormat.sampleRate))
            }
            if let accompPlayer, let accompFile {
                let aSR = accompFile.processingFormat.sampleRate
                let aStart = AVAudioFramePosition(min(Double(max(0, accompFile.length - 1)), accompBaseOffset * aSR))
                let aRem = AVAudioFrameCount(max(0, accompFile.length - aStart))
                if aRem > 0 {
                    accompPlayer.scheduleSegment(accompFile, startingFrame: aStart, frameCount: aRem, at: nil)
                    accompPlayer.play()
                }
            }
            vocalPlayer.play()

            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            let outSettings: [String: Any]
            switch format {
            case .m4a:
                outSettings = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 256_000,
                ]
            case .wav:
                outSettings = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false,
                ]
            }
            let outputFile = try AVAudioFile(forWriting: destinationURL, settings: outSettings,
                                             commonFormat: .pcmFormatFloat32, interleaved: false)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: maxFrames) else {
                throw NSError(domain: "KaraokeMixdownExporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法分配渲染缓冲区"])
            }

            let targetFrames = AVAudioFramePosition((maxDuration + 0.6) * renderFormat.sampleRate)
            while engine.manualRenderingSampleTime < targetFrames {
                let toRender = min(maxFrames, AVAudioFrameCount(targetFrames - engine.manualRenderingSampleTime))
                let status = try engine.renderOffline(toRender, to: buffer)
                switch status {
                case .success:
                    try outputFile.write(from: buffer)
                case .insufficientDataFromInputNode:
                    break
                case .cannotDoInCurrentContext:
                    continue
                case .error:
                    throw NSError(domain: "KaraokeMixdownExporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "离线混音渲染失败"])
                @unknown default:
                    break
                }
            }
            engine.stop()
            return destinationURL
        }.value
    }

    /// Scans a recorded dry vocal file's active RMS and computes studio preamp makeup gain (+6…+24 dB)
    /// so quiet MacBook / iPhone / headphone mics sit cleanly on top of commercial accompaniments.
    static func recommendedAutoGainDB(for vocalURL: URL) -> Float {
        guard let file = try? AVAudioFile(forReading: vocalURL), file.length > 0 else { return 14.0 }
        let format = file.processingFormat
        let chunkFrames: AVAudioFrameCount = 8192
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else { return 14.0 }
        var activeRMSValues: [Float] = []
        var maxPeak: Float = 0
        var scannedFrames: AVAudioFramePosition = 0
        // Scan up to 90 seconds max to stay instant (<15 ms).
        let maxFramesToScan = AVAudioFramePosition(format.sampleRate * 90.0)
        file.framePosition = 0
        while scannedFrames < min(file.length, maxFramesToScan) {
            do {
                try file.read(into: buf, frameCount: chunkFrames)
            } catch { break }
            let n = Int(buf.frameLength)
            guard n > 0, let ch = buf.floatChannelData?[0] else { break }
            var sumSq: Float = 0
            var chunkPeak: Float = 0
            for i in 0..<n {
                let s = ch[i]
                let a = abs(s)
                if a > chunkPeak { chunkPeak = a }
                sumSq += s * s
            }
            if chunkPeak > maxPeak { maxPeak = chunkPeak }
            let rms = sqrtf(sumSq / Float(n))
            if rms > 0.0025 { // active singing / speech above -52 dBFS
                activeRMSValues.append(rms)
            }
            scannedFrames += AVAudioFramePosition(n)
        }
        guard !activeRMSValues.isEmpty else { return 16.0 }
        activeRMSValues.sort()
        // Use 75th-percentile active RMS to target a studio vocal loudness of -15 dBFS.
        let p75RMS = activeRMSValues[min(activeRMSValues.count - 1, Int(Double(activeRMSValues.count) * 0.75))]
        let activeDB = 20.0 * log10f(max(p75RMS, 1e-5))
        let desiredGain = -15.0 - activeDB
        // Respect peak headroom with compressor handling transients.
        let peakDB = 20.0 * log10f(max(maxPeak, 1e-5))
        let safeCeiling = max(6.0, 4.0 - peakDB)
        return max(6.0, min(24.0, min(desiredGain, safeCeiling + 6.0)))
    }

    /// Maps `mix.vocalVolume` (0…2.0) + `autoGainDB` to real dB gain on `AVAudioUnitEQ.globalGain`,
    /// overcoming `AVAudioPlayerNode.volume`'s 1.0 (0 dB) hardware clamp.
    static func applyVocalGain(volume: Float, autoGainDB: Float, player: AVAudioPlayerNode?, eq: AVAudioUnitEQ?) {
        if volume <= 0.01 {
            player?.volume = 0
            eq?.globalGain = 0
            return
        }
        player?.volume = 1.0
        let userDB = 20.0 * log10f(max(volume, 0.05))
        eq?.globalGain = max(-24.0, min(24.0, autoGainDB + userDB))
    }

    /// Gentle studio vocal compressor (`AUDynamicsProcessor`) to keep soft verses clear
    /// and prevent chorus peaks from clipping.
    static func makeVocalCompressor() -> AVAudioUnitEffect {
        let desc = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_DynamicsProcessor,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0
        )
        let comp = AVAudioUnitEffect(audioComponentDescription: desc)
        let au = comp.audioUnit
        AudioUnitSetParameter(au, kDynamicsProcessorParam_Threshold, kAudioUnitScope_Global, 0, -18.0, 0)
        AudioUnitSetParameter(au, kDynamicsProcessorParam_HeadRoom, kAudioUnitScope_Global, 0, 6.0, 0)
        AudioUnitSetParameter(au, kDynamicsProcessorParam_AttackTime, kAudioUnitScope_Global, 0, 0.005, 0)
        AudioUnitSetParameter(au, kDynamicsProcessorParam_ReleaseTime, kAudioUnitScope_Global, 0, 0.08, 0)
        AudioUnitSetParameter(au, kDynamicsProcessorParam_OverallGain, kAudioUnitScope_Global, 0, 2.0, 0)
        return comp
    }

    static func makeVocalEQ(effect: KaraokeVocalEffect, noiseReduction: Bool) -> AVAudioUnitEQ {
        let eq = AVAudioUnitEQ(numberOfBands: 4)
        let gains = effect.eqGains
        // Band 0: High-pass rumble/breath filter when noise reduction is enabled.
        eq.bands[0].filterType = .highPass
        eq.bands[0].frequency = 85
        eq.bands[0].bypass = !noiseReduction

        eq.bands[1].filterType = .lowShelf
        eq.bands[1].frequency = 160
        eq.bands[1].gain = gains.low
        eq.bands[1].bypass = false

        eq.bands[2].filterType = .parametric
        eq.bands[2].frequency = 2800
        eq.bands[2].bandwidth = 1.2
        eq.bands[2].gain = gains.presence
        eq.bands[2].bypass = false

        eq.bands[3].filterType = .highShelf
        eq.bands[3].frequency = 8500
        eq.bands[3].gain = gains.air
        eq.bands[3].bypass = false
        return eq
    }
}
