import Combine
import Foundation
import MediaPlayer
#if os(iOS)
import AVFoundation
import os.log
import UIKit
#endif

/// System Now Playing integration: media keys, Control Center, lock-screen metadata,
/// Dynamic Island, and car Bluetooth AVRCP synchronized lyrics with latency pre-compensation.
@MainActor
final class NowPlayingManager {
    static let shared = NowPlayingManager()

    private weak var player: PlayerService?
    private var artworkTask: Task<Void, Never>?
    private var playbackStateCancellables: Set<AnyCancellable> = []
    private var info: [String: Any] = [:]

    private var baseTrackKey: String?
    private var representedTrack: Track?
    private var baseTrackTitle: String = ""
    private var baseTrackArtist: String = ""
    private var baseTrackAlbum: String = ""
    private var lastLyricPushUptime: TimeInterval = 0
    private var pendingLyricTask: Task<Void, Never>?
    private var liveLyricBoundaryTask: Task<Void, Never>?
    private var residualClearTask: Task<Void, Never>?
    private static let minDebounceInterval: TimeInterval = 0.08

    // Tracks last pushed playback clock anchor to avoid redundant XPC refreshes
    // that make Dynamic Island flash on older iOS versions.
    private var lastElapsedPushUptime: TimeInterval = 0
    private var lastElapsedPushValue: TimeInterval = -1
    private var lastElapsedPushRate: Double = -1

    #if os(iOS)
    private var baseArtworkImage: UIImage?
    private var appliedArtworkTrackKey: String?
    private var renderedArtworkLyricKey: String?
    private var coverRenderTask: Task<Void, Never>?

    // 1:1 Heartbeat iOS 26 Lock Screen Full-Screen Cover pipeline state
    private var artworkData: Data?
    private var lockScreenArtworkTask: Task<Void, Never>?
    private var pendingSquareArtwork: MPMediaItemArtwork?
    private var pendingSquareTrackKey: String?
    private var prewarmTask: Task<Void, Never>?
    private var lockScreenArtworkRequestID: UUID?
    private var lockScreenArtworkRequest: LockScreenArtworkRequest?
    private var squareLockScreenArtworkRequest: LockScreenArtworkRequest?
    private var preparedLockScreenArtwork: Any?
    private var preparedSquareLockScreenArtwork: Any?
    private var preparedLockScreenArtworkTrackKey: String?
    private var prewarmedArtwork: [String: (data: Data, preview: UIImage, useFaceFraming: Bool)] = [:]
    private var prewarmedArtworkOrder: [String] = []
    private var lockScreenArtworkStopped = false
    private var motionArtworkTask: Task<Void, Never>?
    private var publishedMotionTrackKey: String?
    private static let lockScreenArtworkLogger = Logger(
        subsystem: "wow.caicai.coda",
        category: "LockScreenArtwork"
    )
    #endif

    private init() {}

    struct CarBluetoothDisplayFields: Equatable {
        let title: String
        let artist: String
        let album: String
    }

    struct LiveLyricContext: Equatable, Sendable {
        let previous: String?
        let current: String
        let next: String?
        let lineIndex: Int
    }

    enum LockScreenArtworkSource: Equatable, Sendable {
        case disabled
        case motionVideo
        case staticFullScreen
    }

    /// Chooses whether iOS 26+ Lock Screen fullscreen artwork should publish a real moving
    /// Apple Music motion cover video (`motionVideo`) or a Vision-framed static 3:4 still (`staticFullScreen`).
    nonisolated static func resolvedLockScreenArtworkSource(
        hasMotionVideo: Bool,
        motionCoverEnabled: Bool,
        lockScreenFullScreenEnabled: Bool,
        lowPowerMode: Bool
    ) -> LockScreenArtworkSource {
        guard lockScreenFullScreenEnabled, !lowPowerMode else { return .disabled }
        if hasMotionVideo && motionCoverEnabled {
            return .motionVideo
        }
        return .staticFullScreen
    }

    /// Determines whether toggling Lock Screen artwork preference or motion cover should
    /// immediately reload artwork (intentionally independent of `lockScreenArtworkStopped`
    /// so toggling while paused still refreshes the Lock Screen immediately).
    nonisolated static func shouldLoadLockScreenArtworkOnPreferenceChange(
        enabled: Bool,
        lowPowerMode: Bool,
        hasTrack: Bool
    ) -> Bool {
        enabled && !lowPowerMode && hasTrack
    }

    // MARK: - Sync & Latency Compensation Math (Tested in AudioStudioSignalTests)

    nonisolated static func carAdvance(manual: Double?, outputLatency: Double) -> Double {
        if let manual, manual.isFinite { return min(5.0, max(-2.0, manual)) }
        // AVRCP provides no ACK when a car head unit repaints a title.
        // Pre-compensate ~0.75s head-unit display lag minus already-delayed audio output latency.
        let latency = outputLatency.isFinite ? max(0, outputLatency) : 0
        return max(0, 0.75 - min(0.75, latency))
    }

    nonisolated static func lockScreenAdvance(manual: Double?) -> Double {
        if let manual, manual.isFinite { return min(3.0, max(-2.0, manual)) }
        // Compensate SpringBoard XPC + Dynamic Island paint latency.
        return 0.18
    }

    nonisolated static func carLine(at time: Double, lines: [TimedLyricLine]) -> Int? {
        guard time.isFinite, !lines.isEmpty else { return nil }
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    nonisolated static func resolvedCarBluetoothDisplay(
        baseTitle: String,
        baseArtist: String,
        baseAlbum: String,
        lyricLine: String?,
        enabled: Bool,
        isBluetoothOrCar: Bool,
        isPlaying: Bool,
        mode: CarBluetoothLyricsMode
    ) -> CarBluetoothDisplayFields {
        resolvedLiveLyricsDisplay(
            baseTitle: baseTitle,
            baseArtist: baseArtist,
            baseAlbum: baseAlbum,
            lyricLine: lyricLine,
            lockScreenEnabled: false,
            lockScreenMode: .artist,
            carBluetoothEnabled: enabled,
            carBluetoothMode: mode,
            isBluetoothOrCar: isBluetoothOrCar,
            isPlaying: isPlaying
        )
    }

    nonisolated static func resolvedLiveLyricsDisplay(
        baseTitle: String,
        baseArtist: String,
        baseAlbum: String,
        lyricLine: String?,
        lockScreenEnabled: Bool,
        lockScreenMode: CarBluetoothLyricsMode,
        carBluetoothEnabled: Bool,
        carBluetoothMode: CarBluetoothLyricsMode,
        isBluetoothOrCar: Bool,
        isPlaying: Bool,
        isCarPlay: Bool = false,
        carPlayLyricsEnabled: Bool = false
    ) -> CarBluetoothDisplayFields {
        let safeArtist = baseArtist.isEmpty ? "Coda" : baseArtist
        let activeMode: CarBluetoothLyricsMode?
        if isBluetoothOrCar {
            // HARD GATE: When a Bluetooth / car audio output is active, NEVER fall back
            // to `lockScreenEnabled` when Bluetooth lyrics are turned OFF. iOS sends the
            // same MPNowPlayingInfoCenter fields over AVRCP, so falling back leaks lyrics
            // onto the car head unit even after the user disabled Bluetooth lyrics.
            activeMode = carBluetoothEnabled ? carBluetoothMode : nil
        } else if isCarPlay {
            activeMode = carPlayLyricsEnabled ? carBluetoothMode : nil
        } else if lockScreenEnabled {
            activeMode = lockScreenMode
        } else {
            activeMode = nil
        }

        guard let activeMode, isPlaying else {
            return CarBluetoothDisplayFields(title: baseTitle, artist: safeArtist, album: baseAlbum)
        }
        let cleaned = (lyricLine ?? "")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return CarBluetoothDisplayFields(title: baseTitle, artist: safeArtist, album: baseAlbum)
        }
        switch activeMode {
        case .title:
            let combinedArtist = baseTitle.isEmpty ? safeArtist : "\(baseTitle) - \(safeArtist)"
            return CarBluetoothDisplayFields(title: cleaned, artist: combinedArtist, album: baseAlbum)
        case .artist:
            return CarBluetoothDisplayFields(title: baseTitle, artist: cleaned, album: baseAlbum.isEmpty ? safeArtist : baseAlbum)
        }
    }

    /// Pure decision helper verifying whether live metadata lyric boundary scheduling should run
    /// on the current route (prevents unnecessary background wakeups when Bluetooth lyrics are OFF).
    nonisolated static func shouldScheduleMetadataLyricBoundary(
        enhancedFeaturesEnabled: Bool,
        isPlaying: Bool,
        isBluetoothRoute: Bool,
        bluetoothDeviceLyricsEnabled: Bool,
        isCarPlay: Bool,
        carPlayLyricsEnabled: Bool,
        lockScreenLyricsEnabled: Bool,
        lockScreenCoverLyricsEnabled: Bool,
        lowPowerMode: Bool
    ) -> Bool {
        guard enhancedFeaturesEnabled, isPlaying else { return false }
        let needsTextMetadata: Bool
        if isBluetoothRoute {
            needsTextMetadata = bluetoothDeviceLyricsEnabled
        } else if isCarPlay {
            needsTextMetadata = carPlayLyricsEnabled
        } else {
            needsTextMetadata = lockScreenLyricsEnabled
        }
        let needsCover = lockScreenCoverLyricsEnabled && !lowPowerMode
        return needsTextMetadata || needsCover
    }

