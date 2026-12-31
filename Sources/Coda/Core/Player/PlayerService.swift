import Combine
import AVFoundation
import Foundation
#if os(iOS)
import UIKit
#else
import AppKit
import CoreAudio
#endif

enum RepeatMode: String, CaseIterable {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// Where playback started from — listed under "Recently Played" in the Dock
/// menu, where picking one reloads it and starts playing again.
///
/// This is deliberately separate from `PlaySource`: heartbeat mode plays out
/// of the liked-songs playlist for scrobbling purposes, but as a *place* it is
/// its own thing, and the recents page has no source at all.
struct PlayContext: Codable, Hashable {
    enum Kind: String, Codable {
        /// Reloaded by id.
        case playlist, album, artist
        /// Fixed per-account entry points, each reloaded from its own API.
        case daily, cloud, recents, heartbeat, fm
    }

    let kind: Kind
    /// Zero for the fixed entry points, which have no id of their own.
    let id: Int
    let name: String

    static func playlist(id: Int, name: String) -> PlayContext {
        .init(kind: .playlist, id: id, name: name)
    }

    static func album(id: Int, name: String) -> PlayContext {
        .init(kind: .album, id: id, name: name)
    }

    static func artist(id: Int, name: String) -> PlayContext {
        .init(kind: .artist, id: id, name: name)
    }

    static let mergedFavoritesID = -9_900_001

    static var mergedFavorites: PlayContext {
        .init(kind: .playlist, id: mergedFavoritesID, name: String(localized: "全平台收藏歌单"))
    }

    static var daily: PlayContext { .init(kind: .daily, id: 0, name: String(localized: "每日推荐")) }
    static var cloud: PlayContext { .init(kind: .cloud, id: 0, name: String(localized: "音乐云盘")) }
    static var recents: PlayContext { .init(kind: .recents, id: 0, name: String(localized: "最近播放")) }
    static var heartbeat: PlayContext { .init(kind: .heartbeat, id: 0, name: String(localized: "心动模式")) }
    static var fm: PlayContext { .init(kind: .fm, id: 0, name: String(localized: "私人漫游")) }

    /// Identity is the place, not its current title — a renamed playlist is
    /// still the same entry in the recents list.
    static func == (lhs: PlayContext, rhs: PlayContext) -> Bool {
        lhs.kind == rhs.kind && lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(id)
    }
}

enum RightPanel {
    case lyrics, queue
}

/// The player on both platforms: queue, shuffle/repeat, personal FM, URL
/// resolution, lyrics and playback history, backed by MeloX's two-deck engine
/// (`AudioPlaybackEngine`), which also runs AutoMix hand-overs.
/// High-frequency playback position, isolated so per-tick updates only
/// re-render the scrubbers/lyrics that observe it — not every view holding
/// the PlayerService.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var progress: TimeInterval = 0
}

/// A running AutoMix hand-over, for the quality badge (MeloX's 混音中 pill).
/// Isolated like `PlaybackClock`: the engine reports progress about every
/// 80 ms, and only whole-percent changes are published, so the transition
/// re-renders that badge alone rather than every view holding the player.
@MainActor
final class AutoMixTransitionStatus: ObservableObject {
    /// Whole percent, 0...100; nil while no hand-over runs.
    @Published private(set) var percent: Int?
    /// The song being mixed in.
    @Published private(set) var incomingTitle: String?

    var isActive: Bool { percent != nil }

    fileprivate func begin(incomingTitle: String) {
        self.incomingTitle = incomingTitle
        percent = 0
    }

    fileprivate func update(progress: Double) {
        guard percent != nil, progress.isFinite else { return }
        let value = Int((min(max(progress, 0), 1) * 100).rounded(.down))
        if value != percent { percent = value }
    }

    fileprivate func end() {
        if percent != nil { percent = nil }
        if incomingTitle != nil { incomingTitle = nil }
    }
}

@MainActor
final class PlayerService: ObservableObject {
    static let shared = PlayerService()

    // MARK: - Observable state

    @Published private(set) var queue: [Track] = []
    @Published private(set) var shuffledQueue: [Track] = []
    @Published private(set) var playNextList: [Track] = []
    @Published private(set) var currentIndex = -1
    @Published private(set) var currentTrack: Track? {
        didSet {
            if currentTrack?.id != oldValue?.id || currentTrack?.provider != oldValue?.provider {
                interruptRebuffering()
                rebufferHistory = RebufferHistory()
            }
            guard currentTrack?.id != oldValue?.id else { return }
            // Universal single choke point for ALL track switches (manual skip, AutoMix/Gapless
            // handoff, queue end, CarPlay, Lock Screen, mini-player): synchronously mute & unload
            // any previous song's MV so dual audio is 100% impossible!
            if let mv = externalMVTransport {
                externalMVTransport = nil
                isUsingExternalMVAudio = false
                mv.stopAndMuteImmediately()
            }
            NowPlayingMVController.shared.handlePlayerTrackDidChange(to: currentTrack)
            lyricsTimingSteps = currentTrack.map {
                UserDefaults.standard.integer(forKey: "lyrics.timing.\($0.id)")
            } ?? 0
        }
    }
    /// Positive values display lyrics earlier; integer tenths avoid rounding drift.
    @Published private(set) var lyricsTimingSteps = 0 {
        didSet {
            updateLyricsCursor(at: livePlaybackTime)
            lyricsCursor.seekRevision &+= 1
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }
    var lyricsTimeOffset: TimeInterval { Double(lyricsTimingSteps) / 10 }

    func adjustLyricsTiming(by steps: Int) {
        setLyricsTiming(steps: lyricsTimingSteps + steps)
    }

    func setLyricsTiming(steps: Int) {
        guard let track = currentTrack else { return }
        lyricsTimingSteps = steps
        scheduleLyricsResync()
        let key = "lyrics.timing.\(track.id)"
        if steps == 0 { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set(steps, forKey: key) }
    }
    private var playbackAccountID: Int?
    @Published private(set) var source: PlaySource = .none
    private let qishuiContinuation = QishuiQueueContinuation()
    private var qishuiFeedDrained = false
    @Published private var isLoadingQishuiFeed = false
    @Published private(set) var pendingQishuiScene: QishuiListeningScene?
    @Published private var fmLoadID: UUID?

    var showsPlaybackLoading: Bool {
        isLoadingQishuiFeed || fmLoadID != nil
            || (isPlaying && (trackResolution?.generation == resolveGeneration || isBuffering))
    }
    @Published private var trackResolution: (generation: Int, task: Task<Void, Never>)?
    private var qishuiPrefetch: (trackID: String, quality: AudioQuality, task: Task<Void, Never>)?
    @Published private(set) var isPlaying = false {
        didSet {
            if oldValue != isPlaying {
                interruptRebuffering()
                PlaybackDiagnostics.note("isPlaying \(isPlaying) engine=\(engine.state) at=\(Int(progress)) "
                    + "app=\(Self.appStateName)")
                // An idle clock ticks slowly; playing must not wait for its next tick.
                if isPlaying { startClockSampling() }
                syncSpectrumSamplingEnabled()
            }
            updateLyricsCursor(at: livePlaybackTime); samplePlaybackReporting()
        }
    }
    @Published private(set) var isBuffering = false {
        didSet { updateLyricsCursor(at: livePlaybackTime); samplePlaybackReporting() }
    }
    @Published private(set) var duration: TimeInterval = 0
    /// The file or address playing, for its bitrate (`PlaybackBitrate`).
    private(set) var currentAudioURL: URL?
    typealias AudioQualityBadgeState = PlaybackState.AudioQualityBadge
    /// Keep the last resolved badge while the next stream is being resolved.
    @Published private(set) var audioQualityBadgeState: AudioQualityBadgeState?
    @Published private(set) var servedQishuiQualityOption: AudioQualityOption?
    @Published private(set) var servedQuality: String? {
        didSet {
            // A third-party stream keeps its "external source" badge; the
            // badge reads the served tier alongside it.
            if let servedQuality, !servedQuality.isEmpty, externalSource == nil {
                audioQualityBadgeState = .quality(servedQuality)
            }
        }
    }
    @Published private(set) var isSwitchingAudioQuality = false
    private var isReplacingQualityStream = false
    /// The quality title of the third-party stream, with its bitrate.
    @Published private(set) var externalQualityTitle: String?
    /// Bits per second the third-party source reported, kept with its cached copy.
    private var externalBitrate: Int?
    @Published private(set) var externalSource: String? {
        didSet {
            if externalSource == nil { externalQualityTitle = nil; externalBitrate = nil }
            if externalSource != nil {
                audioQualityBadgeState = .externalSource
            } else if oldValue != nil, let servedQuality, !servedQuality.isEmpty {
                audioQualityBadgeState = .quality(servedQuality)
            }
        }
    }
    @Published private(set) var isTrial = false
    let clock = PlaybackClock()
    let lyricsCursor = LyricsCursor()
    let sleepTimer = SleepTimer()
    /// Passthrough to the clock so existing `progress` reads/writes keep working.
    var progress: TimeInterval {
        get { clock.progress }
        set { clock.progress = newValue }
    }
    @Published private(set) var playbackMode: PlaybackMode = .listLoop

    @Published private(set) var activePlaylist: ActivePlaylistDescriptor? {
        didSet {
            if let activePlaylist, let data = try? JSONEncoder().encode(activePlaylist) {
                UserDefaults.standard.set(data, forKey: "player.activePlaylist")
            } else if activePlaylist == nil {
                UserDefaults.standard.removeObject(forKey: "player.activePlaylist")
            }
        }
    }

    @Published private(set) var pendingPlaylistSwitch: PendingPlaylistSwitch?
    @Published var playlistSwitcherPresentationToken = UUID()
    @Published var playbackModeSheetPresentationToken = UUID()

    private var isSyncingPlaybackMode = false
    private var suppressAutoActivePlaylistUpdate = false

    func requestOpenPlaylistSwitcher() {
        playlistSwitcherPresentationToken = UUID()
    }

    func requestOpenPlaybackModeSheet() {
        playbackModeSheetPresentationToken = UUID()
    }

    var canGoPrevious: Bool {
        guard hasCurrentTrack else { return false }
        if isFMMode { return !activeQueue.isEmpty && currentIndex > 0 }
        return !activeQueue.isEmpty && (currentIndex > 0 || playbackMode == .listLoop || playbackMode.usesShuffledOrder || hasCurrentTrack)
    }

    @Published var repeatMode: RepeatMode = .off {
        didSet {
            UserDefaults.standard.set(repeatMode.rawValue, forKey: "player.repeat")
        }
    }

    @Published private(set) var shuffleEnabled = false {
        didSet { queueOrder = shuffleEnabled ? .shuffled : .listed }
    }
    /// The Mac menus' name for the same switch.
    @Published private(set) var queueOrder: QueueOrder = .listed

    func cycleQueueOrder() { toggleShuffle() }

    func setQueueOrder(_ order: QueueOrder) {
        if order == .shuffled {
            setPlaybackMode(.shuffle, triggeredByUser: true)
        } else if playbackMode.usesShuffledOrder {
            setPlaybackMode(.listLoop, triggeredByUser: true)
        }
    }
    @Published var volume: Float = 1 {
        didSet {
            cancelVolumeFade()
            engine.volume = volume
            externalMVTransport?.setVolume(volume)
            #if os(iOS)
            if SettingsManager.shared.preferSystemVolumeHUD {
                UserDefaults.standard.set(volume, forKey: "player.inAppGain")
            }
            #else
            UserDefaults.standard.set(volume, forKey: "player.volume")
            #endif
        }
    }
    private var volumeFadeTask: Task<Void, Never>?
    private var volumeModeObservation: AnyCancellable?
    private var inAppGain: Float {
        let saved = UserDefaults.standard.object(forKey: "player.inAppGain") as? Float
            ?? UserDefaults.standard.object(forKey: "player.volume") as? Float
            ?? 0.8
        return min(max(saved, 0), 1)
    }

    private func cancelVolumeFade() {
        volumeFadeTask?.cancel()
        volumeFadeTask = nil
    }

    /// Gently ramps in-app software gain after an interruption / HFP→A2DP switch without ever
    /// modifying the device's system hardware volume.
    private func applySafeResumeVolumeFade(target: Float, durationMS: Int = 220) {
        cancelVolumeFade()
        let clampedTarget = min(max(target, 0), 1)
        guard clampedTarget > 0.16 else {
            engine.volume = clampedTarget
            externalMVTransport?.setVolume(clampedTarget)
            return
        }
        let startLevel = min(clampedTarget, 0.15)
        let steps = 8
        let stepMS = max(16, durationMS / steps)
        engine.volume = startLevel
        externalMVTransport?.setVolume(startLevel)
        volumeFadeTask = Task { @MainActor [weak self] in
            for i in 1...steps {
                try? await Task.sleep(for: .milliseconds(stepMS))
                guard !Task.isCancelled, let self, self.isPlaying else { return }
                let progress = Float(i) / Float(steps)
                let eased = progress * (2 - progress)
                let next = startLevel + (clampedTarget - startLevel) * eased
                self.engine.volume = next
                self.externalMVTransport?.setVolume(next)
            }
            self?.volumeFadeTask = nil
        }
    }

    /// Ensures engine gain stays strictly at 1.0 (Unity) in iOS System Volume Sync mode so we never
    /// stack a hidden software attenuation underneath the hardware/car Bluetooth volume.
    private func syncEffectiveEngineVolume() {
        #if os(iOS)
        let target: Float = SettingsManager.shared.preferSystemVolumeHUD ? inAppGain : 1.0
        if abs(volume - target) > 0.001 {
            volume = target
        } else {
            engine.volume = target
            externalMVTransport?.setVolume(target)
        }
        #endif
    }

    @Published private(set) var isUsingExternalMVAudio = false
    private weak var externalMVTransport: (any ExternalMVPlaybackTransport)?
    private var hasTriggeredLaunchAutoPlay = false
    private var launchAutoPlayTask: Task<Void, Never>?

    @Published private(set) var isFMMode = false
    /// Whether the active queue originated from Recommendations / Daily / FM / Explore / Radar.
    @Published private(set) var isRecommendationPlayback = false
    /// The QQ listening mode FM is playing; nil is the regular FM feed.
    @Published private(set) var qqFMSceneID: String?
    @Published private(set) var fmUpcoming: [Track] = []
    /// Where playback was most recently started from, newest first —
    /// surfaced as "Recently Played" in the Dock menu.
    @Published private(set) var recentContexts: [PlayContext] = []
    @Published private(set) var lyrics: ParsedLyrics? {
        didSet {
            lyricsRevision &+= 1
            lyricsHaveWordTiming = lyrics?.lines.contains(where: { $0.words?.isEmpty == false }) == true
            updateLyricsCursor(at: livePlaybackTime)
        }
    }
    /// Lets the lyric clock, sampled many times a second, skip comparing the whole lyrics.
    private var lyricsRevision: UInt = 0
    private var lyricsHaveWordTiming = false
    private var lyricsSettingsObservation: AnyCancellable?
    @Published private(set) var lyricsLoadFailed = false
    @Published private(set) var lyricsSource: LyricsSource = .automatic
    @Published private(set) var resolvedLyricsSource: LyricsSource?
    /// Providers whose search for the current track came back without lyrics;
    /// the lyrics source menu greys them out.
    @Published private(set) var lyricsSourcesWithoutLyrics: Set<LyricsSource> = []
    @Published private(set) var lyricsSourceLoading = false
    private var lyricsRequestID = UUID()
    @Published var activePanel: RightPanel? {
        didSet {
            if activePanel == .lyrics, clockIsActive {
                updateLyricsCursor(at: livePlaybackTime)
                startClockSampling()
            }
        }
    }
    @Published var showNowPlaying = false {
        didSet {
            if showNowPlaying, clockIsActive {
                updateLyricsCursor(at: livePlaybackTime)
                startClockSampling()
            }
            if oldValue != showNowPlaying {
                syncSpectrumSamplingEnabled()
            }
        }
    }

    /// The list the player is walking through (shuffled or ordered).
    var activeQueue: [Track] { shuffleEnabled ? shuffledQueue : queue }

    var upcomingTracks: [Track] {
        guard !activeQueue.isEmpty, currentIndex >= 0 else { return playNextList }
        let rest = activeQueue.suffix(from: min(currentIndex + 1, activeQueue.count))
        return playNextList + Array(rest.prefix(200))
    }

    var hasCurrentTrack: Bool { currentTrack != nil }

    // MARK: - Engine

    private let engine = AudioPlaybackEngine()
    private var lastPlaybackCheckpoint = ContinuousClock.now
    #if os(iOS)
    private let backgroundKeepAlive = BackgroundPlaybackKeepAlive()
    #endif
    /// The current wait for sound while playback is wanted: when it began, how
    /// much of it the app was awake for, and for which resolve generation.
    private var playbackStall: (generation: Int, began: ContinuousClock.Instant,
                                awake: Duration, lastTick: ContinuousClock.Instant)?
    /// Automatic restarts spent on the current song by the stall watchdog.
    private var stallRecoveries: (trackID: Int, count: Int)?

    /// Live playback position straight from the player, for smooth per-frame
    /// karaoke highlighting (the published `progress` is intentionally coarse).
    var livePlaybackTime: TimeInterval {
        if let mv = externalMVTransport, let current = mv.currentPlaybackTime, current.isFinite {
            return current
        }
        if let pendingSeek, engine.itemID == pendingSeek.itemID { return pendingSeek.target }
        if let current = engine.currentPlaybackTime, current.isFinite {
            return current
        }
        if isPlaying, !isBuffering, let anchor = lastPlaybackClockAnchor {
            let delta = max(0, ProcessInfo.processInfo.systemUptime - anchor.uptime)
            let rate = max(0.25, Double(engine.rate))
            let projected = anchor.time + delta * rate
            if duration > 0 {
                return min(projected, duration)
            }
            return projected
        }
        return progress
    }
    /// The rate at which the system should extrapolate its clock between
    /// notifications. The user's play intent can be true during a stalled load.
    var nowPlayingRate: Double {
        guard isPlaying else { return 0 }
        if let mv = externalMVTransport {
            return mv.isWaitingForBuffer ? 0 : Double(mv.playbackRate)
        }
        guard pendingSeek == nil, !isBuffering, engine.state == .playing else { return 0 }
        return Double(engine.rate) * Double(AudioStudioManager.shared.tuning.effectivePlaybackRate)
    }

    private var lastPlaybackClockAnchor: (time: TimeInterval, uptime: TimeInterval)?
    private var pendingSeek: (target: TimeInterval, itemID: UUID, requestedAt: ContinuousClock.Instant)?
    private var seekCompletion: (@MainActor () -> Void)?
    private var clockSampling: Task<Void, Never>?
    private var lyricsResync: Task<Void, Never>?
    private var streamCache: StreamingAudioCacheWriter?
    private var audioCacheLease: UUID?
    private var engineInstallationID = UUID()
    private var resolveGeneration = 0
    private var lyricsLoad: (trackID: Int, generation: Int, requestID: UUID, task: Task<Void, Never>)?
    private var consecutiveFailures = 0
    /// Sources used up for the current song; shared with the iOS player.
    private let attempts = StreamAttempts()
    /// Why the current track's sources failed so far, for the final message.
    private var playbackFailure: PlaybackFailure?
    /// The external loop owns failures of the stream it is opening.
    private var openingExternalGeneration: Int?
    @Published private(set) var currentExternalSourceID: AudioSourceID?
    /// The custom source the user picked for the current song, if any.
    @Published private(set) var pinnedSource: PinnedPlaybackSource?
    /// Where the stream being loaded came from, for the song cache to record.
    private var streamOrigin = AudioCacheOrigin()
    /// The resolve generation that already spent its one reload after a
    /// failed item, so a reload that fails too gives up instead of looping.
    private var itemRetryGeneration: Int?
    /// Set when a failure skips to the next song, so that skip keeps counting
    /// toward the stop after five in a row instead of resetting it.
    private var advancingAfterFailure = false
    private var reportingBitrate: Int?
    /// Each platform's own playback reporter (NetEase's play history, KuGou's CSCC upload).
    private var reportersByProvider: [MusicProvider: any PlatformPlayReporter] = [:]
    /// Each served platform's reporter, made once per platform as plugins come.
    private var platformReporters: [any PlatformPlayReporter] {
        for provider in MusicProvider.allCases where reportersByProvider[provider] == nil {
            if let reporter = (provider.platform as? any PlatformPlaybackReporting)?.makePlayReporter() {
                reportersByProvider[provider] = reporter
            }
        }
        return MusicProvider.allCases.compactMap { reportersByProvider[$0] }
    }
    private let cloudHistoryReporter = CloudHistoryReporter()
    private let localHistory = LocalHistoryRecorder()

    // MARK: - Offline playback (downloads)

    /// The song that could not play because it is not on this device.
    @Published var offlineIssue: OfflinePlaybackIssue?
    /// Held while the player item reads a downloaded file, so the download
    /// cannot be deleted from under it.
    private var offlinePlaybackLease: OfflinePlaybackLease?
    /// Whether the current song plays from its downloaded copy.
    var playsDownloadedCopy: Bool { offlinePlaybackLease != nil }
    /// The downloaded copy playing, by its record id.
    var playingDownloadID: String? { offlinePlaybackLease?.descriptor.identity.id }
    /// Whether the current song plays from its copy in the playback cache.
    var playsCachedCopy: Bool { offlinePlaybackLease == nil && audioCacheLease != nil }
    private var offlineScan: Task<Void, Never>?
    private var offlineScanID = UUID()
    private var networkState = DownloadNetworkState.unknown
    private var networkObservation: AnyCancellable?
    /// Set by an automatic advance and consumed by `startPlaying`: a song that
    /// turns out to be missing offline is skipped rather than reported.
    private var pendingAutoAdvance = false
    private var currentWasAdvanced = false

    // MARK: - Queue prefetch (song cache)

    /// Fills the cache with the next few songs while the network is free.
    private let queuePrefetcher = QueuePrefetcher()
    private var prefetchObservations: Set<AnyCancellable> = []
    private var prefetchUpdateScheduled = false

    private enum ResolvedURLLoadResult {
        case loaded
        /// The stream was still wanted but could not be opened.
        case failed
        case superseded
    }

    private init() {
        sleepTimer.onDeadlineReached = { [weak self] in
            PlaybackDiagnostics.note("sleep timer pause")
            self?.pause()
        }
        #if os(macOS)
        // Stopping after this song means no hand-over into the next one.
        sleepTimer.onStateChange = { [weak self] state in
            if state == .endOfCurrentTrack { self?.cancelAutoMixPreparation() }
        }
        #endif
        // On iOS, default to System Volume Sync (`preferSystemVolumeHUD == false`) and keep engine
        // gain strictly at 1.0 (Unity) so hardware keys & car Bluetooth AVRCP control volume cleanly
        // without double attenuation. When the user explicitly opts into independent software gain,
        // restore `player.inAppGain`.
        #if os(iOS)
        volume = SettingsManager.shared.preferSystemVolumeHUD ? inAppGain : 1.0
        volumeModeObservation = SettingsManager.shared.$preferSystemVolumeHUD
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncEffectiveEngineVolume()
                    IOSSystemVolumeMonitor.shared.refresh()
                }
            }
        #else
        volume = UserDefaults.standard.object(forKey: "player.volume") as? Float ?? 0.8
        #endif
        engine.volume = volume
        AudioStudioManager.shared.onRenderConfigurationChanged = { [weak self] config in
            self?.engine.applyStudioConfiguration(config)
        }
        AudioStudioManager.shared.broadcast()
        let legacyRepeat = UserDefaults.standard.string(forKey: "player.repeat")
            .flatMap(RepeatMode.init) ?? .off
        if let savedMode = PlaybackMode.fromPersisted(UserDefaults.standard.string(forKey: "player.playbackMode")) {
            playbackMode = savedMode
        } else {
            playbackMode = PlaybackMode(migratingRepeat: legacyRepeat, shuffled: false, isFM: false)
        }
        repeatMode = playbackMode.legacyRepeatMode
        shuffleEnabled = playbackMode.usesShuffledOrder
        if let data = UserDefaults.standard.data(forKey: "player.activePlaylist"),
           let decoded = try? JSONDecoder().decode(ActivePlaylistDescriptor.self, from: data) {
            activePlaylist = decoded
        }

        #if os(iOS)
        BluetoothAudioMonitor.shared.refreshRoute()
        // Only configure the category on launch without calling `setActive(true)` —
        // activating the session before playback starts interferes with WeChat/QQ voice input
        // and system keyboard dictation even when Coda is idle.
        configureAudioSessionCategoryIfNeeded()
        // @Published delivers before the setting is stored; apply afterwards.
        mixSettingObservation = SettingsManager.shared.$mixWithOtherApps
            .combineLatest(SettingsManager.shared.$enforceBluetoothCarControl)
            .dropFirst().sink { [weak self] _ in
                Task { @MainActor in self?.applyMixSetting() }
            }

