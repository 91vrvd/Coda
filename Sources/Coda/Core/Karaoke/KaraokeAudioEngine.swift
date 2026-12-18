import AVFoundation
#if os(macOS)
import CoreAudio
#endif
import Foundation
import os

enum KaraokeAudioRouteKind: String, Equatable, Sendable {
    case wiredHeadphones = "有线耳机（低延迟推荐）"
    case bluetooth = "蓝牙耳机 / AirPods"
    case speaker = "内置扬声器"

    var recommendedEarReturn: Bool { self == .wiredHeadphones }

    var shortBadge: String {
        switch self {
        case .wiredHeadphones: return "有线耳机"
        case .bluetooth: return "蓝牙耳机"
        case .speaker: return "外放扬声器"
        }
    }

    var adviceText: String {
        switch self {
        case .wiredHeadphones:
            return "已检测到有线耳机，低延迟通道就绪，可安心开启实时耳返。"
        case .bluetooth:
            return "蓝牙耳机存在约 100–180ms 硬件延迟，建议关闭实时耳返防干扰，录完可用同步滑块精准对齐。"
        case .speaker:
            return "外放模式下已自动关闭实时耳返防止啸叫；佩戴有线耳机可获得最佳人声隔离效果。"
        }
    }
}

/// Complete prepared audio bundle for a Karaoke session (all canonical 48 kHz Stereo PCM `.caf`).
struct KaraokePreparedSources: Equatable, Sendable {
    enum QualityKind: String, Equatable, Sendable {
        case aiStems = "AI 分轨双轨"
        case onlineDualTrack = "纯伴奏 + 原唱双轨"
        case vocalReducedDualTrack = "智能消音伴奏 + 原唱"
        case accompanimentOnly = "在线纯伴奏单轨"
        case acapella = "清唱模式"
    }

    let kind: QualityKind
    let accompanimentPCMURL: URL?
    let guideVocalPCMURL: URL?
    let guideTrackKind: KaraokeAudioEngine.GuideTrackKind
    let duration: TimeInterval
    /// Offset in seconds applied to `guideVocalPCMURL` so its beat matches `accompanimentPCMURL`.
    var guideSyncOffsetSeconds: TimeInterval
    let sourceDetail: String

    var supportsOriginalGuide: Bool {
        guideVocalPCMURL != nil && guideTrackKind != .none
    }
}

/// Rebuilt, production-grade cross-platform Karaoke & Multitrack Recording engine.
///
/// Architectural principles (modeled on Apple's AVAudioEngine Playback/Mixing/Recording
/// reference & AudioKit / iOS Karaoke Recorder best practices):
/// - **Canonical 48 kHz Stereo PCM**: All backing & guide files are offline-decoded before
///   playback so `AVAudioPlayerNode` NEVER stalls, drops frames, or goes silent under `.playAndRecord`.
/// - **Pure Native Apple Node Graph**: Uses only Apple built-in `AVAudioPlayerNode`,
///   `AVAudioMixerNode`, `AVAudioUnitTimePitch`, and standard iOS `.playAndRecord` (without
///   destabilizing `VoiceProcessingIO` output-format swaps or custom AU format conflicts).
/// - **Start-Before-Schedule**: Always `engine.prepare()` -> `engine.start()` FIRST, then
///   `scheduleSegment(..., at: nil)` -> `.play()` immediately so backing NEVER misses a future hostTime.
/// - **Full Studio Controls**: Supports 3-2-1 countdown, cueing from any lyric line, live
///   Pause/Resume, instant Restart, click-free 原唱/纯伴奏/跟唱 switching with anti-bleed mute guard,
///   and post-recording scrubbable remix + M4A/WAV export.
@MainActor
final class KaraokeAudioEngine: ObservableObject {
    static let shared = KaraokeAudioEngine()

    enum Phase: Equatable {
        case idle
        case countdown(Int)
        case recording(isPaused: Bool)
        case review(KaraokeRecording)

        var isRecordingOrPaused: Bool {
            if case .recording = self { return true }
            return false
        }

        var isActivelyRecording: Bool {
            if case .recording(let paused) = self { return !paused }
            return false
        }
    }

