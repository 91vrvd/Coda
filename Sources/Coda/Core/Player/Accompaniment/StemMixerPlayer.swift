import AVFoundation
import Foundation

enum StemListeningMode: String, CaseIterable, Identifiable, Sendable {
    case original = "原唱"
    case accompaniment = "纯伴奏"
    case vocalsOnly = "纯人声"
    case singAlong = "跟唱导唱"

    var id: String { rawValue }
}

/// Sample-accurately synchronized multi-stem playback engine for separated
/// AI stems (vocals + accompaniment, or 4-stem vocals/drums/bass/other).
/// Connects through `StudioAudioChain` + `AVAudioUnitTimePitch` so user FX,
/// semitone pitch shift, and speed adjustment apply cleanly to separated stems.
@MainActor
final class StemMixerPlayer: ObservableObject {
    static let shared = StemMixerPlayer()

    @Published private(set) var isLoaded = false
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var loadedTrackKey: String?
    @Published private(set) var hasFourStems = false

    @Published var mode: StemListeningMode = .accompaniment {
        didSet { applyModePreset(mode) }
    }
    @Published var vocalsVolume: Float = 0.0 { didSet { applyStemVolumes() } }
    @Published var accompanimentVolume: Float = 1.0 { didSet { applyStemVolumes() } }
    @Published var drumsVolume: Float = 1.0 { didSet { applyStemVolumes() } }
    @Published var bassVolume: Float = 1.0 { didSet { applyStemVolumes() } }
    @Published var otherVolume: Float = 1.0 { didSet { applyStemVolumes() } }

    private var engine: AVAudioEngine?
    private var players: [String: AVAudioPlayerNode] = [:]
    private var files: [String: AVAudioFile] = [:]
    private var varispeed = AVAudioUnitVarispeed()
    private var timePitch: AVAudioUnitTimePitch = {
        let node = AVAudioUnitTimePitch()
        #if os(iOS)
        node.overlap = 24.0
        #else
        node.overlap = 32.0
        #endif
        return node
    }()
    private let studioChain = StudioAudioChain(includeOutputLimiter: true)
    private var startOffset: TimeInterval = 0
    private var clockTask: Task<Void, Never>?

    private init() {}

    func load(result: SeparatedStemsResult, in directory: URL, startAt: TimeInterval = 0) throws {
        stop()
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!

        var stemURLs: [String: URL] = [
            "vocals": result.url(in: directory, fileName: result.vocalsFileName)
        ]
        if let d = result.drumsFileName, let b = result.bassFileName, let o = result.otherFileName,
           FileManager.default.fileExists(atPath: result.url(in: directory, fileName: d).path),
           FileManager.default.fileExists(atPath: result.url(in: directory, fileName: b).path),
           FileManager.default.fileExists(atPath: result.url(in: directory, fileName: o).path) {
            stemURLs["drums"] = result.url(in: directory, fileName: d)
            stemURLs["bass"] = result.url(in: directory, fileName: b)
            stemURLs["other"] = result.url(in: directory, fileName: o)
            hasFourStems = true
        } else {
            stemURLs["accompaniment"] = result.url(in: directory, fileName: result.accompanimentFileName)
            hasFourStems = false
        }

        let stemMixer = AVAudioMixerNode()
        engine.attach(stemMixer)
        engine.attach(varispeed)
        engine.attach(timePitch)
        for node in studioChain.allNodes { engine.attach(node) }

        var loadedFiles: [String: AVAudioFile] = [:]
        var loadedPlayers: [String: AVAudioPlayerNode] = [:]
        var maxDuration: TimeInterval = result.duration

        for (name, url) in stemURLs {
            let file = try AVAudioFile(forReading: url)
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: stemMixer, format: file.processingFormat)
            loadedFiles[name] = file
            loadedPlayers[name] = node
            let fileDur = Double(file.length) / max(file.processingFormat.sampleRate, 1)
            if fileDur > maxDuration { maxDuration = fileDur }
        }

        engine.connect(stemMixer, to: varispeed, format: format)
        engine.connect(varispeed, to: timePitch, format: format)
        let chainNodes = studioChain.allNodes
        engine.connect(timePitch, to: chainNodes[0], format: nil)
        for idx in 0..<(chainNodes.count - 1) {
            engine.connect(chainNodes[idx], to: chainNodes[idx + 1], format: nil)
        }
        engine.connect(chainNodes.last!, to: engine.mainMixerNode, format: nil)

        applyStudioConfiguration(AudioStudioManager.shared.currentRenderConfiguration)

