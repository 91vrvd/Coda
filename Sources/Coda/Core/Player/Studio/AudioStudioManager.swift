import Combine
import Foundation
import os

/// Central coordinator for Professional Audio Effects (EQ / Spatial / Reverb /
/// Device Optimization / Dynamics) and Pro Playback Tuning (Semitone / Cents /
/// Speed / Formant / Balance / Width / AB Loop / BPM & Key / Per-Track Memory).
///
/// Designed for zero overhead at rest: when effects are disabled and tuning is
/// at default unity, every DSP unit is bypassed.
@MainActor
final class AudioStudioManager: ObservableObject {
    static let shared = AudioStudioManager()

    private struct PersistedState: Codable {
        var fxEnabled: Bool = false
        var equalizerEnabled = true
        var simpleEqualizer = false
        var selectedPresetID: String = AudioEffectPreset.flat.id
        var eqGains: [Float] = [Float](repeating: 0, count: 10)
        var preampDB: Float = 0
        var reverbKind: AudioReverbKind = .off
        var reverbWetMix: Float = 0
        var spatialMode: AudioSpatialMode = .off
        var spatialDepth: Float = 0
        var stereoWidth: Float = 1.0
        var bassPunch: Float = 0
        var detailExciter: Float = 0
        var tubeWarmth: Float = 0
        var transientClarity: Float = 0
        var dynamicsMode: DynamicsMode = .off
        var deviceProfile: DeviceOptimizationProfile = .none
        var antiClippingEnabled: Bool = true
        var customPresets: [AudioEffectPreset] = []
        var rememberPerTrackTuning: Bool = true
        var trackTunings: [String: ProTuningSettings] = [:]
        var customTuningPresets: [ProTuningPreset] = []