        // Resume after interruptions (phone calls, WeChat voice messages, …).
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleAudioInterruption(note)
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.silenceSecondaryAudioHintNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                self?.handleSecondaryAudioHint(note)
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Only reassert the audio session when actively playing and NOT interrupted
                // (never hijack WeChat/QQ voice recording, Siri, or phone calls when switching away).
                if self.hasCurrentTrack {
                    if self.isPlaying && !self.isAudioSessionInterrupted {
                        self.ensureAudioSessionActiveForPlayback()
                    }
                    NowPlayingManager.shared.forceRefresh(player: self)
                }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                BluetoothAudioMonitor.shared.refreshRoute()
                let session = AVAudioSession.sharedInstance()
                let otherAudio = session.isOtherAudioPlaying
                let silenced = session.secondaryAudioShouldBeSilencedHint
                let hasVoiceMic = Self.isIOSRouteUsingVoiceMicrophone()
                let elapsed = self.interruptionBeganAt.map { Date().timeIntervalSince($0) } ?? 0
                // If an interrupting app never sent `.ended` before the user switched back to Coda,
                // clear the stale interruption flag once Coda is foreground active and audio/mic are free.
                let staleInterruptionCleared: Bool
                if self.isAudioSessionInterrupted,
                   self.wasPlayingBeforeInterruption,
                   !otherAudio, !silenced, !hasVoiceMic,
                   elapsed <= AudioInterruptionRecoveryPolicy.maxImplicitAutoResumeSeconds {
                    self.isAudioSessionInterrupted = false
                    staleInterruptionCleared = true
                } else {
                    staleInterruptionCleared = false
                }
                if self.wasPlayingBeforeInterruption,
                   !self.isPlaying,
                   !silenced,
                   AudioInterruptionRecoveryPolicy.shouldReclaimNowPlaying(
                    smartCoexistence: SettingsManager.shared.mixWithOtherApps,
                    hasCurrentTrack: self.hasCurrentTrack,
                    otherAudioPlaying: otherAudio,
                    isAudioSessionInterrupted: self.isAudioSessionInterrupted,
                    isAppActive: true,
                    hasVoiceMicRoute: hasVoiceMic
                   ) {
                    PlaybackDiagnostics.note("foreground recovery trigger staleCleared=\(staleInterruptionCleared) elapsed=\(Int(elapsed))s")
                    Task { @MainActor [weak self] in
                        guard let self, self.wasPlayingBeforeInterruption, !self.isPlaying else { return }
                        if await self.reclaimNowPlayingAfterOtherAppFinished(resumePlayback: true, sourceTag: "foreground-reclaim") {
                            self.cancelInterruptionRecovery()
                            self.cancelOtherAppFinishWatcher()
                            self.wasPlayingBeforeInterruption = false
                            self.isSecondaryAudioSilenced = false
                            self.interruptionBeganAt = nil
                        }
                    }
                }
                self.refreshPlaybackPresentation()
                if self.clockIsActive {
                    self.startClockSampling()
                }
            }
        }
        // Pause when the output route disappears (headphones unplugged).
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let position = self.engine.currentPlaybackTime ?? self.progress
                for reporter in self.platformReporters { reporter.flush(position: position) }
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self,
                      let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
                BluetoothAudioMonitor.shared.refreshRoute()
                let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue)
                PlaybackDiagnostics.note("route change reason=\(reasonValue) outputs=\(outputs) playing=\(self.isPlaying)")
                switch reason {
                case .oldDeviceUnavailable:
                    self.cancelVolumeFade()
                    IOSSystemVolumeMonitor.shared.refresh()
                    if self.isPlaying {
                        self.pauseForHeadphoneRemoval(reason: "ios-route-old-device-unavailable")
                    }
                case .newDeviceAvailable:
                    IOSSystemVolumeMonitor.shared.refresh()
                    let session = AVAudioSession.sharedInstance()
                    let isHeadphones = Self.isIOSCurrentRouteHeadphones()
                    let otherAudio = session.isOtherAudioPlaying
                    let silenced = session.secondaryAudioShouldBeSilencedHint
                    let hasVoiceMic = Self.isIOSRouteUsingVoiceMicrophone()
                    if !self.isAudioSessionInterrupted,
                       !silenced,
                       !hasVoiceMic,
                       HeadphoneAutoResumePolicy.shouldAutoResume(
                        enabled: SettingsManager.shared.autoResumeOnHeadphonesReconnect,
                        pausedByHeadphoneRemovalAt: self.pausedByHeadphoneRemovalAt,
                        hasCurrentTrack: self.hasCurrentTrack,
                        isPlaying: self.isPlaying,
                        isHeadphoneRoute: isHeadphones,
                        otherAudioPlaying: otherAudio
                       ) {
                        self.scheduleHeadphoneAutoResume(delayMilliseconds: 260, reason: "ios-headphones-reconnect")
                    } else if AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
                        kind: .newDeviceAvailable,
                        isPlaying: self.isPlaying,
                        isInterrupted: self.isAudioSessionInterrupted,
                        hasVoiceMicRoute: hasVoiceMic
                    ) {
                        self.syncEffectiveEngineVolume()
                        self.applyMixSetting()
                        self.ensureAudioSessionActiveForPlayback()
                        if SettingsManager.shared.enforceBluetoothCarControl {
                            self.refreshCarBluetoothNowPlaying(userInitiated: false)
                        }
                    }
                case .override, .categoryChange:
                    // NEVER call setCategory/setActive(true) or refreshCarBluetoothNowPlaying here!
                    // When WeChat, QQ, or iOS dictation activates `.playAndRecord`/`.record`, iOS
                    // broadcasts `.categoryChange`/`.override` to background apps; reactivating
                    // `.playback` here immediately hijacks and aborts the user's microphone input
                    // even when Coda is paused.
                    break
                default:
                    break
                }
            }
        }
        // The media server restarted: every audio object is gone, ours too.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMediaServicesReset() }
        }
        for (name, label) in [(UIApplication.didEnterBackgroundNotification, "background"),
                              (UIApplication.willEnterForegroundNotification, "foreground")] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.syncSpectrumSamplingEnabled()
                    let isEnteringBackground = (name == UIApplication.didEnterBackgroundNotification)
                    if isEnteringBackground {
                        if AudioSessionActivationPolicy.shouldDeactivateOnBackground(
                            isPlaying: self.isPlaying,
                            hasPendingHeadphoneAutoResume: self.pausedByHeadphoneRemovalAt != nil,
                            hasPendingInterruptionRecovery: self.wasPlayingBeforeInterruption
                        ) {
                            self.deactivateAudioSessionIfIdle(reason: "did-enter-background-idle")
                        }
                    } else {
                        self.refreshPlaybackPresentation()
                        if self.clockIsActive { self.startClockSampling() }
                    }
                    PlaybackDiagnostics.note("app \(label) playing=\(self.isPlaying) engine=\(self.engine.state) "
                        + "resolving=\(self.trackResolution != nil) at=\(Int(self.progress))")
                }
            }
        }
        #else
        installMacAudioRouteMonitor()
        #endif

        spectrumDemandObservations = [
            SettingsManager.shared.$foliaKineticLyricsEnabled.removeDuplicates().dropFirst().sink { [weak self] _ in
                self?.syncSpectrumSamplingEnabled()
            },
            SettingsManager.shared.$foliaStageModeRaw.removeDuplicates().dropFirst().sink { [weak self] _ in
                self?.syncSpectrumSamplingEnabled()
            },
            SettingsManager.shared.$lowPowerMode.removeDuplicates().dropFirst().sink { [weak self] _ in
                self?.syncSpectrumSamplingEnabled()
            },
            NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.syncSpectrumSamplingEnabled()
                },
        ]
        syncSpectrumSamplingEnabled()

        startClockSampling()

        lyricsSettingsObservation = SettingsManager.shared.$verbatimLyrics
            .removeDuplicates().dropFirst().sink { [weak self] enabled in
                guard let self else { return }
                // This switch changes presentation and lead time, not
                // the authored source timeline. @Published delivers before
                // the setting is stored, so use its incoming value explicitly.
                self.updateLyricsCursor(at: self.livePlaybackTime, wordByWord: enabled)
                self.lyricsCursor.seekRevision &+= 1
            }

        NowPlayingManager.shared.attach(to: self)
        // Delay observer activation to break PlayerService.shared <-> FoliaCastServer.shared
        // synchronous init re-entrancy (#79 SIGTRAP).
        DispatchQueue.main.async {
            FoliaCastServer.shared.activateCarAutoInterconnectObserver()
        }
        networkObservation = DownloadManager.shared.$network.removeDuplicates().sink { [weak self] network in
            self?.networkState = network
            if network.connected {
                PlatformCloudSyncManager.shared.scheduleFlushIfNeeded()
            }
        }
        PlatformCloudSyncManager.shared.autoPullIfStale()
        observePrefetchInputs()
        setUpAutoMix()
        // The cache keeps its default limit until something writes to it, and
        // trims to that on every release; a cache-only session must not lose
        // songs on the way.
        if SettingsManager.shared.enableAudioCache {
            Task { try? await AudioCache.shared.enforce(maximumSizeMB: await SettingsManager.shared.effectiveAudioCacheSizeMB()) }
        }
        restoreState()
        // Restoring a paused session does not call startPlaying. Its lyrics
        // still need to load before the player is opened for the first time.
        Task { await loadCurrentLyricsIfNeeded() }
    }

    /// Set while the user drags the seek bar so the time observer doesn't fight the thumb.
    var isScrubbing = false

    private static var appStateName: String {
        #if os(iOS)
        switch UIApplication.shared.applicationState {
        case .active: return "active"
        case .inactive: return "inactive"
        case .background: return "background"
        @unknown default: return "unknown"
        }
        #else
        return NSApp?.isActive == true ? "active" : "inactive"
        #endif
    }

    /// Timestamp when playback was paused because headphones were taken off / disconnected.
    /// Cleared immediately on any explicit user pause or manual track change so we never fight manual controls.
    private var pausedByHeadphoneRemovalAt: Date?
    private var headphoneAutoResumeTask: Task<Void, Never>?
    private var spectrumDemandObservations: [AnyCancellable] = []

    #if os(macOS)
    private var lastMacOutputWasHeadphones = false
    private var macObservedBuiltInDeviceID: AudioDeviceID = 0
    private var macDefaultOutputListenerBlock: AudioObjectPropertyListenerBlock?
    private var macDataSourceListenerBlock: AudioObjectPropertyListenerBlock?

    private func installMacAudioRouteMonitor() {
        let initialDevice = Self.macDefaultOutputDeviceID()
        lastMacOutputWasHeadphones = Self.isMacDeviceHeadphones(initialDevice)
        attachMacDataSourceListener(for: initialDevice)

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.handleMacAudioOutputRouteChange()
            }
        }
        macDefaultOutputListenerBlock = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
    }

    private func attachMacDataSourceListener(for deviceID: AudioDeviceID) {
        if macObservedBuiltInDeviceID != 0, let prevBlock = macDataSourceListenerBlock {
            var oldAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDataSource,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(macObservedBuiltInDeviceID, &oldAddr, DispatchQueue.main, prevBlock)
            macObservedBuiltInDeviceID = 0
            macDataSourceListenerBlock = nil
        }
        guard deviceID != 0 else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.handleMacAudioOutputRouteChange()
            }
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &addr, DispatchQueue.main, block) == noErr {
            macObservedBuiltInDeviceID = deviceID
            macDataSourceListenerBlock = block
        }
    }

    private func handleMacAudioOutputRouteChange() {
        let deviceID = Self.macDefaultOutputDeviceID()
        if deviceID != macObservedBuiltInDeviceID {
            attachMacDataSourceListener(for: deviceID)
        }
        let nowHeadphones = Self.isMacDeviceHeadphones(deviceID)
        let wasHeadphones = lastMacOutputWasHeadphones
        lastMacOutputWasHeadphones = nowHeadphones
        guard wasHeadphones != nowHeadphones else { return }

        PlaybackDiagnostics.note("mac route change headphones \(wasHeadphones)->\(nowHeadphones) playing=\(isPlaying)")
        if wasHeadphones && !nowHeadphones {
            if isPlaying {
                pauseForHeadphoneRemoval(reason: "mac-headphones-disconnected")
            }
        } else if !wasHeadphones && nowHeadphones {
            if HeadphoneAutoResumePolicy.shouldAutoResume(
                enabled: SettingsManager.shared.autoResumeOnHeadphonesReconnect,
                pausedByHeadphoneRemovalAt: pausedByHeadphoneRemovalAt,
                hasCurrentTrack: hasCurrentTrack,
                isPlaying: isPlaying,
                isHeadphoneRoute: true,
                otherAudioPlaying: false
            ) {
                scheduleHeadphoneAutoResume(delayMilliseconds: 320, reason: "mac-headphones-reconnect")
            }
        }
    }

    private static func macDefaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : 0
    }

    private static func isMacDeviceHeadphones(_ deviceID: AudioDeviceID) -> Bool {
        guard deviceID != 0 else { return false }
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var transportAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &transportAddr, 0, nil, &size, &transport) == noErr {
            if transport == kAudioDeviceTransportTypeBluetooth
                || transport == kAudioDeviceTransportTypeBluetoothLE
                || transport == kAudioDeviceTransportTypeUSB {
                return true
            }
        }
        // Check wired 3.5mm headphone jack on built-in Mac output (`'hdpn'` = 0x6864706E).
        var dataSource: UInt32 = 0
        var dsSize = UInt32(MemoryLayout<UInt32>.size)
        var dsAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &dsAddr, 0, nil, &dsSize, &dataSource) == noErr {
            if dataSource == 0x6864706E { // 'hdpn'
                return true
            }
        }
        return false
    }
    #endif

    #if os(iOS)
    private static func isIOSCurrentRouteHeadphones() -> Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return outputs.contains { desc in
            switch desc.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio, .headsetMic:
                return true
            default:
                return false
            }
        }
    }

    /// Returns `true` when the active iOS audio route currently has an active microphone input
    /// or Bluetooth Hands-Free Profile (HFP) voice channel (WeChat/QQ voice, dictation, calls, Siri).
    private static func isIOSRouteUsingVoiceMicrophone() -> Bool {
        let route = AVAudioSession.sharedInstance().currentRoute
        if !route.inputs.isEmpty {
            return true
        }
        return route.outputs.contains { $0.portType == .bluetoothHFP }
    }
    #endif

    private func pauseForHeadphoneRemoval(reason: String) {
        headphoneAutoResumeTask?.cancel()
        headphoneAutoResumeTask = nil
        pausedByHeadphoneRemovalAt = Date()
        RunLog.info(.playback, "检测到摘下/断开耳机，已自动暂停并等待戴回续播（\(reason)）")
        pause(preserveHeadphoneAutoResume: true)
    }

    /// Invoked by MPRemoteCommandCenter pause/toggle-pause (which includes AirPods Automatic Ear Detection).
    /// On car Bluetooth head units, a steering-wheel/headunit pause is ALWAYS an explicit user pause and
    /// MUST NEVER set `pausedByHeadphoneRemovalAt` (otherwise a later phone call's HFP→A2DP route switch
    /// would erroneously force-play the paused track).
    func pauseFromRemoteCommand() {
        #if os(iOS)
        let onHeadphones = Self.isIOSCurrentRouteHeadphones()
        let isCar = BluetoothAudioMonitor.shared.isCarAudioConnected
            || BluetoothAudioMonitor.shared.activeDeviceKind == .car
        #else
        let onHeadphones = Self.isMacDeviceHeadphones(Self.macDefaultOutputDeviceID())
        let isCar = false
        #endif
        if HeadphoneAutoResumePolicy.shouldTreatRemotePauseAsEarRemoval(
            autoResumeEnabled: SettingsManager.shared.autoResumeOnHeadphonesReconnect,
            isHeadphonePort: onHeadphones,
            isCarDevice: isCar
        ) {
            pauseForHeadphoneRemoval(reason: "remote-ear-detect")
        } else {
            pause()
        }
    }

    /// Resumes playback reliably after AirPods ear-in, headphone reconnect, or remote Play command.
    /// If the audio engine was torn down during route change, seamlessly re-opens the track at `progress`.
    func resumePlaybackReliably(reason: String) {
        headphoneAutoResumeTask?.cancel()
        headphoneAutoResumeTask = nil
        pausedByHeadphoneRemovalAt = nil
        guard let track = currentTrack else { return }
        guard !isPlaying else { return }
        RunLog.info(.playback, "恢复播放（\(reason)）\(PlaybackDiagnostics.name(track)) at=\(Int(progress))")
        if !engine.hasCurrentItem {
            startPlaying(track, resumeAt: progress)
            return
        }
        #if os(iOS)
        ensureAudioSessionActiveForPlayback()
        syncEffectiveEngineVolume()
        #endif
        let resumeTargetVolume = volume
        engine.play()
        isPlaying = engine.state == .playing || engine.state == .loading
        if !isPlaying {
            // Audio engine stopped after hardware route reset: re-open cleanly at current timestamp.
            startPlaying(track, resumeAt: progress)
            return
        }
        if reason.contains("reconnect") || reason.contains("recovery") || reason.contains("interruption") {
            applySafeResumeVolumeFade(target: resumeTargetVolume, durationMS: 220)
        }
        scrobbleStartIfNeeded()
        NowPlayingManager.shared.updateElapsed(progress, rate: Double(AudioStudioManager.shared.tuning.effectivePlaybackRate))
    }

    private func scheduleHeadphoneAutoResume(delayMilliseconds: Int, reason: String) {
        headphoneAutoResumeTask?.cancel()
        headphoneAutoResumeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, let self else { return }
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            guard !self.isAudioSessionInterrupted,
                  !session.secondaryAudioShouldBeSilencedHint,
                  !Self.isIOSRouteUsingVoiceMicrophone() else { return }
            let isHeadphones = Self.isIOSCurrentRouteHeadphones()
            let otherAudio = session.isOtherAudioPlaying
            #else
            let isHeadphones = Self.isMacDeviceHeadphones(Self.macDefaultOutputDeviceID())
            let otherAudio = false
            #endif
            guard HeadphoneAutoResumePolicy.shouldAutoResume(
                enabled: SettingsManager.shared.autoResumeOnHeadphonesReconnect,
                pausedByHeadphoneRemovalAt: self.pausedByHeadphoneRemovalAt,
                hasCurrentTrack: self.hasCurrentTrack,
                isPlaying: self.isPlaying,
                isHeadphoneRoute: isHeadphones,
                otherAudioPlaying: otherAudio
            ) else { return }
            self.resumePlaybackReliably(reason: reason)
        }
    }

    #if os(iOS)
    private var wasPlayingBeforeInterruption = false
    private var isAudioSessionInterrupted = false
    private var isSecondaryAudioSilenced = false
    private var interruptionBeganAt: Date?
    private var otherAppFinishWatcherTask: Task<Void, Never>?
    private var otherAppFinishWatcherOwnerID: UUID?
    private var interruptionWatcherBgTracker = OwnedBackgroundTaskTracker<UIBackgroundTaskIdentifier>()
    private var interruptionRecoveryTask: Task<Void, Never>?
    private var interruptionRecoveryOwnerID: UUID?
    private var interruptionRecoveryBgTracker = OwnedBackgroundTaskTracker<UIBackgroundTaskIdentifier>()
    private var sessionMixesWithOthers = false
    #if DEBUG && targetEnvironment(simulator)
    struct SimulatorInterruptionProbeOverrides {
        var isOtherAudioPlaying: Bool?
        var secondaryAudioShouldBeSilencedHint: Bool?
        var hasVoiceMicRoute: Bool?
        var remainingSetActiveFailures: Int = 0
        var settleDelaysMS: [Int]?
        var watcherTickNanoseconds: UInt64?
        var recoverySuccessCount: Int = 0
    }
    var simulatorInterruptionOverrides: SimulatorInterruptionProbeOverrides?
    #endif
    private var sessionUsesLongFormPolicy = true
    private var mixSettingObservation: AnyCancellable?
    private var backgroundTransitionTaskID: UIBackgroundTaskIdentifier = .invalid
    private var carRefreshTask: Task<Void, Never>?

    /// Never pins raw `.mixWithOthers` on the primary playback session — Apple's iOS MediaRemote
    /// strips Lock Screen, Control Center, and Dynamic Island controls whenever `.mixWithOthers` is set.
    /// Standard `.playback` yields cleanly to other media apps (Douyin, Bilibili, WeChat voice) and
    /// automatically reclaims Lock Screen / Dynamic Island & resumes as soon as the other app finishes.
    private var effectiveSessionMixing: Bool { false }

    /// The long-form policy and `mixWithOthers` cannot be combined.
    /// Respects `enforceBluetoothCarControl`: when ON, prefers `.longFormAudio` for reliable
    /// car steering-wheel / AVRCP track control & metadata, falling back to `.default` if rejected.
    private func setSessionCategory(mixing: Bool, enforceLongForm: Bool? = nil) throws {
        let useLongForm = enforceLongForm ?? SettingsManager.shared.enforceBluetoothCarControl
        let session = AVAudioSession.sharedInstance()
        if mixing {
            try session.setCategory(.playback, mode: .default, policy: .default, options: [.mixWithOthers])
            return
        }
        if useLongForm {
            do {
                try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
                return
            } catch {
                // LiveContainer or specific routes can reject `.longFormAudio`; fall back below.
            }
        }
        try session.setCategory(.playback, mode: .default, options: [])
    }

    private func configureAudioSessionCategoryIfNeeded() {
        let mixing = effectiveSessionMixing
        let enforceLongForm = SettingsManager.shared.enforceBluetoothCarControl
        do {
            try setSessionCategory(mixing: mixing, enforceLongForm: enforceLongForm)
            sessionMixesWithOthers = mixing
            sessionUsesLongFormPolicy = enforceLongForm
        } catch {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        }
    }

    private func deactivateAudioSessionIfIdle(reason: String) {
        guard !isPlaying else { return }
        carRefreshTask?.cancel()
        carRefreshTask = nil
        endBackgroundTransitionGuard()
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            PlaybackDiagnostics.note("audio session deactivated (\(reason))")
        } catch {
            // Normal when another app already owns the audio session.
            PlaybackDiagnostics.note("audio session deactivate skipped (\(reason)): \(error.localizedDescription)")
        }
    }

    #if os(iOS)
    func activateAudioSessionForBackgroundIntent() {
        _ = ensureAudioSessionActiveForPlayback()
    }

    @discardableResult
    func resumeRestoredSessionForBackgroundIntent() -> Bool {
        guard let track = currentTrack else { return false }
        wasPlayingBeforeInterruption = false
        _ = ensureAudioSessionActiveForPlayback()
        if isPlaying {
            progress = livePlaybackTime
            NowPlayingManager.shared.updateElapsed(progress, rate: 1)
            return true
        }
        if !engine.hasCurrentItem {
            startPlaying(track, resumeAt: progress)
        } else {
            engine.play()
            isPlaying = engine.state == .playing || engine.state == .loading
            if isPlaying { scrobbleStartIfNeeded() }
            progress = livePlaybackTime
            NowPlayingManager.shared.updateElapsed(progress, rate: isPlaying ? 1 : 0)
        }
        return true
    }
    #endif

    @discardableResult
    private func ensureAudioSessionActiveForPlayback() -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        if let remaining = simulatorInterruptionOverrides?.remainingSetActiveFailures, remaining > 0 {
            simulatorInterruptionOverrides?.remainingSetActiveFailures = remaining - 1
            PlaybackDiagnostics.note("audio session activate simulated-failure remaining=\(remaining - 1)")
            return false
        }
        #endif
        let mixing = effectiveSessionMixing
        let session = AVAudioSession.sharedInstance()
        do {
            try setSessionCategory(mixing: mixing)
            sessionMixesWithOthers = mixing
            try session.setActive(true)
            return true
        } catch {
            do {
                try session.setCategory(.playback, mode: .default, options: [])
                try session.setActive(true)
                return true
            } catch {
                RunLogStore.shared.log(
                    category: .bluetooth,
                    level: .error,
                    message: "激活音频会话失败：\(error.localizedDescription)（当前类别=\(session.category.rawValue)）"
                )
                return false
            }
        }
    }

    /// Keeps the app alive across track changes, error fallbacks, and remote commands while locked
    /// or connected to a car Bluetooth head unit.
    func beginRemoteCommandBackgroundGuard(reason: String) {
        ensureAudioSessionActiveForPlayback()
        beginBackgroundTransitionTask(reason: reason, startSilentBridge: true)
    }

    private func beginBackgroundTransitionTask(reason: String, startSilentBridge: Bool = true) {
        let previous = backgroundTransitionTaskID
        backgroundTransitionTaskID = UIApplication.shared.beginBackgroundTask(withName: "Coda.\(reason)") { [weak self] in
            Task { @MainActor in
                self?.endBackgroundTransitionGuard()
            }
        }
        if previous != .invalid {
            UIApplication.shared.endBackgroundTask(previous)
        }
        if startSilentBridge,
           SettingsManager.shared.backgroundTransitionKeepAlive,
           UIApplication.shared.applicationState != .active {
            ensureAudioSessionActiveForPlayback()
            backgroundKeepAlive.update(needed: true)
        }
    }

    private func endBackgroundTransitionGuard() {
        let waiting = isPlaying && currentTrack != nil && engine.state != .playing
        if !waiting || UIApplication.shared.applicationState == .active {
            backgroundKeepAlive.update(needed: false)
        }
        if backgroundTransitionTaskID != .invalid {
            let id = backgroundTransitionTaskID
            backgroundTransitionTaskID = .invalid
            UIApplication.shared.endBackgroundTask(id)
        }
    }

    /// Re-asserts audio session policy, remote commands, Now Playing metadata (including full-screen
    /// & motion Lock Screen artwork when user-initiated), Live Activity, and Widget timelines twice
    /// (at 0.35s and 1.2s) so LiveContainer, Lock Screen, Dynamic Island, and car Bluetooth
    /// head units receive song info & controls immediately.
    /// Automatic refreshes NEVER call `setActive(true)` while paused, interrupted, or while
    /// another app owns the microphone.
    @discardableResult
    func refreshCarBluetoothNowPlaying(userInitiated: Bool = true) -> String {
        carRefreshTask?.cancel()
        BluetoothAudioMonitor.shared.refreshRoute()
        guard let track = currentTrack else {
            WidgetSyncBridge.shared.forceRefreshNow(reason: "manual-restore-idle")
            return "当前没有正在播放的歌曲，请先播放一首歌再点恢复"
        }
        let canActivate = AudioSessionActivationPolicy.shouldActivateOnCarRefresh(
            userInitiated: userInitiated,
            isPlaying: isPlaying,
            isInterrupted: isAudioSessionInterrupted,
            isAppActive: UIApplication.shared.applicationState == .active,
            hasVoiceMicRoute: Self.isIOSRouteUsingVoiceMicrophone()
        )
        if canActivate {
            ensureAudioSessionActiveForPlayback()
        }
        NowPlayingManager.shared.forceRefresh(player: self, rebuildLockScreenArtwork: userInitiated)
        WidgetSyncBridge.shared.forceRefreshNow(reason: userInitiated ? "manual-restore" : "auto-restore")
        let session = AVAudioSession.sharedInstance()
        let outputName = BluetoothAudioMonitor.shared.outputDeviceName.isEmpty
            ? "本机扬声器" : BluetoothAudioMonitor.shared.outputDeviceName
        RunLogStore.shared.log(
            category: .bluetooth,
            level: .info,
            message: "刷新锁屏/灵动岛/车机元数据：\(track.name)（输出：\(outputName)，会话：\(session.category.rawValue)，激活=\(canActivate)，重建封面=\(userInitiated)）"
        )
        carRefreshTask = Task { @MainActor [weak self] in
            for delayMS in [350, 1200] {
                try? await Task.sleep(for: .milliseconds(delayMS))
                guard !Task.isCancelled, let self else { return }
                if AudioSessionActivationPolicy.shouldActivateOnCarRefresh(
                    userInitiated: false,
                    isPlaying: self.isPlaying,
                    isInterrupted: self.isAudioSessionInterrupted,
                    isAppActive: UIApplication.shared.applicationState == .active,
                    hasVoiceMicRoute: Self.isIOSRouteUsingVoiceMicrophone()
                ) {
                    self.ensureAudioSessionActiveForPlayback()
                }
                NowPlayingManager.shared.forceRefresh(player: self, rebuildLockScreenArtwork: false)
            }
        }
        if SettingsManager.shared.lowPowerMode {
            return "已同步《\(track.name)》到锁屏与车机（\(outputName)）；注意：当前处于轻量省电模式，锁屏全屏与动态封面会被暂停"
        }
        return "已恢复《\(track.name)》的锁屏封面、实时活动与车机同步（输出：\(outputName)）"
    }

    private func applyMixSetting() {
        let mixing = effectiveSessionMixing
        let enforceLongForm = SettingsManager.shared.enforceBluetoothCarControl
        guard mixing != sessionMixesWithOthers || enforceLongForm != sessionUsesLongFormPolicy else { return }
        let resumes = engine.state == .playing
        if resumes { engine.pause() }
        do {
            try setSessionCategory(mixing: mixing, enforceLongForm: enforceLongForm)
            if resumes || isPlaying {
                try AVAudioSession.sharedInstance().setActive(true)
            }
            sessionMixesWithOthers = mixing
            sessionUsesLongFormPolicy = enforceLongForm
        } catch {
            if !BluetoothAudioMonitor.shared.isRouteBluetoothOrCar {
                SettingsManager.shared.mixWithOtherApps = sessionMixesWithOthers
            }
            ToastCenter.shared.show("无法切换播放方式，请稍后重试")
        }
        NowPlayingManager.shared.reassertRemoteCommands()
        guard resumes else { return }
        engine.play()
        isPlaying = engine.state == .playing || engine.state == .loading
        NowPlayingManager.shared.forceRefresh(player: self)
    }

    private func handleMediaServicesReset() {
        PlaybackDiagnostics.note("media services reset playing=\(isPlaying)")
        configureAudioSessionCategoryIfNeeded()
        NowPlayingManager.shared.reassertRemoteCommands()
        guard isPlaying, let track = currentTrack else { return }
        ensureAudioSessionActiveForPlayback()
        startPlaying(track, resumeAt: progress)
    }

    private func currentInterruptionSessionFlags() -> (otherAudio: Bool, silenced: Bool, hasVoiceMic: Bool) {
        let session = AVAudioSession.sharedInstance()
        var otherAudio = session.isOtherAudioPlaying
        var silenced = session.secondaryAudioShouldBeSilencedHint
        var hasVoiceMic = Self.isIOSRouteUsingVoiceMicrophone()
        #if DEBUG && targetEnvironment(simulator)
        if let overrides = simulatorInterruptionOverrides {
            if let v = overrides.isOtherAudioPlaying { otherAudio = v }
            if let v = overrides.secondaryAudioShouldBeSilencedHint { silenced = v }
            if let v = overrides.hasVoiceMicRoute { hasVoiceMic = v }
        }
        #endif
        return (otherAudio, silenced, hasVoiceMic)
    }

    private func handleAudioInterruption(_ note: Notification) {
        guard let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        let reasonValue = note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt
        let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
        let wasSuspended = reasonValue == AVAudioSession.InterruptionReason.appWasSuspended.rawValue
            || (note.userInfo?["AVAudioSessionInterruptionWasSuspendedKey"] as? Bool) == true
        let hasPendingRecoveryBefore = interruptionRecoveryTask != nil || otherAppFinishWatcherTask != nil
        PlaybackDiagnostics.note("interruption \(type == .began ? "began" : "ended") reason=\(reasonValue.map(String.init) ?? "-") "
            + "options=\(optionsValue.map(String.init) ?? "-") suspended=\(wasSuspended) playing=\(isPlaying) "
            + "wasPlaying=\(wasPlayingBeforeInterruption) pendingRecovery=\(hasPendingRecoveryBefore) "
            + "engine=\(engine.state) app=\(Self.appStateName)")
        switch type {
        case .began where wasSuspended:
            guard isPlaying else { return }
            ensureAudioSessionActiveForPlayback()
            if engine.isReady {
                engine.pause(immediate: true)
                engine.play()
            }
        case .began:
            let hadPendingRecovery = interruptionRecoveryTask != nil || otherAppFinishWatcherTask != nil
            cancelInterruptionRecovery()
            cancelOtherAppFinishWatcher()
            carRefreshTask?.cancel()
            carRefreshTask = nil
            headphoneAutoResumeTask?.cancel()
            headphoneAutoResumeTask = nil
            // Clear any prior ear-removal pause marker so HFP→A2DP transitions after a call
            // never force-play a track that was already paused before the call began.
            pausedByHeadphoneRemovalAt = nil
            endBackgroundTransitionGuard()
            let wasPlayingNow = isPlaying || engine.state == .playing || engine.state == .loading
            let rememberedPlaying = AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
                currentlyPlaying: wasPlayingNow,
                previouslyPlayingBeforeInterruption: wasPlayingBeforeInterruption,
                alreadyInterruptedOrSilenced: isAudioSessionInterrupted || isSecondaryAudioSilenced,
                hasPendingRecovery: hadPendingRecovery
            )
            isAudioSessionInterrupted = true
            wasPlayingBeforeInterruption = rememberedPlaying
            if wasPlayingNow || interruptionBeganAt == nil {
                interruptionBeganAt = Date()
            }
            if wasPlayingNow {
                engine.pause(immediate: true)
                isPlaying = false
                NowPlayingManager.shared.updateElapsed(progress, rate: 0)
                persistState()
            }
            if rememberedPlaying && SettingsManager.shared.mixWithOtherApps {
                startOtherAppFinishWatcher()
            }
        case .ended:
            isAudioSessionInterrupted = false
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
            let hasShouldResume = options.contains(.shouldResume)
            let smartCoexist = SettingsManager.shared.mixWithOtherApps
            let wasPlaying = wasPlayingBeforeInterruption
            let elapsed = interruptionBeganAt.map { Date().timeIntervalSince($0) } ?? 0

            // Never activate `AVAudioSession` in the background when Coda wasn't playing before
            // the interruption — otherwise brief chime→mic transitions in WeChat/QQ get hijacked.
            guard wasPlaying else {
                PlaybackDiagnostics.note("interruption ended skipped: wasPlaying=false")
                cancelInterruptionRecovery()
                cancelOtherAppFinishWatcher()
                wasPlayingBeforeInterruption = false
                interruptionBeganAt = nil
                return
            }

            scheduleInterruptionRecovery(
                hasShouldResume: hasShouldResume,
                elapsed: elapsed,
                smartCoexist: smartCoexist,
                trigger: "interruption-ended"
            )
        @unknown default:
            break
        }
    }

    private func scheduleInterruptionRecovery(
        hasShouldResume: Bool,
        elapsed: TimeInterval,
        smartCoexist: Bool,
        trigger: String = "interruption-ended"
    ) {
        // Already playing cleanly on the target track: never double-resume.
        if isPlaying && engine.state == .playing {
            cancelInterruptionRecovery()
            cancelOtherAppFinishWatcher()
            wasPlayingBeforeInterruption = false
            isSecondaryAudioSilenced = false
            interruptionBeganAt = nil
            return
        }

        // Acquire the NEW owned recovery background task BEFORE cancelling the old task/watcher
        // so iOS never drops the background assertion between hand-off, and bind it to `ownerID`
        // so a late-exiting cancelled task's `defer` can never end this task's assertion.
        let ownerID = UUID()
        let taskTag = String(ownerID.uuidString.prefix(8))
        let oldTask = interruptionRecoveryTask
        let bgToken = UIApplication.shared.beginBackgroundTask(withName: "Coda.InterruptionRecovery.\(taskTag)") { [weak self] in
            Task { @MainActor in
                guard let self, self.interruptionRecoveryBgTracker.isCurrent(ownerID: ownerID) else { return }
                PlaybackDiagnostics.note("interruption recovery bg-expired task=\(taskTag)")
                self.cancelInterruptionRecovery(matching: ownerID)
            }
        }
        if bgToken != .invalid {
            if let superseded = interruptionRecoveryBgTracker.begin(ownerID: ownerID, token: bgToken), superseded != .invalid {
                UIApplication.shared.endBackgroundTask(superseded)
            }
        } else if let cancelled = interruptionRecoveryBgTracker.cancelCurrent(), cancelled.token != .invalid {
            UIApplication.shared.endBackgroundTask(cancelled.token)
        }
        interruptionRecoveryOwnerID = ownerID
        oldTask?.cancel()
        cancelOtherAppFinishWatcher()

        #if DEBUG && targetEnvironment(simulator)
        let settleDelaysMS: [Int] = simulatorInterruptionOverrides?.settleDelaysMS
            ?? (hasShouldResume ? [0, 120, 280, 450, 700, 1000, 1200, 1500] : [120, 280, 450, 700, 1000, 1200, 1500])
        #else
        let settleDelaysMS: [Int] = hasShouldResume
            ? [0, 120, 280, 450, 700, 1000, 1200, 1500]
            : [120, 280, 450, 700, 1000, 1200, 1500]
        #endif
        PlaybackDiagnostics.note(
            "interruption recovery start task=\(taskTag) trigger=\(trigger) shouldResume=\(hasShouldResume) "
                + "elapsed=\(Int(elapsed))s smartCoexist=\(smartCoexist) attempts=\(settleDelaysMS.count)"
        )
        interruptionRecoveryTask = Task { @MainActor [weak self] in
            defer {
                self?.finishInterruptionRecovery(ownerID: ownerID, bgToken: bgToken)
            }
            var lastBlockedByOtherAudioOrMic = false
            var sawOtherAudioOrMicDuringRecovery = false
            for (attempt, delayMS) in settleDelaysMS.enumerated() {
                if delayMS > 0 {
                    try? await Task.sleep(for: .milliseconds(delayMS))
                }
                guard !Task.isCancelled, let self,
                      self.interruptionRecoveryOwnerID == ownerID,
                      !self.isAudioSessionInterrupted,
                      self.wasPlayingBeforeInterruption else { return }
                BluetoothAudioMonitor.shared.refreshRoute(notifyIfActivated: false)
                IOSSystemVolumeMonitor.shared.refresh()
                let flags = self.currentInterruptionSessionFlags()
                let hasVoiceMic = flags.hasVoiceMic
                let otherAudio = flags.otherAudio
                let silenced = flags.silenced
                lastBlockedByOtherAudioOrMic = hasVoiceMic || otherAudio || silenced
                if lastBlockedByOtherAudioOrMic {
                    sawOtherAudioOrMicDuringRecovery = true
                }
                if AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
                    smartCoexistence: smartCoexist,
                    wasPlayingBeforeInterruption: self.wasPlayingBeforeInterruption,
                    hasShouldResumeOption: hasShouldResume,
                    interruptionDuration: elapsed,
                    otherAudioPlaying: otherAudio,
                    secondaryAudioShouldBeSilenced: silenced,
                    hasVoiceMicRoute: hasVoiceMic
                ) {
                    if await self.reclaimNowPlayingAfterOtherAppFinished(resumePlayback: true, sourceTag: "recovery-\(taskTag)-a\(attempt + 1)") {
                        guard self.interruptionRecoveryOwnerID == ownerID else { return }
                        self.wasPlayingBeforeInterruption = false
                        self.isSecondaryAudioSilenced = false
                        self.interruptionBeganAt = nil
                        return
                    }
                    // `setActive(true)` or engine start failed (e.g. CannotInterruptOthers while camera/mic tears down):
                    // keep retrying remaining delays instead of giving up immediately.
                    lastBlockedByOtherAudioOrMic = true
                    PlaybackDiagnostics.note(
                        "interruption recovery retry-after-activate-fail task=\(taskTag) attempt=\(attempt + 1)/\(settleDelaysMS.count) "
                            + "engine=\(self.engine.state) playing=\(self.isPlaying)"
                    )
                    if attempt + 1 < settleDelaysMS.count {
                        continue
                    }
                    break
                }
                let blockReason = [
                    hasVoiceMic ? "voiceMic" : nil,
                    otherAudio ? "otherAudio" : nil,
                    silenced ? "silenced" : nil,
                ].compactMap { $0 }.joined(separator: ",")
                PlaybackDiagnostics.note(
                    "interruption recovery blocked task=\(taskTag) attempt=\(attempt + 1)/\(settleDelaysMS.count) "
                        + "reason=\(blockReason.isEmpty ? "policy" : blockReason) engine=\(self.engine.state)"
                )
                // Car Bluetooth head units and WeChat voice send chimes frequently take 0.3s–4s
                // to release HFP / audio focus. Retry gracefully instead of leaving music dead silent.
                guard BluetoothVolumeRoutingPolicy.shouldRetryInterruptionRecovery(
                    attempt: attempt + 1,
                    maxAttempts: settleDelaysMS.count,
                    isInterrupted: self.isAudioSessionInterrupted,
                    wasPlayingBeforeInterruption: self.wasPlayingBeforeInterruption,
                    hasVoiceMicRoute: hasVoiceMic,
                    otherAudioPlaying: otherAudio || silenced
                ) else {
                    break
                }
            }
            if !Task.isCancelled, let self,
               self.interruptionRecoveryOwnerID == ownerID,
               !self.isPlaying {
                let handoff = smartCoexist && lastBlockedByOtherAudioOrMic && self.wasPlayingBeforeInterruption
                PlaybackDiagnostics.note(
                    "interruption recovery exhausted task=\(taskTag) handoffWatcher=\(handoff) engine=\(self.engine.state)"
                )
                if handoff {
                    // Another app is still finishing playback/mic teardown: keep waiting via watcher
                    // and foreground activation rather than permanently discarding auto-resume.
                    // Carry forward `sawOtherAudioOrMicDuringRecovery` so if the other app stops
                    // during the brief hand-off window before the first watcher tick, we still resume.
                    self.startOtherAppFinishWatcher(initialSawOtherAudioActive: sawOtherAudioOrMicDuringRecovery)
                } else {
                    self.wasPlayingBeforeInterruption = false
                    self.interruptionBeganAt = nil
                }
            }
        }
    }

    private func handleSecondaryAudioHint(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt,
              let hint = AVAudioSession.SilenceSecondaryAudioHintType(rawValue: raw) else { return }
        let hadPendingRecovery = interruptionRecoveryTask != nil || otherAppFinishWatcherTask != nil
        PlaybackDiagnostics.note(
            "secondary audio hint \(hint == .begin ? "begin" : "end") playing=\(isPlaying) "
                + "wasPlaying=\(wasPlayingBeforeInterruption) interrupted=\(isAudioSessionInterrupted) "
                + "silenced=\(isSecondaryAudioSilenced) pendingRecovery=\(hadPendingRecovery)"
        )
        switch hint {
        case .begin:
            cancelVolumeFade()
            carRefreshTask?.cancel()
            carRefreshTask = nil
            endBackgroundTransitionGuard()
            let wasPlayingNow = isPlaying || engine.state == .playing || engine.state == .loading
            let rememberedPlaying = AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
                currentlyPlaying: wasPlayingNow,
                previouslyPlayingBeforeInterruption: wasPlayingBeforeInterruption,
                alreadyInterruptedOrSilenced: isAudioSessionInterrupted || isSecondaryAudioSilenced,
                hasPendingRecovery: hadPendingRecovery
            )
            isSecondaryAudioSilenced = true
            wasPlayingBeforeInterruption = rememberedPlaying
            if wasPlayingNow {
                interruptionBeganAt = Date()
                engine.pause(immediate: true)
                isPlaying = false
                NowPlayingManager.shared.updateElapsed(progress, rate: 0)
                persistState()
            }
            if rememberedPlaying && SettingsManager.shared.mixWithOtherApps && otherAppFinishWatcherTask == nil {
                startOtherAppFinishWatcher()
            }
        case .end:
            isSecondaryAudioSilenced = false
            guard SettingsManager.shared.mixWithOtherApps, wasPlayingBeforeInterruption, !isAudioSessionInterrupted else { return }
            let elapsed = interruptionBeganAt.map { Date().timeIntervalSince($0) } ?? 0
            scheduleInterruptionRecovery(hasShouldResume: true, elapsed: elapsed, smartCoexist: true, trigger: "secondary-hint-end")
        @unknown default:
            break
        }
    }

    private func startOtherAppFinishWatcher(initialSawOtherAudioActive: Bool = false) {
        let ownerID = UUID()
        let taskTag = String(ownerID.uuidString.prefix(8))
        let oldTask = otherAppFinishWatcherTask
        let bgToken = UIApplication.shared.beginBackgroundTask(withName: "Coda.AudioCoexistenceWatcher.\(taskTag)") { [weak self] in
            Task { @MainActor in
                guard let self, self.interruptionWatcherBgTracker.isCurrent(ownerID: ownerID) else { return }
                PlaybackDiagnostics.note("coexistence watcher bg-expired task=\(taskTag)")
                self.cancelOtherAppFinishWatcher(matching: ownerID)
            }
        }
        if bgToken != .invalid {
            if let superseded = interruptionWatcherBgTracker.begin(ownerID: ownerID, token: bgToken), superseded != .invalid {
                UIApplication.shared.endBackgroundTask(superseded)
            }
        } else if let cancelled = interruptionWatcherBgTracker.cancelCurrent(), cancelled.token != .invalid {
            UIApplication.shared.endBackgroundTask(cancelled.token)
        }
        otherAppFinishWatcherOwnerID = ownerID
        oldTask?.cancel()

        #if DEBUG && targetEnvironment(simulator)
        let tickNS: UInt64 = simulatorInterruptionOverrides?.watcherTickNanoseconds ?? 900_000_000
        #else
        let tickNS: UInt64 = 900_000_000
        #endif
        PlaybackDiagnostics.note(
            "coexistence watcher start task=\(taskTag) interrupted=\(isAudioSessionInterrupted) initialSeen=\(initialSawOtherAudioActive)"
        )
        otherAppFinishWatcherTask = Task { @MainActor [weak self] in
            defer {
                self?.finishOtherAppFinishWatcher(ownerID: ownerID, bgToken: bgToken)
            }
            var sawOtherAudioActive = initialSawOtherAudioActive
            var consecutiveSilentTicks = 0
            // Segmented backoff polling (~180s total): covers >25s WeChat long voice messages and short videos.
            for iteration in 0..<90 {
                let sleepNS: UInt64 = iteration < 30 ? tickNS : max(tickNS, 2_500_000_000)
                try? await Task.sleep(nanoseconds: sleepNS)
                guard !Task.isCancelled, let self,
                      self.otherAppFinishWatcherOwnerID == ownerID else { return }
                guard !self.isPlaying, self.wasPlayingBeforeInterruption else { return }
                let flags = self.currentInterruptionSessionFlags()
                let otherPlaying = flags.otherAudio
                let silenced = flags.silenced
                let hasVoiceMic = flags.hasVoiceMic
                if silenced || hasVoiceMic {
                    // Active microphone or silence hint: never count as finished audio and never hijack!
                    consecutiveSilentTicks = 0
                } else if otherPlaying {
                    sawOtherAudioActive = true
                    consecutiveSilentTicks = 0
                } else if sawOtherAudioActive {
                    // Only count silent ticks AFTER another media app was genuinely observed outputting audio
                    // (`isOtherAudioPlaying == true`). During silent voice recording / phone calls / dictation
                    // where `isOtherAudioPlaying` stays `false`, NEVER hijack the microphone.
                    consecutiveSilentTicks += 1
                    if AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
                        consecutiveSilentTicks: consecutiveSilentTicks,
                        otherAudioPlaying: otherPlaying,
                        smartCoexistence: SettingsManager.shared.mixWithOtherApps,
                        sawOtherAudioActive: sawOtherAudioActive,
                        isAudioSessionInterrupted: self.isAudioSessionInterrupted,
                        hasVoiceMicRoute: hasVoiceMic,
                        secondaryAudioShouldBeSilenced: silenced,
                        allowMediaStoppedWhileInterrupted: true
                    ) {
                        PlaybackDiagnostics.note(
                            "coexistence watcher triggering task=\(taskTag) ticks=\(consecutiveSilentTicks) "
                                + "interrupted=\(self.isAudioSessionInterrupted)"
                        )
                        if await self.reclaimNowPlayingAfterOtherAppFinished(resumePlayback: true, sourceTag: "watcher-\(taskTag)") {
                            guard self.otherAppFinishWatcherOwnerID == ownerID else { return }
                            self.isAudioSessionInterrupted = false
                            self.isSecondaryAudioSilenced = false
                            self.wasPlayingBeforeInterruption = false
                            self.interruptionBeganAt = nil
                            return
                        }
                    }
                }
            }
            if !Task.isCancelled, let self, self.otherAppFinishWatcherOwnerID == ownerID {
                PlaybackDiagnostics.note(
                    "coexistence watcher finished task=\(taskTag) sawOtherAudio=\(sawOtherAudioActive) "
                        + "interrupted=\(self.isAudioSessionInterrupted) playing=\(self.isPlaying)"
                )
            }
        }
    }

    private func cancelOtherAppFinishWatcher(matching ownerID: UUID? = nil) {
        if let ownerID, otherAppFinishWatcherOwnerID != ownerID { return }
        otherAppFinishWatcherTask?.cancel()
        otherAppFinishWatcherTask = nil
        otherAppFinishWatcherOwnerID = nil
        if let cancelled = interruptionWatcherBgTracker.cancelCurrent(), cancelled.token != .invalid {
            UIApplication.shared.endBackgroundTask(cancelled.token)
        }
    }

    private func finishOtherAppFinishWatcher(ownerID: UUID, bgToken: UIBackgroundTaskIdentifier) {
        if otherAppFinishWatcherOwnerID == ownerID {
            otherAppFinishWatcherTask = nil
            otherAppFinishWatcherOwnerID = nil
        }
        if bgToken != .invalid,
           let tokenToEnd = interruptionWatcherBgTracker.finish(ownerID: ownerID, token: bgToken),
           tokenToEnd != .invalid {
            UIApplication.shared.endBackgroundTask(tokenToEnd)
        }
    }

    private func cancelInterruptionRecovery(matching ownerID: UUID? = nil) {
        if let ownerID, interruptionRecoveryOwnerID != ownerID { return }
        interruptionRecoveryTask?.cancel()
        interruptionRecoveryTask = nil
        interruptionRecoveryOwnerID = nil
        if let cancelled = interruptionRecoveryBgTracker.cancelCurrent(), cancelled.token != .invalid {
            UIApplication.shared.endBackgroundTask(cancelled.token)
        }
    }

    private func finishInterruptionRecovery(ownerID: UUID, bgToken: UIBackgroundTaskIdentifier) {
        if interruptionRecoveryOwnerID == ownerID {
            interruptionRecoveryTask = nil
            interruptionRecoveryOwnerID = nil
        }
        if bgToken != .invalid,
           let tokenToEnd = interruptionRecoveryBgTracker.finish(ownerID: ownerID, token: bgToken),
           tokenToEnd != .invalid {
            UIApplication.shared.endBackgroundTask(tokenToEnd)
        }
    }

    @discardableResult
    private func reclaimNowPlayingAfterOtherAppFinished(resumePlayback: Bool, sourceTag: String = "reclaim") async -> Bool {
        if resumePlayback && isPlaying && engine.state == .playing {
            return true
        }
        BluetoothAudioMonitor.shared.refreshRoute(notifyIfActivated: false)
        IOSSystemVolumeMonitor.shared.refresh()
        syncEffectiveEngineVolume()
        let activated = ensureAudioSessionActiveForPlayback()
        guard activated else { return false }
        NowPlayingManager.shared.reassertRemoteCommands()
        let beforeSeconds = livePlaybackTime
        let targetTrackID = currentTrack?.id
        if resumePlayback && hasCurrentTrack {
            resumePlaybackReliably(reason: "interruption-recovery")
            // Verify playback actually entered `.playing` — neither `setActive(true)` nor
            // `.loading` / `trackResolution != nil` alone proves audio started flowing.
            // Allow extra wait while the engine is actively buffering/loading on weak networks.
            if engine.state != .playing {
                var attempt = 0
                while attempt < 24 {
                    attempt += 1
                    try? await Task.sleep(for: .milliseconds(50))
                    if Task.isCancelled || isAudioSessionInterrupted || currentTrack?.id != targetTrackID {
                        return false
                    }
                    if engine.state == .playing {
                        isPlaying = true
                        break
                    }
                    if attempt >= 8 && engine.state != .loading {
                        break
                    }
                }
            }
            guard isPlaying && engine.state == .playing else {
                PlaybackDiagnostics.note(
                    "interruption recovery not-yet-playing source=\(sourceTag) track=\(targetTrackID ?? 0) "
                        + "before=\(String(format: "%.2f", beforeSeconds))s engine=\(engine.state) playing=\(isPlaying)"
                )
                return false
            }
            let afterSeconds = livePlaybackTime
            PlaybackDiagnostics.note(
                "interruption recovery succeeded source=\(sourceTag) track=\(targetTrackID ?? 0) "
                    + "before=\(String(format: "%.2f", beforeSeconds))s after=\(String(format: "%.2f", afterSeconds))s engine=\(engine.state)"
            )
            #if DEBUG && targetEnvironment(simulator)
            simulatorInterruptionOverrides?.recoverySuccessCount += 1
            #endif
        }
        NowPlayingManager.shared.forceRefresh(player: self)
        if BluetoothAudioMonitor.shared.isRouteBluetoothOrCar {
            refreshCarBluetoothNowPlaying(userInitiated: false)
        }
        return true
    }

    #if DEBUG && targetEnvironment(simulator)
    func simulatorInjectAudioInterruption(type: AVAudioSession.InterruptionType,
                                          reason: AVAudioSession.InterruptionReason? = nil,
                                          options: AVAudioSession.InterruptionOptions = []) {
        var info: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: type.rawValue]
        if let reason { info[AVAudioSessionInterruptionReasonKey] = reason.rawValue }
        if !options.isEmpty { info[AVAudioSessionInterruptionOptionKey] = options.rawValue }
        handleAudioInterruption(Notification(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: info))
    }

    func simulatorInjectSecondaryAudioHint(_ type: AVAudioSession.SilenceSecondaryAudioHintType) {
        let info: [AnyHashable: Any] = [AVAudioSessionSilenceSecondaryAudioHintTypeKey: type.rawValue]
        handleSecondaryAudioHint(Notification(name: AVAudioSession.silenceSecondaryAudioHintNotification, object: AVAudioSession.sharedInstance(), userInfo: info))
    }

    var simulatorInterruptionDebugSnapshot: (isPlaying: Bool, engineState: String, wasPlayingBeforeInterruption: Bool, isInterrupted: Bool, isSilenced: Bool, hasRecoveryTask: Bool, hasWatcherTask: Bool, progress: TimeInterval) {
        (isPlaying, "\(engine.state)", wasPlayingBeforeInterruption, isAudioSessionInterrupted, isSecondaryAudioSilenced, interruptionRecoveryTask != nil, otherAppFinishWatcherTask != nil, livePlaybackTime)
    }
    #endif
    #else
    @discardableResult
    func refreshCarBluetoothNowPlaying(userInitiated: Bool = true) -> String {
        BluetoothAudioMonitor.shared.refreshRoute()
        guard let track = currentTrack else {
            return "当前没有正在播放的歌曲，请先播放一首歌再点恢复"
        }
        NowPlayingManager.shared.forceRefresh(player: self, rebuildLockScreenArtwork: userInitiated)
        let outputName = BluetoothAudioMonitor.shared.outputDeviceName.isEmpty
            ? "本机扬声器" : BluetoothAudioMonitor.shared.outputDeviceName
        return "已重新同步《\(track.name)》到系统控制中心（输出：\(outputName)）"
    }
    #endif

    /// Non-disruptively updates the unplayed future tail of the queue for Aggregate Roaming 2.0
    /// (live lane/weight changes, 「换一批」, and endless auto-extend) without interrupting the
    /// currently playing song or touching manually queued `playNextList` tracks.
    func applyAggregateRoamingTail(removingIDs: Set<Int>, appending fresh: [Track]) {
        if !removingIDs.isEmpty {
            let currentID = currentTrack?.id
            queue.removeAll { removingIDs.contains($0.id) && $0.id != currentID }
            if shuffleEnabled {
                shuffledQueue.removeAll { removingIDs.contains($0.id) && $0.id != currentID }
            }
            if let currentID, let newIdx = activeQueue.firstIndex(where: { $0.id == currentID }) {
                currentIndex = newIdx
            }
        }
        guard !fresh.isEmpty else { return }
        fresh.forEach { PlatformCatalogStore.shared.restore($0) }
        let existing = Set(queue.map(\.id))
        let unique = fresh.filter { !existing.contains($0.id) }
        guard !unique.isEmpty else { return }
        queue.append(contentsOf: unique)
        if shuffleEnabled {
            shuffledQueue.append(contentsOf: unique)
        }
    }

    /// Batch-append multiple tracks to the Up Next queue without interrupting current playback.
    @discardableResult
    func addTracksToPlayNext(_ tracks: [Track]) -> Int {
        let currentID = currentTrack?.id
        var existingIDs = Set(playNextList.map(\.id))
        var appended: [Track] = []
        appended.reserveCapacity(tracks.count)
        for track in tracks {
            if track.id == currentID { continue }
            guard existingIDs.insert(track.id).inserted else { continue }
            appended.append(track)
        }
        guard !appended.isEmpty else { return 0 }
        playNextList.append(contentsOf: appended)
        if currentTrack == nil {
            advanceToNext(userInitiated: true)
        } else {
            ToastCenter.shared.show("已将 \(appended.count) 首歌曲加入待播放列表")
        }
        return appended.count
    }

    // MARK: - Entry points

    /// - Parameter context: the place these tracks came from. Supplying it
    ///   lists that place in the Dock menu's recently played section; callers
    ///   playing an ad-hoc selection (search results, a single track) omit it.
    func play(tracks: [Track], source: PlaySource, startAt track: Track? = nil,
              context: PlayContext? = nil, isRecommendation: Bool? = nil,
              keepsRoamingSession: Bool = false) {
        guard !tracks.isEmpty else { return }
        RunLog.info(.playback, "播放列表 \(tracks.count) 首，从 \(PlaybackDiagnostics.name(track ?? tracks[0])) 开始")
        tracks.forEach { PlatformCatalogStore.shared.restore($0) }
        if let context { recordRecent(context) }
        if !keepsRoamingSession {
            fmLoadID = nil
            AggregateRoamingService.shared.stopSession(keepQueue: true)
            if playbackMode == .roaming {
                playbackMode = .listLoop
                repeatMode = .all
                UserDefaults.standard.set(PlaybackMode.listLoop.rawValue, forKey: "player.playbackMode")
            }
        }
        isFMMode = false
        isRecommendationPlayback = isRecommendation ?? Self.inferRecommendationSource(source: source, context: context)
        queue = tracks
        self.source = source
        playNextList.removeAll()
        let startTrack = track ?? tracks[0]
        if !suppressAutoActivePlaylistUpdate {
            pendingPlaylistSwitch = nil
            activePlaylist = Self.inferActivePlaylist(source: source, context: context, count: tracks.count)
        }
        if shuffleEnabled {
            reshuffle(keeping: startTrack)
            currentIndex = 0
        } else {
            currentIndex = tracks.firstIndex(where: { $0.id == startTrack.id }) ?? 0
        }
        startPlaying(activeQueue[currentIndex])
        qishuiContinuation.reset()
    }

    func markAggregateRoamingSessionActive() {
        isFMMode = false
        isRecommendationPlayback = true
        shuffleEnabled = false
        repeatMode = .off
        playbackMode = .roaming
        UserDefaults.standard.set(PlaybackMode.roaming.rawValue, forKey: "player.playbackMode")
        activePlaylist = ActivePlaylistDescriptor(
            id: "builtin:roaming:aggregate",
            kind: .roaming,
            title: "跨平台聚合漫游"
        )
    }

    // MARK: - Unified 7-Mode Control & Playlist Switching

    func setPlaybackMode(_ mode: PlaybackMode, triggeredByUser: Bool = true, interruptCurrent: Bool? = nil) {
        guard !isSyncingPlaybackMode else { return }
        let previous = playbackMode
        isSyncingPlaybackMode = true
        defer { isSyncingPlaybackMode = false }

        playbackMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "player.playbackMode")
        repeatMode = mode.legacyRepeatMode
        let wantsShuffle = mode.usesShuffledOrder
        if shuffleEnabled != wantsShuffle {
            shuffleEnabled = wantsShuffle
        }

        if triggeredByUser {
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
        }

        RunLog.info(.playback, "播放模式切换：\(previous.displayName) → \(mode.displayName)")

        if previous == .roaming && mode != .roaming {
            AggregateRoamingService.shared.stopSession(keepQueue: true)
            isFMMode = false
        }

        switch mode {
        case .shuffle:
            isFMMode = false
            if let current = currentTrack {
                shuffledQueue = PlaybackQueuePlan.reshuffledCycle(from: queue.isEmpty ? [current] : queue, keepingFirst: current)
                if !queue.contains(where: { $0.id == current.id }) { queue = shuffledQueue }
                currentIndex = 0
            } else if !queue.isEmpty {
                shuffledQueue = PlaybackQueuePlan.reshuffledCycle(from: queue)
                currentIndex = 0
            }

        case .roaming:
            let originPlaylist = activePlaylist
            isFMMode = false
            isRecommendationPlayback = true
            MusicRoamingEngine.shared.activateSeamlessRoaming(
                in: self,
                originPlaylist: originPlaylist,
                interruptCurrent: interruptCurrent ?? (currentTrack == nil)
            )

        case .sequential, .listLoop, .singleLoop:
            isFMMode = false
            if previous.usesShuffledOrder, let current = currentTrack {
                if let idx = queue.firstIndex(where: { $0.id == current.id }) {
                    currentIndex = idx
                }
            }
        }

        if triggeredByUser {
            ToastCenter.shared.show("播放模式：\(mode.displayName)")
        }
        persistState()
    }

    func cyclePlaybackModeForExternalControl() {
        setPlaybackMode(playbackMode.nextExternalCycle, triggeredByUser: true)
    }

    /// Classic 3-state repeat cycle when user reverts to legacy left/right buttons in Settings.
    func cycleClassicRepeatMode() {
        switch playbackMode {
        case .sequential: setPlaybackMode(.listLoop, triggeredByUser: true)
        case .listLoop: setPlaybackMode(.singleLoop, triggeredByUser: true)
        case .singleLoop: setPlaybackMode(.sequential, triggeredByUser: true)
        case .shuffle, .roaming: setPlaybackMode(.listLoop, triggeredByUser: true)
        }
    }

    /// Single-tap quick playlist cycle: favorites -> cloud playlists -> local playlists -> recent -> roaming.
    func cycleQuickPlaylist() {
        enum Target {
            case favorites
            case cloud(PlaylistSummary)
            case local(LocalPlaylist)
            case recent
            case roaming
            var id: String {
                switch self {
                case .favorites: return "builtin:favorites"
                case .cloud(let p): return "playlist:\(p.id)"
                case .local(let p): return "local:\(p.id.uuidString)"
                case .recent: return "builtin:recent"
                case .roaming: return "builtin:roaming"
                }
            }
        }
        var targets: [Target] = []
        if !MergedCollectionStore.shared.tracks.isEmpty || AccountStore.shared.likedSongsPlaylist != nil || !AccountStore.shared.likedTrackIDs.isEmpty {
            targets.append(.favorites)
        }
        for pl in AccountStore.shared.userPlaylists where AccountStore.shared.likedSongsPlaylist?.id != pl.id {
            targets.append(.cloud(pl))
        }
        if SettingsManager.shared.localPlaylistsEnabled {
            for lp in LocalPlaylistStore.shared.playlists where !lp.tracks.isEmpty {
                targets.append(.local(lp))
            }
        }
        if !LocalPlaybackHistory.shared.tracks.isEmpty {
            targets.append(.recent)
        }
        targets.append(.roaming)

        guard targets.count > 1 else {
            requestOpenPlaylistSwitcher()
            return
        }
        let currentID = playbackMode == .roaming ? "builtin:roaming" : (activePlaylist?.id ?? "")
        let nextIndex = targets.firstIndex(where: { $0.id == currentID }).map { ($0 + 1) % targets.count } ?? 0
        let chosen = targets[nextIndex]

        switch chosen {
        case .favorites:
            let merged = MergedCollectionStore.shared.tracks
            if !merged.isEmpty {
                switchPlaylist(
                    descriptor: .mergedFavorites(count: merged.count),
                    tracks: merged,
                    source: .none,
                    context: .mergedFavorites,
                    timing: .immediate
                )
            } else if let liked = AccountStore.shared.likedSongsPlaylist {
                Task { @MainActor in
                    let ctx = PlayContext.playlist(id: liked.id, name: liked.name)
                    if let res = try? await OfflineContextResolver.resolve(ctx, offline: !DownloadManager.shared.network.connected, online: {
                        let resp = try await MusicLibrary.playlistDetail(id: liked.id)
                        return (resp.playlist.tracks, .playlist(liked.id))
                    }), !res.tracks.isEmpty {
                        self.switchPlaylist(descriptor: .favorites(count: res.tracks.count), tracks: res.tracks, source: res.source, context: ctx, timing: .immediate)
                    } else {
                        self.requestOpenPlaylistSwitcher()
                    }
                }
            } else {
                let favs = LocalPlaybackHistory.shared.tracks.filter { AccountStore.shared.likedTrackIDs.contains($0.id) }
                if !favs.isEmpty {
                    switchPlaylist(descriptor: .favorites(count: favs.count), tracks: favs, source: .none, timing: .immediate)
                } else {
                    requestOpenPlaylistSwitcher()
                }
            }
        case .cloud(let pl):
            Task { @MainActor in
                let ctx = PlayContext.playlist(id: pl.id, name: pl.name)
                if let res = try? await OfflineContextResolver.resolve(ctx, offline: !DownloadManager.shared.network.connected, online: {
                    let resp = try await MusicLibrary.playlistDetail(id: pl.id)
                    return (resp.playlist.tracks, .playlist(pl.id))
                }), !res.tracks.isEmpty {
                    let desc = ActivePlaylistDescriptor(id: "playlist:\(pl.id)", kind: .userPlaylist, title: pl.name, trackCount: res.tracks.count, playlistNumericID: pl.id)
                    self.switchPlaylist(descriptor: desc, tracks: res.tracks, source: res.source, context: ctx, timing: .immediate)
                } else {
                    ToastCenter.shared.show("「\(pl.name)」加载失败，长按可手动选择")
                }
            }
        case .local(let lp):
            let desc = ActivePlaylistDescriptor(id: "local:\(lp.id.uuidString)", kind: .localPlaylist, title: lp.name, trackCount: lp.tracks.count, localPlaylistUUID: lp.id)
            switchPlaylist(descriptor: desc, tracks: lp.tracks, source: .none, timing: .immediate)
        case .recent:
            let tracks = LocalPlaybackHistory.shared.tracks
            switchPlaylist(descriptor: .recent(count: tracks.count), tracks: tracks, source: .none, context: .recents, timing: .immediate)
        case .roaming:
            switchPlaylist(descriptor: .roaming, tracks: [], source: .daily, context: .fm, timing: .immediate, isRoamingTarget: true)
        }
    }

    func applyExternalShuffle(_ enabled: Bool) {
        if enabled {
            setPlaybackMode(.shuffle, triggeredByUser: false)
        } else if playbackMode.usesShuffledOrder {
            setPlaybackMode(.listLoop, triggeredByUser: false)
        }
    }

    func applyExternalRepeat(_ mode: RepeatMode) {
        switch mode {
        case .one: setPlaybackMode(.singleLoop, triggeredByUser: false)
        case .all: setPlaybackMode(.listLoop, triggeredByUser: false)
        case .off: setPlaybackMode(.sequential, triggeredByUser: false)
        }
    }

    func switchPlaylist(
        descriptor: ActivePlaylistDescriptor,
        tracks: [Track],
        source: PlaySource,
        context: PlayContext? = nil,
        timing: PlaylistSwitchTiming,
        isRoamingTarget: Bool = false
    ) {
        if timing == .afterCurrentTrack, hasCurrentTrack {
            pendingPlaylistSwitch = PendingPlaylistSwitch(
                descriptor: descriptor,
                tracks: tracks,
                source: source,
                context: context,
                isRoamingTarget: isRoamingTarget
            )
            let songName = currentTrack?.name ?? "当前歌曲"
            ToastCenter.shared.show("将在《\(songName)》播完后切换到「\(descriptor.title)」")
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
            return
        }

        pendingPlaylistSwitch = nil
        if isRoamingTarget {
            let originPlaylist = activePlaylist
            activePlaylist = originPlaylist ?? .roaming
            setPlaybackMode(.roaming, triggeredByUser: true, interruptCurrent: true)
            return
        }
        guard !tracks.isEmpty else {
            ToastCenter.shared.show("「\(descriptor.title)」暂无可播放歌曲")
            return
        }
        activePlaylist = ActivePlaylistDescriptor(
            id: descriptor.id,
            kind: descriptor.kind,
            title: descriptor.title,
            trackCount: tracks.count,
            providerRaw: descriptor.providerRaw,
            playlistNumericID: descriptor.playlistNumericID,
            localPlaylistUUID: descriptor.localPlaylistUUID
        )
        if playbackMode == .roaming {
            setPlaybackMode(.listLoop, triggeredByUser: false)
        }
        suppressAutoActivePlaylistUpdate = true
        play(tracks: tracks, source: source, context: context, isRecommendation: descriptor.kind == .roaming)
        suppressAutoActivePlaylistUpdate = false
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        ToastCenter.shared.show("已切换到「\(descriptor.title)」（\(tracks.count) 首）")
    }

    func cancelPendingPlaylistSwitch() {
        pendingPlaylistSwitch = nil
        ToastCenter.shared.show("已取消播完切换")
    }

    /// Replaces only upcoming tracks for seamless roaming without interrupting current playback.
    func replaceUpcomingQueueForRoaming(keeping current: Track, upcoming: [Track]) {
        upcoming.forEach { PlatformCatalogStore.shared.restore($0) }
        var seen: Set<Int> = [current.id]
        let filtered = upcoming.filter { seen.insert($0.id).inserted }
        queue = [current] + filtered
        if shuffleEnabled {
            shuffledQueue = queue
        }
        currentIndex = 0
        playNextList.removeAll()
        isRecommendationPlayback = true
        persistState()
    }

    func updateActivePlaylistForRoaming(_ descriptor: ActivePlaylistDescriptor) {
        activePlaylist = descriptor
    }

    func startRoamingQueue(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        tracks.forEach { PlatformCatalogStore.shared.restore($0) }
        isFMMode = false
        isRecommendationPlayback = true
        activePlaylist = .roaming
        queue = tracks
        shuffledQueue = []
        playNextList.removeAll()
        source = .daily
        currentIndex = 0
        startPlaying(tracks[0])
        persistState()
    }

    func appendRoamingTracks(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        tracks.forEach { PlatformCatalogStore.shared.restore($0) }
        let existing = Set(queue.map(\.id))
        let fresh = tracks.filter { !existing.contains($0.id) }
        guard !fresh.isEmpty else { return }
        queue.append(contentsOf: fresh)
        if shuffleEnabled {
            shuffledQueue.append(contentsOf: fresh)
        }
    }

    private static func inferActivePlaylist(source: PlaySource, context: PlayContext?, count: Int) -> ActivePlaylistDescriptor {
        if let context {
            switch context.kind {
            case .playlist:
                if context.id == PlayContext.mergedFavoritesID {
                    return .mergedFavorites(count: count)
                }
                let isLiked = AccountStore.shared.likedSongsPlaylist?.id == context.id
                return ActivePlaylistDescriptor(
                    id: isLiked ? "builtin:favorites" : "playlist:\(context.id)",
                    kind: isLiked ? .favorites : .userPlaylist,
                    title: context.name,
                    trackCount: count,
                    providerRaw: MusicProviderContext.shared.current.rawValue,
                    playlistNumericID: context.id
                )
            case .recents:
                return .recent(count: count)
            case .fm, .heartbeat, .daily:
                return ActivePlaylistDescriptor(
                    id: "builtin:\(context.kind.rawValue)",
                    kind: context.kind == .fm ? .roaming : .other,
                    title: context.name,
                    trackCount: count
                )
            default:
                return ActivePlaylistDescriptor(
                    id: "\(context.kind.rawValue):\(context.id)",
                    kind: .other,
                    title: context.name,
                    trackCount: count
                )
            }
        }
        switch source {
        case .playlist(let id):
            let name = AccountStore.shared.userPlaylists.first(where: { $0.id == id })?.name ?? "歌单 #\(id)"
            return ActivePlaylistDescriptor(
                id: "playlist:\(id)",
                kind: .userPlaylist,
                title: name,
                trackCount: count,
                playlistNumericID: id
            )
        case .daily:
            return ActivePlaylistDescriptor(id: "builtin:daily", kind: .other, title: "每日推荐", trackCount: count)
        case .cloud:
            return ActivePlaylistDescriptor(id: "builtin:cloud", kind: .other, title: "音乐云盘", trackCount: count)
        default:
            return .currentQueue(count: count)
        }
    }

    func playQishuiScene(_ scene: QishuiListeningScene) {
        guard pendingQishuiScene != scene else { return }
        pause()
        let outgoing = currentTrack
        let played = QishuiPlayedMedia(track: outgoing, position: progress)
        let state = QishuiFeedState(kind: .scene(scene), startedAt: Int64(Date().timeIntervalSince1970))
        pendingQishuiScene = scene
        isLoadingQishuiFeed = true
        qishuiContinuation.load(state, excluding: [outgoing].compactMap { $0 },
                                played: [played].compactMap { $0 },
                                replacingExisting: true) { [weak self] result in
            guard let self else { return }
            self.pendingQishuiScene = nil
            self.isLoadingQishuiFeed = false
            switch result {
            case .success(let batch):
                guard !batch.tracks.isEmpty else {
                    ToastCenter.shared.show(String(localized: "此场景暂无推荐歌曲"))
                    return
                }
                self.play(tracks: batch.tracks, source: .qishuiFeed(batch.state, playlistID: nil), isRecommendation: true)
            case .failure(let error):
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    private func cancelQishuiFeedLoad() {
        qishuiContinuation.cancel()
        pendingQishuiScene = nil
        isLoadingQishuiFeed = false
    }

    func playShuffled(tracks: [Track], source: PlaySource, context: PlayContext? = nil, isRecommendation: Bool? = nil) {
        guard !tracks.isEmpty else { return }
        if !playbackMode.usesShuffledOrder {
            setPlaybackMode(.shuffle, triggeredByUser: true)
        }
        let startTrack = tracks.randomElement() ?? tracks[0]
        play(tracks: tracks, source: source, startAt: startTrack, context: context, isRecommendation: isRecommendation)
    }

    func playTrack(_ track: Track) {
        if let idx = activeQueue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = idx
            startPlaying(track)
        } else {
            play(tracks: [track], source: .none)
        }
    }

    /// Insert a track right after the current one.
    func addToPlayNext(_ track: Track, playNow: Bool = false) {
        playNextList.append(track)
        if playNow || currentTrack == nil {
            advanceToNext(userInitiated: true)
        } else {
            ToastCenter.shared.show(String(localized: "已添加到下一首播放"))
        }
    }

    func togglePlayPause() {
        RunLog.info(.playback, isPlaying ? "点击暂停" : "点击播放 \(currentTrack.map(PlaybackDiagnostics.name) ?? "（无歌曲）")")
        if let mv = externalMVTransport {
            if isPlaying {
                mv.pause()
                isPlaying = false
                NowPlayingManager.shared.updateElapsed(progress, rate: 0)
            } else {
                #if os(iOS)
                ensureAudioSessionActiveForPlayback()
                #endif
                mv.play()
                isPlaying = true
                NowPlayingManager.shared.updateElapsed(progress, rate: Double(max(0.25, mv.playbackRate)))
            }
            persistState()
            return
        }
        if isLoadingQishuiFeed || fmLoadID != nil {
            pause()
            return
        }
        guard currentTrack != nil else { return }
        if !isPlaying, qishuiFeedDrained, source.qishuiFeed?.hasMore == true {
            advanceToNext(userInitiated: true)
            return
        }
        if isPlaying {
            pause()
            return
        } else {
            resumePlaybackReliably(reason: "toggle-play")
            return
        }
    }

    func pause() {
        pause(preserveHeadphoneAutoResume: false)
    }

    private func pause(preserveHeadphoneAutoResume: Bool) {
        launchAutoPlayTask?.cancel()
        if !preserveHeadphoneAutoResume {
            pausedByHeadphoneRemovalAt = nil
            headphoneAutoResumeTask?.cancel()
            headphoneAutoResumeTask = nil
        }
        if isPlaying { RunLog.info(.playback, "暂停 \(currentTrack?.id ?? 0) at=\(Int(progress))") }
        fmLoadID = nil
        cancelQishuiFeedLoad()
        if let resolution = trackResolution, resolution.generation == resolveGeneration {
            resolveGeneration += 1
            resolution.task.cancel()
            trackResolution = nil
            clearEngine()
            releaseCurrentPlaybackResources()
        }
        engine.pause()
        externalMVTransport?.pause()
        isPlaying = false
        lastPlaybackClockAnchor = nil
        #if os(iOS)
        cancelInterruptionRecovery()
        cancelOtherAppFinishWatcher()
        wasPlayingBeforeInterruption = false
        isSecondaryAudioSilenced = false
        interruptionBeganAt = nil
        endBackgroundTransitionGuard()
        #endif
        AudioSpectrum.shared.reset()
        NowPlayingManager.shared.updateElapsed(progress, rate: 0)
        persistState()
    }

    func next() {
        RunLog.info(.playback, "下一首（当前 \(currentTrack?.id ?? 0)）")
        advanceToNext(userInitiated: true)
    }

    /// Auto-advances to the next track when a Chorus Preview snippet completes.
    func advanceFromChorusPreview() {
        guard isPlaying else { return }
        #if os(iOS)
        beginBackgroundTransitionTask(reason: "chorus-preview-advance")
        #endif
        if sleepTimer.consumeEndOfCurrentTrack() {
            pause()
            return
        }
        RunLog.info(.playback, "高潮速听片段播完，自动切下一首（当前 \(currentTrack?.id ?? 0)）")
        advanceToNext(userInitiated: false)
    }

    func markRecommendationPlayback(_ active: Bool) {
        isRecommendationPlayback = active
    }

    private static func inferRecommendationSource(source: PlaySource, context: PlayContext?) -> Bool {
        if case .daily = source { return true }
        if case .qishuiFeed = source { return true }
        if let kind = context?.kind, kind == .daily || kind == .fm || kind == .heartbeat {
            return true
        }
        return false
    }

    func previous() {
        RunLog.info(.playback, "上一首（当前 \(currentTrack?.id ?? 0)）")
        guard let idx = PlaybackAdvancePlan.previousIndex(
            queueCount: activeQueue.count, currentIndex: currentIndex,
            isFM: isFMMode, repeatMode: repeatMode) else {
            if hasCurrentTrack { seek(to: 0) }
            return
        }
        currentIndex = idx
        startPlaying(activeQueue[idx])
    }

    /// Recomputes the current lyric line, publishing only on a change.
    /// Uses the same media-time basis as karaoke word highlighting.
    private func updateLyricsCursor(at seconds: TimeInterval, wordByWord: Bool? = nil) {
        let effectiveVerbatim = SettingsManager.shared.verbatimLyrics && !SettingsManager.shared.lowPowerMode
        let wordTimed = (wordByWord ?? effectiveVerbatim) && lyricsHaveWordTiming
        let effectivePlaying: Bool
        let effectiveRate: Double
        if let mv = externalMVTransport {
            effectivePlaying = isPlaying && !mv.isWaitingForBuffer
            effectiveRate = effectivePlaying ? Double(max(0.25, mv.playbackRate)) : 0
        } else {
            effectivePlaying = isPlaying && !isBuffering && pendingSeek == nil
            effectiveRate = Double(engine.rate)
        }
        // Line lyrics lead by 0.2s. Authored word timing uses its original timestamps.
        lyricsCursor.synchronize(lyrics: lyrics, revision: lyricsRevision, at: seconds, playing: effectivePlaying,
            rate: effectiveRate, duration: duration, advanceTime: wordTimed ? 0 : 0.2, timeOffset: lyricsTimeOffset)
    }

    /// After a user adjustment (progress, lyrics timing/source, audio quality),
    /// wait until the engine is actually rendering again, then re-anchor the
    /// lyrics to its media time. A few follow-up checks catch a stream that
    /// settles late; they only redraw when the lyric clock has drifted.
    private func scheduleLyricsResync() {
        lyricsResync?.cancel()
        if externalMVTransport != nil { return }
        lyricsResync = Task { @MainActor [weak self] in
            let deadline = ContinuousClock.now + .seconds(20)
            while ContinuousClock.now < deadline {
                guard !Task.isCancelled, let self else { return }
                if self.externalMVTransport != nil { return }
                if self.pendingSeek == nil, !self.isBuffering, !self.isScrubbing,
                   self.engine.currentPlaybackTime != nil { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            for (index, delay) in [0, 400, 1200, 3000].enumerated() {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                guard !Task.isCancelled, let self, self.externalMVTransport == nil else { return }
                self.resyncLyricsToPlayback(force: index == 0)
            }
        }
    }

    private func resyncLyricsToPlayback(force: Bool) {
        guard externalMVTransport == nil,
              !isScrubbing, pendingSeek == nil, !isBuffering,
              let seconds = engine.currentPlaybackTime, seconds.isFinite else { return }
        let drift = abs(lyricsCursor.playbackTime - lyricsTimeOffset - seconds)
        progress = seconds
        updateLyricsCursor(at: seconds)
        if force || drift > 0.12 {
            zzTrace("lyricsResync t=\(seconds) drift=\(drift) force=\(force)")
            lyricsCursor.seekRevision &+= 1
            NowPlayingManager.shared.updateElapsed(seconds, rate: Double(engine.rate))
        }
    }

    func seek(to seconds: TimeInterval, completion: (@MainActor () -> Void)? = nil) {
        RunLog.info(.playback, "跳转 \(currentTrack?.id ?? 0) \(Int(progress))s → \(Int(seconds))s")
        guard seconds.isFinite else { return }
        let target = min(max(0, seconds), duration > 0 ? duration : max(0, seconds))
        interruptRebuffering()
        ChorusLocatorService.shared.onUserManualSeek(to: target)
        if let mv = externalMVTransport {
            lyricsResync?.cancel()
            cancelQishuiFeedLoad()
            qishuiFeedDrained = false
            cloudHistoryReporter.discontinuity()
            localHistory.discontinuity()
            progress = target
            mv.seek(to: target)
            updateLyricsCursor(at: target)
            lyricsCursor.seekRevision &+= 1
            NowPlayingManager.shared.updateElapsed(target, rate: isPlaying ? Double(max(0.25, mv.playbackRate)) : 0)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
            persistState()
            completion?()
            return
        }
        scheduleLyricsResync()
        cancelQishuiFeedLoad()
        qishuiFeedDrained = false
        cloudHistoryReporter.discontinuity()
        localHistory.discontinuity()
        for reporter in platformReporters { reporter.willSeek(position: engine.currentPlaybackTime ?? progress) }
        zzTrace("seek target=\(target) item=\(engine.itemID != nil) state=\(engine.state) progress=\(progress)")
        progress = target
        NowPlayingMVController.shared.handlePlayerExplicitSeek(to: target, player: self)
        guard let itemID = engine.itemID else {
            updateLyricsCursor(at: target)
            lyricsCursor.seekRevision &+= 1
            NowPlayingManager.shared.updateElapsed(
                target,
                rate: isPlaying ? Double(AudioStudioManager.shared.tuning.effectivePlaybackRate) : 0,
                force: true
            )
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
            persistState()
            completion?()
            return
        }
        seekCompletion?()
        cancelAutoMix()
        pendingSeek = (target, itemID, .now)
        seekCompletion = completion
        lastPlaybackClockAnchor = (target, ProcessInfo.processInfo.systemUptime)
        engine.seek(to: target)
        updateLyricsCursor(at: target)
        lyricsCursor.seekRevision &+= 1
        NowPlayingManager.shared.updateElapsed(target, rate: 0, force: true)
        NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        persistState()
    }

    /// Resolve first while the old stream keeps playing. Only swap after a
    /// usable URL arrives; the queue, lyrics and current play/pause state stay put.
    func switchAudioQuality(to quality: AudioQuality?, alwaysHighest: Bool) async {
        interruptRebuffering()
        await switchStream(to: quality, alwaysHighest: alwaysHighest, choice: nil)
    }

    /// Plays the current song from one source the user picked, without
    /// touching the quality preference.
    func switchSource(to choice: PlaybackSourceChoice) async {
        interruptRebuffering()
        switch choice {
        case .downloaded, .cached: await switchToLocalCopy(choice)
        default: await switchStream(to: nil, alwaysHighest: true, choice: choice)
        }
    }

    /// Moves the current song onto its downloaded or cached file at the same
    /// position. Needs no network; a file that fails to open takes the
    /// ordinary failure path, which loads the song again without local copies.
    private func switchToLocalCopy(_ choice: PlaybackSourceChoice) async {
        guard !isSwitchingAudioQuality, let track = currentTrack else { return }
        var generation = resolveGeneration
        isSwitchingAudioQuality = true
        defer {
            isSwitchingAudioQuality = false
            interruptRebuffering()
        }
        var offlineLease: OfflinePlaybackLease?
        var cached: (entry: AudioCacheEntry, lease: UUID)?
        switch choice {
        case .downloaded(let id):
            offlineLease = try? await OfflineStore.shared.acquire(id: id)
        case .cached:
            if let entry = try? await AudioCache.shared.fallbackEntry(for: track) {
                cached = (entry, await AudioCache.shared.retain(entry))
            }
        default:
            return
        }
        guard generation == resolveGeneration, currentTrack?.id == track.id,
              let url = offlineLease?.url ?? cached?.entry.fileURL else {
            if let offlineLease { Task { try? await OfflineStore.shared.release(offlineLease) } }
            if let cached { releaseAudioCacheLease(cached.lease) }
            if generation == resolveGeneration, currentTrack?.id == track.id {
                ToastCenter.shared.show(String(localized: "本地文件已不可用"))
            }
            return
        }
        // The load still in flight is superseded by the chosen file.
        if !engine.hasCurrentItem || isBuffering {
            resolveGeneration &+= 1
            generation = resolveGeneration
        }
        let position = livePlaybackTime
        progress = position
        pinnedSource = nil
        currentExternalSourceID = nil
        servedQishuiQualityOption = nil
        isTrial = false
        let reported = offlineLease?.descriptor.identity.quality ?? cached?.entry.metadata.servedQuality
        servedQuality = AudioQualityCheck.localLevel(url: url, reported: reported)
        if let cached, case .external(let name) = cached.entry.metadata.source {
            externalSource = name
            externalQualityTitle = cachedQualityTitle(cached.entry, track: track)
            externalBitrate = cached.entry.metadata.servedBitrate
            reportingBitrate = externalBitrate.map { $0 / 1000 }
        } else {
            externalSource = nil
            reportingBitrate = nil
        }
        AudioSpectrum.shared.beginPreparing()
        let loaded = await installResolvedAsset(AVURLAsset(url: url), for: track, generation: generation,
                                                durationMS: offlineLease.map { Int($0.descriptor.duration * 1000) },
                                                cacheLease: cached?.lease, offlineLease: offlineLease,
                                                resumeAt: position)
        guard generation == resolveGeneration, currentTrack?.id == track.id, case .loaded = loaded else { return }
        scheduleLyricsResync()
        persistState()
        let quality = servedQuality.flatMap(AudioQuality.init(rawValue:))
            .map { AudioQualityOption.unifiedTitle(quality: $0) } ?? String(localized: "未知音质")
        ToastCenter.shared.show(offlineLease != nil
            ? String(localized: "已切换到已下载的文件（\(quality)）")
            : String(localized: "已切换到已缓存的文件（\(quality)）"))
    }

    /// The source and tier a switch asks, when it is not the platform's own
    /// stream: a chosen platform, or the source serving a gray track.
    private func replacementTarget(_ choice: PlaybackSourceChoice?) -> (AudioSourceID, AudioQuality)? {
        let settings = SettingsManager.shared
        switch choice {
        case .platform(let id, let quality)?: return (id, quality)
        case nil:
            guard let id = currentExternalSourceID ?? (settings.playbackSourceMode == .custom ? .custom : nil) else { return nil }
            return (id, settings.preferredPlaybackQuality)
        default: return nil
        }
    }

    private func switchStream(to quality: AudioQuality?, alwaysHighest: Bool, choice: PlaybackSourceChoice?,
                              recovery: RecoveryRequest? = nil) async {
        guard !isSwitchingAudioQuality else { return }
        let settings = SettingsManager.shared
        if choice == nil {
            settings.alwaysHighestAudioQuality = alwaysHighest
            if let quality { settings.audioQuality = quality }
        }
        guard let track = currentTrack else { return }
        guard networkState.connected else {
            ToastCenter.shared.show(choice == nil ? String(localized: "音质偏好已保存，联网播放时生效") : String(localized: "联网后才能切换音源"))
            return
        }
        // A chosen source may replace a song that is still loading or stuck
        // buffering, which is when it is needed most; a preference change
        // waits for the next load.
        let replacesLoading = !engine.hasCurrentItem || isBuffering
        guard choice != nil || !replacesLoading else {
            ToastCenter.shared.show(String(localized: "音质偏好已保存，下次载入时生效"))
            return
        }
        var generation = resolveGeneration
        let scope = offlineAccountScope
        isSwitchingAudioQuality = true
        defer {
            isSwitchingAudioQuality = false
            interruptRebuffering()
        }
        do {
            var url: URL
            let served: String?
            var qishuiOption: AudioQualityOption?
            var bitrate: Int?
            var durationMS: Int?
            var trial = false
            var external: ResolvedAudioSource?
            if case .custom(let pin)? = choice {
                let resolved: ResolvedAudioSource
                do {
                    resolved = try await CustomAudioSource.resolve(track: track, pin: pin)
                } catch is CancellationError {
                    return
                } catch {
                    guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
                    ToastCenter.shared.show(String(localized: "该音源暂时无法播放：\(PlaybackFailure.describe(error))"))
                    return
                }
                guard !Task.isCancelled, generation == resolveGeneration,
                      currentTrack?.id == track.id, scope == offlineAccountScope else { return }
                url = resolved.url
                served = resolved.quality?.rawValue
                external = resolved
            } else if let (sourceID, wanted) = replacementTarget(choice) {
                // A gray track switches tiers on the source that is serving
                // it; a chosen platform is asked for the chosen tier.
                let resolution = await AudioSourceResolver.resolve(track, source: sourceID, quality: wanted)
                guard !Task.isCancelled, generation == resolveGeneration,
                      currentTrack?.id == track.id, scope == offlineAccountScope else { return }
                guard let resolved = resolution.source else {
                    if choice != nil {
                        let reason = resolution.failures.first?.reason ?? String(localized: "没有找到这首歌")
                        ToastCenter.shared.show(String(localized: "该音源暂时无法播放：\(reason)"))
                    } else {
                        ToastCenter.shared.show("当前音源暂不支持此音质，继续原音质播放")
                    }
                    return
                }
                url = resolved.url
                served = resolved.quality?.rawValue
                external = resolved
            } else {
                let result: SongURLData?
                if case .official(let level)? = choice {
                    result = try await MusicLibrary.songURL(ids: [track.id], level: level.rawValue).first
                } else if alwaysHighest {
                    result = try await MusicLibrary.preferredSongURL(id: track.id,
                        quality: settings.preferredPlaybackQuality, alwaysHighest: true)
                } else {
                    result = try await MusicLibrary.songURL(ids: [track.id], level: settings.audioQuality.rawValue).first
                }
                guard !Task.isCancelled, generation == resolveGeneration,
                      currentTrack?.id == track.id, scope == offlineAccountScope else { return }
                guard let data = result, let address = data.url,
                      let platformURL = track.playbackURL(address) else {
                    ToastCenter.shared.show("当前歌曲或账号暂不支持此音质，继续原音质播放")
                    return
                }
                guard data.freeTrialInfo == nil || isTrial else {
                    ToastCenter.shared.show("此音质仅可试听，继续原音质完整播放")
                    return
                }
                url = platformURL
                served = data.resolvedAudioQuality?.rawValue ?? data.level
                qishuiOption = track.platformSong?.source == .qishui ? data.qishuiQualityOption : nil
                bitrate = data.br > 0 ? data.br / 1000 : nil
                durationMS = data.time
                trial = data.freeTrialInfo != nil
            }
            let actual = served.flatMap(AudioQuality.init(rawValue:))
            if let recovery {
                guard acceptsRecovery(recovery, track: track), !trial, let actual,
                      !ContentDecryption.isEncrypted(url), !url.isFileURL else { return }
                if recovery.candidate.sameSource {
                    guard let previous = servedQuality.flatMap(AudioQuality.init(rawValue:)),
                          AudioQualityOption.isBelow(actual, previous) else { return }
                }
                if let ceiling = recoveryQualityCeiling, AudioQualityOption.isBelow(ceiling, actual) { return }
            }
            if choice == nil || external == nil, let served, served == servedQuality,
               external?.id == currentExternalSourceID, trial == isTrial {
                if choice != nil { pinnedSource = nil; return }
                if let actual, !alwaysHighest, actual != quality {
                    ToastCenter.shared.show("当前可播放音质为\(actual.displayName)")
                }
                return
            }
            if ContentDecryption.isEncrypted(url) {
                do {
                    url = try await ContentDecryption.prepareForPlayback(url)
                    if var ext = external {
                        ext.url = url
                        external = ext
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
                    ToastCenter.shared.show(String(localized: "该音源暂时无法播放：\(PlaybackFailure.describe(error))"))
                    return
                }
                guard !Task.isCancelled, generation == resolveGeneration,
                      currentTrack?.id == track.id, scope == offlineAccountScope else { return }
            }
            // The load still in flight is superseded by the chosen source.
            if replacesLoading {
                resolveGeneration &+= 1
                generation = resolveGeneration
            }
            let position = livePlaybackTime
            let previousURL = engine.sourceURL
            let previousQuality = servedQuality
            let previousQishuiQualityOption = servedQishuiQualityOption
            let previousBitrate = reportingBitrate
            let previousDuration = duration
            let previousTrial = isTrial
            let previousExternal = externalSource
            let previousExternalTitle = externalQualityTitle
            let previousExternalBitrate = externalBitrate
            let previousSourceID = currentExternalSourceID
            let previousOrigin = streamOrigin
            // Hold a file lease until the replacement succeeds, so a cache trim
            // cannot remove the rollback file while the new stream is buffering.
            let previousCacheLease = audioCacheLease
            let previousOfflineLease = offlinePlaybackLease
            audioCacheLease = nil
            offlinePlaybackLease = nil
            var transferredPreviousLeases = false
            defer {
                isReplacingQualityStream = false
                if !transferredPreviousLeases {
                    if let previousCacheLease { releaseAudioCacheLease(previousCacheLease) }
                    if let previousOfflineLease {
                        Task { try? await OfflineStore.shared.release(previousOfflineLease) }
                    }
                }
            }
            isReplacingQualityStream = true
            progress = position
            servedQuality = served
            servedQishuiQualityOption = qishuiOption
            reportingBitrate = bitrate
            isTrial = trial
            externalSource = external?.displayName
            externalQualityTitle = external?.title
            externalBitrate = external?.bitrate
            if let external { reportingBitrate = external.bitrate.map { $0 / 1000 } }
            currentExternalSourceID = external?.id
            streamOrigin = AudioCacheOrigin(sourceID: external?.id, pin: external?.pin)
            AudioSpectrum.shared.beginPreparing()
            let loaded = await loadResolvedURL(track, url: url, durationMS: durationMS,
                generation: generation, resumeAt: position, temporaryQuality: recovery == nil ? nil : served)
            guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
            if case .loaded = loaded {
                scheduleLyricsResync()
                persistState()
                if case .custom(let pin)? = choice {
                    pinnedSource = PinnedPlaybackSource(trackID: track.id, pin: pin)
                } else {
                    pinnedSource = external?.pin.map { PinnedPlaybackSource(trackID: track.id, pin: $0) }
                }
                if let choice {
                    if recovery == nil {
                        TrackSourcePreferenceStore.shared.remember(track: track, choice: choice, servedQuality: actual)
                    }
                    ToastCenter.shared.show(PlaybackSourceChoice.switchedMessage(external: external, served: actual))
                }
                if let actual, !alwaysHighest, actual != quality {
                    ToastCenter.shared.show("当前可播放音质为\(actual.displayName)")
                }
            } else if let previousURL {
                servedQuality = previousQuality
                servedQishuiQualityOption = previousQishuiQualityOption
                reportingBitrate = previousBitrate
                duration = previousDuration
                NowPlayingManager.shared.updateMetadata(for: track, duration: duration)
                isTrial = previousTrial
                externalSource = previousExternal
                externalQualityTitle = previousExternalTitle
                externalBitrate = previousExternalBitrate
                currentExternalSourceID = previousSourceID
                streamOrigin = previousOrigin
                transferredPreviousLeases = true
                let restored = await installResolvedAsset(AVURLAsset(url: previousURL), for: track,
                    generation: generation, durationMS: nil,
                    remoteURL: previousURL.isFileURL ? nil : previousURL,
                    cacheLease: previousCacheLease, offlineLease: previousOfflineLease,
                    resumeAt: position)
                guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
                if case .loaded = restored {
                    scheduleLyricsResync()
                    ToastCenter.shared.show("音质切换失败，已恢复原音源")
                } else {
                    ToastCenter.shared.show("音质切换失败，请重试播放")
                }
            } else if replacesLoading {
                // Nothing played before: look for a source again from here.
                ToastCenter.shared.show(String(localized: "该音源暂时无法播放，正在查找其他音源"))
                await resolveAndLoad(track, generation: generation, resumeAt: position)
            }
        } catch is CancellationError { return }
        catch {
            guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
            ToastCenter.shared.show("音质切换失败，继续原音质播放")
        }
    }

    private func finishSeek() {
        guard let pendingSeek, engine.itemID == pendingSeek.itemID else { return }
        self.pendingSeek = nil
        let actual = engine.currentPlaybackTime
        if let actual, actual.isFinite {
            lastPlaybackClockAnchor = (actual, ProcessInfo.processInfo.systemUptime)
        }
        progress = livePlaybackTime
        zzTrace("finishSeek progress=\(progress)")
        updateLyricsCursor(at: progress)
        lyricsCursor.seekRevision &+= 1
        NowPlayingManager.shared.updateElapsed(progress, rate: nowPlayingRate, force: true)
        NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        let completion = seekCompletion
        seekCompletion = nil
        completion?()
        persistState()
    }

    private func clearEngine() {
        if let mv = externalMVTransport {
            externalMVTransport = nil
            isUsingExternalMVAudio = false
            mv.stopAndMuteImmediately()
        }
        cancelAutoMix()
        engineInstallationID = UUID()
        engine.onStateChanged = nil
        engine.onSeekCompleted = nil
        engine.onEnded = nil
        engine.onFailure = nil
        pendingSeek = nil
        lastPlaybackClockAnchor = nil
        let completion = seekCompletion
        seekCompletion = nil
        engine.clear()
        engine.httpDataSink = nil
        isBuffering = false
        completion?()
    }

    /// Reanchor from the engine before showing lyrics after system overlays or
    /// background suspension; a projected clock may span missed engine events.
    func refreshPlaybackPresentation() {
        samplePlaybackClock()
        updateLyricsCursor(at: livePlaybackTime)
        lyricsCursor.seekRevision &+= 1
    }

    /// Playback is wanted but nothing sounds: a song resolving, opening or
    /// buffering. In the background the keep-alive holds the app awake through
    /// it; a wait that outlasts every source's timeouts is a stall the player
    /// will not leave by itself (a request frozen by a suspension, a lost
    /// callback), and gets the restart a manual pause and play would give it.
    /// Samples the engine's clock at 30 Hz while anything moves. Paused or
    /// stopped, nothing does: it then ticks once a second instead of waking
    /// the app 30 times a second, in the background too.
    private func startClockSampling() {
        clockSampling?.cancel()
        clockSampling = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let interval = self?.clockSampleInterval ?? .seconds(1)
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                self?.syncSpectrumSamplingEnabled()
                self?.superviseSoundGap()
                self?.samplePlaybackClock()
            }
        }
    }

    private var clockIsActive: Bool {
        isPlaying || isBuffering || engine.state == .playing || engine.state == .loading
    }

    private var clockSampleInterval: Duration {
        guard clockIsActive else { return .seconds(1) }
        let settings = SettingsManager.shared
        #if os(iOS)
        if UIApplication.shared.applicationState == .background {
            return .seconds(1)
        }
        let showsLyrics = showNowPlaying || activePanel == .lyrics
        #else
        let showsLyrics = showNowPlaying || activePanel == .lyrics || settings.showDesktopLyrics
        if !MainWindowVisibility.shared.isVisible && !settings.showDesktopLyrics {
            return .seconds(1)
        }
        #endif
        if !showsLyrics {
            if settings.enhancedFeaturesEnabled && settings.appleMusicBarLiveLyricsEnabled && !settings.lowPowerMode {
                return .milliseconds(180)
            }
            return .milliseconds(250)
        }
        if settings.lowPowerMode || !settings.enhancedFeaturesEnabled { return .milliseconds(160) }
        // Folia runs its own 10 Hz bridge anchor + JS performance.now() extrapolation.
        if showNowPlaying && settings.foliaKineticLyricsEnabled { return .milliseconds(100) }
        return .milliseconds(50)
    }

    private func syncSpectrumSamplingEnabled() {
        let settings = SettingsManager.shared
        #if os(iOS)
        let visible = UIApplication.shared.applicationState != .background
        #else
        let visible = MainWindowVisibility.shared.isVisible
        #endif
        let thermalState = ProcessInfo.processInfo.thermalState
        let thermalWarm = thermalState == .serious || thermalState == .critical
        let isFoliaStill = settings.foliaKineticLyricsEnabled
            && FoliaStageMode.resolve(settings.foliaStageModeRaw) == .still
        let hasLiveVisualizer = settings.enhancedFeaturesEnabled && isPlaying
            && ((showNowPlaying && !isFoliaStill) || FoliaCastServer.shared.hasActiveProjection)
        let tapEnabled = visible && !settings.lowPowerMode && !thermalWarm && hasLiveVisualizer
        engine.setSpectrumTapEnabled(tapEnabled)
        AudioSpectrum.shared.setBackgroundBypass(!visible)
        AudioSpectrum.shared.setPowerSaverBypass(settings.lowPowerMode || !settings.enhancedFeaturesEnabled)
        AudioSpectrum.shared.setThermalBypass(thermalWarm)
        AudioSpectrum.shared.setDemandBypass(!hasLiveVisualizer)
    }

    // MARK: - Repeated rebuffering (independent of the long-hang watchdog)

    private var rebufferHistory = RebufferHistory()
    private var recoveryLookup: Task<Void, Never>?
    private var recoveryRevision = 0

    private struct RecoveryRequest {
        let revision: Int
        let installation: UUID
        let policy: RebufferPolicy
        let sourceMode: PlaybackSourceMode
        let accountScope: String?
        let requestedAt: TimeInterval
        let candidate: RebufferPolicy.Candidate
    }

    private func interruptRebuffering() {
        recoveryRevision &+= 1
        recoveryLookup?.cancel()
        recoveryLookup = nil
        let now = ProcessInfo.processInfo.systemUptime
        rebufferHistory.interrupt(at: now)
        if isPlaying, engine.state == .playing, let policy = PlaybackEnhancements.recoveryPolicy() {
            _ = rebufferHistory.observe(.playing, at: now, policy: policy)
        }
    }

    private var eligibleForRebuffering: Bool {
        guard isPlaying, !isFMMode, !usesOfflineQueue, SettingsManager.shared.enhancedFeaturesEnabled,
              externalMVTransport == nil, !autoMixStatus.isActive, pendingSeek == nil, !isScrubbing,
              let track = currentTrack, !track.noCopyright, track.duration > 0,
              track.provider.descriptor.audioSource != nil else { return false }
        return RebufferHistory.permitsMedia(url: currentAudioURL, downloaded: playsDownloadedCopy,
                                            cached: playsCachedCopy, trial: isTrial, cloud: track.isCloud,
                                            connected: networkState.connected)
    }

    private var recoveryQualityCeiling: AudioQuality? {
        (networkState.expensive || networkState.constrained) ? SettingsManager.shared.activePlaybackQuality.quality : nil
    }

    private func observeRebuffering(track: Track) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let policy = PlaybackEnhancements.recoveryPolicy() else {
            rebufferHistory = RebufferHistory()
            return
        }
        let event: RebufferHistory.Event
        if !eligibleForRebuffering || isSwitchingAudioQuality || recoveryLookup != nil {
            event = .inactive
        } else {
            switch engine.state {
            case .playing: event = .playing
            case .loading: event = .loading
            case .paused, .idle: event = .inactive
            }
        }
        guard rebufferHistory.observe(event, at: now, policy: policy), recoveryLookup == nil else { return }
        let mode = SettingsManager.shared.playbackSourceMode
        let revision = recoveryRevision
        let installation = engineInstallationID
        let scope = offlineAccountScope
        let currentSource = currentExternalSourceID
        let pin = pinnedSource?.trackID == track.id ? pinnedSource?.pin : nil
        recoveryLookup = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            let choices = await RebufferSources.choices(for: track, current: currentSource, pin: pin, mode: mode)
            guard !Task.isCancelled, let self, revision == self.recoveryRevision else { return }
            self.recoveryLookup = nil
            let available = choices.filter { RebufferSources.allowed($0.choice, track: track, mode: mode) }
            guard let candidate = policy.select(from: available,
                                                current: self.servedQuality.flatMap(AudioQuality.init(rawValue:)),
                                                ceiling: self.recoveryQualityCeiling) else { return }
            let request = RecoveryRequest(revision: revision, installation: installation, policy: policy, sourceMode: mode,
                                          accountScope: scope, requestedAt: now, candidate: candidate)
            guard self.acceptsRecovery(request, track: track) else { return }
            await self.switchStream(to: nil, alwaysHighest: true, choice: candidate.choice, recovery: request)
        }
    }

    /// The user may seek, pause, change accounts, turn off a source or move
    /// to a metered network while a source is being queried.
    private func acceptsRecovery(_ request: RecoveryRequest, track: Track) -> Bool {
        guard request.revision == recoveryRevision, request.installation == engineInstallationID,
              request.accountScope == offlineAccountScope, eligibleForRebuffering,
              ProcessInfo.processInfo.systemUptime - request.requestedAt < 15,
              PlaybackEnhancements.recoveryPolicy() == request.policy,
              request.sourceMode == SettingsManager.shared.playbackSourceMode,
              RebufferSources.allowed(request.candidate.choice, track: track, mode: request.sourceMode) else { return false }
        return request.candidate.permitted(upTo: recoveryQualityCeiling)
    }

    private func superviseSoundGap() {
        // Never treat an intentional MV-original-audio handoff as an audio-engine stall!
        let waiting = externalMVTransport == nil && isPlaying && currentTrack != nil && engine.state != .playing
        #if os(iOS)
        backgroundKeepAlive.update(needed: waiting && UIApplication.shared.applicationState != .active)
        #endif
        if isPlaying, engine.state == .playing, stallRecoveries?.trackID == currentTrack?.id {
            stallRecoveries = nil
        }
        guard waiting, let track = currentTrack else { playbackStall = nil; return }
        let now = ContinuousClock.now
        guard var stall = playbackStall, stall.generation == resolveGeneration else {
            playbackStall = (resolveGeneration, now, .zero, now)
            return
        }
        // Only time the app was running counts toward `awake`: after a
        // suspension the frozen requests get a moment to finish on their own.
        stall.awake += min(stall.lastTick.duration(to: now), .milliseconds(500))
        stall.lastTick = now
        playbackStall = stall
        guard stall.began.duration(to: now) >= .seconds(90), stall.awake >= .seconds(8) else { return }
        playbackStall = nil
        let count = stallRecoveries?.trackID == track.id ? stallRecoveries!.count : 0
        let resumeAt = progress
        PlaybackDiagnostics.note("stall \(track.id) for \(Int(stall.began.duration(to: now).components.seconds))s "
            + "awake=\(Int(stall.awake.components.seconds))s engine=\(engine.state) resolving=\(trackResolution != nil) "
            + "recoveries=\(count) -> \(count < 2 ? "restart at \(Int(resumeAt))" : "pause")")
        guard count < 2 else {
            stallRecoveries = nil
            pause()
            ToastCenter.shared.show(String(localized: "播放长时间没有响应，已暂停"))
            return
        }
        stallRecoveries = (track.id, count + 1)
        startPlaying(track, resumeAt: resumeAt)
    }

    private func samplePlaybackClock() {
        // When MV original audio owns playback, its periodic time observer drives progress & lyrics directly.
        if externalMVTransport != nil { return }
        // Recover automatically if a seek already finished on the deck without clearing pendingSeek.
        if let pending = pendingSeek {
            if engine.itemID != pending.itemID {
                pendingSeek = nil
            } else if engine.state == .playing,
                      let actual = engine.currentPlaybackTime, actual.isFinite {
                finishSeek()
            } else if pending.requestedAt.duration(to: .now) >= .seconds(5.0),
                      engine.state == .playing || engine.state == .paused {
                finishSeek()
            }
        }
        // Self-heal stale buffering state if the underlying engine is already actively playing.
        if isBuffering && engine.state == .playing {
            isBuffering = false
        }
        guard !isScrubbing, pendingSeek == nil,
              let seconds = engine.currentPlaybackTime, seconds.isFinite else { return }
        let activelyAdvancing = isPlaying && engine.state == .playing && !isBuffering
        if activelyAdvancing {
            lastPlaybackClockAnchor = (seconds, ProcessInfo.processInfo.systemUptime)
        } else {
            lastPlaybackClockAnchor = nil
        }
        samplePlaybackReporting(position: seconds, advancing: activelyAdvancing)
        if isPlaying, let loopTarget = AudioStudioManager.shared.abLoopJumpTarget(for: seconds) {
            seek(to: loopTarget)
            return
        }
        updateLyricsCursor(at: seconds)
        if let actualDuration = engine.playbackDuration(referenceDuration: currentTrack?.duration ?? duration), abs(actualDuration - duration) > 0.1 {
            duration = actualDuration
            if let track = currentTrack { NowPlayingManager.shared.updateMetadata(for: track, duration: duration) }
        }
        if abs(seconds - progress) > 0.25 {
            progress = seconds
            NowPlayingManager.shared.updateElapsed(seconds, rate: Double(engine.rate))
        }
        if isPlaying, lastPlaybackCheckpoint.duration(to: .now) >= .seconds(20) { persistState() }
        if lastAutoMixCheck.duration(to: .now) >= .milliseconds(250) {
            lastAutoMixCheck = .now
            prepareAutoMixIfNeeded()
        }
    }

    func toggleShuffle() {
        if playbackMode.usesShuffledOrder {
            setPlaybackMode(.listLoop, triggeredByUser: true)
        } else {
            setPlaybackMode(.shuffle, triggeredByUser: true)
        }
    }

    func cycleRepeatMode() {
        cycleClassicRepeatMode()
    }

    /// Jump to a track in the upcoming list (queue panel click).
    func jumpTo(_ track: Track) {
        if let nextIdx = playNextList.firstIndex(where: { $0.id == track.id }) {
            playNextList.removeSubrange(0...nextIdx)
            startPlaying(track)
            return
        }
        if let idx = activeQueue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = idx
            startPlaying(track)
        }
    }

    func removeFromUpcoming(_ track: Track) {
        if let idx = playNextList.firstIndex(where: { $0.id == track.id }) {
            playNextList.remove(at: idx)
            return
        }
        if let idx = queue.firstIndex(where: { $0.id == track.id }), idx != currentIndex || shuffleEnabled {
            queue.remove(at: idx)
            if !shuffleEnabled && idx < currentIndex {
                currentIndex = max(0, currentIndex - 1)
            }
        }
        if let idx = shuffledQueue.firstIndex(where: { $0.id == track.id }), idx != currentIndex || !shuffleEnabled {
            shuffledQueue.remove(at: idx)
            if shuffleEnabled && idx < currentIndex {
                currentIndex = max(0, currentIndex - 1)
            }
        }
    }

    /// Queue rows carry their occurrence, so a repeated song selects the row
    /// the listener clicked rather than its first occurrence.
    func jumpToUpcoming(at index: Int, matching trackID: Int) {
        guard let selected = upcomingCandidate(at: index, matching: trackID) else { return }
        switch selected.origin {
        case .inserted(let offset):
            playNextList.removeSubrange(0...offset)
        case .queue(let offset):
            if !playNextList.isEmpty { playNextList.removeAll() }
            currentIndex = offset
        case .fm: return
        }
        startPlaying(selected.track)
    }

    /// Removes the row itself: a repeated song leaves the occurrence the
    /// listener chose, not its first one, so the current index stays put.
    func removeUpcoming(at index: Int, matching trackID: Int) {
        guard let selected = upcomingCandidate(at: index, matching: trackID) else { return }
        switch selected.origin {
        case .inserted(let offset): playNextList.remove(at: offset)
        case .queue(let offset): removeQueueRow(at: offset, trackID: selected.track.id)
        case .fm: return
        }
    }

    /// Match the displayed snapshot so a drag cannot edit a different row if
    /// playback advances before it is dropped. Index-based movement preserves
    /// separate occurrences of the same song.
    @discardableResult
    func moveUpcoming(from offsets: IndexSet, to destination: Int, matching trackIDs: [Int]) -> Bool {
        guard !isFMMode, upcomingTracks.map(\.id) == trackIDs,
              offsets.allSatisfy({ trackIDs.indices.contains($0) }),
              (0...trackIDs.count).contains(destination),
              let reordered = PlaybackQueuePlan.reorderingUpcoming(
                queue: activeQueue, currentIndex: currentIndex, inserted: playNextList,
                from: offsets, to: destination
              ) else { return false }
        if shuffleEnabled {
            // Keep the canonical order's membership in sync when priority
            // entries are promoted without duplicating existing tracks.
            let existingIDs = Set(queue.map(\.id))
            queue.append(contentsOf: playNextList.filter { !existingIDs.contains($0.id) })
            shuffledQueue = reordered
        } else {
            queue = reordered
        }
        playNextList.removeAll()
        persistState()
        return true
    }

    /// The row sits after the current index in the active order; the other
    /// order drops one copy of the same song so both stay the same length.
    private func removeQueueRow(at offset: Int, trackID: Int) {
        if shuffleEnabled {
            shuffledQueue.remove(at: offset)
            if let idx = queue.firstIndex(where: { $0.id == trackID }) { queue.remove(at: idx) }
        } else {
            queue.remove(at: offset)
            if let idx = shuffledQueue.firstIndex(where: { $0.id == trackID }) { shuffledQueue.remove(at: idx) }
        }
    }

    /// The row at `index` of `upcomingTracks`, if it still shows `trackID`.
    private func upcomingCandidate(at index: Int, matching trackID: Int) -> PlaybackQueueCandidate? {
        let candidates = PlaybackQueuePlan.next(queue: activeQueue, currentIndex: currentIndex, inserted: playNextList,
                                                fm: [], isFM: false, repeatAll: false, limit: max(0, index + 1))
        guard candidates.indices.contains(index), candidates[index].track.id == trackID else { return nil }
        return candidates[index]
    }

    // MARK: - Personal FM

    /// - Parameter provider: the platform to roam; defaults to the active one.
    func startFM(provider: MusicProvider? = nil, qqScene: QQMusicRecommendationMode? = nil) {
        let context = MusicProviderContext.shared
        let provider = provider ?? context.current
        let switchesProvider = context.fmProvider != provider
        let switchesScene = qqScene?.id != qqFMSceneID || switchesProvider
        AggregateRoamingService.shared.stopSession(keepQueue: true)
        fmLoadID = nil
        guard !isFMMode || !isPlaying || switchesScene else { return }
        context.fmProvider = provider
        if switchesProvider { fmUpcoming = [] }
        if provider == .qq {
            if switchesScene { fmUpcoming = [] }
            qqFMSceneID = qqScene?.id
        }
        qishuiContinuation.reset()
        qishuiFeedDrained = false
        recordRecent(.fm)
        isFMMode = true
        isRecommendationPlayback = true
        shuffleEnabled = false
        repeatMode = .off
        activePlaylist = ActivePlaylistDescriptor(
            id: "builtin:fm:\(provider.rawValue)",
            kind: .roaming,
            title: "\(provider.name) · 私人漫游",
            providerRaw: provider.rawValue
        )
        queue = []
        shuffledQueue = []
        playNextList = []
        currentIndex = -1
        source = .none
        Task { await fmAdvance() }
    }

    func fmNext() {
        guard isFMMode else { return }
        Task { await fmAdvance() }
    }

    func fmTrash() {
        guard isFMMode, let track = currentTrack else { return }
        Task {
            await fmAdvance()
            try? await MusicLibrary.fmTrash(id: track.id)
        }
    }

    private func fmAdvance() async {
        guard isFMMode, fmLoadID == nil else { return }
        if usesOfflineQueue {
            advanceOffline()
            return
        }
        if fmUpcoming.isEmpty {
            pause()
            let requestID = UUID()
            fmLoadID = requestID
            let refill = await PersonalFMRefill.load { self.fmLoadID == requestID }
            if refill == .superseded { return }
            if case .loaded(let tracks) = refill { fmUpcoming = tracks }
            fmLoadID = nil
        }
        guard !fmUpcoming.isEmpty else { return }
        let track = fmUpcoming.removeFirst()
        queue = [track] + fmUpcoming
        shuffledQueue = []
        currentIndex = 0
        pendingAutoAdvance = true
        startPlaying(track)
        if fmUpcoming.isEmpty {
            let generation = resolveGeneration
            if let more = try? await MusicLibrary.personalFM(),
               isFMMode, fmLoadID == nil, generation == resolveGeneration {
                fmUpcoming.append(contentsOf: more)
                let existing = Set(queue.map(\.id))
                let fresh = more.filter { !existing.contains($0.id) }
                if !fresh.isEmpty {
                    queue.append(contentsOf: fresh)
                }
            }
        }
    }

    // MARK: - Advancing

    private var isManualGaplessPromote = false

    private func advanceToNext(userInitiated: Bool) {
        let outgoingTrack = currentTrack
        let outgoingSeconds = engine.currentPlaybackTime ?? progress
        if pendingQishuiScene != nil { cancelQishuiFeedLoad() }
        if userInitiated, isPlaying, SettingsManager.shared.gaplessPlaybackEnabled,
           let target = autoMixTarget() {
            isManualGaplessPromote = true
            let promoted = autoMix.promotePreparedIfReady(for: target.id, wantsPlayback: true)
            isManualGaplessPromote = false
            if promoted {
                AggregateRoamingService.shared.recordTrackTransition(
                    finishedTrack: outgoingTrack,
                    listenedSeconds: outgoingSeconds,
                    userSkipped: true,
                    in: self
                )
                return
            }
        }
        let step = PlaybackAdvancePlan.next(
            queueCount: activeQueue.count, currentIndex: currentIndex,
            hasPlayNext: !playNextList.isEmpty, isFM: isFMMode,
            offlineHasCandidates: usesOfflineQueue && !nextCandidates().isEmpty,
            playbackMode: playbackMode, userInitiated: userInitiated,
            qishuiFeed: source.qishuiFeed, isLoadingQishuiFeed: isLoadingQishuiFeed)
        switch step {
        case .offline:
            pendingAutoAdvance = !userInitiated
            advanceOffline()
        case .personalFM:
            Task { await fmAdvance() }
        case .playNext:
            let track = playNextList.removeFirst()
            pendingAutoAdvance = !userInitiated
            startPlaying(track)
        case .queue(let idx):
            if idx == 0 && playbackMode.usesShuffledOrder && queue.count > 1 {
                // Start a fresh shuffle cycle without immediately repeating the song that just ended.
                shuffledQueue = PlaybackQueuePlan.reshuffledCycle(
                    from: queue,
                    avoidingFirstID: outgoingTrack?.id,
                    keepingFirst: nil
                )
            }
            currentIndex = idx
            pendingAutoAdvance = !userInitiated
            startPlaying(activeQueue[idx])
        case .loadMoreQishui(let feed):
            loadMoreQishui(feed, userInitiated: userInitiated)
        case .endOfQueue:
            if userInitiated {
                ToastCenter.shared.show(String(localized: "已经是最后一首了"))
            } else {
                isPlaying = false
                NowPlayingManager.shared.updateElapsed(progress, rate: 0)
            }
        case .waitForQishui, .idle:
            break
        }
        MusicRoamingEngine.shared.recordTransition(
            finishedTrack: outgoingTrack,
            listenedSeconds: outgoingSeconds,
            userSkipped: userInitiated
        )
        AggregateRoamingService.shared.recordTrackTransition(
            finishedTrack: outgoingTrack,
            listenedSeconds: outgoingSeconds,
            userSkipped: userInitiated,
            in: self
        )
        if playbackMode == .roaming {
            MusicRoamingEngine.shared.replenishIfNeeded(in: self)
        }
    }

    private func loadMoreQishui(_ state: QishuiFeedState, userInitiated: Bool) {
        pause()
        qishuiFeedDrained = true
        isLoadingQishuiFeed = true
        qishuiContinuation.record(currentTrack, position: progress)
        let excluded = PlaybackAdvancePlan.qishuiExclusions(
            queue: queue, playNext: playNextList, current: currentTrack)
        qishuiContinuation.load(state, excluding: excluded) { [weak self] result in
            guard let self else { return }
            self.isLoadingQishuiFeed = false
            let message: String
            switch result {
            case .success(let batch):
                self.source = self.source.withQishuiFeed(batch.state)
                let tracks = batch.tracks
                if !tracks.isEmpty {
                    self.queue.append(contentsOf: tracks)
                    if self.shuffleEnabled { self.shuffledQueue.append(contentsOf: tracks) }
                    self.advanceToNext(userInitiated: userInitiated)
                    return
                }
                message = String(localized: "汽水暂时没有新的推荐歌曲")
            case .failure(let error):
                message = error.localizedDescription
            }
            self.persistState()
            ToastCenter.shared.show(message)
        }
    }

    private func handleItemEnded() {
        PlaybackDiagnostics.note("ended \(currentTrack?.id ?? 0) at=\(Int(progress)) playing=\(isPlaying) app=\(Self.appStateName)")
        scrobbleIfNeeded(completed: true)
        MusicRoamingEngine.shared.recordTransition(
            finishedTrack: currentTrack,
            listenedSeconds: max(duration, progress),
            userSkipped: false
        )

        if sleepTimer.consumeEndOfCurrentTrack() {
            progress = duration
            updateLyricsCursor(at: duration)
            pause()
            clearEngine()
            releaseCurrentPlaybackResources()
            return
        }

        guard isPlaying else { return }
        #if os(iOS)
        beginBackgroundTransitionTask(reason: "track-ended")
        #endif

        if let pending = pendingPlaylistSwitch {
            pendingPlaylistSwitch = nil
            switchPlaylist(
                descriptor: pending.descriptor,
                tracks: pending.tracks,
                source: pending.source,
                context: pending.context,
                timing: .immediate,
                isRoamingTarget: pending.isRoamingTarget
            )
            return
        }

        if playbackMode == .singleLoop, !isFMMode {
            for reporter in platformReporters { reporter.restart() }
            seek(to: 0)
            engine.play()
            isPlaying = true
            scrobbleStartIfNeeded()
            return
        }
        advanceToNext(userInitiated: false)
    }

    // MARK: - Source resolution

    private func startPlaying(_ track: Track,
                              localLease: OfflinePlaybackLease? = nil, resumeAt: TimeInterval = 0) {
        PlaybackDiagnostics.note("play \(PlaybackDiagnostics.name(track)) platform=\(track.provider.rawValue) "
            + "auto=\(pendingAutoAdvance) resumeAt=\(Int(resumeAt)) local=\(localLease != nil)")
        fmLoadID = nil
        cancelQishuiFeedLoad()
        qishuiFeedDrained = false
        PlatformCatalogStore.shared.restore(track)
        offlineScan?.cancel()
        offlineScan = nil
        offlineScanID = UUID()
        offlineIssue = nil
        currentWasAdvanced = pendingAutoAdvance
        pendingAutoAdvance = false
        scrobbleIfNeeded(completed: false)
        if let mv = externalMVTransport {
            externalMVTransport = nil
            isUsingExternalMVAudio = false
            mv.stopAndMuteImmediately()
        }
        NowPlayingMVController.shared.handlePlayerTrackDidChange(to: track)
        clearEngine()
        releaseCurrentPlaybackResources()
        // Clear previous track's lyrics & cursor BEFORE publishing `currentTrack` so observers
        // (such as ChorusLocatorService) never pair track B with track A's lyrics.
        lyrics = nil
        resolvedLyricsSource = nil
        lyricsSourcesWithoutLyrics = []
        lyricsLoadFailed = false
        lyricsCursor.activeIndex = nil
        currentTrack = track
        playbackAccountID = AccountStore.shared.profile?.userId
        progress = resumeAt
        duration = track.duration
        reportingBitrate = nil
        servedQishuiQualityOption = nil
        servedQuality = nil
        externalSource = nil
        currentExternalSourceID = nil
        attempts.reset()
        playbackFailure = nil
        isTrial = false
        for reporter in platformReporters { reporter.restart() }
        isPlaying = true
        // Before the URL is even resolved: holds the bars still rather than
        // letting them fall back to the decorative animation for the moment it
        // takes to find out whether this source can be tapped.
        AudioSpectrum.shared.beginPreparing()
        resolveGeneration += 1
        let generation = resolveGeneration
        if advancingAfterFailure {
            advancingAfterFailure = false
        } else {
            consecutiveFailures = 0
        }

        let localURL = localLease?.url
        ChorusLocatorService.shared.onTrackWillStart(track: track)
        AudioStudioManager.shared.handleTrackChanged(trackKey: "\(track.provider.rawValue):\(track.id)", localFileURL: localURL)
        Task { await AccompanimentCoordinator.shared.handleTrackChanged(track) }
        NowPlayingManager.shared.updateMetadata(for: track, duration: track.duration)
        persistState()

        trackResolution?.task.cancel()
        let resolution = Task {
            defer {
                if trackResolution?.generation == generation { trackResolution = nil }
            }
            guard generation == resolveGeneration else { return }
            await resolveAndLoad(track, generation: generation, localLease: localLease, resumeAt: resumeAt)
        }
        trackResolution = (generation, resolution)
        Task {
            await loadLyrics(for: track, generation: generation)
        }
    }

    /// Downloads first, then the song cache, then every enabled source at
    /// once (`PlaybackSourceResolver`). A local copy plays when it serves the
    /// expected tier, or was lately found as good as anything the sources had
    /// for it (`BestOfferMemory`, `AudioCacheMetadata.bestFor`); otherwise
    /// the sources are asked, and a local copy at least as good as their best
    /// still plays.
    ///
    /// - Parameter skipsLocalCopies: set when the downloaded or cached copy
    ///   just failed to play, so the reload fetches the song again instead
    ///   of the same file.
    private func resolveAndLoad(_ track: Track, generation: Int,
                                localLease: OfflinePlaybackLease? = nil,
                                skipsLocalCopies: Bool = false,
                                resumeAt: TimeInterval = 0) async {
        let goal = QualityRace.Goal.current
        let cacheEnabled = SettingsManager.shared.enableAudioCache && !skipsLocalCopies
        // A stream found by a fresh resolution is the best the sources had
        // for the goal; one found after a source failed may not be.
        streamOrigin = AudioCacheOrigin(bestFor: attempts.excluded.isEmpty ? goal : nil)

        // A device-local audio file (MP3/FLAC/M4A/WAV) plays immediately offline with zero network.
        if track.id < 0, LocalAudioLibraryStore.hasSavedIndexFile,
           let deviceFileURL = LocalAudioLibraryStore.shared.playableFileURL(for: track.id) {
            await playDeviceLocalFile(deviceFileURL, for: track, generation: generation, resumeAt: resumeAt)
            return
        }

        // A downloaded copy beats the network, and is all there is without one.
        if !skipsLocalCopies, let lease = await acquireOfflineLease(for: track, generation: generation, reusing: localLease, goal: goal) {
            await playOfflineFile(lease, for: track, generation: generation, resumeAt: resumeAt)
            return
        }
        guard generation == resolveGeneration else { return }

        if cacheEnabled, !usesOfflineQueue, let cached = await goodCachedCopy(of: track, goal: goal) {
            guard generation == resolveGeneration else { return }
            await playCachedCopy(cached, for: track, generation: generation, resumeAt: resumeAt)
            return
        }
        guard generation == resolveGeneration else { return }

        // Without a network, the cache is the last place to look.
        if usesOfflineQueue {
            if cacheEnabled, await loadFallbackCache(for: track, generation: generation, resumeAt: resumeAt) { return }
            guard generation == resolveGeneration else { return }
            unavailableOffline(track, generation: generation)
            return
        }

        // The same chain for every platform: every enabled source at once,
        // then a local copy of any tier, then the platform's preview.
        guard let resolution = await openResolvedSource(track, official: nil, generation: generation,
                                                        prefersLocalCopy: !skipsLocalCopies, resumeAt: resumeAt) else { return }
        if resolution.url == nil || resolution.isTrial {
            // No full stream anywhere: any local copy beats a preview.
            if !skipsLocalCopies, let lease = await acquireOfflineLease(for: track, generation: generation, anyQuality: true) {
                await playOfflineFile(lease, for: track, generation: generation, resumeAt: resumeAt)
                return
            }
            guard generation == resolveGeneration else { return }
            if cacheEnabled, await loadFallbackCache(for: track, generation: generation, resumeAt: resumeAt) { return }
            guard generation == resolveGeneration else { return }
        }
        guard let url = resolution.url else {
            handleUnplayable(track)
            return
        }
        let data = resolution.data
        streamOrigin = AudioCacheOrigin(bestFor: streamOrigin.bestFor)
        if !skipsLocalCopies, !resolution.isTrial,
           await playBetterLocalCopy(track, than: data?.resolvedAudioQuality?.rawValue ?? data?.level,
                                     generation: generation, resumeAt: resumeAt) { return }

        servedQuality = data?.resolvedAudioQuality?.rawValue ?? data?.level
        servedQishuiQualityOption = track.platformSong?.source == .qishui ? data?.qishuiQualityOption : nil
        reportingBitrate = data.flatMap { $0.br > 0 ? $0.br / 1000 : nil }
        if data?.freeTrialInfo != nil {
            isTrial = true
            ToastCenter.shared.show(String(localized: "VIP 歌曲，当前为试听片段"))
        }
        _ = await loadResolvedURL(track, url: url, durationMS: data?.time, generation: generation, resumeAt: resumeAt)
    }

    /// The song's cached copy when it is good enough for `goal`: it serves the
    /// tier, it was the best on offer when cached, or the sources lately had
    /// nothing better.
    private func goodCachedCopy(of track: Track, goal: QualityRace.Goal) async -> AudioCacheEntry? {
        if let entry = try? await AudioCache.shared.entry(for: track, goal: goal) { return entry }
        guard let floor = await BestOfferMemory.shared.floor(trackID: track.id, goal: goal),
              let entry = try? await AudioCache.shared.storedEntry(for: track),
              AudioCache.rank(entry.metadata.servedQuality) >= floor else { return nil }
        return entry
    }

    private func playCachedCopy(_ cached: AudioCacheEntry, for track: Track, generation: Int,
                                resumeAt: TimeInterval) async {
        let lease = await AudioCache.shared.retain(cached)
        guard generation == resolveGeneration else {
            releaseAudioCacheLease(lease)
            return
        }
        servedQuality = AudioQualityCheck.localLevel(url: cached.fileURL, reported: cached.metadata.servedQuality)
        if case .external(let source) = cached.metadata.source {
            externalSource = source
            externalQualityTitle = cachedQualityTitle(cached, track: track)
        }
        _ = await installResolvedAsset(
            AVURLAsset(url: cached.fileURL),
            for: track,
            generation: generation,
            durationMS: nil,
            cacheLease: lease,
            resumeAt: resumeAt
        )
    }

    /// Resolves the track and opens replacement streams one after another until
    /// one plays. Returns nil when that happened (or the track was replaced),
    /// otherwise what is left: the platform's own stream, or nothing.
    private func openResolvedSource(
        _ track: Track,
        official: PlaybackSourceResolver.Official?,
        generation: Int,
        requiresActivePlayback: Bool = false,
        prefersLocalCopy: Bool = false,
        resumeAt: TimeInterval = 0
    ) async -> PlaybackSourceResolver.Resolution? {
        var official = official
        var pass = 0
        while true {
            guard generation == resolveGeneration, !requiresActivePlayback || isPlaying else { return nil }
            // After a stream failed, the next one is not known to be the best.
            if pass > 0 { streamOrigin.bestFor = nil }
            pass += 1
            let fresh = official == nil ? streamOrigin.bestFor : nil
            let resolution = await PlaybackSourceResolver.resolve(track, official: official, excluding: attempts.excluded)
            guard generation == resolveGeneration, !requiresActivePlayback || isPlaying else { return nil }
            attempts.resolved(resolution.attemptedSources)
            official = official ?? resolution.official
            noteFailure(resolution.failure)
            // Every source was asked: what won is the best there is for now.
            if let goal = fresh, resolution.url != nil, !resolution.isTrial {
                let data = resolution.data
                let best = resolution.external.map { $0.quality?.rawValue } ?? (data?.resolvedAudioQuality?.rawValue ?? data?.level)
                await BestOfferMemory.shared.record(trackID: track.id, goal: goal, best: best)
            }
            guard let external = resolution.external else { return resolution }
            if pass == 1, prefersLocalCopy,
               await playBetterLocalCopy(track, than: external.quality?.rawValue, generation: generation, resumeAt: resumeAt) {
                return nil
            }

            currentExternalSourceID = external.id
            pinnedSource = external.pin.map { PinnedPlaybackSource(trackID: track.id, pin: $0) }
            streamOrigin = AudioCacheOrigin(sourceID: external.id, pin: external.pin, bestFor: streamOrigin.bestFor)
            externalSource = external.displayName
            externalQualityTitle = external.title
            externalBitrate = external.bitrate
            reportingBitrate = external.bitrate.map { $0 / 1000 }
            servedQishuiQualityOption = nil
            servedQuality = external.quality?.rawValue
            isTrial = false
            openingExternalGeneration = generation
            let result = await loadResolvedURL(track, url: external.url, durationMS: nil,
                                               generation: generation, resumeAt: resumeAt)
            if openingExternalGeneration == generation { openingExternalGeneration = nil }
            guard case .failed = result else { return nil }
            let loadError = engine.error
            // The address answered but the stream parser could not read it:
            // the whole file usually plays, as it does on the Mac.
            if StreamAttempts.playsAsWholeFile(loadError) {
                PlaybackDiagnostics.note("load \(track.id) downloading whole file after: \(loadError.map(PlaybackFailure.describe) ?? "?")")
                isBuffering = true
                let file: URL?
                do {
                    file = try await WholeFileDownload.fetch(external.url)
                } catch {
                    file = nil
                    PlaybackDiagnostics.note("load \(track.id) whole file failed: \(PlaybackFailure.describe(error))")
                }
                if let file, generation == resolveGeneration, !requiresActivePlayback || isPlaying {
                    openingExternalGeneration = generation
                    let fileResult = await installResolvedAsset(AVURLAsset(url: file), for: track, generation: generation,
                                                                durationMS: nil, resumeAt: resumeAt)
                    if openingExternalGeneration == generation { openingExternalGeneration = nil }
                    guard case .failed = fileResult else { return nil }
                }
                guard generation == resolveGeneration else { return nil }
            }
            noteFailure(source: external.id, reason: loadError.map(PlaybackFailure.describe)
                        ?? String(localized: "音频无法播放"))
            await attempts.streamFailed(external.id, pin: external.pin, track: track, error: loadError)
            currentExternalSourceID = nil
            externalSource = nil
            externalQualityTitle = nil
            externalBitrate = nil
            reportingBitrate = nil
            servedQuality = nil
            clearEngine()
            releaseCurrentPlaybackResources()
            AudioSpectrum.shared.beginPreparing()
        }
    }

    /// Keeps the first answer of each source: a later pass excludes the ones already tried.
    private func noteFailure(_ failure: PlaybackFailure) {
        guard let previous = playbackFailure else { playbackFailure = failure; return }
        var merged = PlaybackFailure(platform: previous.platform ?? failure.platform,
                                     official: failure.official ?? previous.official,
                                     reason: failure.reason ?? previous.reason, sources: previous.sources)
        for item in failure.sources where !merged.sources.contains(where: { $0.source == item.source }) {
            merged.sources.append(item)
        }
        playbackFailure = merged
    }

    private func noteFailure(source: AudioSourceID, reason: String) {
        guard var failure = playbackFailure else { return }
        failure.sources.removeAll { $0.source == source }
        failure.sources.append(.init(source: source, reason: reason))
        playbackFailure = failure
    }

    private func handleUnplayable(_ track: Track) {
        consecutiveFailures += 1
        let failure = playbackFailure ?? (SettingsManager.shared.playbackSourceMode.usesOfficial
            ? PlaybackFailure(platform: PlaybackSourceResolver.platformName(track), official: String(localized: "没有返回播放地址"))
            : PlaybackSourceResolver.noSourceFailure)
        PlaybackDiagnostics.note("unplayable \(track.id) streak=\(consecutiveFailures) playing=\(isPlaying) -> skip: \(failure.lines)")
        ToastCenter.shared.show(failure.message(for: track))
        guard isPlaying else {
            clearEngine()
            releaseCurrentPlaybackResources()
            #if os(iOS)
            endBackgroundTransitionGuard()
            #endif
            return
        }
        #if os(iOS)
        let inBackground = UIApplication.shared.applicationState != .active
        let allowBackgroundSkip = SettingsManager.shared.autoSkipUnplayableInBackground
        if inBackground && !allowBackgroundSkip {
            isPlaying = false
            endBackgroundTransitionGuard()
            NowPlayingManager.shared.updateElapsed(progress, rate: 0)
            return
        }
        let maxFailures = allowBackgroundSkip ? 8 : 5
        if consecutiveFailures < maxFailures {
            RunLogStore.shared.log(
                category: .playback,
                level: .warning,
                message: "《\(track.name)》无法播放（连续第 \(consecutiveFailures) 首），自动切下一首"
            )
            beginBackgroundTransitionTask(reason: "skip-unplayable")
            advancingAfterFailure = true
            advanceToNext(userInitiated: false)
        } else {
            RunLogStore.shared.log(
                category: .playback,
                level: .error,
                message: "连续 \(consecutiveFailures) 首歌曲无法播放，已自动暂停"
            )
            isPlaying = false
            endBackgroundTransitionGuard()
            NowPlayingManager.shared.updateElapsed(progress, rate: 0)
        }
        #else
        if consecutiveFailures < 5 {
            advancingAfterFailure = true
            advanceToNext(userInitiated: false)
        } else {
            isPlaying = false
        }
        #endif
    }

    private func loadResolvedURL(
        _ track: Track,
        url: URL,
        durationMS: Int?,
        generation: Int,
        resumeAt: TimeInterval = 0,
        temporaryQuality: String? = nil
    ) async -> ResolvedURLLoadResult {
        // Skip a CDN host that just failed to connect (see NeteaseCDNHost).
        let remote = url.isFileURL ? url : NeteaseCDNHost.preferred(for: url)

        return await installResolvedAsset(
            AVURLAsset(url: remote), for: track, generation: generation,
            durationMS: durationMS, remoteURL: remote.isFileURL ? nil : remote, resumeAt: resumeAt,
            temporaryQuality: temporaryQuality
        )
    }

    /// The sources were asked and their best is no better than a local copy
    /// of the song: the copy plays instead, a download first. A cached copy is
    /// kept as the best there is for the goal.
    private func playBetterLocalCopy(_ track: Track, than served: String?, generation: Int,
                                     resumeAt: TimeInterval) async -> Bool {
        let candidateIDs = DownloadManager.shared.matchingOfflineTrackIDs(for: track)
        for candidateID in candidateIDs {
            if let copy = try? await OfflineStore.shared.playableCopies(accountScope: DownloadManager.scope, trackID: candidateID).first,
               AudioCache.rank(copy.descriptor.identity.quality) >= AudioCache.rank(served),
               let lease = try? await OfflineStore.shared.acquire(id: copy.descriptor.identity.id) {
                guard generation == resolveGeneration else {
                    try? await OfflineStore.shared.release(lease)
                    return true
                }
                PlaybackDiagnostics.note("download \(candidateID) \(copy.descriptor.identity.quality) beats \(served ?? "?")")
                await playOfflineFile(lease, for: track, generation: generation, resumeAt: resumeAt)
                return true
            }
        }
        guard generation == resolveGeneration, SettingsManager.shared.enableAudioCache,
              let cached = try? await AudioCache.shared.storedEntry(for: track),
              AudioCache.rank(cached.metadata.servedQuality) >= AudioCache.rank(served),
              generation == resolveGeneration else { return false }
        PlaybackDiagnostics.note("cache \(track.id) \(cached.metadata.servedQuality ?? "?") beats \(served ?? "?")")
        if let goal = streamOrigin.bestFor { try? await AudioCache.shared.confirmBest(cached, for: goal) }
        return await loadFallbackCache(for: track, generation: generation, resumeAt: resumeAt)
    }

    private func loadFallbackCache(
        for track: Track,
        generation: Int,
        resumeAt: TimeInterval = 0
    ) async -> Bool {
        do {
            guard let cached = try await AudioCache.shared.fallbackEntry(for: track) else { return false }
            guard generation == resolveGeneration else { return true }
            let lease = await AudioCache.shared.retain(cached)
            guard generation == resolveGeneration else {
                releaseAudioCacheLease(lease)
                return true
            }
            servedQuality = AudioQualityCheck.localLevel(url: cached.fileURL, reported: cached.metadata.servedQuality)
            servedQishuiQualityOption = nil
            if case .external(let source) = cached.metadata.source {
                externalSource = source
                externalQualityTitle = cachedQualityTitle(cached, track: track)
            }
            _ = await installResolvedAsset(
                AVURLAsset(url: cached.fileURL),
                for: track,
                generation: generation,
                durationMS: nil,
                cacheLease: lease,
                resumeAt: resumeAt
            )
            return true
        } catch {
            print("Audio cache fallback lookup failed: \(error)")
            return false
        }
    }

    /// The bitrate the source reported when the file was cached; only older
    /// entries without one fall back to measuring the file.
    private func cachedQualityTitle(_ cached: AudioCacheEntry, track: Track) -> String? {
        servedQuality.flatMap(AudioQuality.init(rawValue:)).map { quality in
            if let bitrate = cached.metadata.servedBitrate {
                return AudioQualityOption.unifiedTitle(quality: quality, bitrate: Double(bitrate))
            }
            return AudioQualityOption.unifiedLocal(url: cached.fileURL, quality: quality, duration: track.duration).title
        }
    }

    private func installResolvedAsset(
        _ asset: AVURLAsset,
        for track: Track,
        generation: Int,
        durationMS: Int?,
        remoteURL: URL? = nil,
        cacheLease: UUID? = nil,
        offlineLease: OfflinePlaybackLease? = nil,
        resumeAt: TimeInterval = 0,
        temporaryQuality: String? = nil
    ) async -> ResolvedURLLoadResult {
        guard generation == resolveGeneration else {
            if let cacheLease { releaseAudioCacheLease(cacheLease) }
            if let offlineLease { Task { try? await OfflineStore.shared.release(offlineLease) } }
            return .superseded
        }
        currentAudioURL = asset.url
        clearEngine()
        releaseCurrentPlaybackResources()
        audioCacheLease = cacheLease
        offlinePlaybackLease = offlineLease
        let installationID = engineInstallationID
        let sourceID = currentExternalSourceID
        if let remoteURL, SettingsManager.shared.enableAudioCache, !isTrial, !ContentDecryption.isEncrypted(remoteURL) {
            final class WriterBox: @unchecked Sendable { weak var writer: StreamingAudioCacheWriter? }
            let writerBox = WriterBox()
            let writer = await StreamingAudioCacheWriter.make(
                url: remoteURL, track: track,
                requestedQuality: temporaryQuality ?? (SettingsManager.shared.alwaysHighestAudioQuality
                    ? (servedQuality ?? SettingsManager.shared.preferredPlaybackQuality.rawValue)
                    : SettingsManager.shared.preferredPlaybackQuality.rawValue),
                servedQuality: servedQuality,
                source: externalSource.map(AudioCacheSource.external) ?? .netease,
                servedBitrate: externalSource == nil ? nil : externalBitrate,
                origin: streamOrigin,
                allowLowerQuality: temporaryQuality != nil,
                onCompleted: { [weak self] in
                    guard let self, let w = writerBox.writer, self.streamCache === w,
                          self.currentTrack?.id == track.id else { return }
                    self.engine.httpDataSink = nil
                },
                onFailed: { [weak self] in
                    guard let self, let w = writerBox.writer, self.streamCache === w,
                          self.currentTrack?.id == track.id else { return }
                    self.engine.httpDataSink = nil
                })
            writerBox.writer = writer
            guard generation == resolveGeneration, installationID == engineInstallationID else {
                writer?.cancel()
                return .superseded
            }
            streamCache = writer
            engine.httpDataSink = writer.map { writer in { chunk in writer.receive(chunk) } }
            engine.cachedChunkReader = writer.map { writer in
                { offset, maxLength in writer.readCached(from: offset, maxLength: maxLength) }
            }
        } else {
            engine.cachedChunkReader = nil
        }
        engine.sampleSink = AudioSpectrum.shared.makeStreamingSink()
        bindEngineCallbacks(track: track, generation: generation, installationID: installationID,
                            sourceID: sourceID, remoteURL: remoteURL, durationMS: durationMS)
        if let durationMS, durationMS > 0 {
            duration = TimeInterval(durationMS) / 1000
            NowPlayingManager.shared.updateMetadata(for: track, duration: duration)
        }
        let length = durationMS.map { TimeInterval($0) / 1000 } ?? duration
        let initialPosition = max(0, length > 0.1 ? min(resumeAt, length - 0.1) : resumeAt)
        zzTrace("install start=\(initialPosition) resumeAt=\(resumeAt) file=\(asset.url.isFileURL) ext=\(asset.url.pathExtension)")
        let extendedBuffer = !asset.url.isFileURL
            && ["lossless", "hires", "jyeffect", "sky", "jymaster"].contains(servedQuality ?? "")
        let loadStart = Date()
        PlaybackDiagnostics.note("load \(track.id) \(asset.url.isFileURL ? "file" : (asset.url.host ?? "?")) "
            + "source=\(sourceID?.rawValue ?? "official") quality=\(servedQuality ?? "?") at=\(Int(initialPosition))")
        let loaded = await engine.load(asset.url, identifier: track.id, startAt: initialPosition,
                                       autoplay: isPlaying && externalMVTransport == nil, bufferDuration: extendedBuffer ? 16 : 8,
                                       startTimeout: asset.url.isFileURL ? nil : StreamAttempts.noDataTimeout)
        PlaybackDiagnostics.note("load \(track.id) \(loaded ? "playing" : "failed") in \(String(format: "%.1f", Date().timeIntervalSince(loadStart)))s"
            + (engine.error.map { " error=\(PlaybackFailure.describe($0))" } ?? ""))
        // Hard guard against async race: if MV original audio took over while `engine.load` was in flight,
        // immediately pause the audio deck so both tracks can NEVER play simultaneously!
        if externalMVTransport != nil {
            engine.pause()
            return .superseded
        }
        guard generation == resolveGeneration, installationID == engineInstallationID else { return .superseded }
        if loaded {
            #if os(iOS)
            if isPlaying {
                ensureAudioSessionActiveForPlayback()
            }
            endBackgroundTransitionGuard()
            #endif
            itemBecameReady(generation: generation)
            if track.platformSong?.source == .qishui, asset.url.isFileURL,
               let option = AudioQualityOption.qishuiLocal(url: asset.url, level: servedQuality, duration: duration) {
                servedQishuiQualityOption = option
            }
            progress = livePlaybackTime
            updateLyricsCursor(at: progress)
            lyricsCursor.seekRevision &+= 1
            if isPlaying { scrobbleStartIfNeeded() }
            if initialPosition > 0 {
                streamCache?.fillLeadingMissingRangesIfNeeded()
            }
            ChorusLocatorService.shared.onAudioReady(track: track, duration: duration, resumeAt: initialPosition, in: self)
            zzTrace("install loaded t=\(String(describing: engine.currentPlaybackTime)) progress=\(progress)")
        }
        return loaded ? .loaded : .failed
    }

    /// Routes the active deck's events to the song it plays. Called for every
    /// load and again when an AutoMix hand-over gives playback to the next
    /// song, so a late event from either can only reach its own song.
    private func bindEngineCallbacks(track: Track, generation: Int, installationID: UUID,
                                     sourceID: AudioSourceID?, remoteURL: URL?, durationMS: Int?) {
        interruptRebuffering()
        engine.onStateChanged = { [weak self] in
            guard let self, generation == self.resolveGeneration, installationID == self.engineInstallationID else { return }
            if self.isPlaying, self.engine.state != .idle {
                PlaybackDiagnostics.note("engine \(self.engine.state) at=\(Int(self.livePlaybackTime)) app=\(Self.appStateName)")
            }
            self.isBuffering = self.engine.state == .loading
            self.observeRebuffering(track: track)
            self.updateLyricsCursor(at: self.livePlaybackTime)
            NowPlayingManager.shared.updateElapsed(self.livePlaybackTime, rate: Double(self.engine.rate))
        }
        engine.onSeekCompleted = { [weak self] in
            guard let self, installationID == self.engineInstallationID else { return }
            self.finishSeek()
        }
        engine.onEnded = { [weak self] in
            guard let self, generation == self.resolveGeneration, installationID == self.engineInstallationID else { return }
            self.progress = self.engine.currentPlaybackTime ?? self.duration
            self.handleItemEnded()
        }
        engine.onFailure = { [weak self] error in
            guard let self else { return }
            // Decided now, while the load that owns this failure is still
            // waiting: by the time the task below runs, the opener has already
            // cleared its flag and is retrying, and the failure must not be
            // handled a second time.
            let ownedByLoader = self.isReplacingQualityStream || self.openingExternalGeneration == generation
            // Leave the delegate stack before replacing/discarding its player.
            Task { @MainActor in
                guard generation == self.resolveGeneration, installationID == self.engineInstallationID else { return }
                // A quality replacement owns its rollback. It must not trigger
                // the ordinary failure path that may advance to another song.
                guard !ownedByLoader else { return }
                if let sourceID {
                    self.handleExternalItemFailure(track: track, generation: generation, sourceID: sourceID, error: error)
                } else {
                    self.handleItemFailure(track: track, generation: generation, remoteURL: remoteURL,
                                           durationMS: durationMS, error: error)
                }
            }
        }
    }

    private func handleExternalItemFailure(
        track: Track,
        generation: Int,
        sourceID: AudioSourceID,
        error: Error
    ) {
        guard generation == resolveGeneration,
              currentTrack?.id == track.id,
              currentExternalSourceID == sourceID
        else { return }

        noteFailure(source: sourceID, reason: PlaybackFailure.describe(error))
        PlaybackDiagnostics.note("stream failed \(track.id) source=\(sourceID.rawValue) at=\(Int(progress)): \(PlaybackFailure.describe(error))")
        let resumeAt = progress > 1 ? progress : 0
        let pin = pinnedSource.flatMap { $0.trackID == track.id ? $0.pin : nil }
        currentExternalSourceID = nil
        externalSource = nil
        clearEngine()
        releaseCurrentPlaybackResources()
        AudioSpectrum.shared.beginPreparing()

        guard isPlaying else {
            return
        }
        Task {
            await attempts.streamFailed(sourceID, pin: pin, track: track, error: error)
            guard generation == resolveGeneration else { return }
            openAnotherSource(track, generation: generation, reason: nil, requiresActivePlayback: true, resumeAt: resumeAt)
        }
    }

    /// The stream that was playing is beyond saving: try every source not yet
    /// tried, or say why nothing plays.
    private func openAnotherSource(_ track: Track, generation: Int, reason: Error?,
                                   requiresActivePlayback: Bool, resumeAt: TimeInterval) {
        Task {
            if let reason, ConnectivityFailure.matches(reason),
               let lease = await acquireOfflineLease(for: track, generation: generation, anyQuality: true) {
                await playOfflineFile(lease, for: track, generation: generation, resumeAt: resumeAt)
                return
            }
            guard generation == resolveGeneration else { return }
            let official = PlaybackSourceResolver.Official(error: reason)
            guard let rest = await openResolvedSource(track, official: official, generation: generation,
                                                      requiresActivePlayback: requiresActivePlayback,
                                                      resumeAt: resumeAt) else { return }
            guard generation == resolveGeneration, rest.url == nil else { return }
            handleUnplayable(track)
        }
    }

    /// The song is playing for real: the failure streak is over.
    private func itemBecameReady(generation: Int) {
        guard generation == resolveGeneration else { return }
        consecutiveFailures = 0
    }

    /// A NetEase stream or a cached file failed. The song gets one reload,
    /// resuming where it stopped: on the CDN twin when the host could not be
    /// reached (the caching loader already swaps hosts itself, so this covers
    /// streams that bypass it), otherwise from a freshly resolved URL, since a
    /// signature may have expired, the network changed, or the local file
    /// was bad. With no network at all, or when the reload fails for lack of
    /// one, a downloaded copy takes over; any other second failure goes to the
    /// third-party sources, then skips.
    private func handleItemFailure(
        track: Track,
        generation: Int,
        remoteURL: URL?,
        durationMS: Int?,
        error: Error?
    ) {
        guard generation == resolveGeneration,
              currentTrack?.id == track.id,
              currentExternalSourceID == nil
        else { return }

        PlaybackDiagnostics.note("stream failed \(track.id) source=official at=\(Int(progress)): \(error.map(PlaybackFailure.describe) ?? "?")")
        clearEngine()
        releaseCurrentPlaybackResources()
        let connectivity = error.map(ConnectivityFailure.matches) ?? false

        guard itemRetryGeneration != generation else {
            if connectivity, usesOfflineQueue {
                handleConnectivityItemFailure(track: track, generation: generation)
                return
            }
            openAnotherSource(track, generation: generation, reason: error, requiresActivePlayback: false,
                              resumeAt: progress > 1 ? progress : 0)
            return
        }
        itemRetryGeneration = generation
        let twin = remoteURL.flatMap { url in
            error.flatMap { NeteaseCDNHost.failover(from: url, after: $0) }
        }
        // No network at all: the downloaded copy is the only way on.
        if twin == nil, connectivity, usesOfflineQueue {
            handleConnectivityItemFailure(track: track, generation: generation)
            return
        }
        AudioSpectrum.shared.beginPreparing()
        let resumeAt = progress > 1 ? progress : 0
        zzTrace("itemFailure resumeAt=\(resumeAt) error=\(String(describing: error))")
        Task {
            if let twin {
                _ = await loadResolvedURL(track, url: twin, durationMS: durationMS, generation: generation, resumeAt: resumeAt)
            } else {
                await resolveAndLoad(track, generation: generation, skipsLocalCopies: remoteURL == nil, resumeAt: resumeAt)
            }
        }
    }

    private func releaseAudioCacheLease(_ leaseID: UUID) {
        Task {
            do {
                try await AudioCache.shared.release(leaseID)
            } catch {
                print("Audio cache could not release its playback lease: \(error)")
            }
        }
    }

    private func releaseCurrentPlaybackResources() {
        let cacheLease = audioCacheLease
        audioCacheLease = nil
        streamCache?.cancel()
        streamCache = nil
        if let cacheLease {
            releaseAudioCacheLease(cacheLease)
        }
        releaseOfflineLease()
    }

    private func displayLyrics(_ response: LyricResponse) {
        lyrics = LyricsParser.parse(response, track: currentTrack)
    }

    func selectLyricsSource(_ source: LyricsSource) async {
        guard let track = currentTrack else { return }
        lyricsLoad?.task.cancel()
        lyricsLoad = nil
        source.save(for: track.id)
        await loadLyrics(for: track, generation: resolveGeneration, userInitiated: true)
        scheduleLyricsResync()
    }

    func loadCurrentLyricsIfNeeded() async {
        guard lyrics == nil, !lyricsSourceLoading, let track = currentTrack else { return }
        await loadLyrics(for: track, generation: resolveGeneration)
    }

    /// Exposes the active local file URL (cache or offline lease) for Karaoke & AI stem separation.
    func activeLocalAudioURL(for trackID: Int) -> URL? {
        guard currentTrack?.id == trackID else { return nil }
        if let local = currentAudioURL, local.isFileURL, FileManager.default.fileExists(atPath: local.path) {
            return local
        }
        if let offline = offlinePlaybackLease?.url, FileManager.default.fileExists(atPath: offline.path) {
            return offline
        }
        return nil
    }

    /// Exposes the active stream URL so Karaoke/AI separation can cache audio on demand.
    func activeRemoteAudioURL(for trackID: Int) -> URL? {
        guard currentTrack?.id == trackID, let url = currentAudioURL, !url.isFileURL else { return nil }
        return url
    }

    private func loadLyrics(for track: Track, generation: Int, userInitiated: Bool = false) async {
        guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
        if !userInitiated,
           track.id < 0, LocalAudioLibraryStore.hasSavedIndexFile,
           let localLRC = LocalAudioLibraryStore.shared.sidecarLyrics(for: track.id) {
            let response = LyricResponse(
                lrc: .init(lyric: localLRC),
                tlyric: nil, romalrc: nil, yrc: nil, ytlrc: nil, yromalrc: nil,
                lyricUser: nil, transUser: nil, nolyric: nil, uncollected: nil
            )
            let parsed = LyricsParser.parse(response, track: track)
            if !parsed.isEmpty {
                lyrics = parsed
                let source = LyricsSource.saved(for: track.id)
                lyricsSource = source
                resolvedLyricsSource = source
                updateLyricsCursor(at: livePlaybackTime)
                return
            }
        }
        if !userInitiated,
           let binding = AccompanimentCoordinator.shared.lyricsBinding(for: track.id),
           let boundLyrics = binding.parsedLyrics, !boundLyrics.isEmpty {
            lyrics = boundLyrics
            let source = LyricsSource.saved(for: track.id)
            lyricsSource = source
            resolvedLyricsSource = binding.resolvedSource ?? source
            updateLyricsCursor(at: livePlaybackTime)
            return
        }
        if let pending = lyricsLoad, pending.trackID == track.id, pending.generation == generation {
            await pending.task.value
            return
        }
        lyricsLoad?.task.cancel()
        lyricsLoadFailed = false
        // Owned by the player, so closing the lyric view does not cancel a
        // useful request. Startup and presentation share this same task.
        let requestID = UUID()
        lyricsRequestID = requestID
        let source = LyricsSource.saved(for: track.id)
        if lyrics == nil { lyricsSource = source }
        lyricsSourceLoading = true
        let lookupTrack = (!userInitiated ? AccompanimentCoordinator.shared.lyricsBinding(for: track.id)?.originalTrack : nil) ?? track
        let task = Task { await fetchLyrics(for: lookupTrack, playingTrackID: track.id, generation: generation, source: source, requestID: requestID, userInitiated: userInitiated) }
        lyricsLoad = (track.id, generation, requestID, task)
        await task.value
        if lyricsLoad?.requestID == requestID {
            lyricsLoad = nil
        }
    }

    private func fetchLyrics(for track: Track, playingTrackID: Int? = nil, generation: Int, source: LyricsSource, requestID: UUID, userInitiated: Bool) async {
        defer { if lyricsRequestID == requestID { lyricsSourceLoading = false } }
        let expectedTrackID = playingTrackID ?? track.id
        let reqTag = String(requestID.uuidString.prefix(8))
        func isCurrent() -> Bool {
            lyricsRequestID == requestID && generation == resolveGeneration && currentTrack?.id == expectedTrackID
        }
        // Lyrics kept with a download or a cached copy show at once; offline
        // they are all there is, whichever source they came from. A source
        // the listener just picked is asked even when a copy is kept.
        let scope = DownloadManager.scope
        let offline = usesOfflineQueue
        let activeProviders = LyricsSource.activeProviders
        let accountSignature = AggregateMode.shared.signedInSignature
        var showedStored = false
        if offline || !userInitiated, let stored = await OfflineMetadataStore.shared.lyrics(trackID: track.id, scope: scope),
           offline || stored.requested == source.rawValue {
            guard !Task.isCancelled, isCurrent() else { return }
            showStoredLyrics(stored, source: source)
            showedStored = stored.response != nil
            if offline || stored.isFresh(activeProviders: activeProviders, accountSignature: accountSignature) {
                RunLog.info(.playback, "歌词命中本地缓存 req=\(reqTag) track=\(track.id) requested=\(source.rawValue) hasLyrics=\(showedStored)")
                return
            }
        }
        RunLog.info(.playback, "开始请求歌词 req=\(reqTag) track=\(track.id) requested=\(source.rawValue) user=\(userInitiated) accounts=\(accountSignature)")
        let checks = LyricsSourceChecks()
        do {
            guard !offline else { throw URLError(.notConnectedToInternet) }
            let selection = try await AlternativeLyricsAPI.resolve(track: track, source: source, onUpdate: { [weak self] interim in
                await MainActor.run {
                    guard let self, self.lyricsRequestID == requestID,
                          self.resolveGeneration == generation, self.currentTrack?.id == expectedTrackID else { return }
                    self.displayLyrics(interim.response)
                    self.lyricsSource = source
                    self.resolvedLyricsSource = interim.source
                    self.updateLyricsCursor(at: self.livePlaybackTime)
                }
            }, onChecked: { [weak self] checked, hasLyrics in
                await checks.record(checked, hasLyrics)
                await MainActor.run {
                    guard let self, self.lyricsRequestID == requestID,
                          self.resolveGeneration == generation, self.currentTrack?.id == expectedTrackID else { return }
                    if hasLyrics {
                        self.lyricsSourcesWithoutLyrics.remove(checked)
                    } else {
                        self.lyricsSourcesWithoutLyrics.insert(checked)
                    }
                }
            })
            guard !Task.isCancelled, isCurrent() else { return }
            displayLyrics(selection.response)
            lyricsSource = source
            resolvedLyricsSource = selection.source
            updateLyricsCursor(at: livePlaybackTime)
            let kind = selection.response.pureMusic == true
                ? "instrumental"
                : ((selection.response.yrc?.lyric?.isEmpty == false) ? "verbatim" : "lrc")
            RunLog.info(.playback, "歌词命中 req=\(reqTag) track=\(track.id) requested=\(source.rawValue) resolved=\(selection.source.rawValue) kind=\(kind)")
            await keepLyrics(OfflineLyrics(requested: source, selection: selection, checks: await checks.values,
                                           activeProviders: LyricsSource.activeProviders,
                                           accountSignature: accountSignature,
                                           definitiveMiss: false), for: track)
        } catch {
            guard !Task.isCancelled, isCurrent() else { return }
            let checkedValues = await checks.values
            let isDefinitiveNoMatch = (error as? AlternativeLyricsAPI.Failure) == .noMatch && !checkedValues.isEmpty
            let shouldCacheMiss = isDefinitiveNoMatch && !showedStored && lyrics == nil
            if shouldCacheMiss {
                // Only cache "none found" when every queried provider definitively answered with no lyrics.
                await keepLyrics(OfflineLyrics(requested: source, selection: nil, checks: checkedValues,
                                               activeProviders: LyricsSource.activeProviders,
                                               accountSignature: accountSignature,
                                               definitiveMiss: true), for: track)
                guard isCurrent() else { return }
            }
            let errorLabel = (error as? AlternativeLyricsAPI.Failure).map { String(describing: $0) }
                ?? String(describing: type(of: error))
            RunLog.warning(
                .playback,
                "歌词未命中 req=\(reqTag) track=\(track.id) requested=\(source.rawValue) error=\(errorLabel) cachedMiss=\(shouldCacheMiss) checked=\(checkedValues.count)"
            )
            lyricsLoadFailed = lyrics == nil
            // Keep the displayed lyrics and their selection if a replacement fails.
            if lyrics != nil { lyricsSource.save(for: track.id) }
            // A refresh of kept lyrics fails quietly: they are still showing.
            guard !(showedStored && !userInitiated) else { return }
            if let message = source.failureToast(for: error, userInitiated: userInitiated, keptLyrics: !(lyrics?.isEmpty ?? true)) {
                ToastCenter.shared.show(message)
            }
        }
    }

    /// Shows lyrics kept on disk, as a finished load would.
    private func showStoredLyrics(_ stored: OfflineLyrics, source: LyricsSource) {
        for (raw, hasLyrics) in stored.checks {
            guard let checked = LyricsSource(rawValue: raw) else { continue }
            if hasLyrics { lyricsSourcesWithoutLyrics.remove(checked) } else { lyricsSourcesWithoutLyrics.insert(checked) }
        }
        guard let response = stored.response else {
            lyricsLoadFailed = lyrics == nil
            return
        }
        displayLyrics(response)
        lyricsSource = LyricsSource(rawValue: stored.requested) ?? source
        resolvedLyricsSource = stored.source.flatMap(LyricsSource.init(rawValue:))
        lyricsLoadFailed = false
        updateLyricsCursor(at: livePlaybackTime)
    }

    /// Keeps a song's lyrics with its download or cached copy, and its record
    /// and artwork with them. Only for songs that can play offline.
    private func keepLyrics(_ lyrics: OfflineLyrics, for track: Track) async {
        guard SettingsManager.shared.enableAudioCache || DownloadManager.shared.isDownloaded(trackID: track.id) else { return }
        let scope = DownloadManager.scope
        try? await OfflineMetadataStore.shared.saveLyrics(lyrics, trackID: track.id, scope: scope)
        await QueuePrefetcher.keepPlaybackData(track: track)
    }

    // MARK: - AutoMix (MeloX)

    private let autoMixAnalyzer = AutoMixAudioAnalyzer()
    private var autoMix: AutoMixPlaybackCoordinator!
    /// The running hand-over, for the now-playing quality badge.
    let autoMixStatus = AutoMixTransitionStatus()
    private var lastAutoMixCheck = ContinuousClock.now
    private var autoMixSettingObservation: AnyCancellable?
    /// The outgoing song's leases and cache writer: its deck keeps reading
    /// the file (or the stream keeps arriving) until the fade has finished.
    private var outgoingResources: (cacheLease: UUID?, offlineLease: OfflinePlaybackLease?,
                                    streamCache: StreamingAudioCacheWriter?)?

    private func setUpAutoMix() {
        autoMix = AutoMixPlaybackCoordinator(
            engine: engine, analyzer: autoMixAnalyzer,
            resolve: { [weak self] track in
                guard let self else { throw CancellationError() }
                return try await self.resolveAutoMixSource(for: track)
            },
            discard: { [weak self] incoming in self?.discardAutoMixSource(incoming) })
        autoMix.onTransitionBegan = { [weak self] context, plan in
            guard let self, context.outgoingTrackID == self.currentTrack?.id else { return }
            PlaybackDiagnostics.note("automix begin \(context.outgoingTrackID)->\(context.incoming.id) "
                + "\(plan.kind.rawValue) at=\(Int(self.livePlaybackTime))")
            self.autoMixStatus.begin(incomingTitle: context.incoming.name)
        }
        autoMix.onTransitionProgress = { [weak self] progress in
            self?.autoMixStatus.update(progress: progress)
        }
        autoMix.onPlaybackHandoff = { [weak self] context in self?.adoptAutoMixTrack(context) }
        autoMix.onTransitionCompleted = { [weak self] context in
            guard let self else { return }
            PlaybackDiagnostics.note("automix done \(context.incoming.id)")
            self.autoMixStatus.end()
            self.releaseOutgoingResources()
        }
        autoMixSettingObservation = Publishers.CombineLatest4(
            SettingsManager.shared.$automixEnabled.removeDuplicates(),
            SettingsManager.shared.$gaplessPlaybackEnabled.removeDuplicates(),
            AutoMixPreferences.shared.$mode.removeDuplicates(),
            AutoMixPreferences.shared.$fixedDuration.removeDuplicates()
        )
        .dropFirst()
        .sink { [weak self] automixOn, gaplessOn, _, _ in
            self?.cancelAutoMixPreparation()
            if automixOn || gaplessOn {
                self?.prepareAutoMixIfNeeded()
            }
        }
    }

    /// The song the player would move to on its own, when a hand-over into it
    /// is possible: not a trial, a repeated song, the offline queue, personal
    /// FM (fetched on demand) or the end of a Qishui feed.
    private func autoMixTarget() -> Track? {
        guard !isTrial,
              playbackMode != .singleLoop,
              pendingPlaylistSwitch == nil,
              !isFMMode, !usesOfflineQueue, pendingQishuiScene == nil,
              sleepTimer.state != .endOfCurrentTrack else { return nil }
        if let next = playNextList.first { return next }
        guard !activeQueue.isEmpty, currentIndex >= 0 else { return nil }
        let index = currentIndex + 1
        if index < activeQueue.count { return activeQueue[index] }
        return playbackMode.legacyRepeatMode == .all && source.qishuiFeed == nil ? activeQueue.first : nil
    }

    private func prepareAutoMixIfNeeded() {
        guard let track = currentTrack, let url = currentAudioURL else { return }
        if SettingsManager.shared.lowPowerMode {
            cancelAutoMixPreparation()
            return
        }
        let automixOn = SettingsManager.shared.automixEnabled
        let gaplessOn = !automixOn && SettingsManager.shared.gaplessPlaybackEnabled
        let enabled = (automixOn || gaplessOn) && !isSwitchingAudioQuality && pendingSeek == nil
        let target = enabled ? autoMixTarget() : nil
        guard let target else {
            cancelAutoMixPreparation()
            return
        }
        autoMix.prepareIfNeeded(
            isEnabled: true,
            isPlaying: isPlaying && engine.state == .playing,
            repeatsCurrentSong: repeatMode == .one,
            outgoing: track,
            outgoingSource: PlaybackSource(url: url, format: url.pathExtension.isEmpty ? nil : url.pathExtension),
            outgoingSourceIsLocal: url.isFileURL,
            outgoingDuration: duration,
            outgoingProgress: livePlaybackTime,
            incoming: target,
            configuration: AutoMixPreferences.shared.configuration,
            gaplessOnly: gaplessOn)
    }

    /// Drops a preparation that has not started; a running hand-over goes on.
    private func cancelAutoMixPreparation() {
        guard !autoMixStatus.isActive else { return }
        autoMix?.cancelPreparation()
    }

    /// Stops AutoMix outright: a hard track change, a seek or a new load.
    private func cancelAutoMix() {
        autoMix?.cancel()
        autoMixStatus.end()
        releaseOutgoingResources()
    }

    private func releaseOutgoingResources() {
        guard let resources = outgoingResources else { return }
        outgoingResources = nil
        resources.streamCache?.cancel()
        if let lease = resources.cacheLease { releaseAudioCacheLease(lease) }
        if let lease = resources.offlineLease { Task { try? await OfflineStore.shared.release(lease) } }
    }

    /// The next song through the same chain as playback: a download, a
    /// cached copy good enough for the wanted tier, then the sources. A
    /// stream is mirrored into the song cache as an ordinary load is.
    private func resolveAutoMixSource(for track: Track) async throws -> AutoMixIncomingSource {
        let incoming = try await resolveAutoMixIncomingSource(for: track)
        incoming.spectrumChannel = AudioSpectrum.shared.makeDetachedChannel()
        return incoming
    }

    private func resolveAutoMixIncomingSource(for track: Track) async throws -> AutoMixIncomingSource {
        let settings = SettingsManager.shared
        let wanted = settings.preferredPlaybackQuality.rawValue
        let goal = QualityRace.Goal.current
        let filter = await downloadFilter(for: track, goal: goal)
        for candidateID in DownloadManager.shared.matchingOfflineTrackIDs(for: track) {
            if let lease = try? await OfflineStore.shared.acquire(
                accountScope: DownloadManager.scope, trackID: candidateID, preferredQuality: wanted,
                accepts: filter) {
                return AutoMixIncomingSource(
                    source: PlaybackSource(url: lease.url, format: lease.url.pathExtension),
                    isLocal: true,
                    servedQuality: AudioQualityCheck.localLevel(url: lease.url, reported: lease.descriptor.identity.quality),
                    durationMS: Int(lease.descriptor.duration * 1000),
                    offlineLease: lease)
            }
        }
        try Task.checkCancellation()
        if settings.enableAudioCache, let cached = await goodCachedCopy(of: track, goal: goal) {
            let lease = await AudioCache.shared.retain(cached)
            var name: String?
            if case .external(let source) = cached.metadata.source { name = source }
            return AutoMixIncomingSource(
                source: PlaybackSource(url: cached.fileURL, format: cached.fileURL.pathExtension),
                isLocal: true,
                servedQuality: AudioQualityCheck.localLevel(url: cached.fileURL, reported: cached.metadata.servedQuality),
                durationMS: nil,
                externalSourceName: name,
                externalQualityTitle: name == nil ? nil : cachedQualityTitle(cached, track: track),
                cacheLease: lease)
        }
        try Task.checkCancellation()
        let resolution = await PlaybackSourceResolver.resolve(track, purpose: .prefetch)
        try Task.checkCancellation()
        guard let url = resolution.url, !resolution.isTrial else { throw AutoMixPreparationError.itemFailed(nil) }
        let external = resolution.external
        let data = resolution.data
        let served = external?.quality?.rawValue ?? data?.resolvedAudioQuality?.rawValue ?? data?.level
        let remote = url.isFileURL ? url : NeteaseCDNHost.preferred(for: url)
        let quality = served.flatMap(AudioQuality.init(rawValue:))
        let incoming = AutoMixIncomingSource(
            source: PlaybackSource(
                url: remote, format: remote.pathExtension.isEmpty ? nil : remote.pathExtension,
                bufferDuration: !remote.isFileURL && [.lossless, .hires, .jyeffect, .sky, .jymaster].contains(quality)
                    ? 16 : 8),
            isLocal: remote.isFileURL,
            servedQuality: served,
            durationMS: external == nil ? data?.time : nil,
            externalSourceID: external?.id,
            externalSourceName: external?.displayName,
            externalQualityTitle: external?.title,
            externalBitrate: external?.bitrate)
        if !remote.isFileURL, settings.enableAudioCache, !ContentDecryption.isEncrypted(remote) {
            incoming.streamCache = await StreamingAudioCacheWriter.make(
                url: remote, track: track,
                requestedQuality: settings.alwaysHighestAudioQuality ? (served ?? wanted) : wanted,
                servedQuality: served,
                source: external.map { AudioCacheSource.external($0.displayName) } ?? .netease,
                servedBitrate: external?.bitrate,
                origin: AudioCacheOrigin(sourceID: external?.id, pin: external?.pin, bestFor: .current))
        }
        return incoming
    }

    /// Releases what an unused preparation held. Safe to call twice.
    private func discardAutoMixSource(_ incoming: AutoMixIncomingSource) {
        incoming.streamCache?.cancel()
        incoming.streamCache = nil
        incoming.spectrumChannel = nil
        if let lease = incoming.cacheLease { releaseAudioCacheLease(lease) }
        incoming.cacheLease = nil
        if let lease = incoming.offlineLease { Task { try? await OfflineStore.shared.release(lease) } }
        incoming.offlineLease = nil
    }

    /// Moves the queue onto `track` the way an automatic advance would,
    /// without loading anything. False when `track` is no longer next.
    private func advanceQueueForAutoMix(to track: Track) -> Bool {
        if let next = playNextList.first {
            guard next.id == track.id else { return false }
            playNextList.removeFirst()
            return true
        }
        guard !activeQueue.isEmpty, currentIndex >= 0 else { return false }
        let index = currentIndex + 1 < activeQueue.count ? currentIndex + 1 : (repeatMode == .all ? 0 : -1)
        guard index >= 0, activeQueue[index].id == track.id else { return false }
        currentIndex = index
        return true
    }

    /// The transition midpoint: the incoming deck now carries playback, and
    /// the player takes its song over — the same state `startPlaying` sets,
    /// without touching the engine.
    private func adoptAutoMixTrack(_ context: PreparedAutoMixContext) {
        let track = context.incoming
        let incoming = context.source
        guard context.outgoingTrackID == currentTrack?.id else { return }
        if !advanceQueueForAutoMix(to: track) {
            PlaybackDiagnostics.note("automix handoff \(track.id) is no longer next; adopting it anyway")
        }
        PlaybackDiagnostics.note("automix handoff \(context.outgoingTrackID)->\(track.id) "
            + "source=\(incoming.externalSourceID?.rawValue ?? "official") local=\(incoming.isLocal)")
        scrobbleIfNeeded(completed: !isManualGaplessPromote)

        releaseOutgoingResources()
        outgoingResources = (audioCacheLease, offlinePlaybackLease, streamCache)
        audioCacheLease = incoming.cacheLease
        offlinePlaybackLease = incoming.offlineLease
        streamCache = incoming.streamCache
        if let spectrumChannel = incoming.spectrumChannel {
            AudioSpectrum.shared.activate(spectrumChannel)
        }
        incoming.cacheLease = nil
        incoming.offlineLease = nil
        incoming.streamCache = nil
        incoming.spectrumChannel = nil

        trackResolution?.task.cancel()
        trackResolution = nil
        fmLoadID = nil
        qishuiFeedDrained = false
        PlatformCatalogStore.shared.restore(track)
        offlineScan?.cancel()
        offlineScan = nil
        offlineScanID = UUID()
        offlineIssue = nil
        currentWasAdvanced = true
        pendingAutoAdvance = false
        // Clear previous track's lyrics & cursor BEFORE publishing the incoming track.
        lyrics = nil
        resolvedLyricsSource = nil
        lyricsSourcesWithoutLyrics = []
        lyricsLoadFailed = false
        lyricsCursor.activeIndex = nil
        currentTrack = track
        playbackAccountID = AccountStore.shared.profile?.userId
        resolveGeneration += 1
        let generation = resolveGeneration
        engineInstallationID = UUID()
        pendingSeek = nil
        progress = engine.currentPlaybackTime ?? 0
        duration = incoming.durationMS.map { TimeInterval($0) / 1000 } ?? track.duration
        servedQishuiQualityOption = nil
        servedQuality = nil
        externalSource = incoming.externalSourceName
        externalQualityTitle = incoming.externalQualityTitle
        externalBitrate = incoming.externalBitrate
        servedQuality = incoming.servedQuality
        reportingBitrate = incoming.externalBitrate.map { $0 / 1000 }
        currentExternalSourceID = incoming.externalSourceID
        pinnedSource = nil
        attempts.reset()
        playbackFailure = nil
        itemRetryGeneration = nil
        isTrial = false
        for reporter in platformReporters { reporter.restart() }
        consecutiveFailures = 0
        currentAudioURL = incoming.source.url
        bindEngineCallbacks(track: track, generation: generation, installationID: engineInstallationID,
                            sourceID: incoming.externalSourceID,
                            remoteURL: incoming.source.url.isFileURL ? nil : incoming.source.url,
                            durationMS: incoming.durationMS)
        isBuffering = engine.state == .loading
        AudioStudioManager.shared.handleTrackChanged(
            trackKey: "\(track.provider.rawValue):\(track.id)",
            localFileURL: incoming.source.url.isFileURL ? incoming.source.url : nil
        )
        Task { await AccompanimentCoordinator.shared.handleTrackChanged(track) }
        NowPlayingManager.shared.updateMetadata(for: track, duration: duration)
        NowPlayingManager.shared.updateElapsed(progress, rate: Double(engine.rate))
        updateLyricsCursor(at: progress)
        lyricsCursor.seekRevision &+= 1
        if isPlaying { scrobbleStartIfNeeded() }
        ChorusLocatorService.shared.onAudioReady(track: track, duration: duration, resumeAt: 0, in: self)
        persistState()
        Task { await loadLyrics(for: track, generation: generation) }
        scheduleUpdatePrefetch()
    }

    // MARK: - Offline playback

    /// The signed-in account a quality switch started under.
    private var offlineAccountScope: String? { AccountStore.shared.offlineScope }
    private var usesOfflineQueue: Bool { networkState.isKnown && !networkState.connected }

    private func nextCandidates(limit: Int = .max) -> [PlaybackQueueCandidate] {
        PlaybackQueuePlan.next(queue: activeQueue, currentIndex: currentIndex, inserted: playNextList,
                               fm: fmUpcoming, isFM: isFMMode, repeatAll: repeatMode == .all && source.qishuiFeed == nil,
                               limit: limit)
    }

    /// Everything the prefetch window depends on. `@Published` fires before
    /// the value lands, so the update itself waits for the next turn.
    private func observePrefetchInputs() {
        let player: [AnyPublisher<Void, Never>] = [
            $queue.map { _ in }.eraseToAnyPublisher(), $shuffledQueue.map { _ in }.eraseToAnyPublisher(),
            $shuffleEnabled.map { _ in }.eraseToAnyPublisher(), $playNextList.map { _ in }.eraseToAnyPublisher(),
            $currentIndex.map { _ in }.eraseToAnyPublisher(), $currentTrack.map { _ in }.eraseToAnyPublisher(),
            $fmUpcoming.map { _ in }.eraseToAnyPublisher(), $isFMMode.map { _ in }.eraseToAnyPublisher(),
            $repeatMode.map { _ in }.eraseToAnyPublisher(), $isPlaying.map { _ in }.eraseToAnyPublisher(),
            $isBuffering.map { _ in }.eraseToAnyPublisher(),
        ]
        let environment: [AnyPublisher<Void, Never>] = [
            DownloadManager.shared.$network.map { _ in }.eraseToAnyPublisher(),
            DownloadManager.shared.$jobs.map { _ in }.eraseToAnyPublisher(),
            SettingsManager.shared.$enableAudioCache.map { _ in }.eraseToAnyPublisher(),
            SettingsManager.shared.$audioQuality.map { _ in }.eraseToAnyPublisher(),
            SettingsManager.shared.$alwaysHighestAudioQuality.map { _ in }.eraseToAnyPublisher(),
            SettingsManager.shared.$wifiPrefetchCount.map { _ in }.eraseToAnyPublisher(),
            SettingsManager.shared.$cellularPrefetchCount.map { _ in }.eraseToAnyPublisher(),
            SettingsManager.shared.$lowPowerMode.map { _ in }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).map { _ in }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(player + environment)
            .sink { [weak self] _ in self?.scheduleUpdatePrefetch() }
            .store(in: &prefetchObservations)
    }

    private func scheduleUpdatePrefetch() {
        guard !prefetchUpdateScheduled else { return }
        prefetchUpdateScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.prefetchUpdateScheduled = false
            self.updatePrefetch()
        }
    }

    /// Buffering holds the window rather than ending it: a seek or a song
    /// change buffers briefly, and ending the window there threw away the
    /// sources' answers (several scripts and platforms each) only to ask
    /// for the same songs again a moment later.
    private func updatePrefetch() {
        let prefetchCount = SettingsManager.shared.preferredPrefetchCount(expensiveNetwork: networkState.expensive)
        guard isPlaying, SettingsManager.shared.enableAudioCache,
              prefetchCount > 0,
              let current = currentTrack,
              QueuePrefetcher.permits(
                network: networkState,
                lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                allowsExpensive: networkState.expensive && SettingsManager.shared.cellularPrefetchCount > 0
              )
        else { cancelQishuiPrefetch(); queuePrefetcher.update(nil); return }
        if current.platformSong?.source == .qishui {
            queuePrefetcher.update(nil)
            cancelQishuiPrefetch()
            return
        }
        cancelQishuiPrefetch()
        guard !SettingsManager.shared.alwaysHighestAudioQuality else { queuePrefetcher.update(nil); return }
        let upcoming = PrefetchLimits(tracks: prefetchCount).window(nextCandidates(limit: prefetchCount).map(\.track))
        guard !upcoming.isEmpty else { queuePrefetcher.update(nil); return }
        let pending = Set(DownloadManager.shared.pendingJobs.map(\.track.id))
        queuePrefetcher.update(.init(currentTrackID: current.id, tracks: upcoming,
                                     quality: SettingsManager.shared.preferredPlaybackQuality.rawValue,
                                     pendingDownloadTrackIDs: pending,
                                     maxTracks: prefetchCount,
                                     allowsExpensiveNetwork: networkState.expensive && SettingsManager.shared.cellularPrefetchCount > 0),
                              held: isBuffering)
    }

    private func cancelQishuiPrefetch() {
        qishuiPrefetch?.task.cancel()
        qishuiPrefetch = nil
    }

    /// A downloaded copy of the track. Online it must match the chosen quality
    /// or better; offline, any quality will do.
    /// Which downloaded tiers are good enough for `goal`: one serving its
    /// tier, or one at least as good as the best the sources lately had
    /// (`BestOfferMemory`). Without a network every tier is.
    private func downloadFilter(for track: Track, goal: QualityRace.Goal) async -> (@Sendable (String) -> Bool)? {
        guard networkState.connected else { return nil }
        let floor = await BestOfferMemory.shared.floor(trackID: track.id, goal: goal)
        return { quality in
            goal.meetsTier(AudioQuality(rawValue: quality)) || floor.map { AudioCache.rank(quality) >= $0 } == true
        }
    }

    /// A downloaded copy of the song to play. With a `goal` and a network,
    /// only one good enough for it: one serving the goal's tier, or one at
    /// least as good as the best the sources lately had (`BestOfferMemory`).
    /// Otherwise any tier, the best first.
    private func acquireOfflineLease(for track: Track, generation: Int, reusing lease: OfflinePlaybackLease? = nil,
                                     goal: QualityRace.Goal? = nil,
                                     anyQuality: Bool = false) async -> OfflinePlaybackLease? {
        var lease = lease
        if lease == nil {
            var accepts: (@Sendable (String) -> Bool)?
            if !anyQuality, let goal { accepts = await downloadFilter(for: track, goal: goal) }
            let preferred = (goal?.wanted ?? SettingsManager.shared.preferredPlaybackQuality).rawValue
            for candidateID in DownloadManager.shared.matchingOfflineTrackIDs(for: track) {
                if let matched = try? await OfflineStore.shared.acquire(accountScope: DownloadManager.scope, trackID: candidateID,
                    preferredQuality: preferred, accepts: accepts) {
                    lease = matched
                    break
                }
            }
        }
        guard let lease else { return nil }
        guard generation == resolveGeneration else {
            try? await OfflineStore.shared.release(lease)
            return nil
        }
        return lease
    }

    private func playDeviceLocalFile(_ fileURL: URL, for track: Track, generation: Int,
                                     resumeAt: TimeInterval = 0) async {
        servedQishuiQualityOption = nil
        servedQuality = AudioQualityCheck.localLevel(url: fileURL, reported: nil)
        _ = await installResolvedAsset(AVURLAsset(url: fileURL), for: track, generation: generation,
                                       durationMS: track.durationMS, resumeAt: resumeAt)
    }

    private func playOfflineFile(_ lease: OfflinePlaybackLease, for track: Track, generation: Int,
                                 resumeAt: TimeInterval = 0) async {
        servedQishuiQualityOption = nil
        servedQuality = AudioQualityCheck.localLevel(url: lease.url, reported: lease.descriptor.identity.quality)
        externalSource = nil
        externalQualityTitle = nil
        externalBitrate = nil
        currentExternalSourceID = nil
        pinnedSource = nil
        _ = await installResolvedAsset(AVURLAsset(url: lease.url), for: track, generation: generation,
                                       durationMS: Int(lease.descriptor.duration * 1000),
                                       offlineLease: lease, resumeAt: resumeAt)
    }

    /// The stream died for lack of network. A download of the same song picks
    /// up where it stopped; otherwise the song is reported or skipped.
    private func handleConnectivityItemFailure(track: Track, generation: Int) {
        guard generation == resolveGeneration, currentTrack?.id == track.id else { return }
        let position = max(progress, livePlaybackTime)
        resolveGeneration += 1
        let recovery = resolveGeneration
        clearEngine()
        releaseCurrentPlaybackResources()
        Task {
            if let lease = await acquireOfflineLease(for: track, generation: recovery, anyQuality: true) {
                await playOfflineFile(lease, for: track, generation: recovery, resumeAt: position)
                return
            }
            guard recovery == resolveGeneration else { return }
            unavailableOffline(track, generation: recovery, autoAdvance: currentWasAdvanced && position < 0.5)
        }
    }

    private func releaseOfflineLease() {
        guard let lease = offlinePlaybackLease else { return }
        offlinePlaybackLease = nil
        Task { try? await OfflineStore.shared.release(lease) }
    }

    private func unavailableOffline(_ track: Track, generation: Int, autoAdvance: Bool? = nil) {
        guard generation == resolveGeneration else { return }
        if autoAdvance ?? currentWasAdvanced {
            advanceOffline(initialSkipped: 1, excludingFailedCurrent: true)
            return
        }
        clearEngine()
        releaseCurrentPlaybackResources()
        isPlaying = false
        isBuffering = false
        offlineIssue = .init(kind: .missingTrack, trackName: track.name)
        NowPlayingManager.shared.updateElapsed(progress, rate: 0)
    }

    func playNextAvailableOffline() {
        offlineIssue = nil
        advanceOffline()
    }

    /// Walks the upcoming list for the first song that is on this device.
    private func advanceOffline(initialSkipped: Int = 0, excludingFailedCurrent: Bool = false) {
        offlineScan?.cancel()
        let requestID = UUID()
        offlineScanID = requestID
        resolveGeneration += 1
        let generation = resolveGeneration
        var candidates = nextCandidates()
        if excludingFailedCurrent { candidates.removeAll { $0.origin == .queue(currentIndex) } }
        clearEngine()
        releaseCurrentPlaybackResources()
        isPlaying = false
        offlineScan = Task { [weak self] in
            guard let self, !Task.isCancelled, self.offlineScanID == requestID else { return }
            let selected = try? await OfflineQueueSelector.firstAvailable(candidates,
                quality: SettingsManager.shared.preferredPlaybackQuality.rawValue, store: .shared,
                isCached: { await self.isCachedForOffline($0) })
            guard !Task.isCancelled, self.offlineScanID == requestID, self.resolveGeneration == generation else {
                if let lease = selected?.lease { try? await OfflineStore.shared.release(lease) }
                return
            }
            self.offlineScan = nil
            guard let selected else {
                self.pendingAutoAdvance = false
                self.offlineIssue = .init(kind: .emptyQueue, trackName: nil)
                self.isBuffering = false
                NowPlayingManager.shared.updateElapsed(self.progress, rate: 0)
                return
            }
            // The queue may have been edited while the scan ran.
            guard self.stillHolds(selected.candidate) else {
                if let lease = selected.lease { try? await OfflineStore.shared.release(lease) }
                self.advanceOffline(initialSkipped: initialSkipped, excludingFailedCurrent: excludingFailedCurrent)
                return
            }
            switch selected.candidate.origin {
            case .inserted(let index): self.playNextList.removeSubrange(0...index)
            case .queue(let index):
                if !self.playNextList.isEmpty { self.playNextList.removeAll() }
                self.currentIndex = index
            case .fm(let index): self.fmUpcoming.removeSubrange(0...index)
            }
            let skipped = initialSkipped + selected.skipped
            self.pendingAutoAdvance = true
            self.startPlaying(selected.candidate.track, localLease: selected.lease)
            if skipped > 0 { ToastCenter.shared.show(String(localized: "已跳过 \(skipped) 首未下载歌曲")) }
        }
    }

    /// Whether the song cache can play the track without the network.
    private func isCachedForOffline(_ trackID: Int) async -> Bool {
        guard SettingsManager.shared.enableAudioCache else { return false }
        return (try? await AudioCache.shared.fallbackEntry(for: trackID)) != nil
    }

    private func stillHolds(_ candidate: PlaybackQueueCandidate) -> Bool {
        switch candidate.origin {
        case .inserted(let index): return playNextList.indices.contains(index) && playNextList[index].id == candidate.track.id
        case .queue(let index): return activeQueue.indices.contains(index) && activeQueue[index].id == candidate.track.id
        case .fm(let index): return fmUpcoming.indices.contains(index) && fmUpcoming[index].id == candidate.track.id
        }
    }

    // MARK: - Scrobble

    private func samplePlaybackReporting() {
        guard !isScrubbing, pendingSeek == nil else { return }
        samplePlaybackReporting(position: engine.currentPlaybackTime ?? progress,
            advancing: isPlaying && !isBuffering && engine.state == .playing)
    }


    private func samplePlaybackReporting(position: TimeInterval, advancing: Bool) {
        for reporter in platformReporters { reporter.sample(position: position, advancing: advancing) }
        cloudHistoryReporter.sample(position: position, advancing: advancing)
        localHistory.sample(position: position, advancing: advancing)
    }

    private func scrobbleStartIfNeeded() {
        guard let track = currentTrack else { return }
        localHistory.begin(track)
        if !isTrial { cloudHistoryReporter.begin(track) }
        let report = PlaybackReport(track: track, position: engine.currentPlaybackTime ?? progress,
                                    sourceID: source.sourceID > 0 ? source.sourceID : track.album.id,
                                    quality: servedQuality, bitrate: reportingBitrate)
        for reporter in platformReporters { reporter.begin(report) }
    }

    private func scrobbleIfNeeded(completed: Bool) {
        cloudHistoryReporter.finish()
        localHistory.finish()
        if source.qishuiFeed != nil { qishuiContinuation.record(currentTrack, position: progress) }
        let end = PlaybackEnd(position: engine.currentPlaybackTime ?? progress, progress: progress,
                              duration: duration, completed: completed)
        for reporter in platformReporters { reporter.finish(end) }
    }

    // MARK: - Shuffle helpers

    private func reshuffle(keeping first: Track) {
        shuffledQueue = PlaybackQueuePlan.reshuffledCycle(from: queue, keepingFirst: first)
    }

    // MARK: - Persistence

    private static let recentContextsLimit = 6

    private func recordRecent(_ context: PlayContext) {
        recentContexts.removeAll { $0 == context }
        recentContexts.insert(context, at: 0)
        if recentContexts.count > Self.recentContextsLimit {
            recentContexts.removeLast(recentContexts.count - Self.recentContextsLimit)
        }
        let sample = currentTrack ?? queue.first
        let fallbackAlbumCover: String? = {
            guard context.kind == .album else { return nil }
            if let current = currentTrack, current.album.id == context.id, current.album.picUrl?.isEmpty == false {
                return current.album.picUrl
            }
            return queue.first(where: { $0.album.id == context.id && $0.album.picUrl?.isEmpty == false })?.album.picUrl
        }()
        RecentCollectionHistory.shared.record(
            context: context,
            coverURL: fallbackAlbumCover,
            provider: PlatformCatalogStore.shared.provider(ofID: context.id) ?? sample?.provider
        )
    }

    /// Reloads a place from the recents list and starts playing it again.
    func play(context: PlayContext, isRecommendation: Bool? = nil) {
        // Personal FM is a stream, not a fixed list — restart it in place.
        guard context.kind != .fm else { return startFM() }
        Task {
            do {
                guard let resolved = try await resolve(context) else { return }
                play(tracks: resolved.tracks, source: resolved.source, context: context, isRecommendation: isRecommendation)
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    func resolve(_ context: PlayContext) async throws -> (tracks: [Track], source: PlaySource)? {
        try await OfflineContextResolver.resolve(context, offline: usesOfflineQueue) { try await resolveOnline(context) }
    }

    private func resolveOnline(_ context: PlayContext) async throws -> (tracks: [Track], source: PlaySource)? {
        switch context.kind {
        case .fm:
            return nil
        case .album:
            return (try await MusicLibrary.album(id: context.id).songs, .album(context.id))
        case .artist:
            return (try await MusicLibrary.artist(id: context.id).hotSongs, .artist(context.id))
        case .daily:
            return (try await MusicLibrary.dailyRecommendSongs(), .daily)
        case .cloud:
            let songs = try await MusicLibrary.cloudSongs().data?.compactMap(\.simpleSong) ?? []
            return (songs, .cloud)
        case .recents:
            await LocalPlaybackHistory.shared.load()
            let local = LocalPlaybackHistory.shared.tracks
            if !local.isEmpty { return (local, .none) }
            if MusicProviderContext.shared.current == .qishui {
                return (try await MusicLibrary.recentSongs().map(\.song), .none)
            }
            guard let uid = AccountStore.shared.profile?.userId else { return nil }
            return (try await MusicLibrary.playRecords(uid: uid, week: false).map(\.song), .none)
        case .heartbeat:
            // Regenerated from a fresh seed, the same way the Home card does it.
            guard let liked = AccountStore.shared.likedSongsPlaylist,
                  let seed = AccountStore.shared.likedTrackIDs.randomElement() else { return nil }
            let tracks = try await MusicLibrary.intelligenceList(songID: seed, playlistID: liked.id)
            return (tracks, .playlist(liked.id))
        case .playlist:
            let response = try await MusicLibrary.playlistDetail(id: context.id)
            if response.playlist.qishuiFeed != nil {
                return (response.playlist.tracks, response.playlist.playSource)
            }
            var tracks = response.playlist.tracks
            // /v6/playlist/detail only carries the first page of tracks.
            let remaining = response.playlist.trackIds.map(\.id).dropFirst(tracks.count)
            for chunk in stride(from: 0, to: remaining.count, by: 500)
                .map({ Array(remaining.dropFirst($0).prefix(500)) }) {
                guard let more = try? await MusicLibrary.songDetails(ids: chunk) else { break }
                tracks += more.songs
            }
            return (tracks, .playlist(context.id))
        }
    }

    var playbackSession: PlaybackSession? {
        guard let currentTrack else { return nil }
        return PlaybackSession(accountID: playbackAccountID, queue: queue, orderedQueue: activeQueue,
                               currentIndex: currentIndex, currentTrack: currentTrack, playNext: playNextList,
                               source: source, repeatMode: repeatMode.rawValue, shuffled: shuffleEnabled,
                               automaticOrder: false, isFM: isFMMode, progress: progress,
                               playbackMode: playbackMode.rawValue,
                               activePlaylistTitle: activePlaylist?.title,
                               activePlaylistID: activePlaylist?.id)
    }

    func resume(_ session: PlaybackSession) throws {
        let accountID = AccountStore.shared.authenticatedAccountID
        try session.validateAccess(accountID: accountID)
        scrobbleIfNeeded(completed: false)
        pause()
        applyPlaybackSession(session)
        startPlaying(session.currentTrack, resumeAt: session.progress)
    }

    private func applyPlaybackSession(_ session: PlaybackSession) {
        // Older Mac builds could reorder the queue for AutoMix; keep that order as listed.
        queue = session.automaticOrder ? session.orderedQueue : session.queue
        shuffledQueue = session.shuffled ? session.orderedQueue : []
        shuffleEnabled = session.shuffled
        currentIndex = session.currentIndex
        currentTrack = session.currentTrack
        playbackAccountID = session.accountID
        playNextList = session.playNext
        qishuiContinuation.reset()
        qishuiFeedDrained = false
        source = PlatformCatalogStore.shared.restoredPlaySource(session.source)
        if let mode = RepeatMode(rawValue: session.repeatMode) { repeatMode = mode }
        if let pm = PlaybackMode.fromPersisted(session.playbackMode) {
            playbackMode = pm
            repeatMode = pm.legacyRepeatMode
            shuffleEnabled = pm.usesShuffledOrder
            UserDefaults.standard.set(pm.rawValue, forKey: "player.playbackMode")
        } else {
            let migrated = PlaybackMode(migratingRepeat: repeatMode, shuffled: session.shuffled, isFM: session.isFM)
            playbackMode = migrated
        }
        if let title = session.activePlaylistTitle, !title.isEmpty, activePlaylist == nil {
            activePlaylist = ActivePlaylistDescriptor(
                id: session.activePlaylistID ?? "restored:\(title)",
                kind: playbackMode == .roaming ? .roaming : .other,
                title: title,
                trackCount: session.queue.count
            )
        }
        isFMMode = session.isFM
        fmUpcoming = []
        progress = session.progress
        duration = session.currentTrack.duration
        for reporter in platformReporters { reporter.skipCurrent() }
    }

    func checkpointPlayback() { samplePlaybackReporting(); localHistory.checkpoint(); persistState() }

    func finishPlaybackReporting() async {
        pause()
        for reporter in platformReporters { reporter.flush(position: engine.currentPlaybackTime ?? progress) }
        for reporter in platformReporters { await reporter.waitForPendingSubmissions(timeout: 3) }
    }

    func suspendForAccountChange() {
        cloudHistoryReporter.finish()
        localHistory.finish()
        resolveGeneration += 1
        trackResolution?.task.cancel()
        trackResolution = nil
        cancelQishuiPrefetch()
        for reporter in platformReporters { reporter.skipCurrent() }
        pause()
        clearEngine()
        releaseCurrentPlaybackResources()
    }

    func resetForMusicAccountChange() {
        suspendForAccountChange()
        qishuiContinuation.reset()
        qishuiFeedDrained = false
        queue = []; shuffledQueue = []; playNextList = []
        currentTrack = nil; currentIndex = -1
        recentContexts = []; source = .none; fmUpcoming = []
        progress = 0; duration = 0
        isPlaying = false; isBuffering = false; isFMMode = false
        showNowPlaying = false
        audioQualityBadgeState = nil
        lyricsLoad?.task.cancel(); lyricsLoad = nil
        lyricsRequestID = UUID(); lyrics = nil
        lyricsSourcesWithoutLyrics = []
        lyricsSourceLoading = false
        persistState()
        NowPlayingManager.shared.clear()
    }

    private func persistState() {
        lastPlaybackCheckpoint = .now
        let state = PlaybackState(session: playbackSession, recentContexts: recentContexts, audioQualityBadge: audioQualityBadgeState)
        PlaybackStateStorage.save(state, to: Self.stateFileURL)
    }

    private func restoreState() {
        guard let data = try? Data(contentsOf: Self.stateFileURL),
              let state = try? JSONDecoder().decode(PlaybackState.self, from: data)
        else { return }
        // Recents outlive the queue: restore them before bailing out on an
        // empty queue, or the next played track persists an empty list over
        // them and the Dock menu loses its history for good.
        recentContexts = Array((state.recentContexts ?? []).prefix(Self.recentContextsLimit))
        if let session = state.session {
            do {
                try session.validate()
                applyPlaybackSession(session)
                audioQualityBadgeState = state.audioQualityBadge
                NowPlayingManager.shared.updateMetadata(for: session.currentTrack, duration: duration)
                let savedQueue = session.queue
                Task { @MainActor in
                    await PlatformCatalogStore.shared.prepareCatalog()
                    savedQueue.forEach { PlatformCatalogStore.shared.restore($0) }
                    self.scheduleAutoPlayOnLaunchIfNeeded()
                }
            } catch { ToastCenter.shared.show(error.localizedDescription) }
            return
        }
        guard MusicProviderContext.shared.current == .netease, let legacy = state.legacy, !legacy.queue.isEmpty else { return }
        queue = legacy.queue
        shuffleEnabled = legacy.shuffle
        if shuffleEnabled {
            shuffledQueue = queue.shuffled()
        }
        if let id = legacy.currentID,
           let idx = activeQueue.firstIndex(where: { $0.id == id }) {
            currentIndex = idx
            currentTrack = activeQueue[idx]
            duration = activeQueue[idx].duration
            NowPlayingManager.shared.updateMetadata(for: activeQueue[idx], duration: duration)
            scheduleAutoPlayOnLaunchIfNeeded()
        }
    }

    // MARK: - External MV Original Audio & Launch Auto-Play

    /// Hands audio output & playback clock over to the active Music Video's original audio track
    /// while keeping Now Playing controls, scrubber, lyrics, and lock-screen metadata unified.
    func attachExternalMVTransport(_ transport: any ExternalMVPlaybackTransport) {
        resolveGeneration += 1
        if let resolution = trackResolution {
            resolution.task.cancel()
            trackResolution = nil
        }
        cancelAutoMix()
        engine.pause()
        externalMVTransport = transport
        isUsingExternalMVAudio = true
        transport.setVolume(volume)
        #if os(iOS)
        ensureAudioSessionActiveForPlayback()
        #endif
    }

    /// Releases the MV original audio track and optionally resumes normal song audio from `time`.
    func detachExternalMVTransport(resumeAudio: Bool, seekTo time: TimeInterval? = nil) {
        guard externalMVTransport != nil || isUsingExternalMVAudio else { return }
        let oldTransport = externalMVTransport
        externalMVTransport = nil
        isUsingExternalMVAudio = false
        oldTransport?.muteExternalAudioImmediately()
        if let time, time.isFinite, time >= 0 {
            let clamped = duration > 0 ? min(time, duration) : time
            progress = clamped
            updateLyricsCursor(at: clamped)
            lyricsCursor.seekRevision &+= 1
        }
        if resumeAudio, currentTrack != nil {
            if engine.hasCurrentItem {
                #if os(iOS)
                ensureAudioSessionActiveForPlayback()
                #endif
                engine.seek(to: progress)
                engine.play()
                isPlaying = true
                NowPlayingManager.shared.updateElapsed(progress, rate: Double(AudioStudioManager.shared.tuning.effectivePlaybackRate))
            } else {
                resumePlaybackReliably(reason: "mv-audio-handoff")
            }
        }
    }

    /// Receives live clock ticks from the active MV original audio track so scrubber & lyrics track 1:1.
    func updateExternalMVClock(time: TimeInterval, duration mvDuration: TimeInterval?, isPlaying mvPlaying: Bool, rate: Double) {
        guard externalMVTransport != nil else { return }
        if time.isFinite && time >= 0 {
            progress = time
        }
        if duration <= 0, let mvDuration, mvDuration.isFinite, mvDuration > 1 {
            duration = mvDuration
        }
        if isPlaying != mvPlaying {
            isPlaying = mvPlaying
        }
        updateLyricsCursor(at: progress)
        NowPlayingManager.shared.updateElapsed(progress, rate: mvPlaying ? rate : 0)
    }

    func advanceFromExternalMVEnd() {
        guard externalMVTransport != nil else { return }
        if sleepTimer.consumeEndOfCurrentTrack() {
            pause()
            return
        }
        advanceToNext(userInitiated: false)
    }

    /// Pure decision helper so launch auto-play policy can be unit-tested cleanly.
    nonisolated static func shouldAutoPlayOnLaunch(
        enhancedFeaturesEnabled: Bool,
        autoPlayOnLaunchEnabled: Bool,
        hasRestoredTrack: Bool,
        alreadyPlaying: Bool,
        isRunningTests: Bool,
        voiceMicOrInterrupted: Bool
    ) -> Bool {
        enhancedFeaturesEnabled
            && autoPlayOnLaunchEnabled
            && hasRestoredTrack
            && !alreadyPlaying
            && !isRunningTests
            && !voiceMicOrInterrupted
    }

    private func scheduleAutoPlayOnLaunchIfNeeded() {
        guard !hasTriggeredLaunchAutoPlay else { return }
        hasTriggeredLaunchAutoPlay = true
        scheduleAutomaticResume(returning: false)
    }

    func scheduleAutomaticResume(returning: Bool) {
        if returning && !HostFeature.resumeOnReturn.enabled() { return }
        guard let expectedTrack = currentTrack?.id, !isBuffering, !showsPlaybackLoading else { return }
        let runningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard Self.shouldAutoPlayOnLaunch(
            enhancedFeaturesEnabled: SettingsManager.shared.enhancedFeaturesEnabled,
            autoPlayOnLaunchEnabled: SettingsManager.shared.autoPlayOnLaunchEnabled,
            hasRestoredTrack: currentTrack != nil,
            alreadyPlaying: isPlaying,
            isRunningTests: runningTests,
            voiceMicOrInterrupted: false
        ) else { return }

        launchAutoPlayTask?.cancel()
        launchAutoPlayTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            #if os(iOS)
            guard !returning || (HostFeature.resumeOnReturn.enabled() && UIApplication.shared.applicationState == .active) else { return }
            let session = AVAudioSession.sharedInstance()
            let blocked = self.isAudioSessionInterrupted
                || session.secondaryAudioShouldBeSilencedHint
                || Self.isIOSRouteUsingVoiceMicrophone()
            #else
            let blocked = false
            #endif
            guard Self.shouldAutoPlayOnLaunch(
                enhancedFeaturesEnabled: SettingsManager.shared.enhancedFeaturesEnabled,
                autoPlayOnLaunchEnabled: SettingsManager.shared.autoPlayOnLaunchEnabled,
                hasRestoredTrack: self.currentTrack?.id == expectedTrack,
                alreadyPlaying: self.isPlaying || self.showsPlaybackLoading || self.isBuffering,
                isRunningTests: runningTests,
                voiceMicOrInterrupted: blocked
            ) else { return }
            RunLog.info(.playback, "启动自动续播触发：\(self.currentTrack.map(PlaybackDiagnostics.name) ?? "") at=\(Int(self.progress))s")
            self.resumePlaybackReliably(reason: "launch-auto-play")
            // Single verification retry if the first auto-play attempt silently failed to start
            // (prevents CodaTweak v1.36's stuck-autoplay edge case).
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            #if os(iOS)
            guard UIApplication.shared.applicationState == .active else { return }
            #endif
            guard SettingsManager.shared.enhancedFeaturesEnabled,
                  SettingsManager.shared.autoPlayOnLaunchEnabled,
                  self.currentTrack?.id == expectedTrack,
                  !self.isPlaying, !self.isBuffering else { return }
            RunLog.info(.playback, "启动自动续播校验重试：\(self.currentTrack.map(PlaybackDiagnostics.name) ?? "")")
            self.resumePlaybackReliably(reason: "launch-auto-play-retry")
        }
    }

    private static var stateFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Coda", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("player-state.json")
    }
}