    /// Pure decision helper determining whether switching or connecting on a Bluetooth route with
    /// Bluetooth lyrics OFF must immediately flush clean base metadata (bypassing debounce) to
    /// clear any residual lyric text cached by a car head unit's AVRCP parser.
    nonisolated static func shouldForceClearResidualBluetoothLyrics(
        isBluetoothRoute: Bool,
        bluetoothDeviceLyricsEnabled: Bool,
        forceRepublish: Bool,
        currentPublishedTitle: String,
        currentPublishedArtist: String,
        baseTitle: String,
        baseArtist: String
    ) -> Bool {
        guard isBluetoothRoute && !bluetoothDeviceLyricsEnabled else { return false }
        if forceRepublish { return true }
        let safeArtist = baseArtist.isEmpty ? "Coda" : baseArtist
        return currentPublishedTitle != baseTitle || currentPublishedArtist != safeArtist
    }

    nonisolated static func shouldPushElapsedUpdate(
        elapsed: TimeInterval,
        rate: Double,
        lastElapsed: TimeInterval,
        lastRate: Double,
        secondsSinceLastPush: TimeInterval,
        force: Bool = false
    ) -> Bool {
        if force || lastRate < 0 || abs(rate - lastRate) > 0.001 {
            return true
        }
        if rate <= 0 {
            return abs(elapsed - lastElapsed) >= 0.5
        }
        let predicted = lastElapsed + max(0, secondsSinceLastPush) * lastRate
        return abs(elapsed - predicted) >= 2.0
    }

    nonisolated static func resolvedLockScreenPlaybackState(
        isPlayingIntent: Bool,
        rate: Double
    ) -> MPNowPlayingPlaybackState {
        (isPlayingIntent || rate > 0) ? .playing : .paused
    }

    nonisolated static func shouldStopLockScreenArtwork(
        isPlayingIntent: Bool,
        rate: Double
    ) -> Bool {
        !isPlayingIntent && rate <= 0
    }

    nonisolated static func effectiveLyricDebounceInterval(
        hasFullScreenAnimatedArtwork: Bool,
        isBluetoothOrCar: Bool
    ) -> TimeInterval {
        (hasFullScreenAnimatedArtwork && !isBluetoothOrCar) ? 0.85 : minDebounceInterval
    }

    // MARK: - Attachment & Remote Commands

    private var isAttached = false