        try engine.start()
        self.engine = engine
        self.players = loadedPlayers
        self.files = loadedFiles
        self.duration = maxDuration
        self.loadedTrackKey = result.trackKey
        self.isLoaded = true
        applyModePreset(mode)
        seek(to: startAt, autoplay: true)
    }

    func applyStudioConfiguration(_ config: StudioRenderConfiguration) {
        varispeed.rate = min(max(config.varispeedRate, 0.25), 4.0)
        varispeed.bypass = !config.isVarispeedActive
        timePitch.rate = min(max(config.rate, 0.25), 4.0)
        timePitch.pitch = min(max(config.pitchCents, -2400), 2400)
        timePitch.bypass = !config.isTimePitchActive
        studioChain.apply(config)
    }

    func play() {
        guard isLoaded, !isPlaying else { return }
        if engine?.isRunning == false { try? engine?.start() }
        scheduleAndStart(at: currentTime)
    }

    func pause() {
        guard isPlaying else { return }
        currentTime = livePosition()
        for node in players.values { node.stop() }
        isPlaying = false
        clockTask?.cancel()
        clockTask = nil
    }

    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    func seek(to seconds: TimeInterval, autoplay: Bool? = nil) {
        guard isLoaded else { return }
        let clamped = min(max(seconds, 0), max(duration - 0.1, 0))
        let shouldPlay = autoplay ?? isPlaying
        for node in players.values { node.stop() }
        currentTime = clamped
        startOffset = clamped
        if shouldPlay {
            scheduleAndStart(at: clamped)
        } else {
            isPlaying = false
        }
    }

    func stop() {
        clockTask?.cancel()
        clockTask = nil
        for node in players.values { node.stop() }
        engine?.stop()
        engine = nil
        players = [:]
        files = [:]
        isLoaded = false
        isPlaying = false
        currentTime = 0
        duration = 0
        loadedTrackKey = nil
    }

    private func scheduleAndStart(at offset: TimeInterval) {
        guard let engine else { return }
        if !engine.isRunning { try? engine.start() }
        startOffset = offset
        for (name, node) in players {
            guard let file = files[name] else { continue }
            let sr = file.processingFormat.sampleRate
            let startFrame = AVAudioFramePosition(min(max(0, offset * sr), Double(max(0, file.length - 1))))
            let remaining = AVAudioFrameCount(max(0, file.length - startFrame))
            guard remaining > 0 else { continue }
            node.stop()
            node.scheduleSegment(file, startingFrame: startFrame, frameCount: remaining, at: nil)
        }
        // Sample-accurate simultaneous host-clock start across all stems (20ms lead).
        let startHostTime = mach_absolute_time() &+ AVAudioTime.hostTime(forSeconds: 0.03)
        let when = AVAudioTime(hostTime: startHostTime)
        for node in players.values {
            node.play(at: when)
        }
        isPlaying = true
        applyStemVolumes()
        startClock()
    }

    private func startClock() {
        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, self.isPlaying else { return }
                let pos = self.livePosition()
                self.currentTime = min(pos, self.duration)
                if let loopTarget = AudioStudioManager.shared.abLoopJumpTarget(for: self.currentTime) {
                    self.seek(to: loopTarget, autoplay: true)
                    continue
                }
                if self.duration > 0 && pos >= self.duration - 0.1 {
                    self.pause()
                    self.currentTime = 0
                }
            }
        }
    }

    private func livePosition() -> TimeInterval {
        guard let node = players["vocals"] ?? players.values.first,
              let nodeTime = node.lastRenderTime,
              let playerTime = node.playerTime(forNodeTime: nodeTime) else {
            return currentTime
        }
        return max(0, startOffset + Double(playerTime.sampleTime) / max(playerTime.sampleRate, 1))
    }

    private func applyModePreset(_ mode: StemListeningMode) {
        switch mode {
        case .original:
            vocalsVolume = 1.0
            accompanimentVolume = 1.0
            drumsVolume = 1.0; bassVolume = 1.0; otherVolume = 1.0
        case .accompaniment:
            vocalsVolume = 0.0
            accompanimentVolume = 1.0
            drumsVolume = 1.0; bassVolume = 1.0; otherVolume = 1.0
        case .vocalsOnly:
            vocalsVolume = 1.0
            accompanimentVolume = 0.0
            drumsVolume = 0.0; bassVolume = 0.0; otherVolume = 0.0
        case .singAlong:
            vocalsVolume = 0.25
            accompanimentVolume = 1.0
            drumsVolume = 1.0; bassVolume = 1.0; otherVolume = 1.0
        }
    }

    private func applyStemVolumes() {
        players["vocals"]?.volume = vocalsVolume
        players["accompaniment"]?.volume = accompanimentVolume
        players["drums"]?.volume = drumsVolume * accompanimentVolume
        players["bass"]?.volume = bassVolume * accompanimentVolume
        players["other"]?.volume = otherVolume * accompanimentVolume
    }
}