import os
private let zzLog = Logger(subsystem: "wow.caicai.coda.zz", category: "seek")
func zzTrace(_ m: String) { zzLog.notice("ZZ \(m, privacy: .public)") }

#if os(iOS)
/// Holds the app awake in the background while playback is wanted but no
/// song is producing sound: between songs the engine is torn down while the
/// next source resolves and opens, and iOS suspends an app whose audio has
/// stopped for a few seconds — freezing the very requests that would bring
/// the sound back. A looping, muted, silent clip keeps the session playing
/// until real audio starts. It must start before the app is suspended, so the
/// player starts it the moment the gap opens.
@MainActor
final class BackgroundPlaybackKeepAlive {
    /// Long enough for every source to time out more than once; past this the
    /// stall watchdog has already recovered or stopped playback.
    private static let limit: Duration = .seconds(240)
    private var player: AVAudioPlayer?
    private var startedAt: ContinuousClock.Instant?

    var isActive: Bool { player?.isPlaying == true }

    func update(needed: Bool) {
        guard needed else { stop(); return }
        if let startedAt {
            if startedAt.duration(to: .now) > Self.limit { stop(keepsExpiry: true) }
            return
        }
        start()
    }

    private func start() {
        if player == nil {
            player = try? AVAudioPlayer(data: Self.silence)
            player?.numberOfLoops = -1
            player?.volume = 0
        }
        startedAt = .now
        if player?.play() == true {
            PlaybackDiagnostics.note("keep-alive on")
        } else {
            PlaybackDiagnostics.note("keep-alive failed to start")
        }
    }

    /// - Parameter keepsExpiry: an expired keep-alive stays off until the gap
    ///   closes, so it is not restarted on the next tick.
    private func stop(keepsExpiry: Bool = false) {
        if player?.isPlaying == true {
            player?.stop()
            PlaybackDiagnostics.note(keepsExpiry ? "keep-alive expired" : "keep-alive off")
        }
        if !keepsExpiry { startedAt = nil }
    }

    /// Half a second of 8 kHz, 16-bit mono silence as a WAV file.
    private static let silence: Data = {
        let sampleRate: UInt32 = 8000
        let samples = Data(count: Int(sampleRate / 2) * 2)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + samples.count))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(sampleRate); append(sampleRate * 2); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(samples.count))
        data.append(samples)
        return data
    }()
}
#endif