    func attach(to player: PlayerService) {
        self.player = player
        #if os(iOS)
        UIApplication.shared.beginReceivingRemoteControlEvents()
        #endif
        let center = MPRemoteCommandCenter.shared()

        bindPlayerObservers(player: player, center: center)

        if isAttached {
            reassertRemoteCommands()
            return
        }
        isAttached = true

        configureRemoteCommandAvailability(center)

        center.playCommand.addTarget { [weak player] _ in
            PlaybackDiagnostics.note("remote play playing=\(player?.isPlaying == true)")
            guard let player, player.hasCurrentTrack else { return .noActionableNowPlayingItem }
            #if os(iOS)
            player.beginRemoteCommandBackgroundGuard(reason: "remote-play")
            #endif
            if !player.isPlaying { player.resumePlaybackReliably(reason: "remote-play") }
            return .success
        }
        center.pauseCommand.addTarget { [weak player] _ in
            PlaybackDiagnostics.note("remote pause playing=\(player?.isPlaying == true)")
            guard let player, player.hasCurrentTrack else { return .noActionableNowPlayingItem }
            if player.isPlaying { player.pauseFromRemoteCommand() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak player] _ in
            PlaybackDiagnostics.note("remote togglePlayPause playing=\(player?.isPlaying == true)")
            guard let player, player.hasCurrentTrack else { return .noActionableNowPlayingItem }
            #if os(iOS)
            player.beginRemoteCommandBackgroundGuard(reason: "remote-toggle")
            #endif
            if player.isPlaying {
                player.pauseFromRemoteCommand()
            } else {
                player.resumePlaybackReliably(reason: "remote-toggle")
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak player] _ in
            guard let player, player.hasCurrentTrack else { return .noActionableNowPlayingItem }
            #if os(iOS)
            player.beginRemoteCommandBackgroundGuard(reason: "remote-next")
            #endif
            player.next()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak player] _ in
            guard let player, player.hasCurrentTrack else { return .noActionableNowPlayingItem }
            #if os(iOS)
            player.beginRemoteCommandBackgroundGuard(reason: "remote-previous")
            #endif
            player.previous()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak player] event in
            guard let player, player.hasCurrentTrack else { return .noActionableNowPlayingItem }
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            #if os(iOS)
            player.beginRemoteCommandBackgroundGuard(reason: "remote-seek")
            #endif
            player.seek(to: event.positionTime)
            return .success
        }

        center.likeCommand.localizedTitle = String(localized: "喜欢")
        center.likeCommand.localizedShortTitle = String(localized: "喜欢")
        center.likeCommand.addTarget { [weak player] _ in
            guard let track = player?.currentTrack else { return .noActionableNowPlayingItem }
            Task { @MainActor in
                await AccountStore.shared.toggleLike(trackID: track.id)
                NowPlayingManager.shared.refreshLikeState()
            }
            return .success
        }

        updateBookmarkModeCommandTitle(for: player.playbackMode)
        center.bookmarkCommand.addTarget { [weak player] _ in
            guard let player else { return .noActionableNowPlayingItem }
            Task { @MainActor in
                player.cyclePlaybackModeForExternalControl()
                NowPlayingManager.shared.updateBookmarkModeCommandTitle(for: player.playbackMode)
            }
            return .success
        }

        center.changeShuffleModeCommand.addTarget { [weak player] event in
            guard let player,
                  let event = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            let wantOn = event.shuffleType != .off
            player.applyExternalShuffle(wantOn)
            return .success
        }
        center.changeRepeatModeCommand.addTarget { [weak player] event in
            guard let player,
                  let event = event as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            let target: RepeatMode? = switch event.repeatType {
            case .off: .off
            case .one: .one
            case .all: .all
            default: nil
            }
            if let target { player.applyExternalRepeat(target) }
            return .success
        }
    }

    private func bindPlayerObservers(player: PlayerService, center: MPRemoteCommandCenter) {
        playbackStateCancellables.removeAll()
        player.$playbackMode
            .removeDuplicates()
            .sink { [weak self] mode in
                self?.updateBookmarkModeCommandTitle(for: mode)
                switch mode {
                case .shuffle:
                    center.changeShuffleModeCommand.currentShuffleType = .items
                    center.changeRepeatModeCommand.currentRepeatType = .all
                case .singleLoop:
                    center.changeShuffleModeCommand.currentShuffleType = .off
                    center.changeRepeatModeCommand.currentRepeatType = .one
                case .listLoop:
                    center.changeShuffleModeCommand.currentShuffleType = .off
                    center.changeRepeatModeCommand.currentRepeatType = .all
                case .sequential, .roaming:
                    center.changeShuffleModeCommand.currentShuffleType = .off
                    center.changeRepeatModeCommand.currentRepeatType = .off
                }
            }
            .store(in: &playbackStateCancellables)

        AccountStore.shared.$likedTrackIDs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshLikeState()
            }
            .store(in: &playbackStateCancellables)

        player.lyricsCursor.$seekRevision
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshBluetoothLyricsState(immediate: true)
            }
            .store(in: &playbackStateCancellables)

        player.$lyrics
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshBluetoothLyricsState(immediate: true)
            }
            .store(in: &playbackStateCancellables)

        player.$isPlaying
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshBluetoothLyricsState(immediate: true)
            }
            .store(in: &playbackStateCancellables)

        BluetoothAudioMonitor.shared.$isBluetoothConnected
            .combineLatest(
                BluetoothAudioMonitor.shared.$isCarAudioConnected,
                BluetoothAudioMonitor.shared.$currentConnectionSessionID
            )
            .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] bt, car, _ in
                let onBluetooth = bt || car
                let forceClear = onBluetooth && !SettingsManager.shared.bluetoothDeviceLyricsEnabled
                self?.refreshBluetoothLyricsState(immediate: true, forceRepublish: forceClear)
            }
            .store(in: &playbackStateCancellables)

        SettingsManager.shared.$lowPowerMode
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshBluetoothLyricsState(immediate: true)
            }
            .store(in: &playbackStateCancellables)

        #if os(iOS)
        CarPlayConnector.shared.$isConnected
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshBluetoothLyricsState(immediate: true)
            }
            .store(in: &playbackStateCancellables)
        #endif
    }

    func refreshLikeState() {
        guard let track = player?.currentTrack else {
            MPRemoteCommandCenter.shared().likeCommand.isActive = false
            return
        }
        MPRemoteCommandCenter.shared().likeCommand.isActive = AccountStore.shared.isLiked(track.id)
    }

    func updateBookmarkModeCommandTitle(for mode: PlaybackMode) {
        let bookmark = MPRemoteCommandCenter.shared().bookmarkCommand
        bookmark.localizedTitle = "切换播放模式（当前：\(mode.shortTitle)）"
        bookmark.localizedShortTitle = "模式·\(mode.shortTitle)"
        bookmark.isActive = (mode == .shuffle || mode == .roaming)
    }

    private func configureRemoteCommandAvailability(_ center: MPRemoteCommandCenter) {
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        center.changeShuffleModeCommand.isEnabled = true
        center.changeRepeatModeCommand.isEnabled = true

        // Place playback mode switching inside the native translucent Lock Screen media card's
        // left feedback slot (without creating a separate black Live Activity bar or taking over
        // the Dynamic Island).
        switch SettingsManager.shared.lockScreenLeftActionStyle {
        case .likeAndModeMenu:
            center.likeCommand.isEnabled = true
            center.bookmarkCommand.isEnabled = true
        case .modeCycleOnly:
            center.likeCommand.isEnabled = false
            center.bookmarkCommand.isEnabled = true
        case .likeOnly:
            center.likeCommand.isEnabled = true
            center.bookmarkCommand.isEnabled = false
        }
        if let mode = player?.playbackMode {
            updateBookmarkModeCommandTitle(for: mode)
        }

        // Explicitly disable competing commands that can displace prev/next/scrubber
        // on the Lock Screen after AVKit, WKWebView, or system media interactions.
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
        center.dislikeCommand.isEnabled = false
        center.ratingCommand.isEnabled = false
        center.changePlaybackRateCommand.isEnabled = false
    }

    func reassertRemoteCommands() {
        #if os(iOS)
        UIApplication.shared.beginReceivingRemoteControlEvents()
        #endif
        configureRemoteCommandAvailability(MPRemoteCommandCenter.shared())
    }

    func forceRefresh(player: PlayerService, rebuildLockScreenArtwork: Bool = false) {
        reassertRemoteCommands()
        guard let track = player.currentTrack else { return }
        #if os(iOS)
        if #available(iOS 26.0, *), rebuildLockScreenArtwork {
            prewarmTask?.cancel()
            prewarmTask = nil
            prewarmedArtwork = [:]
            prewarmedArtworkOrder = []
            lockScreenArtworkStopped = false
            removeLockScreenArtwork(publish: false)
        }
        #endif
        let dur = player.duration > 0 ? player.duration : track.duration
        updateMetadata(
            for: track,
            duration: dur,
            elapsed: player.livePlaybackTime,
            rate: player.isPlaying ? Double(AudioStudioManager.shared.tuning.effectivePlaybackRate) : 0.0,
            forceArtworkReload: rebuildLockScreenArtwork
        )
    }

    func updateMetadata(for track: Track, duration: TimeInterval,
                        elapsed: TimeInterval = 0.0, rate: Double = 1.0,
                        forceArtworkReload: Bool = false) {
        let safeDuration = duration.isFinite && duration > 0 ? duration : max(track.duration, 1)
        let snapshot = playbackSnapshot(for: track, duration: safeDuration)
            ?? NowPlayingClockSnapshot(elapsed: elapsed, rate: rate, duration: safeDuration)
        let safeElapsed = snapshot.elapsed
        let rate = snapshot.rate
        let trackKey = "\(track.provider.rawValue):\(track.id):\(track.name)"
        let sameTrack = (baseTrackKey == trackKey)
        let artworkChanged = forceArtworkReload
            || !sameTrack
            || representedTrack?.album.picUrl != track.album.picUrl
            || info[MPMediaItemPropertyArtwork] == nil
        let previousInfo = info
        baseTrackKey = trackKey
        representedTrack = track
        baseTrackTitle = track.name
        baseTrackArtist = track.artistNames.isEmpty ? "Coda" : track.artistNames
        baseTrackAlbum = track.album.name

        residualClearTask?.cancel()
        residualClearTask = nil

        let settings = SettingsManager.shared
        let isCarPlay: Bool = {
            #if os(iOS)
            return CarPlayConnector.shared.isConnected
            #else
            return false
            #endif
        }()
        let isBluetoothRoute = BluetoothAudioMonitor.shared.isRouteBluetoothOrCar
        let effectiveCarLyricsEnabled = settings.enhancedFeaturesEnabled && settings.bluetoothDeviceLyricsEnabled
        let effectiveCarPlayLyricsEnabled = settings.enhancedFeaturesEnabled && settings.carPlayNowPlayingLyricsEnabled
        let effectiveLockLyricsEnabled = settings.enhancedFeaturesEnabled && settings.lockScreenLyricsEnabled
        let isPlaying = (player?.isPlaying ?? false) && rate > 0
        let liveCtx = resolveLiveLyricContext(playing: isPlaying, isBluetoothRoute: isBluetoothRoute, isCarPlay: isCarPlay)
        let display = Self.resolvedLiveLyricsDisplay(
            baseTitle: baseTrackTitle,
            baseArtist: baseTrackArtist,
            baseAlbum: baseTrackAlbum,
            lyricLine: liveCtx?.current,
            lockScreenEnabled: effectiveLockLyricsEnabled,
            lockScreenMode: settings.lockScreenLyricsMode,
            carBluetoothEnabled: effectiveCarLyricsEnabled,
            carBluetoothMode: settings.carBluetoothLyricsMode,
            isBluetoothOrCar: isBluetoothRoute,
            isPlaying: isPlaying,
            isCarPlay: isCarPlay,
            carPlayLyricsEnabled: effectiveCarPlayLyricsEnabled
        )

        var nextInfo: [String: Any] = [
            MPMediaItemPropertyTitle: display.title,
            MPMediaItemPropertyArtist: display.artist,
            MPMediaItemPropertyAlbumTitle: display.album,
            MPMediaItemPropertyPlaybackDuration: safeDuration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: safeElapsed,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false,
            MPNowPlayingInfoPropertyExternalContentIdentifier: trackKey,
        ]
        if let player {
            let count = max(player.activeQueue.count, 1)
            let idx = min(max(0, player.currentIndex), count - 1)
            nextInfo[MPNowPlayingInfoPropertyPlaybackQueueIndex] = idx
            nextInfo[MPNowPlayingInfoPropertyPlaybackQueueCount] = count
        }

        if artworkChanged {
            artworkTask?.cancel()
            #if os(iOS)
            baseArtworkImage = nil
            appliedArtworkTrackKey = nil
            renderedArtworkLyricKey = nil
            coverRenderTask?.cancel()
            coverRenderTask = nil
            artworkData = nil
            if #available(iOS 26.0, *) {
                prewarmTask?.cancel()
                prewarmTask = nil
                if track.album.picUrl == nil {
                    removeLockScreenArtwork()
                } else {
                    cancelLockScreenArtworkRequest()
                }
                lockScreenArtworkStopped = false
            }
            #endif
        } else if let existingArt = previousInfo[MPMediaItemPropertyArtwork] {
            nextInfo[MPMediaItemPropertyArtwork] = existingArt
        }

        var publishedPrewarmedArtwork = false
        #if os(iOS)
        if #available(iOS 26.0, *),
           settings.lockScreenFullScreenArtworkEnabled,
           !settings.lowPowerMode,
           let picUrl = track.album.picUrl {
            let wantFaceFraming = settings.lockScreenFaceFramingEnabled
            if artworkChanged,
               let prewarmed = prewarmedArtwork[picUrl],
               prewarmed.useFaceFraming == wantFaceFraming,
               let cover = UIImage(data: prewarmed.data) {
                // Pre-warmed while the previous song played: publish square + 3:4 fullscreen
                // artwork atomically in the VERY FIRST write — zero square flash!
                artworkData = prewarmed.data
                baseArtworkImage = cover
                appliedArtworkTrackKey = trackKey
                renderedArtworkLyricKey = "plain:\(trackKey)"
                nextInfo[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cover.size) { _ in cover }
                nextInfo[MPNowPlayingInfoProperty3x4AnimatedArtwork] = makeLockScreenArtwork(
                    trackKey: trackKey,
                    trackID: track.id,
                    data: prewarmed.data,
                    useFaceFraming: wantFaceFraming,
                    previewImage: prewarmed.preview,
                    fallbackImage: cover
                )
                publishedPrewarmedArtwork = true
            } else {
                // Hold the previous song's fullscreen artwork across the switch instead of
                // dropping back to square while the new cover + 3:4 preview prepare.
                nextInfo[MPNowPlayingInfoProperty3x4AnimatedArtwork] = previousInfo[MPNowPlayingInfoProperty3x4AnimatedArtwork]
                nextInfo[MPNowPlayingInfoProperty1x1AnimatedArtwork] = previousInfo[MPNowPlayingInfoProperty1x1AnimatedArtwork]
            }
        }
        #endif

        info = nextInfo
        let isPlayingIntent = player?.isPlaying ?? (rate > 0)
        publishMetadata(snapshot: snapshot)
        MPNowPlayingInfoCenter.default().playbackState = Self.resolvedLockScreenPlaybackState(
            isPlayingIntent: isPlayingIntent,
            rate: rate
        )
        if artworkChanged || previousInfo.isEmpty {
            reassertRemoteCommands()
        }
        refreshLikeState()

        if !artworkChanged {
            #if os(iOS)
            if baseArtworkImage != nil, appliedArtworkTrackKey == trackKey {
                updateLockScreenCoverLyricsIfNeeded(context: liveCtx, isPlaying: isPlaying)
            }
            #endif
            return
        }

        if publishedPrewarmedArtwork {
            #if os(iOS)
            if #available(iOS 26.0, *), let artworkData {
                let faceFraming = settings.lockScreenFaceFramingEnabled
                Task { await LockScreenArtworkStore.shared.noteArtworkPublished(data: artworkData, useFaceFraming: faceFraming) }
                scheduleMotionLockScreenArtworkUpgrade(for: track, trackKey: trackKey, fallbackImage: baseArtworkImage)
                maybePrewarmNextLockScreenArtwork()
            }
            #endif
            return
        }

        loadArtwork(for: track, expectedTrackKey: trackKey)
    }

    private func loadArtwork(for track: Track, expectedTrackKey: String) {
        guard track.album.picUrl != nil else { return }
        #if os(iOS)
        if #available(iOS 26.0, *),
           SettingsManager.shared.lockScreenFullScreenArtworkEnabled,
           !SettingsManager.shared.lowPowerMode {
            loadArtworkData(for: track, expectedTrackKey: expectedTrackKey)
            return
        }
        #endif
        loadCachedArtwork(for: track, expectedTrackKey: expectedTrackKey)
    }

    private func loadCachedArtwork(for track: Track, expectedTrackKey: String) {
        artworkTask?.cancel()
        guard let url = track.album.picUrl?.resizedImageURL(1024) else {
            #if os(iOS)
            if #available(iOS 26.0, *),
               preparedLockScreenArtworkTrackKey != expectedTrackKey {
                removeLockScreenArtwork(publish: false)
            }
            #endif
            info.removeValue(forKey: MPMediaItemPropertyArtwork)
            publishMetadata()
            return
        }
        artworkTask = Task { [weak self] in
            var appliedOnce = false
            let apply: ImageCache.CachedImageHandler = { [weak self] image in
                guard let self, !Task.isCancelled, self.baseTrackKey == expectedTrackKey else { return }
                #if os(iOS)
                if #available(iOS 26.0, *),
                   self.preparedLockScreenArtworkTrackKey == expectedTrackKey,
                   self.info[MPMediaItemPropertyArtwork] != nil {
                    return
                }
                #endif
                if appliedOnce { return }
                appliedOnce = true
                #if os(iOS)
                self.baseArtworkImage = image
                self.appliedArtworkTrackKey = expectedTrackKey
                self.renderedArtworkLyricKey = "plain:\(expectedTrackKey)"
                #endif
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                #if os(iOS)
                if #available(iOS 26.0, *),
                   SettingsManager.shared.lockScreenFullScreenArtworkEnabled,
                   !SettingsManager.shared.lowPowerMode,
                   !self.lockScreenArtworkStopped,
                   self.artworkData == nil,
                   self.baseTrackKey == expectedTrackKey,
                   let jpegData = image.jpegData(compressionQuality: 0.92) {
                    self.artworkData = jpegData
                    self.pendingSquareArtwork = artwork
                    self.pendingSquareTrackKey = expectedTrackKey
                    if self.prepareLockScreenArtwork(fallbackImage: image) {
                        return
                    }
                    self.pendingSquareArtwork = nil
                    self.pendingSquareTrackKey = nil
                }
                if #available(iOS 26.0, *),
                   self.preparedLockScreenArtworkTrackKey != expectedTrackKey {
                    self.removeLockScreenArtwork(publish: false)
                }
                #endif
                self.info[MPMediaItemPropertyArtwork] = artwork
                self.publishMetadata()
                #if os(iOS)
                let currentlyPlaying = (self.player?.isPlaying ?? false)
                    && ((self.info[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0) > 0)
                let carPlay = CarPlayConnector.shared.isConnected
                let ctx = self.resolveLiveLyricContext(
                    playing: currentlyPlaying,
                    isBluetoothRoute: BluetoothAudioMonitor.shared.isRouteBluetoothOrCar,
                    isCarPlay: carPlay
                )
                self.updateLockScreenCoverLyricsIfNeeded(context: ctx, isPlaying: currentlyPlaying)
                #endif
            }
            if let image = await ImageCache.shared.image(for: url, onCachedImage: apply) {
                apply(image)
            } else {
                guard let self, !Task.isCancelled, self.baseTrackKey == expectedTrackKey else { return }
                #if os(iOS)
                if #available(iOS 26.0, *),
                   self.preparedLockScreenArtworkTrackKey != expectedTrackKey {
                    self.removeLockScreenArtwork(publish: false)
                }
                #endif
                if !appliedOnce {
                    self.info.removeValue(forKey: MPMediaItemPropertyArtwork)
                    self.publishMetadata()
                }
            }
        }
    }

    // MARK: - Unified Single-Timer Boundary Scheduler

    private func resolveLiveLyricContext(playing: Bool, isBluetoothRoute: Bool, isCarPlay: Bool = false) -> LiveLyricContext? {
        liveLyricBoundaryTask?.cancel()
        liveLyricBoundaryTask = nil

        let settings = SettingsManager.shared
        let needsLiveLyric = Self.shouldScheduleMetadataLyricBoundary(
            enhancedFeaturesEnabled: settings.enhancedFeaturesEnabled,
            isPlaying: playing,
            isBluetoothRoute: isBluetoothRoute,
            bluetoothDeviceLyricsEnabled: settings.bluetoothDeviceLyricsEnabled,
            isCarPlay: isCarPlay,
            carPlayLyricsEnabled: settings.carPlayNowPlayingLyricsEnabled,
            lockScreenLyricsEnabled: settings.lockScreenLyricsEnabled,
            lockScreenCoverLyricsEnabled: settings.lockScreenCoverLyricsEnabled,
            lowPowerMode: settings.lowPowerMode
        )
        guard needsLiveLyric, let player, let lyrics = player.lyrics else { return nil }
        let lines = lyrics.synchronizedLines
        guard !lines.isEmpty else { return nil }

        let speed = max(0.25, Double(AudioStudioManager.shared.tuning.effectivePlaybackRate))
        #if os(iOS)
        let outputLatency = AVAudioSession.sharedInstance().outputLatency
        #else
        let outputLatency = 0.0
        #endif

        let advance: Double
        if isBluetoothRoute && settings.bluetoothDeviceLyricsEnabled {
            advance = Self.carAdvance(manual: settings.carLyricOffset, outputLatency: outputLatency)
        } else if isCarPlay && settings.carPlayNowPlayingLyricsEnabled && !isBluetoothRoute {
            // Wired/Wireless CarPlay renders via local display pipeline (~0.20s paint lag).
            advance = Self.lockScreenAdvance(manual: settings.carLyricOffset)
        } else {
            advance = Self.lockScreenAdvance(manual: settings.lockScreenLyricOffset)
        }

        let queryTime = player.livePlaybackTime + player.lyricsTimeOffset + advance * speed
        let activeIndex = Self.carLine(at: queryTime, lines: lines)
        let nextBoundaryIndex = (activeIndex ?? -1) + 1
        if lines.indices.contains(nextBoundaryIndex) {
            let delay = (lines[nextBoundaryIndex].time - queryTime) / speed
            if delay.isFinite && delay > 0 && delay < 86_400 {
                let expectedKey = baseTrackKey
                liveLyricBoundaryTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(max(0.025, delay)))
                    guard !Task.isCancelled, let self, self.baseTrackKey == expectedKey else { return }
                    self.refreshBluetoothLyricsState(immediate: true)
                }
            }
        }

        guard let activeIndex, lines.indices.contains(activeIndex) else { return nil }
        let clean: (String) -> String = {
            $0.replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let current = clean(lines[activeIndex].text)
        guard !current.isEmpty else { return nil }
        let prev = activeIndex > 0 ? clean(lines[activeIndex - 1].text) : nil
        let next = activeIndex + 1 < lines.count ? clean(lines[activeIndex + 1].text) : nil
        return LiveLyricContext(
            previous: prev?.isEmpty == false ? prev : nil,
            current: current,
            next: next?.isEmpty == false ? next : nil,
            lineIndex: activeIndex
        )
    }

    /// Immediately applies a user toggle of the independent "蓝牙设备显示歌词" switch.
    /// Turning it OFF cancels all pending lyric pushes, immediately restores real track title/artist/album,
    /// preserves all remote controls (play/pause/prev/next), and schedules one clean AVRCP confirmation flush
    /// to clear residual lyric text cached on older car head units.
    func handleBluetoothLyricsToggleChanged(enabled: Bool) {
        residualClearTask?.cancel()
        residualClearTask = nil
        if !enabled {
            liveLyricBoundaryTask?.cancel()
            liveLyricBoundaryTask = nil
            pendingLyricTask?.cancel()
            pendingLyricTask = nil
        }
        refreshBluetoothLyricsState(immediate: true, forceRepublish: !enabled)
    }

    /// Updates or restores the Lock Screen / Dynamic Island / Car Bluetooth AVRCP title/artist
    /// and optional Lock Screen 3-line cover artwork lyrics cleanly.
    func refreshBluetoothLyricsState(immediate: Bool = false, forceRepublish: Bool = false) {
        guard !info.isEmpty, baseTrackKey != nil else { return }
        let settings = SettingsManager.shared
        let isCarPlay: Bool = {
            #if os(iOS)
            return CarPlayConnector.shared.isConnected
            #else
            return false
            #endif
        }()
        let isBluetoothRoute = BluetoothAudioMonitor.shared.isRouteBluetoothOrCar
        let effectiveCarLyricsEnabled = settings.enhancedFeaturesEnabled && settings.bluetoothDeviceLyricsEnabled
        let effectiveCarPlayLyricsEnabled = settings.enhancedFeaturesEnabled && settings.carPlayNowPlayingLyricsEnabled
        let effectiveLockLyricsEnabled = settings.enhancedFeaturesEnabled && settings.lockScreenLyricsEnabled
        let isPlaying = (player?.isPlaying ?? false)
            && ((info[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0) > 0)

        let lyricCtx = resolveLiveLyricContext(playing: isPlaying, isBluetoothRoute: isBluetoothRoute, isCarPlay: isCarPlay)
        let display = Self.resolvedLiveLyricsDisplay(
            baseTitle: baseTrackTitle,
            baseArtist: baseTrackArtist,
            baseAlbum: baseTrackAlbum,
            lyricLine: lyricCtx?.current,
            lockScreenEnabled: effectiveLockLyricsEnabled,
            lockScreenMode: settings.lockScreenLyricsMode,
            carBluetoothEnabled: effectiveCarLyricsEnabled,
            carBluetoothMode: settings.carBluetoothLyricsMode,
            isBluetoothOrCar: isBluetoothRoute,
            isPlaying: isPlaying,
            isCarPlay: isCarPlay,
            carPlayLyricsEnabled: effectiveCarPlayLyricsEnabled
        )

        #if os(iOS)
        updateLockScreenCoverLyricsIfNeeded(context: lyricCtx, isPlaying: isPlaying)
        if #available(iOS 26.0, *), (!settings.lockScreenFullScreenArtworkEnabled || settings.lowPowerMode) {
            if info[MPNowPlayingInfoProperty3x4AnimatedArtwork] != nil || info[MPNowPlayingInfoProperty1x1AnimatedArtwork] != nil {
                removeLockScreenArtwork()
            }
        }
        #endif

        let currentTitle = info[MPMediaItemPropertyTitle] as? String ?? ""
        let currentArtist = info[MPMediaItemPropertyArtist] as? String ?? ""
        let currentAlbum = info[MPMediaItemPropertyAlbumTitle] as? String ?? ""
        let clearingResidualBluetooth = Self.shouldForceClearResidualBluetoothLyrics(
            isBluetoothRoute: isBluetoothRoute,
            bluetoothDeviceLyricsEnabled: settings.bluetoothDeviceLyricsEnabled,
            forceRepublish: forceRepublish,
            currentPublishedTitle: currentTitle,
            currentPublishedArtist: currentArtist,
            baseTitle: baseTrackTitle,
            baseArtist: baseTrackArtist
        )

        guard forceRepublish
                || clearingResidualBluetooth
                || currentTitle != display.title
                || currentArtist != display.artist
                || currentAlbum != display.album else {
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let elapsedSinceLast = now - lastLyricPushUptime
        let hasFullScreenAnimatedArtwork: Bool = {
            #if os(iOS)
            if #available(iOS 26.0, *) {
                return settings.lockScreenFullScreenArtworkEnabled
                    && !settings.lowPowerMode
                    && info[MPNowPlayingInfoProperty3x4AnimatedArtwork] != nil
            }
            #endif
            return false
        }()
        let minInterval = Self.effectiveLyricDebounceInterval(
            hasFullScreenAnimatedArtwork: hasFullScreenAnimatedArtwork,
            isBluetoothOrCar: isBluetoothRoute
        )
        // Never delay/throttle when actively clearing lyrics back to real track metadata.
        let shouldThrottle = !forceRepublish
            && !clearingResidualBluetooth
            && elapsedSinceLast < minInterval
            && (!immediate || (hasFullScreenAnimatedArtwork && !isBluetoothRoute && isPlaying))
        if shouldThrottle {
            let wait = minInterval - elapsedSinceLast
            pendingLyricTask?.cancel()
            pendingLyricTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(max(0.05, wait)))
                guard !Task.isCancelled else { return }
                self?.refreshBluetoothLyricsState(immediate: true)
            }
            return
        }

        pendingLyricTask?.cancel()
        pendingLyricTask = nil
        lastLyricPushUptime = now
        info[MPMediaItemPropertyTitle] = display.title
        info[MPMediaItemPropertyArtist] = display.artist
        info[MPMediaItemPropertyAlbumTitle] = display.album
        publishMetadata()

        if clearingResidualBluetooth {
            reassertRemoteCommands()
            scheduleResidualBluetoothMetadataFlush(expectedTrackKey: baseTrackKey)
        }
    }

    /// Sends one clean follow-up real-metadata refresh (~350ms later) after clearing Bluetooth lyrics
    /// so car head units that drop single rapid AVRCP attribute updates reliably discard residual lyric text,
    /// without ever interrupting audio playback or remote transport controls.
    private func scheduleResidualBluetoothMetadataFlush(expectedTrackKey: String?) {
        residualClearTask?.cancel()
        guard let expectedTrackKey else { return }
        residualClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled,
                  let self,
                  self.baseTrackKey == expectedTrackKey,
                  !self.info.isEmpty,
                  BluetoothAudioMonitor.shared.isRouteBluetoothOrCar,
                  !SettingsManager.shared.bluetoothDeviceLyricsEnabled else { return }
            let safeArtist = self.baseTrackArtist.isEmpty ? "Coda" : self.baseTrackArtist
            self.info[MPMediaItemPropertyTitle] = self.baseTrackTitle
            self.info[MPMediaItemPropertyArtist] = safeArtist
            self.info[MPMediaItemPropertyAlbumTitle] = self.baseTrackAlbum
            self.publishMetadata()
            self.reassertRemoteCommands()
            self.residualClearTask = nil
        }
    }

    #if os(iOS)
    private func updateLockScreenCoverLyricsIfNeeded(context: LiveLyricContext?, isPlaying: Bool) {
        guard let baseImage = baseArtworkImage, let trackKey = baseTrackKey else { return }
        let settings = SettingsManager.shared
        // On iOS 26+ when full-screen 3:4 Lock Screen artwork is active, never overwrite
        // `MPMediaItemPropertyArtwork` on each lyric line — mutating the square cover knocks
        // iOS 26 Lock Screen back out of fullscreen cover mode.
        if #available(iOS 26.0, *),
           settings.lockScreenFullScreenArtworkEnabled,
           !settings.lowPowerMode,
           info[MPNowPlayingInfoProperty3x4AnimatedArtwork] != nil {
            return
        }
        let shouldDraw = settings.enhancedFeaturesEnabled && settings.lockScreenCoverLyricsEnabled && !settings.lowPowerMode && isPlaying && context != nil

        guard shouldDraw, let context else {
            if renderedArtworkLyricKey != "plain:\(trackKey)" {
                coverRenderTask?.cancel()
                coverRenderTask = nil
                renderedArtworkLyricKey = "plain:\(trackKey)"
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: baseImage.size) { _ in baseImage }
                publishMetadata()
            }
            return
        }

        let renderKey = "\(trackKey)#\(context.lineIndex)#\(context.current)"
        guard renderedArtworkLyricKey != renderKey else { return }
        renderedArtworkLyricKey = renderKey
        coverRenderTask?.cancel()

        coverRenderTask = Task.detached(priority: .utility) { [weak self] in
            let composed = Self.renderLockScreenLyricCover(baseImage: baseImage, context: context)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.baseTrackKey == trackKey, self.renderedArtworkLyricKey == renderKey else { return }
                let artwork = MPMediaItemArtwork(boundsSize: composed.size) { _ in composed }
                self.info[MPMediaItemPropertyArtwork] = artwork
                self.publishMetadata()
            }
        }
    }

    nonisolated static func renderLockScreenLyricCover(baseImage: UIImage, context: LiveLyricContext) -> UIImage {
        let side: CGFloat = 600
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let imgSize = baseImage.size
            if imgSize.width > 0 && imgSize.height > 0 {
                let scale = max(side / imgSize.width, side / imgSize.height)
                let drawW = imgSize.width * scale
                let drawH = imgSize.height * scale
                let drawRect = CGRect(x: (side - drawW) / 2, y: (side - drawH) / 2, width: drawW, height: drawH)
                baseImage.draw(in: drawRect)
            } else {
                UIColor.black.setFill()
                ctx.fill(rect)
            }

            let colors = [
                UIColor.black.withAlphaComponent(0.0).cgColor,
                UIColor.black.withAlphaComponent(0.62).cgColor,
                UIColor.black.withAlphaComponent(0.88).cgColor
            ] as CFArray
            let locations: [CGFloat] = [0.0, 0.42, 1.0]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) {
                ctx.cgContext.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: side * 0.46),
                    end: CGPoint(x: 0, y: side),
                    options: []
                )
            }

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byTruncatingTail
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.75)
            shadow.shadowBlurRadius = 8
            shadow.shadowOffset = CGSize(width: 0, height: 2)

            let insetX: CGFloat = 28
            let textW = side - insetX * 2

            if let prev = context.previous {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 21, weight: .medium),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.55),
                    .paragraphStyle: paragraph,
                    .shadow: shadow
                ]
                (prev as NSString).draw(in: CGRect(x: insetX, y: side - 190, width: textW, height: 30), withAttributes: attrs)
            }

            let currentParagraph = NSMutableParagraphStyle()
            currentParagraph.alignment = .center
            currentParagraph.lineBreakMode = .byWordWrapping
            let currentAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .bold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: currentParagraph,
                .shadow: shadow
            ]
            (context.current as NSString).draw(
                with: CGRect(x: insetX, y: side - 152, width: textW, height: 82),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: currentAttrs,
                context: nil
            )

            if let next = context.next {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.70),
                    .paragraphStyle: paragraph,
                    .shadow: shadow
                ]
                (next as NSString).draw(in: CGRect(x: insetX, y: side - 58, width: textW, height: 32), withAttributes: attrs)
            }
        }
    }

    // MARK: - 1:1 Heartbeat iOS 26 Full-Screen Lock Screen Artwork Pipeline

    @available(iOS 26.0, *)
    private func loadArtworkData(for track: Track, expectedTrackKey: String) {
        guard let picUrl = track.album.picUrl else { return }
        let isNeteaseCover = URLComponents(string: picUrl)?.host?.lowercased()
            .hasSuffix(".music.126.net") == true
        guard let requestURL = isNeteaseCover
            ? picUrl.resizedImageURL(2048) : picUrl.resizedImageURL(1024) else {
            loadCachedArtwork(for: track, expectedTrackKey: expectedTrackKey)
            return
        }
        artworkTask?.cancel()
        artworkTask = Task { [weak self, requestURL] in
            do {
                var request = URLRequest(url: requestURL)
                request.cachePolicy = .returnCacheDataElseLoad
                let (data, _) = try await URLSession.shared.data(for: request)
                try Task.checkCancellation()
                guard let self,
                      self.baseTrackKey == expectedTrackKey,
                      self.representedTrack?.album.picUrl == picUrl else { return }
                guard SettingsManager.shared.lockScreenFullScreenArtworkEnabled,
                      !SettingsManager.shared.lowPowerMode else {
                    self.artworkData = nil
                    self.loadCachedArtwork(for: track, expectedTrackKey: expectedTrackKey)
                    return
                }
                guard let image = UIImage(data: data) else {
                    self.loadCachedArtwork(for: track, expectedTrackKey: expectedTrackKey)
                    return
                }
                self.artworkData = data
                self.baseArtworkImage = image
                self.appliedArtworkTrackKey = expectedTrackKey
                self.renderedArtworkLyricKey = "plain:\(expectedTrackKey)"
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                // Square + fullscreen in ONE atomic write: publishing the new square cover
                // while the previous song's animated artwork is still attached makes iOS 26
                // drop to the square first! Hold it in `pendingSquareArtwork` until ready.
                self.pendingSquareArtwork = artwork
                self.pendingSquareTrackKey = expectedTrackKey
                if !self.prepareLockScreenArtwork(fallbackImage: image) {
                    self.pendingSquareArtwork = nil
                    self.pendingSquareTrackKey = nil
                    if self.preparedLockScreenArtworkTrackKey != expectedTrackKey {
                        self.removeLockScreenArtwork(publish: false)
                    }
                    self.info[MPMediaItemPropertyArtwork] = artwork
                    self.publishMetadata()
                }
            } catch {
                guard !Task.isCancelled, let self,
                      self.baseTrackKey == expectedTrackKey else { return }
                self.loadCachedArtwork(for: track, expectedTrackKey: expectedTrackKey)
            }
        }
    }

    @available(iOS 26.0, *)
    func applyLockScreenArtworkPreference() {
        prewarmTask?.cancel()
        prewarmTask = nil
        prewarmedArtwork = [:]
        prewarmedArtworkOrder = []
        removeLockScreenArtwork()
        if SettingsManager.shared.lockScreenFullScreenArtworkEnabled,
           !SettingsManager.shared.lowPowerMode {
            lockScreenArtworkStopped = false
            if Self.shouldLoadLockScreenArtworkOnPreferenceChange(
                enabled: SettingsManager.shared.lockScreenFullScreenArtworkEnabled,
                lowPowerMode: SettingsManager.shared.lowPowerMode,
                hasTrack: representedTrack != nil && baseTrackKey != nil
            ), let track = representedTrack, let trackKey = baseTrackKey {
                artworkTask?.cancel()
                loadArtwork(for: track, expectedTrackKey: trackKey)
            } else if let player, player.currentTrack != nil {
                forceRefresh(player: player, rebuildLockScreenArtwork: true)
                return
            }
        } else {
            artworkTask?.cancel()
            artworkTask = nil
            artworkData = nil
            if let track = representedTrack, let trackKey = baseTrackKey {
                loadCachedArtwork(for: track, expectedTrackKey: trackKey)
            }
        }
        reassertRemoteCommands()
    }

    /// Marks animated artwork as paused without removing the already-published fullscreen cover
    /// so pausing or scrubbing on the Lock Screen never flashes back to a square thumbnail.
    @available(iOS 26.0, *)
    private func stopLockScreenArtwork() {
        lockScreenArtworkStopped = true
        lockScreenArtworkTask?.cancel()
        lockScreenArtworkTask = nil
    }

    @available(iOS 26.0, *)
    private func cancelLockScreenArtworkRequest() {
        lockScreenArtworkTask?.cancel()
        lockScreenArtworkTask = nil
        motionArtworkTask?.cancel()
        motionArtworkTask = nil
        publishedMotionTrackKey = nil
        pendingSquareArtwork = nil
        pendingSquareTrackKey = nil
        lockScreenArtworkRequest?.cancel()
        lockScreenArtworkRequest = nil
        squareLockScreenArtworkRequest?.cancel()
        squareLockScreenArtworkRequest = nil
        lockScreenArtworkRequestID = nil
    }

    @available(iOS 26.0, *)
    private func removeLockScreenArtwork(publish: Bool = true) {
        lockScreenArtworkTask?.cancel()
        lockScreenArtworkTask = nil
        motionArtworkTask?.cancel()
        motionArtworkTask = nil
        publishedMotionTrackKey = nil
        pendingSquareArtwork = nil
        pendingSquareTrackKey = nil
        lockScreenArtworkRequest?.cancel()
        lockScreenArtworkRequest = nil
        squareLockScreenArtworkRequest?.cancel()
        squareLockScreenArtworkRequest = nil
        preparedLockScreenArtwork = nil
        preparedSquareLockScreenArtwork = nil
        preparedLockScreenArtworkTrackKey = nil
        Task { await LockScreenArtworkStore.shared.noteArtworkRemoved() }
        info.removeValue(forKey: MPNowPlayingInfoProperty3x4AnimatedArtwork)
        info.removeValue(forKey: MPNowPlayingInfoProperty1x1AnimatedArtwork)
        lockScreenArtworkRequestID = nil
        if publish, baseTrackKey != nil {
            publishMetadata()
        }
    }

    @available(iOS 26.0, *)
    private func makeMotionLockScreenArtwork(
        trackKey: String,
        trackID: Int,
        videoURL: URL,
        previewImage: UIImage?,
        fallbackImage: UIImage
    ) -> MPMediaItemAnimatedArtwork {
        let requestID = UUID()
        lockScreenArtworkRequestID = requestID
        Self.lockScreenArtworkLogger.notice("Publishing real motion Lock Screen artwork for song \(trackID, privacy: .public), request \(requestID, privacy: .public)")
        let request = LockScreenArtworkRequest(id: requestID, motionVideoURL: videoURL)
        let artwork = MPMediaItemAnimatedArtwork(
            artworkID: LockScreenArtworkStore.motionIdentifier(videoURL: videoURL),
            previewImageRequestHandler: { _ in
                if let previewImage { return previewImage }
                guard let preview = try? await LockScreenArtworkStore.shared.motionPreviewData(from: videoURL),
                      let image = UIImage(data: preview) else {
                    return fallbackImage
                }
                return image
            },
            videoAssetFileURLRequestHandler: { _ in await request.fileURL() }
        )
        lockScreenArtworkRequest = request
        preparedLockScreenArtwork = artwork
        preparedLockScreenArtworkTrackKey = trackKey
        publishedMotionTrackKey = trackKey
        return artwork
    }

    @available(iOS 26.0, *)
    private func makeSquareMotionLockScreenArtwork(
        trackKey: String,
        trackID: Int,
        videoURL: URL,
        previewImage: UIImage?,
        fallbackImage: UIImage
    ) -> MPMediaItemAnimatedArtwork {
        let requestID = UUID()
        Self.lockScreenArtworkLogger.notice("Publishing 1:1 motion Lock Screen artwork for song \(trackID, privacy: .public), request \(requestID, privacy: .public)")
        let request = LockScreenArtworkRequest(id: requestID, squareMotionVideoURL: videoURL)
        let artwork = MPMediaItemAnimatedArtwork(
            artworkID: LockScreenArtworkStore.squareMotionIdentifier(videoURL: videoURL),
            previewImageRequestHandler: { _ in
                if let previewImage { return previewImage }
                guard let preview = try? await LockScreenArtworkStore.shared.squareMotionPreviewData(from: videoURL),
                      let image = UIImage(data: preview) else {
                    return fallbackImage
                }
                return image
            },
            videoAssetFileURLRequestHandler: { _ in await request.fileURL() }
        )
        squareLockScreenArtworkRequest = request
        preparedSquareLockScreenArtwork = artwork
        preparedLockScreenArtworkTrackKey = trackKey
        publishedMotionTrackKey = trackKey
        return artwork
    }

    /// Upgrades the Lock Screen 3:4 & 1:1 artwork slots to the real Apple Music animated video cover
    /// whenever one is cached or finishes downloading (#28), instead of leaving it frozen.
    @available(iOS 26.0, *)
    private func scheduleMotionLockScreenArtworkUpgrade(
        for track: Track,
        trackKey: String,
        fallbackImage: UIImage?
    ) {
        let settings = SettingsManager.shared
        let supportedKeys = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
        let supports3x4 = supportedKeys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork)
        let supports1x1 = supportedKeys.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork)
        guard settings.motionCoverEnabled,
              settings.lockScreenFullScreenArtworkEnabled,
              !settings.lowPowerMode,
              !lockScreenArtworkStopped,
              publishedMotionTrackKey != trackKey,
              supports3x4 || supports1x1 else { return }

        motionArtworkTask?.cancel()
        motionArtworkTask = Task { [weak self] in
            let videoURL: URL?
            if let cached = MotionCoverStore.shared.cached(for: track) {
                videoURL = cached
            } else {
                videoURL = await MotionCoverStore.shared.video(for: track)
            }
            guard !Task.isCancelled,
                  let self,
                  let videoURL,
                  self.baseTrackKey == trackKey,
                  !self.lockScreenArtworkStopped,
                  SettingsManager.shared.motionCoverEnabled,
                  SettingsManager.shared.lockScreenFullScreenArtworkEnabled,
                  !SettingsManager.shared.lowPowerMode else { return }

            let previewData = supports3x4 ? (try? await LockScreenArtworkStore.shared.motionPreviewData(from: videoURL)) : nil
            let squarePreviewData = supports1x1 ? (try? await LockScreenArtworkStore.shared.squareMotionPreviewData(from: videoURL)) : nil
            guard !Task.isCancelled,
                  self.baseTrackKey == trackKey,
                  !self.lockScreenArtworkStopped else { return }

            let fallback = fallbackImage ?? self.baseArtworkImage
                ?? (previewData.flatMap(UIImage.init(data:)))
                ?? (squarePreviewData.flatMap(UIImage.init(data:)))
            guard let fallback else { return }
            self.mergePendingSquareArtwork(for: trackKey)
            if supports3x4 {
                let preview = previewData.flatMap(UIImage.init(data:)) ?? fallback
                self.info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = self.makeMotionLockScreenArtwork(
                    trackKey: trackKey,
                    trackID: track.id,
                    videoURL: videoURL,
                    previewImage: preview,
                    fallbackImage: fallback
                )
            }
            if supports1x1 {
                let sqPreview = squarePreviewData.flatMap(UIImage.init(data:)) ?? fallback
                self.info[MPNowPlayingInfoProperty1x1AnimatedArtwork] = self.makeSquareMotionLockScreenArtwork(
                    trackKey: trackKey,
                    trackID: track.id,
                    videoURL: videoURL,
                    previewImage: sqPreview,
                    fallbackImage: fallback
                )
            }
            self.publishMetadata()
            Task {
                if supports3x4 {
                    await LockScreenArtworkStore.shared.noteMotionArtworkPublished(videoURL: videoURL)
                }
                if supports1x1 {
                    await LockScreenArtworkStore.shared.noteSquareMotionArtworkPublished(videoURL: videoURL)
                }
            }
        }
    }

    @available(iOS 26.0, *)
    private func makeLockScreenArtwork(
        trackKey: String,
        trackID: Int,
        data: Data,
        useFaceFraming: Bool,
        previewImage: UIImage?,
        fallbackImage: UIImage
    ) -> MPMediaItemAnimatedArtwork {
        let requestID = UUID()
        lockScreenArtworkRequestID = requestID
        Self.lockScreenArtworkLogger.notice("Publishing Lock Screen fullscreen artwork for song \(trackID, privacy: .public), request \(requestID, privacy: .public)")
        let request = LockScreenArtworkRequest(id: requestID, data: data, useFaceFraming: useFaceFraming)
        let artwork = MPMediaItemAnimatedArtwork(
            artworkID: LockScreenArtworkStore.identifier(data: data, useFaceFraming: useFaceFraming),
            previewImageRequestHandler: { _ in
                if let previewImage { return previewImage }
                guard let preview = try? await LockScreenArtworkStore.shared.previewData(from: data, useFaceFraming: useFaceFraming),
                      let image = UIImage(data: preview) else {
                    return fallbackImage
                }
                return image
            },
            videoAssetFileURLRequestHandler: { _ in await request.fileURL() }
        )
        lockScreenArtworkRequest = request
        preparedLockScreenArtwork = artwork
        preparedLockScreenArtworkTrackKey = trackKey
        return artwork
    }

    @available(iOS 26.0, *)
    @discardableResult
    private func prepareLockScreenArtwork(fallbackImage: UIImage? = nil) -> Bool {
        let settings = SettingsManager.shared
        guard settings.lockScreenFullScreenArtworkEnabled,
              !settings.lowPowerMode,
              !lockScreenArtworkStopped,
              MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.contains(
                MPNowPlayingInfoProperty3x4AnimatedArtwork
              ),
              let track = representedTrack,
              let trackKey = baseTrackKey,
              let data = artworkData,
              let fallbackImage = fallbackImage ?? UIImage(data: data) else { return false }
        let useFaceFraming = settings.lockScreenFaceFramingEnabled
        if let picUrl = track.album.picUrl,
           let cached = prewarmedArtwork[picUrl],
           cached.useFaceFraming == useFaceFraming {
            publishLockScreenArtwork(
                track: track,
                trackKey: trackKey,
                data: data,
                useFaceFraming: useFaceFraming,
                previewImage: cached.preview,
                fallbackImage: fallbackImage
            )
            return true
        }
        let requestID = UUID()
        lockScreenArtworkRequestID = requestID
        lockScreenArtworkTask?.cancel()
        lockScreenArtworkTask = Task { [weak self] in
            do {
                let previewData = try await LockScreenArtworkStore.shared.previewData(
                    from: data,
                    useFaceFraming: useFaceFraming
                )
                try Task.checkCancellation()
                guard let self,
                      self.lockScreenArtworkRequestID == requestID,
                      self.baseTrackKey == trackKey,
                      SettingsManager.shared.lockScreenFullScreenArtworkEnabled,
                      !SettingsManager.shared.lowPowerMode,
                      !self.lockScreenArtworkStopped else { return }
                guard let preview = UIImage(data: previewData) else {
                    self.mergePendingSquareArtwork(for: trackKey)
                    self.removeLockScreenArtwork()
                    self.maybePrewarmNextLockScreenArtwork()
                    return
                }
                self.publishLockScreenArtwork(
                    track: track,
                    trackKey: trackKey,
                    data: data,
                    useFaceFraming: useFaceFraming,
                    previewImage: preview,
                    fallbackImage: fallbackImage
                )
            } catch is CancellationError {
                // Superseded by track change or toggle-off.
            } catch {
                Self.lockScreenArtworkLogger.error("Failed to prepare Lock Screen artwork: \(error.localizedDescription, privacy: .public)")
                guard let self, self.lockScreenArtworkRequestID == requestID else { return }
                self.mergePendingSquareArtwork(for: trackKey)
                self.removeLockScreenArtwork()
                self.maybePrewarmNextLockScreenArtwork()
            }
        }
        return true
    }

    @available(iOS 26.0, *)
    private func mergePendingSquareArtwork(for trackKey: String) {
        if pendingSquareTrackKey == trackKey, let pendingSquareArtwork {
            info[MPMediaItemPropertyArtwork] = pendingSquareArtwork
        }
        pendingSquareArtwork = nil
        pendingSquareTrackKey = nil
    }

    @available(iOS 26.0, *)
    private func publishLockScreenArtwork(
        track: Track,
        trackKey: String,
        data: Data,
        useFaceFraming: Bool,
        previewImage: UIImage,
        fallbackImage: UIImage
    ) {
        let settings = SettingsManager.shared
        // If a real Apple Music motion cover is already cached locally, publish it immediately
        // instead of overwriting the Lock Screen with a frozen 2-frame still (#28).
        if Self.resolvedLockScreenArtworkSource(
            hasMotionVideo: MotionCoverStore.shared.cached(for: track) != nil,
            motionCoverEnabled: settings.motionCoverEnabled,
            lockScreenFullScreenEnabled: settings.lockScreenFullScreenArtworkEnabled,
            lowPowerMode: settings.lowPowerMode
        ) == .motionVideo, let motionURL = MotionCoverStore.shared.cached(for: track) {
            let supportedKeys = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
            let supports3x4 = supportedKeys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork)
            let supports1x1 = supportedKeys.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork)
            mergePendingSquareArtwork(for: trackKey)
            if supports3x4 {
                info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = makeMotionLockScreenArtwork(
                    trackKey: trackKey,
                    trackID: track.id,
                    videoURL: motionURL,
                    previewImage: previewImage,
                    fallbackImage: fallbackImage
                )
            }
            if supports1x1 {
                info[MPNowPlayingInfoProperty1x1AnimatedArtwork] = makeSquareMotionLockScreenArtwork(
                    trackKey: trackKey,
                    trackID: track.id,
                    videoURL: motionURL,
                    previewImage: nil,
                    fallbackImage: fallbackImage
                )
            }
            publishMetadata()
            Task {
                if supports3x4 {
                    await LockScreenArtworkStore.shared.noteMotionArtworkPublished(videoURL: motionURL)
                }
                if supports1x1 {
                    await LockScreenArtworkStore.shared.noteSquareMotionArtworkPublished(videoURL: motionURL)
                }
            }
            lockScreenArtworkTask = nil
            maybePrewarmNextLockScreenArtwork()
            return
        }

        mergePendingSquareArtwork(for: trackKey)
        info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = makeLockScreenArtwork(
            trackKey: trackKey,
            trackID: track.id,
            data: data,
            useFaceFraming: useFaceFraming,
            previewImage: previewImage,
            fallbackImage: fallbackImage
        )
        publishMetadata()
        Task { await LockScreenArtworkStore.shared.noteArtworkPublished(data: data, useFaceFraming: useFaceFraming) }
        lockScreenArtworkTask = nil
        scheduleMotionLockScreenArtworkUpgrade(for: track, trackKey: trackKey, fallbackImage: fallbackImage)
        maybePrewarmNextLockScreenArtwork()
    }

    @available(iOS 26.0, *)
    private func maybePrewarmNextLockScreenArtwork() {
        let settings = SettingsManager.shared
        guard settings.lockScreenFullScreenArtworkEnabled,
              !settings.lowPowerMode,
              !lockScreenArtworkStopped,
              lockScreenArtworkTask == nil,
              let next = player?.upcomingTracks.first,
              next.id != representedTrack?.id else { return }
        let network = DownloadManager.shared.network
        guard network.isKnown, network.connected, !network.expensive, !network.constrained else { return }
        let useFaceFraming = settings.lockScreenFaceFramingEnabled
        prewarmTask?.cancel()
        prewarmTask = Task(priority: .utility) { [weak self] in
            await self?.prewarmLockScreenArtwork(for: next, useFaceFraming: useFaceFraming)
        }
    }

    @available(iOS 26.0, *)
    private func prewarmLockScreenArtwork(for track: Track, useFaceFraming: Bool) async {
        guard let picUrl = track.album.picUrl else { return }
        if let existing = prewarmedArtwork[picUrl], existing.useFaceFraming == useFaceFraming { return }
        let isNeteaseCover = URLComponents(string: picUrl)?.host?.lowercased()
            .hasSuffix(".music.126.net") == true
        guard let requestURL = isNeteaseCover
            ? picUrl.resizedImageURL(2048) : picUrl.resizedImageURL(1024) else { return }
        do {
            try await Task.sleep(for: .seconds(3))
            var request = URLRequest(url: requestURL)
            request.cachePolicy = .returnCacheDataElseLoad
            let (data, _) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            let previewData = try await LockScreenArtworkStore.shared.previewData(
                from: data,
                useFaceFraming: useFaceFraming
            )
            try Task.checkCancellation()
            _ = try await LockScreenArtworkStore.shared.prepare(
                data: data,
                useFaceFraming: useFaceFraming,
                requestID: UUID(),
                onScreen: false
            )
            try Task.checkCancellation()
            guard let preview = UIImage(data: previewData) else { return }
            prewarmedArtwork[picUrl] = (data: data, preview: preview, useFaceFraming: useFaceFraming)
            prewarmedArtworkOrder.removeAll { $0 == picUrl }
            prewarmedArtworkOrder.append(picUrl)
            while prewarmedArtworkOrder.count > 2 {
                prewarmedArtwork.removeValue(forKey: prewarmedArtworkOrder.removeFirst())
            }
        } catch is CancellationError {
            // Superseded by track change.
        } catch {
            Self.lockScreenArtworkLogger.error("Failed to pre-warm Lock Screen artwork for song \(track.id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }
    #endif

    /// Cover, title and lyric changes republish the entire system dictionary.
    /// Reusing its old timestamp would rewind the OS clock at every line.
    /// Never borrow the clock of a different item during a queue hand-off.
    private func playbackSnapshot(for track: Track?, duration: TimeInterval?) -> NowPlayingClockSnapshot? {
        guard PlaybackEnhancements.usesLiveClock(), let track, let player,
              let current = player.currentTrack, current.id == track.id, current.provider == track.provider else {
            return nil
        }
        return NowPlayingClockSnapshot(elapsed: player.livePlaybackTime, rate: player.nowPlayingRate, duration: duration)
    }

    private func publishMetadata(snapshot explicit: NowPlayingClockSnapshot? = nil) {
        guard !info.isEmpty else { return }
        if let snapshot = explicit ?? playbackSnapshot(for: representedTrack,
                                                        duration: info[MPMediaItemPropertyPlaybackDuration] as? Double) {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = snapshot.elapsed
            info[MPNowPlayingInfoPropertyPlaybackRate] = snapshot.rate
            lastElapsedPushUptime = ProcessInfo.processInfo.systemUptime
            lastElapsedPushValue = snapshot.elapsed
            lastElapsedPushRate = snapshot.rate
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func updateDuration(_ duration: TimeInterval) {
        guard !info.isEmpty, duration.isFinite, duration > 0 else { return }
        if let existing = info[MPMediaItemPropertyPlaybackDuration] as? TimeInterval,
           abs(existing - duration) < 0.5 {
            return
        }
        info[MPMediaItemPropertyPlaybackDuration] = duration
        publishMetadata()
    }

    func updateElapsed(_ elapsed: TimeInterval, rate: Double, force: Bool = false) {
        guard !info.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let snapshot = NowPlayingClockSnapshot(
            elapsed: elapsed, rate: PlaybackEnhancements.usesLiveClock() ? (player?.nowPlayingRate ?? rate) : rate,
            duration: info[MPMediaItemPropertyPlaybackDuration] as? Double)
        let elapsed = snapshot.elapsed, rate = snapshot.rate
        let shouldPush = Self.shouldPushElapsedUpdate(
            elapsed: elapsed,
            rate: rate,
            lastElapsed: lastElapsedPushValue,
            lastRate: lastElapsedPushRate,
            secondsSinceLastPush: now - lastElapsedPushUptime,
            force: force
        )
        guard shouldPush else { return }

        let isPlayingIntent = player?.isPlaying ?? (rate > 0)
        #if os(iOS)
        if #available(iOS 26.0, *), (isPlayingIntent || rate > 0), lockScreenArtworkStopped {
            lockScreenArtworkStopped = false
            if preparedLockScreenArtworkTrackKey == baseTrackKey {
                if let prepared = preparedLockScreenArtwork {
                    info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = prepared
                }
                if let preparedSquare = preparedSquareLockScreenArtwork {
                    info[MPNowPlayingInfoProperty1x1AnimatedArtwork] = preparedSquare
                }
                if let track = representedTrack,
                   let trackKey = baseTrackKey,
                   SettingsManager.shared.motionCoverEnabled,
                   publishedMotionTrackKey != trackKey {
                    scheduleMotionLockScreenArtworkUpgrade(
                        for: track,
                        trackKey: trackKey,
                        fallbackImage: baseArtworkImage
                    )
                }
            } else if lockScreenArtworkTask == nil, representedTrack != nil {
                prepareLockScreenArtwork()
            }
        }
        #endif

        publishMetadata(snapshot: snapshot)
        MPNowPlayingInfoCenter.default().playbackState = Self.resolvedLockScreenPlaybackState(
            isPlayingIntent: isPlayingIntent,
            rate: rate
        )
        #if os(iOS)
        if #available(iOS 26.0, *), Self.shouldStopLockScreenArtwork(isPlayingIntent: isPlayingIntent, rate: rate) {
            stopLockScreenArtwork()
        }
        #endif
        if Self.shouldStopLockScreenArtwork(isPlayingIntent: isPlayingIntent, rate: rate)
            || BluetoothAudioMonitor.shared.isRouteBluetoothOrCar
            || SettingsManager.shared.lockScreenLyricsEnabled
            || SettingsManager.shared.lockScreenCoverLyricsEnabled {
            refreshBluetoothLyricsState(immediate: true)
        }
    }

    func clear() {
        liveLyricBoundaryTask?.cancel()
        liveLyricBoundaryTask = nil
        residualClearTask?.cancel()
        residualClearTask = nil
        artworkTask?.cancel()
        artworkTask = nil
        pendingLyricTask?.cancel()
        pendingLyricTask = nil
        lastElapsedPushUptime = 0
        lastElapsedPushValue = -1
        lastElapsedPushRate = -1
        #if os(iOS)
        coverRenderTask?.cancel()
        coverRenderTask = nil
        if #available(iOS 26.0, *) {
            prewarmTask?.cancel()
            prewarmTask = nil
            prewarmedArtwork = [:]
            prewarmedArtworkOrder = []
            removeLockScreenArtwork()
        }
        baseArtworkImage = nil
        appliedArtworkTrackKey = nil
        renderedArtworkLyricKey = nil
        artworkData = nil
        #endif
        baseTrackKey = nil
        representedTrack = nil
        baseTrackTitle = ""
        baseTrackArtist = ""
        baseTrackAlbum = ""
        info = [:]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        MPRemoteCommandCenter.shared().likeCommand.isActive = false
    }
}