        init(
            fxEnabled: Bool = false,
            equalizerEnabled: Bool = true,
            simpleEqualizer: Bool = false,
            selectedPresetID: String = AudioEffectPreset.flat.id,
            eqGains: [Float] = [Float](repeating: 0, count: 10),
            preampDB: Float = 0,
            reverbKind: AudioReverbKind = .off,
            reverbWetMix: Float = 0,
            spatialMode: AudioSpatialMode = .off,
            spatialDepth: Float = 0,
            stereoWidth: Float = 1.0,
            bassPunch: Float = 0,
            detailExciter: Float = 0,
            tubeWarmth: Float = 0,
            transientClarity: Float = 0,
            dynamicsMode: DynamicsMode = .off,
            deviceProfile: DeviceOptimizationProfile = .none,
            antiClippingEnabled: Bool = true,
            customPresets: [AudioEffectPreset] = [],
            rememberPerTrackTuning: Bool = true,
            trackTunings: [String: ProTuningSettings] = [:],
            customTuningPresets: [ProTuningPreset] = []
        ) {
            self.fxEnabled = fxEnabled
            self.equalizerEnabled = equalizerEnabled
            self.simpleEqualizer = simpleEqualizer
            self.selectedPresetID = selectedPresetID
            self.eqGains = eqGains
            self.preampDB = preampDB
            self.reverbKind = reverbKind
            self.reverbWetMix = reverbWetMix
            self.spatialMode = spatialMode
            self.spatialDepth = spatialDepth
            self.stereoWidth = stereoWidth
            self.bassPunch = bassPunch
            self.detailExciter = detailExciter
            self.tubeWarmth = tubeWarmth
            self.transientClarity = transientClarity
            self.dynamicsMode = dynamicsMode
            self.deviceProfile = deviceProfile
            self.antiClippingEnabled = antiClippingEnabled
            self.customPresets = customPresets
            self.rememberPerTrackTuning = rememberPerTrackTuning
            self.trackTunings = trackTunings
            self.customTuningPresets = customTuningPresets
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            fxEnabled = try c.decodeIfPresent(Bool.self, forKey: .fxEnabled) ?? false
            equalizerEnabled = try c.decodeIfPresent(Bool.self, forKey: .equalizerEnabled) ?? true
            simpleEqualizer = try c.decodeIfPresent(Bool.self, forKey: .simpleEqualizer) ?? false
            selectedPresetID = try c.decodeIfPresent(String.self, forKey: .selectedPresetID) ?? AudioEffectPreset.flat.id
            eqGains = try c.decodeIfPresent([Float].self, forKey: .eqGains) ?? [Float](repeating: 0, count: 10)
            preampDB = try c.decodeIfPresent(Float.self, forKey: .preampDB) ?? 0
            reverbKind = try c.decodeIfPresent(AudioReverbKind.self, forKey: .reverbKind) ?? .off
            reverbWetMix = try c.decodeIfPresent(Float.self, forKey: .reverbWetMix) ?? 0
            spatialMode = try c.decodeIfPresent(AudioSpatialMode.self, forKey: .spatialMode) ?? .off
            spatialDepth = try c.decodeIfPresent(Float.self, forKey: .spatialDepth) ?? 0
            stereoWidth = try c.decodeIfPresent(Float.self, forKey: .stereoWidth) ?? 1.0
            bassPunch = try c.decodeIfPresent(Float.self, forKey: .bassPunch) ?? 0
            detailExciter = try c.decodeIfPresent(Float.self, forKey: .detailExciter) ?? 0
            tubeWarmth = try c.decodeIfPresent(Float.self, forKey: .tubeWarmth) ?? 0
            transientClarity = try c.decodeIfPresent(Float.self, forKey: .transientClarity) ?? 0
            dynamicsMode = try c.decodeIfPresent(DynamicsMode.self, forKey: .dynamicsMode) ?? .off
            deviceProfile = try c.decodeIfPresent(DeviceOptimizationProfile.self, forKey: .deviceProfile) ?? .none
            antiClippingEnabled = try c.decodeIfPresent(Bool.self, forKey: .antiClippingEnabled) ?? true
            customPresets = try c.decodeIfPresent([AudioEffectPreset].self, forKey: .customPresets) ?? []
            rememberPerTrackTuning = try c.decodeIfPresent(Bool.self, forKey: .rememberPerTrackTuning) ?? true
            trackTunings = try c.decodeIfPresent([String: ProTuningSettings].self, forKey: .trackTunings) ?? [:]
            customTuningPresets = try c.decodeIfPresent([ProTuningPreset].self, forKey: .customTuningPresets) ?? []
        }
    }

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "audio-studio")

    // MARK: - Published FX State

    @Published var fxEnabled: Bool = false { didSet { if !isBatchUpdating { broadcast(); persistState(immediate: true) } } }
    @Published var equalizerEnabled = true { didSet { if !isBatchUpdating { broadcast(); persistState(immediate: true) } } }
    @Published var simpleEqualizer = false { didSet { if !isBatchUpdating { persistState(immediate: true) } } }
    @Published var selectedPresetID: String = AudioEffectPreset.flat.id
    @Published var eqGains: [Float] = [Float](repeating: 0, count: 10) { didSet { persistAndBroadcast() } }
    @Published var preampDB: Float = 0 { didSet { persistAndBroadcast() } }
    @Published var reverbKind: AudioReverbKind = .off { didSet { persistAndBroadcast() } }
    @Published var reverbWetMix: Float = 0 { didSet { persistAndBroadcast() } }
    @Published var spatialMode: AudioSpatialMode = .off { didSet { persistAndBroadcast() } }
    @Published var spatialDepth: Float = 0 { didSet { persistAndBroadcast() } }
    @Published var effectStereoWidth: Float = 1.0 { didSet { persistAndBroadcast() } }
    @Published var bassPunch: Float = 0 { didSet { persistAndBroadcast() } }
    @Published var detailExciter: Float = 0 { didSet { persistAndBroadcast() } }
    @Published var tubeWarmth: Float = 0 { didSet { persistAndBroadcast() } }
    @Published var transientClarity: Float = 0 { didSet { persistAndBroadcast() } }
    @Published var dynamicsMode: DynamicsMode = .off { didSet { persistAndBroadcast() } }
    @Published var deviceProfile: DeviceOptimizationProfile = .none { didSet { persistAndBroadcast() } }
    @Published var antiClippingEnabled: Bool = true { didSet { persistAndBroadcast() } }
    @Published private(set) var customPresets: [AudioEffectPreset] = []

    // MARK: - Published Pro Tuning State

    @Published var tuning: ProTuningSettings = .default {
        didSet {
            guard !isBatchUpdating else { return }
            if rememberPerTrackTuning, let key = activeTrackKey {
                if tuning.isDefault {
                    trackTunings.removeValue(forKey: key)
                } else {
                    trackTunings[key] = tuning
                }
            }
            persistAndBroadcast()
        }
    }
    @Published var rememberPerTrackTuning: Bool = true { didSet { persistState(immediate: true) } }
    @Published private(set) var customTuningPresets: [ProTuningPreset] = []
    @Published private(set) var currentTrackTheory: TrackTheoryInfo?
    @Published private(set) var isAnalyzingTheory: Bool = false

    private var trackTunings: [String: ProTuningSettings] = [:]
    private var theoryCache: [String: TrackTheoryInfo] = [:]
    private var activeTrackKey: String?
    private var isBatchUpdating = false
    private var analysisTask: Task<Void, Never>?
    private let fileURL: URL

    /// Live render-configuration sink wired by `PlayerService` (macOS & iOS).
    var onRenderConfigurationChanged: ((StudioRenderConfiguration) -> Void)?

    var allPresets: [AudioEffectPreset] {
        AudioEffectPreset.builtInPresets + customPresets
    }

    var isAnyEffectOrTuningActive: Bool {
        currentRenderConfiguration.hasAnyActiveNode || tuning.abLoopEnabled
    }

    var currentRenderConfiguration: StudioRenderConfiguration {
        // Pure Vanilla Mode bypasses all Studio FX and pitch/speed DSP for stock dry playback & lowest power.
        if !SettingsManager.shared.enhancedFeaturesEnabled {
            return StudioRenderConfiguration()
        }
        // Low-power mode suspends heavy visualizers and optional EQ/Reverb/Spatial FX,
        // but ALWAYS honors explicit user pitch/speed/varispeed tuning so 升降调 never silently breaks.
        if SettingsManager.shared.lowPowerMode {
            let hasPitchOrSpeed = !tuning.isTimePitchUnity
            let hasBasicSpatial = !tuning.isDSPDefault
            let spatial = hasBasicSpatial
                ? StudioDSPSnapshot(
                    stereoWidth: Float(tuning.stereoWidth),
                    balance: Float(tuning.balance),
                    formantShift: Float(tuning.formantShift),
                    dspVocalSuppression: Float(tuning.dspVocalSuppression),
                    softLimiterEnabled: antiClippingEnabled
                )
                : .identity
            return StudioRenderConfiguration(
                fxEnabled: false,
                antiClippingEnabled: antiClippingEnabled && (hasPitchOrSpeed || hasBasicSpatial),
                spatialSnapshot: spatial,
                rate: tuning.clampedSpeed,
                pitchCents: tuning.residualPitchCents,
                varispeedRate: tuning.varispeedRate
            )
        }
        let useFX = fxEnabled
        // Bypassing the equalizer leaves the other effects and their stored controls intact.
        let useEQ = useFX && equalizerEnabled
        // Combine active preset EQ + Device Optimization compensation smoothly.
        var combinedEQ = [Float](repeating: 0, count: 10)
        let devOffsets = deviceProfile.eqOffsets
        var maxPositiveBoost: Float = 0
        for i in 0..<10 {
            let base = useEQ && i < eqGains.count ? eqGains[i] : 0
            let dev = useEQ ? devOffsets[i] : 0
            let sum = min(max(base + dev, -12), 12)
            combinedEQ[i] = sum
            if sum > maxPositiveBoost { maxPositiveBoost = sum }
        }
        // Automatic headroom guard when EQ boosts stack with device optimization.
        let autoHeadroom: Float = maxPositiveBoost > 4.0 ? -(maxPositiveBoost - 4.0) * 0.45 : 0
        let totalPreamp = useEQ ? min(max(preampDB + autoHeadroom, -12), 6) : 0

        let combinedWidth: Float = {
            let fxW = useFX ? (effectStereoWidth + deviceProfile.stereoWidthBoost) : 1.0
            return min(max(fxW * Float(tuning.stereoWidth), 0.0), 2.0)
        }()

        let combinedBass = useFX ? min(max(bassPunch + deviceProfile.bassPunchBoost, 0), 1) : 0
        let combinedExciter = useFX ? min(max(detailExciter, 0), 1) : 0
        let combinedTube = useFX ? min(max(tubeWarmth + deviceProfile.tubeWarmthBoost, 0), 1) : 0
        let combinedClarity = useFX ? min(max(transientClarity + deviceProfile.transientClarityBoost, 0), 1) : 0
        let crossfeed = useFX ? deviceProfile.headphoneCrossfeed : 0

        // Only engage the dynamics compressor when explicitly enabled by the user's FX preset/mode.
        // Never secretly insert a -20 dB compressor on iOS just because AutoMix is enabled.
        let effectiveDynamics: DynamicsMode = (useFX && dynamicsMode != .off) ? dynamicsMode : .off
        let spatial = StudioDSPSnapshot(
            stereoWidth: combinedWidth,
            balance: Float(tuning.balance),
            spatialMode: useFX ? spatialMode : .off,
            spatialDepth: useFX ? spatialDepth : 0,
            headphoneCrossfeed: crossfeed,
            bassPunch: combinedBass,
            detailExciter: combinedExciter,
            tubeWarmth: combinedTube,
            transientClarity: combinedClarity,
            formantShift: Float(tuning.formantShift),
            dspVocalSuppression: Float(tuning.dspVocalSuppression),
            softLimiterEnabled: antiClippingEnabled && (useFX || tuning.hasActiveAudioModification || effectiveDynamics != .off)
        )

        return StudioRenderConfiguration(
            fxEnabled: useFX || effectiveDynamics != .off,
            eqGains: combinedEQ,
            preampDB: totalPreamp,
            reverbKind: useFX ? reverbKind : .off,
            reverbWetMix: useFX ? reverbWetMix : 0,
            dynamicsMode: effectiveDynamics,
            antiClippingEnabled: antiClippingEnabled,
            spatialSnapshot: spatial,
            rate: tuning.clampedSpeed,
            pitchCents: tuning.residualPitchCents,
            varispeedRate: tuning.varispeedRate
        )
    }

    init(fileURL: URL = CodaDirectories.applicationSupport("Studio").appendingPathComponent("audio-studio.json")) {
        self.fileURL = fileURL
        loadPersistedState()
    }

    // MARK: - Preset Selection & Custom Presets

    func selectPreset(_ preset: AudioEffectPreset) {
        isBatchUpdating = true
        selectedPresetID = preset.id
        fxEnabled = preset.id != AudioEffectPreset.flat.id
        eqGains = preset.eqGains.count == 10 ? preset.eqGains : [Float](repeating: 0, count: 10)
        preampDB = preset.preampDB
        reverbKind = preset.reverbKind
        reverbWetMix = preset.reverbWetMix
        spatialMode = preset.spatialMode
        spatialDepth = preset.spatialDepth
        effectStereoWidth = preset.stereoWidth
        bassPunch = preset.bassPunch
        detailExciter = preset.detailExciter
        tubeWarmth = preset.tubeWarmth
        transientClarity = preset.transientClarity
        dynamicsMode = preset.dynamicsMode
        isBatchUpdating = false
        persistAndBroadcast()
    }

    func resetEffectsToFlat() {
        isBatchUpdating = true
        fxEnabled = false
        selectedPresetID = AudioEffectPreset.flat.id
        eqGains = [Float](repeating: 0, count: 10)
        preampDB = 0
        reverbKind = .off
        reverbWetMix = 0
        spatialMode = .off
        spatialDepth = 0
        effectStereoWidth = 1.0
        bassPunch = 0
        detailExciter = 0
        tubeWarmth = 0
        transientClarity = 0
        dynamicsMode = .off
        deviceProfile = .none
        isBatchUpdating = false
        persistAndBroadcast()
    }

    @discardableResult
    func saveCurrentAsCustomPreset(name: String) -> AudioEffectPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "自定义音效 \(customPresets.count + 1)" : String(trimmed.prefix(32))
        let preset = AudioEffectPreset(
            id: "custom.\(UUID().uuidString)",
            name: title,
            category: .custom,
            summary: "自定义 10 段均衡与空间参数",
            eqGains: eqGains,
            preampDB: preampDB,
            reverbKind: reverbKind,
            reverbWetMix: reverbWetMix,
            spatialMode: spatialMode,
            spatialDepth: spatialDepth,
            stereoWidth: effectStereoWidth,
            bassPunch: bassPunch,
            detailExciter: detailExciter,
            tubeWarmth: tubeWarmth,
            transientClarity: transientClarity,
            dynamicsMode: dynamicsMode,
            isBuiltIn: false
        )
        customPresets.append(preset)
        selectedPresetID = preset.id
        persistState(immediate: true)
        return preset
    }

    func deleteCustomPreset(_ id: String) {
        customPresets.removeAll { $0.id == id }
        if selectedPresetID == id {
            selectedPresetID = AudioEffectPreset.flat.id
        }
        persistState(immediate: true)
    }

    // MARK: - Pro Tuning & Per-Track Memory

    func resetTuningToDefault() {
        tuning = .default
    }

    func saveCurrentTuningPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "调音预设 \(customTuningPresets.count + 1)" : String(trimmed.prefix(32))
        var clean = tuning
        clean.abLoopEnabled = false
        clean.abLoopStart = nil
        clean.abLoopEnd = nil
        customTuningPresets.append(ProTuningPreset(id: UUID().uuidString, name: title, settings: clean))
        persistState(immediate: true)
    }

    func applyTuningPreset(_ preset: ProTuningPreset) {
        var next = preset.settings
        next.abLoopEnabled = tuning.abLoopEnabled
        next.abLoopStart = tuning.abLoopStart
        next.abLoopEnd = tuning.abLoopEnd
        tuning = next
    }

    func deleteTuningPreset(_ id: String) {
        customTuningPresets.removeAll { $0.id == id }
        persistState(immediate: true)
    }

    /// Sets speed so playback matches a desired target BPM based on detected original BPM.
    func setTargetBPM(_ targetBPM: Double) {
        guard let original = currentTrackTheory?.bpm, original > 20 else { return }
        let ratio = min(max(targetBPM / original, 0.5), 2.0)
        tuning.speed = (ratio * 100).rounded() / 100.0
    }

    // MARK: - AB Loop

    func setABStart(_ time: TimeInterval) {
        tuning.abLoopStart = max(0, time)
        if let end = tuning.abLoopEnd, end <= time + 0.5 {
            tuning.abLoopEnd = nil
            tuning.abLoopEnabled = false
        }
    }

    func setABEnd(_ time: TimeInterval) {
        let start = tuning.abLoopStart ?? 0
        guard time > start + 0.5 else { return }
        tuning.abLoopEnd = time
        tuning.abLoopEnabled = true
    }

    func clearABLoop() {
        tuning.abLoopEnabled = false
        tuning.abLoopStart = nil
        tuning.abLoopEnd = nil
    }

    /// Called by PlayerService on playback clock ticks; returns target seek time if B-point reached.
    func abLoopJumpTarget(for currentTime: TimeInterval) -> TimeInterval? {
        guard tuning.abLoopEnabled,
              let start = tuning.abLoopStart,
              let end = tuning.abLoopEnd,
              end > start + 0.5,
              currentTime >= end else {
            return nil
        }
        return start
    }

    // MARK: - Track Switching & On-Demand BPM/Key Analysis

    private var saveTask: Task<Void, Never>?
    private static let persistenceQueue = DispatchQueue(label: "wow.caicai.coda.audio-studio.io", qos: .utility)

    func handleTrackChanged(trackKey: String?, localFileURL: URL?) {
        activeTrackKey = trackKey
        analysisTask?.cancel()
        analysisTask = nil

        let legacyKey = trackKey?.replacingOccurrences(of: ":", with: "_")
        let savedTuning = trackKey.flatMap { trackTunings[$0] } ?? legacyKey.flatMap { trackTunings[$0] }
        if rememberPerTrackTuning, let saved = savedTuning {
            isBatchUpdating = true
            tuning = saved
            isBatchUpdating = false
            broadcast()
        } else if !tuning.isDefault {
            isBatchUpdating = true
            // Clear AB loop on track change; reset per-track tuning if memory is on.
            if rememberPerTrackTuning {
                tuning = .default
            } else {
                tuning.abLoopEnabled = false
                tuning.abLoopStart = nil
                tuning.abLoopEnd = nil
            }
            isBatchUpdating = false
            broadcast()
        }

        let cachedTheory = trackKey.flatMap { theoryCache[$0] } ?? legacyKey.flatMap { theoryCache[$0] }
        if let cached = cachedTheory {
            currentTrackTheory = cached
            isAnalyzingTheory = false
        } else {
            currentTrackTheory = nil
            isAnalyzingTheory = false
            // Theory BPM/Key analysis now runs on demand when the Audio Studio sheet requests it
            // rather than decoding 90s of audio on every ordinary track switch.
            _ = localFileURL
        }
    }

    func analyzeTheoryIfNeeded(trackKey: String, fileURL: URL) {
        if let cached = theoryCache[trackKey] {
            currentTrackTheory = cached
            return
        }
        analysisTask?.cancel()
        isAnalyzingTheory = true
        analysisTask = Task.detached(priority: .utility) {
            let result = TrackMusicTheoryAnalyzer.analyze(fileURL: fileURL)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.isAnalyzingTheory = false
                if let result {
                    self.theoryCache[trackKey] = result
                    if self.activeTrackKey == trackKey {
                        self.currentTrackTheory = result
                    }
                }
            }
        }
    }

    /// Called when macOS `AnalysisStore` already has BPM/Key so we skip redundant decode.
    func adoptCachedAnalysis(trackKey: String, bpm: Double, keyPitchClass: Int?, keyIsMinor: Bool, confidence: Double) {
        guard bpm > 0 else { return }
        let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        let keyName: String? = keyPitchClass.flatMap { pc in
            (0..<12).contains(pc) ? "\(names[pc]) \(keyIsMinor ? "小调" : "大调")" : nil
        }
        let info = TrackTheoryInfo(bpm: bpm, keyName: keyName, confidence: confidence)
        theoryCache[trackKey] = info
        if activeTrackKey == trackKey {
            currentTrackTheory = info
            isAnalyzingTheory = false
        }
    }

    func broadcast() {
        onRenderConfigurationChanged?(currentRenderConfiguration)
    }

    private func persistAndBroadcast() {
        guard !isBatchUpdating else { return }
        broadcast()
        persistState()
    }

    func reloadFromDisk() {
        loadPersistedState()
        objectWillChange.send()
    }

    private func loadPersistedState() {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        isBatchUpdating = true
        fxEnabled = saved.fxEnabled
        equalizerEnabled = saved.equalizerEnabled
        simpleEqualizer = saved.simpleEqualizer
        selectedPresetID = saved.selectedPresetID
        eqGains = saved.eqGains.count == 10 ? saved.eqGains : [Float](repeating: 0, count: 10)
        preampDB = saved.preampDB
        reverbKind = saved.reverbKind
        reverbWetMix = saved.reverbWetMix
        spatialMode = saved.spatialMode
        spatialDepth = saved.spatialDepth
        effectStereoWidth = saved.stereoWidth
        bassPunch = saved.bassPunch
        detailExciter = saved.detailExciter
        tubeWarmth = saved.tubeWarmth
        transientClarity = saved.transientClarity
        dynamicsMode = saved.dynamicsMode
        deviceProfile = saved.deviceProfile
        antiClippingEnabled = saved.antiClippingEnabled
        customPresets = saved.customPresets
        rememberPerTrackTuning = saved.rememberPerTrackTuning
        trackTunings = saved.trackTunings
        customTuningPresets = saved.customTuningPresets
        isBatchUpdating = false
    }

    private func persistState(immediate: Bool = false) {
        saveTask?.cancel()
        saveTask = nil
        if immediate {
            writeSnapshot(synchronous: true)
            return
        }
        saveTask = Task { @MainActor [weak self] in
            // Coalesce rapid EQ / pitch slider drags so main thread performs zero synchronous disk IO.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.writeSnapshot(synchronous: false)
        }
    }

    func flushPendingSave() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        writeSnapshot(synchronous: true)
    }

    private func writeSnapshot(synchronous: Bool) {
        let state = PersistedState(
            fxEnabled: fxEnabled,
            equalizerEnabled: equalizerEnabled,
            simpleEqualizer: simpleEqualizer,
            selectedPresetID: selectedPresetID,
            eqGains: eqGains,
            preampDB: preampDB,
            reverbKind: reverbKind,
            reverbWetMix: reverbWetMix,
            spatialMode: spatialMode,
            spatialDepth: spatialDepth,
            stereoWidth: effectStereoWidth,
            bassPunch: bassPunch,
            detailExciter: detailExciter,
            tubeWarmth: tubeWarmth,
            transientClarity: transientClarity,
            dynamicsMode: dynamicsMode,
            deviceProfile: deviceProfile,
            antiClippingEnabled: antiClippingEnabled,
            customPresets: customPresets,
            rememberPerTrackTuning: rememberPerTrackTuning,
            trackTunings: trackTunings,
            customTuningPresets: customTuningPresets
        )
        let targetURL = fileURL
        let work = {
            do {
                let data = try JSONEncoder().encode(state)
                try data.write(to: targetURL, options: .atomic)
            } catch {
                Self.log.error("Failed to save audio studio state: \(error.localizedDescription, privacy: .public)")
            }
        }
        if synchronous {
            Self.persistenceQueue.sync(execute: work)
        } else {
            Self.persistenceQueue.async(execute: work)
        }
    }
}