    enum GuideTrackKind: Equatable, Sendable {
        case none
        /// AI-separated isolated vocal stem (additive with accompaniment).
        case aiIsolatedVocal
        /// Full original vocal track synchronized alongside a pure/vocal-reduced accompaniment.
        case fullOriginalMix
    }

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "karaoke-engine")

    // MARK: - Published UI State

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var routeKind: KaraokeAudioRouteKind = .speaker
    @Published private(set) var estimatedLatencyMS: Double = 0
    @Published private(set) var isPlayingReview = false
    @Published private(set) var isPreviewingBacking = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var recordedDuration: TimeInterval = 0
    @Published private(set) var pitchReading: VocalPitchReading = .silent
    @Published private(set) var micSignalDetected = false
    @Published private(set) var inputLevel: Float = 0
    @Published private(set) var isMicMutedForOriginalGuide = false
    @Published private(set) var appliedAutoGainDB: Float = 0
    @Published private(set) var activeGuideTrackKind: GuideTrackKind = .none
    @Published private(set) var backingIsActuallyPlaying = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?

    @Published var guideMode: StemListeningMode = .accompaniment {
        didSet {
            applyBackingVolumes()
            syncCaptureStateFlags()
        }
    }
    /// Relative guide-vocal level in「跟唱」mode (0.15 ... 0.70, default 0.36).
    @Published var singAlongGuideLevel: Float = 0.36 {
        didSet { applyBackingVolumes() }
    }
    /// Manual/auto alignment offset between accompaniment and guide vocal (seconds).
    @Published var guideSyncOffsetSeconds: TimeInterval = 0 {
        didSet {
            if isPreviewingBacking, let sources = activePreparedSources {
                var updated = sources
                updated.guideSyncOffsetSeconds = guideSyncOffsetSeconds
                startPreviewPlayback(sources: updated, from: currentTime)
            }
        }
    }
    /// Enable 3-2-1 countdown before recording starts.
    @Published var countdownEnabled: Bool = true
    /// When ON, switching to「原唱」while recording writes silence frames to `vocal_raw.caf`
    /// so original vocals are NEVER recorded into the user's dry vocal track.
    @Published var muteMicDuringOriginalGuide: Bool = true {
        didSet { syncCaptureStateFlags() }
    }
    @Published var earReturnEnabled: Bool = false {
        didSet { applyMonitorGain() }
    }
    @Published var monitorVolume: Float = 0.75 {
        didSet { applyMonitorGain() }
    }
    @Published var mix: KaraokeMixSettings = KaraokeMixSettings() {
        didSet { applyLiveMixSettings(reloadPreset: oldValue.vocalEffect != mix.vocalEffect) }
    }
    @Published var pitchShiftSemitones: Int = 0 {
        didSet { applyBackingPitchAndSpeed() }
    }
    @Published var playbackSpeed: Double = 1.0 {
        didSet { applyBackingPitchAndSpeed() }
    }

    // MARK: - Active Session & Engines

    private var recordEngine: AVAudioEngine?
    private var backingPlayer: AVAudioPlayerNode?
    private var guideVocalPlayer: AVAudioPlayerNode?
    private var backingGainMixer: AVAudioMixerNode?
    private var guideGainMixer: AVAudioMixerNode?
    private var backingTimePitch: AVAudioUnitTimePitch?
    private var monitorMixer: AVAudioMixerNode?
    private var monitorEQ: AVAudioUnitEQ?
    private var monitorReverb: AVAudioUnitReverb?

    private var activeBackingFile: AVAudioFile?
    private var activeGuideFile: AVAudioFile?
    private var segmentAnchorTime: TimeInterval = 0
    private var takeStartOffset: TimeInterval = 0
    private var pausedAtTime: TimeInterval = 0
    private var countdownTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?

    private var vocalWriteQueue: DispatchQueue?
    private var captureController: CaptureControlBridge?

    // Preview engine (reuses the exact same PCM segment scheduler & gain mixer architecture)
    private var previewEngine: AVAudioEngine?
    private var previewBackingPlayer: AVAudioPlayerNode?
    private var previewGuidePlayer: AVAudioPlayerNode?
    private var previewBackingGain: AVAudioMixerNode?
    private var previewGuideGain: AVAudioMixerNode?
    private var previewTimePitch: AVAudioUnitTimePitch?
    private var previewStartOffset: TimeInterval = 0

    // Recording metadata for current take
    private var activeRecordingID: String?
    private var activeTrack: Track?
    private var activePreparedSources: KaraokePreparedSources?
    private var activeAccompanimentCopyURL: URL?

    // Post-recording review & remix engine
    private var reviewEngine: AVAudioEngine?
    private var reviewVocalPlayer: AVAudioPlayerNode?
    private var reviewAccompPlayer: AVAudioPlayerNode?
    private var reviewVocalEQ: AVAudioUnitEQ?
    private var reviewVocalReverb: AVAudioUnitReverb?
    private var reviewAutoGainDB: Float = 14.0
    private var reviewStartOffset: TimeInterval = 0
    #if os(iOS)
    private var didActivateAudioSession = false
    #endif

    private final class CaptureControlBridge: @unchecked Sendable {
        let queue: DispatchQueue
        let updateFlags: (_ isPaused: Bool, _ muteForOriginal: Bool) -> Void
        let beginWritingNow: () -> Void
        let closeFile: () -> Void

        init(
            queue: DispatchQueue,
            updateFlags: @escaping (_ isPaused: Bool, _ muteForOriginal: Bool) -> Void,
            beginWritingNow: @escaping () -> Void,
            closeFile: @escaping () -> Void
        ) {
            self.queue = queue
            self.updateFlags = updateFlags
            self.beginWritingNow = beginWritingNow
            self.closeFile = closeFile
        }
    }

    private init() {
        refreshAudioRoute()
        #if os(iOS)
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleRouteChanged()
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleAudioInterruption(note)
            }
        }
        #endif
    }

    // MARK: - Audio Route & Permission

    func refreshAudioRoute() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs
        if outputs.contains(where: { $0.portType == .headphones || $0.portType == .usbAudio || $0.portType == .headsetMic }) {
            routeKind = .wiredHeadphones
        } else if outputs.contains(where: { $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE }) {
            routeKind = .bluetooth
        } else {
            routeKind = .speaker
        }
        estimatedLatencyMS = (session.inputLatency + session.outputLatency + session.ioBufferDuration) * 1000.0
        #else
        routeKind = Self.detectMacOSOutputRoute()
        estimatedLatencyMS = routeKind == .bluetooth ? 140.0 : 12.0
        #endif
        if !routeKind.recommendedEarReturn && earReturnEnabled {
            // Protect against acoustic feedback howl if headphones were unplugged.
            earReturnEnabled = false
        }
    }

    #if os(iOS)
    private func handleRouteChanged() {
        refreshAudioRoute()
        applyMonitorGain()
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            if case .recording(let paused) = phase, !paused {
                pauseRecording()
                statusMessage = "通话或系统音频中断，录音已自动暂停"
            } else if isPreviewingBacking {
                stopPreviewPlayback()
            } else if isPlayingReview {
                stopReviewPlayback()
            }
        }
    }
    #endif

    #if os(macOS)
    private static func detectMacOSOutputRoute() -> KaraokeAudioRouteKind {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else {
            return .speaker
        }
        var transport: UInt32 = 0
        var tSize = UInt32(MemoryLayout<UInt32>.size)
        var tAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &tAddr, 0, nil, &tSize, &transport) == noErr {
            if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE {
                return .bluetooth
            }
            if transport == kAudioDeviceTransportTypeUSB || transport == kAudioDeviceTransportTypeThunderbolt {
                return .wiredHeadphones
            }
            if transport == kAudioDeviceTransportTypeBuiltIn {
                var dataSource: UInt32 = 0
                var dsSize = UInt32(MemoryLayout<UInt32>.size)
                var dsAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyDataSource,
                    mScope: kAudioObjectPropertyScopeOutput,
                    mElement: kAudioObjectPropertyElementMain
                )
                if AudioObjectGetPropertyData(deviceID, &dsAddr, 0, nil, &dsSize, &dataSource) == noErr {
                    if dataSource == 0x6864706E { return .wiredHeadphones }
                    return .speaker
                }
                return .speaker
            }
        }
        return .speaker
    }
    #endif

    func requestMicrophonePermission() async -> Bool {
        #if os(iOS)
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        } else {
            return await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        default:
            return false
        }
        #endif
    }

    // MARK: - Cue / Duration Binding (Idle State)

    func configurePreparedDuration(_ totalDuration: TimeInterval, guideKind: GuideTrackKind, guideOffset: TimeInterval) {
        if case .idle = phase {
            duration = max(0, totalDuration)
            activeGuideTrackKind = guideKind
            guideSyncOffsetSeconds = guideOffset
            if currentTime > duration { currentTime = 0 }
        }
    }

    /// Sets the cue position (e.g. tapping a lyric line or scrubbing while idle/previewing).
    func cueTo(time: TimeInterval, sources: KaraokePreparedSources? = nil) {
        let clamped = min(max(0, time), max(duration, 0))
        currentTime = clamped
        if isPreviewingBacking, let sources {
            startPreviewPlayback(sources: sources, from: clamped)
        }
    }

    // MARK: - Recording Lifecycle (Countdown -> Recording -> Pause/Resume -> Restart -> Finish)

    func beginSinging(track: Track, sources: KaraokePreparedSources, startAt: TimeInterval? = nil) async {
        stopPreviewPlayback()
        countdownTask?.cancel()
        countdownTask = nil
        errorMessage = nil

        let granted = await requestMicrophonePermission()
        guard granted else {
            errorMessage = "未获得麦克风权限，请在系统设置中允许 Coda 使用麦克风后再试"
            return
        }

        let cueOffset = max(0, min(startAt ?? currentTime, max(0, sources.duration - 1.0)))
        currentTime = cueOffset

        if countdownEnabled {
            phase = .countdown(3)
            countdownTask = Task { @MainActor [weak self] in
                guard let self else { return }
                for tick in [3, 2, 1] {
                    guard !Task.isCancelled else { return }
                    self.phase = .countdown(tick)
                    try? await Task.sleep(for: .milliseconds(720))
                }
                guard !Task.isCancelled else { return }
                self.countdownTask = nil
                await self.startRecordingNow(track: track, sources: sources, startOffset: cueOffset)
            }
        } else {
            await startRecordingNow(track: track, sources: sources, startOffset: cueOffset)
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        if case .countdown = phase {
            phase = .idle
        }
    }

    func startRecordingNow(track: Track, sources: KaraokePreparedSources, startOffset: TimeInterval = 0) async {
        stopPreviewPlayback()
        stopReviewPlayback()
        stopRecordEngineOnly()

        errorMessage = nil
        statusMessage = nil
        micSignalDetected = false
        backingIsActuallyPlaying = false
        recordedDuration = 0
        activeGuideTrackKind = sources.guideTrackKind
        activePreparedSources = sources
        guideSyncOffsetSeconds = sources.guideSyncOffsetSeconds
        takeStartOffset = max(0, startOffset)
        segmentAnchorTime = takeStartOffset
        pausedAtTime = takeStartOffset

        // Pause main music player & stem mixer cleanly while singing.
        PlayerService.shared.pause()
        StemMixerPlayer.shared.pause()

        // Configure iOS AVAudioSession cleanly for simultaneous full-fidelity playback + recording.
        // IMPORTANT: Keep mode `.default` and native hardware sample rate (do NOT force VoiceProcessingIO
        // or 44.1 kHz mismatch, which previously caused backing tracks to go completely silent on iOS!).
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
            // Include HFP option only when a Bluetooth headset is not purely A2DP or if needed for mic routing;
            // on AirPods, `.allowBluetoothA2DP` keeps high-quality 48kHz stereo backing on AirPods while
            // capturing crisp voice from iPhone mic (or wired headset mic when plugged in).
            if routeKind != .bluetooth {
                options.insert(.allowBluetooth)
            }
            try session.setCategory(.playAndRecord, mode: .default, options: options)
            try session.setPreferredIOBufferDuration(routeKind == .wiredHeadphones ? 0.005 : 0.012)
            try session.setActive(true)
            didActivateAudioSession = true
        } catch {
            errorMessage = "配置录音音频会话失败：\(error.localizedDescription)"
            RunLogStore.shared.log(category: .playback, level: .error, message: "K歌录音会话配置失败：\(error.localizedDescription)")
            return
        }
        #endif
        refreshAudioRoute()

        let recordingID = "rec-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6))"
        let folder = KaraokeRecordingStore.shared.folder(for: recordingID)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            errorMessage = "创建录音目录失败：\(error.localizedDescription)"
            return
        }

        let vocalDest = folder.appendingPathComponent("vocal_raw.caf")
        var copiedAccompURL: URL?
        if let accompPCM = sources.accompanimentPCMURL, FileManager.default.fileExists(atPath: accompPCM.path) {
            let dest = folder.appendingPathComponent("accompaniment.caf")
            try? FileManager.default.copyItem(at: accompPCM, to: dest)
            if FileManager.default.fileExists(atPath: dest.path) {
                copiedAccompURL = dest
            }
        }

        // Open canonical PCM files before constructing the engine graph.
        var backingFile: AVAudioFile?
        var guideFile: AVAudioFile?
        if let accompURL = sources.accompanimentPCMURL {
            backingFile = try? AVAudioFile(forReading: accompURL)
        }
        if let guideURL = sources.guideVocalPCMURL,
           guideURL.standardizedFileURL != sources.accompanimentPCMURL?.standardizedFileURL {
            guideFile = try? AVAudioFile(forReading: guideURL)
        }
        if guideFile == nil && sources.guideTrackKind != .none {
            activeGuideTrackKind = .none
        }

        // Build clean, 100% native Apple AVAudioEngine graph (NO custom AudioUnits, NO VoiceProcessingIO).
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwInputFormat = inputNode.outputFormat(forBus: 0)
        guard hwInputFormat.sampleRate > 0, hwInputFormat.channelCount > 0 else {
            errorMessage = "未检测到可用麦克风输入设备"
            return
        }
        let outBusFormat = engine.outputNode.inputFormat(forBus: 0)
        let graphSR = outBusFormat.sampleRate > 0 ? outBusFormat.sampleRate : (hwInputFormat.sampleRate > 0 ? hwInputFormat.sampleRate : 48_000)
        guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: graphSR, channels: 2) else {
            errorMessage = "初始化立体声输出格式失败"
            return
        }

        // Always attach native TimePitch (bypassed at 原调 1.0x for zero latency) so key changes work live.
        let backingSum = AVAudioMixerNode()
        let timePitch = AVAudioUnitTimePitch()
        timePitch.configureStudioPitchQuality()
        let needsTP = (pitchShiftSemitones != 0 || abs(playbackSpeed - 1.0) > 0.001)
        timePitch.rate = Float(min(max(playbackSpeed, 0.5), 2.0))
        timePitch.pitch = Float(pitchShiftSemitones) * 100
        timePitch.bypass = !needsTP

        engine.attach(backingSum)
        engine.attach(timePitch)
        engine.connect(backingSum, to: timePitch, format: stereoFormat)
        engine.connect(timePitch, to: engine.mainMixerNode, format: stereoFormat)

        var totalDuration = max(track.duration, sources.duration)
        var bPlayer: AVAudioPlayerNode?
        var bGain: AVAudioMixerNode?
        if let backingFile {
            let node = AVAudioPlayerNode()
            let gain = AVAudioMixerNode()
            node.volume = 1.0
            engine.attach(node)
            engine.attach(gain)
            engine.connect(node, to: gain, format: backingFile.processingFormat)
            engine.connect(gain, to: backingSum, format: stereoFormat)
            bPlayer = node
            bGain = gain
            totalDuration = max(totalDuration, Double(backingFile.length) / max(backingFile.processingFormat.sampleRate, 1))
        }

        var gPlayer: AVAudioPlayerNode?
        var gGain: AVAudioMixerNode?
        if let guideFile {
            let node = AVAudioPlayerNode()
            let gain = AVAudioMixerNode()
            node.volume = 1.0
            engine.attach(node)
            engine.attach(gain)
            engine.connect(node, to: gain, format: guideFile.processingFormat)
            engine.connect(gain, to: backingSum, format: stereoFormat)
            gPlayer = node
            gGain = gain
            totalDuration = max(totalDuration, Double(guideFile.length) / max(guideFile.processingFormat.sampleRate, 1))
        }

        // Optional real-time ear-return monitor chain (only wired when wired headphones + user enabled).
        var micUp: AVAudioMixerNode?
        var vEQ: AVAudioUnitEQ?
        var vComp: AVAudioUnitEffect?
        var vReverb: AVAudioUnitReverb?
        var mMixer: AVAudioMixerNode?
        if earReturnEnabled && routeKind == .wiredHeadphones {
            let up = AVAudioMixerNode()
            let eq = KaraokeMixdownExporter.makeVocalEQ(effect: mix.vocalEffect, noiseReduction: mix.noiseReductionEnabled)
            eq.globalGain = 10.0
            let comp = KaraokeMixdownExporter.makeVocalCompressor()
            let rev = AVAudioUnitReverb()
            rev.loadFactoryPreset(mix.vocalEffect.reverbPreset)
            rev.wetDryMix = mix.reverbWetMix
            let mon = AVAudioMixerNode()
            mon.outputVolume = monitorVolume

            engine.attach(up)
            engine.attach(eq)
            engine.attach(comp)
            engine.attach(rev)
            engine.attach(mon)
            engine.connect(inputNode, to: up, format: hwInputFormat)
            engine.connect(up, to: eq, format: stereoFormat)
            engine.connect(eq, to: comp, format: stereoFormat)
            engine.connect(comp, to: rev, format: stereoFormat)
            engine.connect(rev, to: mon, format: stereoFormat)
            engine.connect(mon, to: engine.mainMixerNode, format: stereoFormat)
            micUp = up
            vEQ = eq
            vComp = comp
            vReverb = rev
            mMixer = mon
        } else if earReturnEnabled && routeKind != .wiredHeadphones {
            earReturnEnabled = false
        }

        // Dedicated thread-safe vocal capture state owned strictly by `writeQueue`.
        final class CaptureState: @unchecked Sendable {
            let destURL: URL
            var file: AVAudioFile?
            var armed = false
            var isPaused = false
            var muteCapture = false
            var pitchBusy = false
            var framesWritten: Int64 = 0
            var sampleRate: Double = 48_000
            init(destURL: URL) { self.destURL = destURL }
        }
        let capture = CaptureState(destURL: vocalDest)
        capture.muteCapture = (guideMode == .original && muteMicDuringOriginalGuide && activeGuideTrackKind != .none)
        let writeQueue = DispatchQueue(label: "wow.caicai.coda.karaoke-capture", qos: .userInitiated)
        let pitchQueue = DispatchQueue(label: "wow.caicai.coda.karaoke-pitch", qos: .utility)

        // Install mic tap with `format: nil` so it ALWAYS matches live hardware input bus format.
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let src = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            let bufFormat = buffer.format
            let frames = Int(buffer.frameLength)
            let channels = Int(bufFormat.channelCount)
            guard let copy = AVAudioPCMBuffer(pcmFormat: bufFormat, frameCapacity: buffer.frameLength),
                  let dst = copy.floatChannelData else { return }
            copy.frameLength = buffer.frameLength

            var peak: Float = 0
            for c in 0..<channels {
                memcpy(dst[c], src[c], frames * MemoryLayout<Float>.size)
            }
            for i in 0..<frames {
                let a = abs(src[0][i])
                if a > peak { peak = a }
            }
            let bufSR = bufFormat.sampleRate

            writeQueue.async {
                guard capture.armed, !capture.isPaused else { return }
                if capture.file == nil {
                    capture.sampleRate = bufSR
                    let settings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: bufSR,
                        AVNumberOfChannelsKey: channels,
                        AVLinearPCMBitDepthKey: 32,
                        AVLinearPCMIsFloatKey: true,
                        AVLinearPCMIsBigEndianKey: false,
                        AVLinearPCMIsNonInterleaved: false
                    ]
                    capture.file = try? AVAudioFile(forWriting: capture.destURL, settings: settings,
                                                    commonFormat: .pcmFormatFloat32, interleaved: false)
                }
                guard let outFile = capture.file else { return }

                if capture.muteCapture {
                    for c in 0..<channels {
                        memset(dst[c], 0, frames * MemoryLayout<Float>.size)
                    }
                    try? outFile.write(from: copy)
                    capture.framesWritten += Int64(frames)
                    let recSec = Double(capture.framesWritten) / max(capture.sampleRate, 1)
                    Task { @MainActor [weak self] in
                        self?.pitchReading = .silent
                        self?.inputLevel = 0
                        self?.recordedDuration = recSec
                    }
                    return
                }

                try? outFile.write(from: copy)
                capture.framesWritten += Int64(frames)
                let recSec = Double(capture.framesWritten) / max(capture.sampleRate, 1)
                let normLevel = min(1, max(0, sqrtf(peak) * 1.45))

                if !capture.pitchBusy {
                    capture.pitchBusy = true
                    let mono = Array(UnsafeBufferPointer(start: dst[0], count: frames))
                    let voiceDetected = peak > 0.0025
                    pitchQueue.async {
                        let reading = VocalPitchTracker.detect(samples: mono, sampleRate: bufSR)
                        writeQueue.async { capture.pitchBusy = false }
                        Task { @MainActor [weak self] in
                            self?.pitchReading = reading
                            self?.inputLevel = normLevel
                            self?.recordedDuration = recSec
                            if voiceDetected { self?.micSignalDetected = true }
                        }
                    }
                } else {
                    Task { @MainActor [weak self] in
                        self?.inputLevel = normLevel
                    }
                }
            }
        }

        // CRITICAL STEP 1: Prepare & START the engine BEFORE scheduling player segments!
        do {
            engine.prepare()
            try engine.start()
        } catch {
            // If monitor chain caused a format conflict, strip monitor chain and retry cleanly.
            if let eq = vEQ, let comp = vComp, let rev = vReverb, let mon = mMixer {
                engine.disconnectNodeOutput(inputNode)
                if let up = micUp { engine.detach(up) }
                engine.detach(eq)
                engine.detach(comp)
                engine.detach(rev)
                engine.detach(mon)
                micUp = nil; vEQ = nil; vComp = nil; vReverb = nil; mMixer = nil
                earReturnEnabled = false
                do {
                    engine.prepare()
                    try engine.start()
                } catch {
                    inputNode.removeTap(onBus: 0)
                    errorMessage = "启动录音引擎失败：\(error.localizedDescription)"
                    RunLogStore.shared.log(category: .playback, level: .error, message: "K歌录音引擎启动失败：\(error.localizedDescription)")
                    return
                }
            } else {
                inputNode.removeTap(onBus: 0)
                errorMessage = "启动录音引擎失败：\(error.localizedDescription)"
                RunLogStore.shared.log(category: .playback, level: .error, message: "K歌录音引擎启动失败：\(error.localizedDescription)")
                return
            }
        }

        recordEngine = engine
        backingPlayer = bPlayer
        guideVocalPlayer = gPlayer
        backingGainMixer = bGain
        guideGainMixer = gGain
        backingTimePitch = timePitch
        monitorMixer = mMixer
        monitorEQ = vEQ
        monitorReverb = vReverb
        activeBackingFile = backingFile
        activeGuideFile = guideFile
        vocalWriteQueue = writeQueue
        activeRecordingID = recordingID
        activeTrack = track
        activeAccompanimentCopyURL = copiedAccompURL
        duration = max(totalDuration, 1.0)
        currentTime = takeStartOffset

        // Set initial gains BEFORE starting playback so there is zero pop or original vocal burst.
        applyBackingVolumes()
        applyMonitorGain()

        // CRITICAL STEP 2: Engine is running -> schedule segments at exact cue offset & play IMMEDIATELY!
        scheduleAndStartBacking(from: takeStartOffset)

        // Arm vocal capture synchronously right after backing players begin rendering!
        writeQueue.sync { capture.armed = true }

        captureController = CaptureControlBridge(
            queue: writeQueue,
            updateFlags: { paused, muted in
                writeQueue.async {
                    capture.isPaused = paused
                    capture.muteCapture = muted
                }
            },
            beginWritingNow: {
                writeQueue.sync {
                    capture.isPaused = false
                    capture.armed = true
                }
            },
            closeFile: {
                writeQueue.sync {
                    capture.armed = false
                    capture.file = nil
                }
            }
        )

        // Auto-estimate hardware round-trip I/O latency for post-recording vocal alignment.
        let hwLatencyMS = (inputNode.presentationLatency + engine.outputNode.presentationLatency) * 1000.0
        if routeKind == .bluetooth {
            mix.vocalLatencyOffsetMS = -min(240, max(120, hwLatencyMS > 20 ? hwLatencyMS : estimatedLatencyMS))
        } else if hwLatencyMS > 5 && hwLatencyMS < 250 {
            mix.vocalLatencyOffsetMS = -hwLatencyMS.rounded()
        } else {
            mix.vocalLatencyOffsetMS = -35
        }

        phase = .recording(isPaused: false)
        backingIsActuallyPlaying = bPlayer?.isPlaying ?? gPlayer?.isPlaying ?? false
        syncCaptureStateFlags()
        statusMessage = backingFile == nil ? "清唱录音中" : "K 歌录音中"

        RunLogStore.shared.log(
            category: .playback,
            level: .info,
            message: "K歌录音已启动：路由=\(routeKind.shortBadge) 伴奏播放=\(backingIsActuallyPlaying) 双轨=\(activeGuideTrackKind != .none) 模式=\(guideMode.rawValue) 起点=\(String(format: "%.1fs", takeStartOffset))"
        )

        startRecordingClock()
    }

    /// Pauses both backing tracks and vocal writing cleanly without losing what was already recorded.
    func pauseRecording() {
        guard case .recording(let paused) = phase, !paused else { return }
        pausedAtTime = currentTime
        captureController?.updateFlags(true, isMicMutedForOriginalGuide)
        backingPlayer?.stop()
        guideVocalPlayer?.stop()
        clockTask?.cancel()
        clockTask = nil
        backingIsActuallyPlaying = false
        pitchReading = .silent
        inputLevel = 0
        phase = .recording(isPaused: true)
        statusMessage = "录音已暂停，点击「继续唱」可无缝接唱"
    }

    /// Resumes backing playback and vocal capture seamlessly from the paused timestamp.
    func resumeRecording() {
        guard case .recording(let paused) = phase, paused,
              let engine = recordEngine else { return }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                errorMessage = "恢复录音失败：\(error.localizedDescription)"
                return
            }
        }
        segmentAnchorTime = pausedAtTime
        applyBackingVolumes()
        scheduleAndStartBacking(from: pausedAtTime)
        captureController?.updateFlags(false, computeShouldMuteForOriginal())
        backingIsActuallyPlaying = backingPlayer?.isPlaying ?? guideVocalPlayer?.isPlaying ?? false
        phase = .recording(isPaused: false)
        syncCaptureStateFlags()
        statusMessage = "K 歌录音中"
        startRecordingClock()
    }

    func togglePauseRecording() {
        guard case .recording(let paused) = phase else { return }
        if paused {
            resumeRecording()
        } else {
            pauseRecording()
        }
    }

    /// Discards the current in-progress take and restarts cleanly from the start (or cue offset).
    func restartRecording(fromStart: Bool = true) async {
        guard let track = activeTrack, let sources = activePreparedSources else {
            stopAll()
            return
        }
        let discardID = activeRecordingID
        stopRecordEngineOnly()
        if let discardID {
            try? FileManager.default.removeItem(at: KaraokeRecordingStore.shared.folder(for: discardID))
        }
        phase = .idle
        let targetOffset = fromStart ? 0 : takeStartOffset
        currentTime = targetOffset
        await beginSinging(track: track, sources: sources, startAt: targetOffset)
    }

    func finishRecording(lyrics: ParsedLyrics? = nil) {
        guard case .recording = phase, let id = activeRecordingID, let track = activeTrack else { return }
        let finalDur = max(1.0, recordedDuration > 0.5 ? recordedDuration : max(1.0, currentTime - takeStartOffset))
        let startOffset = takeStartOffset
        let accompName = activeAccompanimentCopyURL?.lastPathComponent
        stopRecordEngineOnly()

        let recording = KaraokeRecording(
            id: id,
            title: track.name,
            artist: track.artistNames,
            coverURL: track.album.picUrl,
            createdAt: Date(),
            duration: finalDur,
            vocalFileName: "vocal_raw.caf",
            accompanimentFileName: accompName,
            mix: mix,
            accompanimentStartOffset: startOffset
        )
        KaraokeRecordingStore.shared.saveRecording(recording)
        if let lyrics, !lyrics.lines.isEmpty {
            KaraokeRecordingStore.shared.saveLyrics(lyrics, for: id)
        }
        duration = finalDur
        currentTime = 0
        phase = .review(recording)
        statusMessage = "录制完成，可拖动进度条试听、调人声与伴奏比例或对齐延迟后导出"
    }

    func enterReview(recording: KaraokeRecording) {
        stopAll()
        mix = recording.mix
        duration = max(recording.duration, 0.1)
        currentTime = 0
        phase = .review(recording)
    }

    // MARK: - Backing Segment Scheduler (Shared for Start & Resume)

    private func scheduleAndStartBacking(from offset: TimeInterval) {
        guard let engine = recordEngine, engine.isRunning else { return }
        backingPlayer?.stop()
        guideVocalPlayer?.stop()

        if let bNode = backingPlayer, let bFile = activeBackingFile {
            let sr = bFile.processingFormat.sampleRate
            let startFrame = AVAudioFramePosition(min(Double(max(0, bFile.length - 1)), max(0, offset) * sr))
            let remaining = AVAudioFrameCount(max(0, bFile.length - startFrame))
            if remaining > 0 {
                bNode.scheduleSegment(bFile, startingFrame: startFrame, frameCount: remaining, at: nil)
                bNode.play()
            }
        }

        if let gNode = guideVocalPlayer, let gFile = activeGuideFile {
            let sr = gFile.processingFormat.sampleRate
            let adjusted = offset + guideSyncOffsetSeconds
            if adjusted >= 0 {
                let startFrame = AVAudioFramePosition(min(Double(max(0, gFile.length - 1)), adjusted * sr))
                let remaining = AVAudioFrameCount(max(0, gFile.length - startFrame))
                if remaining > 0 {
                    gNode.scheduleSegment(gFile, startingFrame: startFrame, frameCount: remaining, at: nil)
                    gNode.play()
                }
            } else {
                // Guide starts slightly after accompaniment -> schedule with small sample delay on guide node.
                let delayFrames = AVAudioFramePosition((-adjusted) * sr)
                let remaining = AVAudioFrameCount(max(0, gFile.length))
                if remaining > 0 {
                    gNode.scheduleSegment(gFile, startingFrame: 0, frameCount: remaining,
                                          at: AVAudioTime(sampleTime: delayFrames, atRate: sr))
                    gNode.play()
                }
            }
        }
    }

    private func startRecordingClock() {
        let wallStart = ProcessInfo.processInfo.systemUptime
        let anchor = segmentAnchorTime
        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, case .recording(let paused) = self.phase, !paused else { return }
                if let player = self.backingPlayer ?? self.guideVocalPlayer,
                   player.isPlaying,
                   let nt = player.lastRenderTime, nt.isSampleTimeValid,
                   let pt = player.playerTime(forNodeTime: nt), pt.sampleRate > 0 {
                    let elapsed = Double(pt.sampleTime) / pt.sampleRate
                    if elapsed >= 0 {
                        let nextTime = anchor + elapsed
                        self.currentTime = min(nextTime, max(self.duration, nextTime))
                        self.backingIsActuallyPlaying = true
                        if self.duration > 2 && nextTime >= self.duration - 0.15 {
                            self.finishRecording()
                            return
                        }
                        continue
                    }
                }
                let fallback = anchor + (ProcessInfo.processInfo.systemUptime - wallStart) * self.playbackSpeed
                self.currentTime = min(fallback, max(self.duration, fallback))
            }
        }
    }

    // MARK: - Pre-Recording Audition (Test 原唱 / 纯伴奏 / 跟唱 & Key Live)

    func togglePreviewPlayback(sources: KaraokePreparedSources) {
        if isPreviewingBacking {
            stopPreviewPlayback()
        } else {
            startPreviewPlayback(sources: sources, from: currentTime)
        }
    }

    func startPreviewPlayback(sources: KaraokePreparedSources, from offset: TimeInterval) {
        guard case .idle = phase else { return }
        guard let accompURL = sources.accompanimentPCMURL,
              let aFile = try? AVAudioFile(forReading: accompURL) else {
            errorMessage = "尚未加载可试听的伴奏音频"
            return
        }
        stopPreviewPlayback()
        PlayerService.shared.pause()
        StemMixerPlayer.shared.pause()

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if (try? session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])) == nil {
            try? session.setCategory(.playback, mode: .default, options: [])
        }
        try? session.setActive(true)
        didActivateAudioSession = true
        #endif
        errorMessage = nil

        let engine = AVAudioEngine()
        let outSR = engine.outputNode.inputFormat(forBus: 0).sampleRate
        let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: outSR > 0 ? outSR : 48_000, channels: 2)!
        let sumMixer = AVAudioMixerNode()
        let tp = AVAudioUnitTimePitch()
        tp.configureStudioPitchQuality()
        let needsTP = (pitchShiftSemitones != 0 || abs(playbackSpeed - 1.0) > 0.001)
        tp.rate = Float(min(max(playbackSpeed, 0.5), 2.0))
        tp.pitch = Float(pitchShiftSemitones) * 100
        tp.bypass = !needsTP

        engine.attach(sumMixer)
        engine.attach(tp)
        engine.connect(sumMixer, to: tp, format: stereoFormat)
        engine.connect(tp, to: engine.mainMixerNode, format: stereoFormat)

        let bNode = AVAudioPlayerNode()
        let bGain = AVAudioMixerNode()
        bNode.volume = 1.0
        engine.attach(bNode)
        engine.attach(bGain)
        engine.connect(bNode, to: bGain, format: aFile.processingFormat)
        engine.connect(bGain, to: sumMixer, format: stereoFormat)

        var gNode: AVAudioPlayerNode?
        var gGain: AVAudioMixerNode?
        var gFile: AVAudioFile?
        var effectiveKind = sources.guideTrackKind
        if let guideURL = sources.guideVocalPCMURL,
           guideURL.standardizedFileURL != accompURL.standardizedFileURL,
           let opened = try? AVAudioFile(forReading: guideURL) {
            let node = AVAudioPlayerNode()
            let gain = AVAudioMixerNode()
            node.volume = 1.0
            engine.attach(node)
            engine.attach(gain)
            engine.connect(node, to: gain, format: opened.processingFormat)
            engine.connect(gain, to: sumMixer, format: stereoFormat)
            gNode = node
            gGain = gain
            gFile = opened
        } else if effectiveKind != .none {
            effectiveKind = .none
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            errorMessage = "试听启动失败：\(error.localizedDescription)"
            return
        }

        activeGuideTrackKind = effectiveKind
        activePreparedSources = sources
        guideSyncOffsetSeconds = sources.guideSyncOffsetSeconds
        previewEngine = engine
        previewBackingPlayer = bNode
        previewGuidePlayer = gNode
        previewBackingGain = bGain
        previewGuideGain = gGain
        previewTimePitch = tp
        applyBackingVolumes()

        let fileDuration = Double(aFile.length) / max(aFile.processingFormat.sampleRate, 1)
        let clampedOffset = min(max(0, offset), max(0, fileDuration - 0.5))
        previewStartOffset = clampedOffset

        let aSR = aFile.processingFormat.sampleRate
        let aStart = AVAudioFramePosition(clampedOffset * aSR)
        let aRem = AVAudioFrameCount(max(0, aFile.length - aStart))
        if aRem > 0 {
            bNode.scheduleSegment(aFile, startingFrame: aStart, frameCount: aRem, at: nil)
            bNode.play()
        }
        if let gNode, let gFile {
            let gSR = gFile.processingFormat.sampleRate
            let gAdjusted = clampedOffset + guideSyncOffsetSeconds
            if gAdjusted >= 0 {
                let gStart = AVAudioFramePosition(min(Double(max(0, gFile.length - 1)), gAdjusted * gSR))
                let gRem = AVAudioFrameCount(max(0, gFile.length - gStart))
                if gRem > 0 {
                    gNode.scheduleSegment(gFile, startingFrame: gStart, frameCount: gRem, at: nil)
                    gNode.play()
                }
            } else {
                let delayFrames = AVAudioFramePosition((-gAdjusted) * gSR)
                let gRem = AVAudioFrameCount(max(0, gFile.length))
                if gRem > 0 {
                    gNode.scheduleSegment(gFile, startingFrame: 0, frameCount: gRem,
                                          at: AVAudioTime(sampleTime: delayFrames, atRate: gSR))
                    gNode.play()
                }
            }
        }

        duration = fileDuration
        currentTime = clampedOffset
        isPreviewingBacking = true

        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard let self, self.isPreviewingBacking,
                      let node = self.previewBackingPlayer,
                      let nt = node.lastRenderTime, nt.isSampleTimeValid,
                      let pt = node.playerTime(forNodeTime: nt), pt.sampleRate > 0 else { continue }
                let t = self.previewStartOffset + max(0, Double(pt.sampleTime) / pt.sampleRate)
                self.currentTime = min(t, self.duration)
                if self.duration > 0 && t >= self.duration - 0.1 {
                    self.stopPreviewPlayback()
                    self.currentTime = 0
                }
            }
        }
    }

    func stopPreviewPlayback() {
        if isPreviewingBacking {
            clockTask?.cancel()
            clockTask = nil
        }
        previewBackingPlayer?.stop()
        previewGuidePlayer?.stop()
        previewEngine?.stop()
        previewEngine = nil
        previewBackingPlayer = nil
        previewGuidePlayer = nil
        previewBackingGain = nil
        previewGuideGain = nil
        previewTimePitch = nil
        isPreviewingBacking = false
    }

    // MARK: - Post-Recording Review & Live Remix

    func toggleReviewPlayback() {
        guard case .review(let recording) = phase else { return }
        if isPlayingReview {
            stopReviewPlayback()
        } else {
            startReviewPlayback(recording: recording, from: currentTime >= duration - 0.3 ? 0 : currentTime)
        }
    }

    func seekReview(to targetTime: TimeInterval) {
        guard case .review(let recording) = phase else { return }
        let clamped = min(max(0, targetTime), max(0, duration))
        let wasPlaying = isPlayingReview
        currentTime = clamped
        if wasPlaying {
            startReviewPlayback(recording: recording, from: clamped)
        }
    }

    func reapplyReviewLatencyIfPlaying() {
        guard isPlayingReview, case .review(let recording) = phase else { return }
        startReviewPlayback(recording: recording, from: currentTime)
    }

    func startReviewPlayback(recording: KaraokeRecording, from offset: TimeInterval = 0) {
        stopReviewPlayback()
        PlayerService.shared.pause()
        StemMixerPlayer.shared.pause()

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if (try? session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])) == nil {
            try? session.setCategory(.playback, mode: .default, options: [])
        }
        try? session.setActive(true)
        didActivateAudioSession = true
        #endif

        let vocalURL = KaraokeRecordingStore.shared.vocalURL(for: recording)
        guard FileManager.default.fileExists(atPath: vocalURL.path),
              let vFile = try? AVAudioFile(forReading: vocalURL) else {
            errorMessage = "找不到录音人声文件"
            return
        }

        let engine = AVAudioEngine()
        let autoGain = KaraokeMixdownExporter.recommendedAutoGainDB(for: vocalURL)
        reviewAutoGainDB = autoGain
        appliedAutoGainDB = autoGain

        let vNode = AVAudioPlayerNode()
        let vUpMixer = AVAudioMixerNode()
        let vEQ = KaraokeMixdownExporter.makeVocalEQ(effect: mix.vocalEffect, noiseReduction: mix.noiseReductionEnabled)
        let vComp = KaraokeMixdownExporter.makeVocalCompressor()
        let vReverb = AVAudioUnitReverb()
        vReverb.loadFactoryPreset(mix.vocalEffect.reverbPreset)
        vReverb.wetDryMix = mix.reverbWetMix
        vReverb.bypass = mix.reverbWetMix < 0.5

        let limiterDesc = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0
        )
        let outLimiter = AVAudioUnitEffect(audioComponentDescription: limiterDesc)

        engine.attach(vNode)
        engine.attach(vUpMixer)
        engine.attach(vEQ)
        engine.attach(vComp)
        engine.attach(vReverb)
        engine.attach(outLimiter)

        KaraokeMixdownExporter.applyVocalGain(volume: mix.vocalVolume, autoGainDB: autoGain, player: vNode, eq: vEQ)
        engine.connect(vNode, to: vUpMixer, format: vFile.processingFormat)
        engine.connect(vUpMixer, to: vEQ, format: nil)
        engine.connect(vEQ, to: vComp, format: nil)
        engine.connect(vComp, to: vReverb, format: nil)
        engine.connect(vReverb, to: engine.mainMixerNode, format: nil)

        var aNode: AVAudioPlayerNode?
        var aFile: AVAudioFile?
        if let aURL = KaraokeRecordingStore.shared.accompanimentURL(for: recording),
           FileManager.default.fileExists(atPath: aURL.path),
           let file = try? AVAudioFile(forReading: aURL) {
            let node = AVAudioPlayerNode()
            node.volume = mix.accompanimentVolume
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
            aNode = node
            aFile = file
        }
        engine.connect(engine.mainMixerNode, to: outLimiter, format: nil)
        engine.connect(outLimiter, to: engine.outputNode, format: nil)

        do {
            engine.prepare()
            try engine.start()
        } catch {
            errorMessage = "回听引擎启动失败：\(error.localizedDescription)"
            return
        }

        let vSR = vFile.processingFormat.sampleRate
        let offsetSec = mix.vocalLatencyOffsetMS / 1000.0
        let rawVocalSeek = offset - offsetSec
        let vocalStartDelay: TimeInterval = rawVocalSeek < 0 ? -rawVocalSeek : 0
        let vSeekPos = max(0, rawVocalSeek)
        let vStart = AVAudioFramePosition(min(Double(max(0, vFile.length - 1)), vSeekPos * vSR))
        let vRem = AVAudioFrameCount(max(0, vFile.length - vStart))
        if vRem > 0 {
            if vocalStartDelay > 0.002 {
                let delaySamples = AVAudioFramePosition(vocalStartDelay * vSR)
                vNode.scheduleSegment(vFile, startingFrame: vStart, frameCount: vRem,
                                      at: AVAudioTime(sampleTime: delaySamples, atRate: vSR))
            } else {
                vNode.scheduleSegment(vFile, startingFrame: vStart, frameCount: vRem, at: nil)
            }
            vNode.play()
        }

        if let aNode, let aFile {
            let aSR = aFile.processingFormat.sampleRate
            let accompPos = max(0, recording.accompanimentStartOffset + offset)
            let aStart = AVAudioFramePosition(min(Double(max(0, aFile.length - 1)), accompPos * aSR))
            let aRem = AVAudioFrameCount(max(0, aFile.length - aStart))
            if aRem > 0 {
                aNode.scheduleSegment(aFile, startingFrame: aStart, frameCount: aRem, at: nil)
                aNode.play()
            }
        }

        reviewEngine = engine
        reviewVocalPlayer = vNode
        reviewAccompPlayer = aNode
        reviewVocalEQ = vEQ
        reviewVocalReverb = vReverb
        reviewStartOffset = offset
        duration = max(recording.duration, 0.1)
        currentTime = min(offset, duration)
        isPlayingReview = true

        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, self.isPlayingReview else { return }
                let clockNode = self.reviewAccompPlayer ?? self.reviewVocalPlayer
                guard let node = clockNode,
                      let nt = node.lastRenderTime, nt.isSampleTimeValid,
                      let pt = node.playerTime(forNodeTime: nt),
                      pt.sampleRate > 0 else { continue }
                let elapsed = Double(pt.sampleTime) / pt.sampleRate
                guard elapsed >= 0 else { continue }
                let pos = self.reviewStartOffset + elapsed
                self.currentTime = min(max(self.reviewStartOffset, pos), self.duration)
                if self.duration > 0 && pos >= self.duration {
                    self.stopReviewPlayback()
                    self.currentTime = 0
                }
            }
        }
    }

    func stopReviewPlayback() {
        clockTask?.cancel()
        clockTask = nil
        reviewVocalPlayer?.stop()
        reviewAccompPlayer?.stop()
        reviewEngine?.stop()
        reviewEngine = nil
        reviewVocalPlayer = nil
        reviewAccompPlayer = nil
        reviewVocalEQ = nil
        reviewVocalReverb = nil
        isPlayingReview = false
    }

    // MARK: - Teardown & Session Restore

    func stopAll() {
        countdownTask?.cancel()
        countdownTask = nil
        stopPreviewPlayback()
        stopRecordEngineOnly()
        stopReviewPlayback()
        phase = .idle
        pitchReading = .silent
        isMicMutedForOriginalGuide = false
        backingIsActuallyPlaying = false
        currentTime = 0
        recordedDuration = 0
        #if os(iOS)
        if didActivateAudioSession {
            didActivateAudioSession = false
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            if (try? session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])) == nil {
                try? session.setCategory(.playback, mode: .default, options: [])
            }
            NowPlayingManager.shared.reassertRemoteCommands()
        }
        #endif
    }

    private func stopRecordEngineOnly() {
        clockTask?.cancel()
        clockTask = nil
        recordEngine?.inputNode.removeTap(onBus: 0)
        backingPlayer?.stop()
        guideVocalPlayer?.stop()
        recordEngine?.stop()
        if let ctrl = captureController {
            ctrl.closeFile()
            captureController = nil
        } else {
            vocalWriteQueue?.sync {}
        }
        vocalWriteQueue = nil
        recordEngine = nil
        backingPlayer = nil
        guideVocalPlayer = nil
        backingGainMixer = nil
        guideGainMixer = nil
        backingTimePitch = nil
        monitorMixer = nil
        monitorEQ = nil
        monitorReverb = nil
        activeBackingFile = nil
        activeGuideFile = nil
        isMicMutedForOriginalGuide = false
        backingIsActuallyPlaying = false
        pitchReading = .silent
        inputLevel = 0
    }

    // MARK: - Live Mixing & Guide Switching

    private func computeShouldMuteForOriginal() -> Bool {
        phase.isRecordingOrPaused
            && muteMicDuringOriginalGuide
            && (guideMode == .original)
            && (activeGuideTrackKind != .none)
    }

    private func syncCaptureStateFlags() {
        let shouldMute = computeShouldMuteForOriginal()
        isMicMutedForOriginalGuide = shouldMute
        let paused: Bool
        if case .recording(let isPaused) = phase {
            paused = isPaused
        } else {
            paused = false
        }
        captureController?.updateFlags(paused, shouldMute)
    }

    private func applyMonitorGain() {
        monitorMixer?.outputVolume = (earReturnEnabled && routeKind == .wiredHeadphones) ? monitorVolume : 0.0
    }

    private func applyBackingVolumes() {
        let baseVol = min(1.2, max(0.0, mix.accompanimentVolume))
        let guideRatio = min(0.75, max(0.15, singAlongGuideLevel))
        let bGainVal: Float
        let gGainVal: Float

        switch activeGuideTrackKind {
        case .aiIsolatedVocal:
            bGainVal = baseVol
            switch guideMode {
            case .original: gGainVal = baseVol
            case .accompaniment: gGainVal = 0.0
            case .singAlong: gGainVal = baseVol * guideRatio
            case .vocalsOnly: gGainVal = baseVol
            }

        case .fullOriginalMix:
            switch guideMode {
            case .accompaniment:
                bGainVal = baseVol
                gGainVal = 0.0
            case .singAlong:
                bGainVal = baseVol * 0.78
                gGainVal = baseVol * guideRatio
            case .original, .vocalsOnly:
                bGainVal = 0.0
                gGainVal = baseVol
            }

        case .none:
            bGainVal = baseVol
            gGainVal = 0.0
        }

        backingGainMixer?.outputVolume = bGainVal
        guideGainMixer?.outputVolume = gGainVal
        previewBackingGain?.outputVolume = bGainVal
        previewGuideGain?.outputVolume = gGainVal
    }

    private func applyBackingPitchAndSpeed() {
        let needsTP = (pitchShiftSemitones != 0 || abs(playbackSpeed - 1.0) > 0.001)
        for tp in [backingTimePitch, previewTimePitch].compactMap({ $0 }) {
            tp.rate = Float(min(max(playbackSpeed, 0.5), 2.0))
            tp.pitch = Float(pitchShiftSemitones) * 100
            tp.bypass = !needsTP
        }
    }

    private func applyLiveMixSettings(reloadPreset: Bool = true) {
        applyBackingVolumes()
        if reloadPreset { monitorReverb?.loadFactoryPreset(mix.vocalEffect.reverbPreset) }
        monitorReverb?.wetDryMix = mix.reverbWetMix
        KaraokeMixdownExporter.applyVocalGain(
            volume: mix.vocalVolume,
            autoGainDB: reviewAutoGainDB,
            player: reviewVocalPlayer,
            eq: reviewVocalEQ
        )
        reviewAccompPlayer?.volume = min(1.2, max(0.0, mix.accompanimentVolume))
        if reloadPreset { reviewVocalReverb?.loadFactoryPreset(mix.vocalEffect.reverbPreset) }
        reviewVocalReverb?.wetDryMix = mix.reverbWetMix
        reviewVocalReverb?.bypass = mix.reverbWetMix < 0.5
        for eq in [reviewVocalEQ, monitorEQ].compactMap({ $0 }) {
            let g = mix.vocalEffect.eqGains
            eq.bands[0].bypass = !mix.noiseReductionEnabled
            eq.bands[1].gain = g.low
            eq.bands[2].gain = g.presence
            eq.bands[3].gain = g.air
        }
        if case .review(let rec) = phase {
            KaraokeRecordingStore.shared.updateMix(rec.id, mix: mix)
        }
    }
}
