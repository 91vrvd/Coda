import Combine
import Foundation
import MediaPlayer
#if os(iOS)
import AVFoundation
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
    private var baseTrackTitle: String = ""
    private var baseTrackArtist: String = ""
    private var baseTrackAlbum: String = ""
    private var lastLyricPushUptime: TimeInterval = 0
    private var pendingLyricTask: Task<Void, Never>?
    private var liveLyricBoundaryTask: Task<Void, Never>?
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
    private var animatedArtworkTask: Task<Void, Never>?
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
        isPlaying: Bool
    ) -> CarBluetoothDisplayFields {
        let safeArtist = baseArtist.isEmpty ? "Coda" : baseArtist
        let activeMode: CarBluetoothLyricsMode?
        if isBluetoothOrCar && carBluetoothEnabled {
            activeMode = carBluetoothMode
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

        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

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
            guard let player else { return .noActionableNowPlayingItem }
            #if os(iOS)
            player.beginRemoteCommandBackgroundGuard(reason: "remote-next")
            #endif
            player.next()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak player] _ in
            guard let player else { return .noActionableNowPlayingItem }
            #if os(iOS)
            player.beginRemoteCommandBackgroundGuard(reason: "remote-previous")
            #endif
            player.previous()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak player] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            player?.seek(to: event.positionTime)
            return .success
        }

        center.likeCommand.isEnabled = true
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

        center.changeShuffleModeCommand.addTarget { [weak player] event in
            guard let player,
                  let event = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            let wantOn = event.shuffleType != .off
            if player.shuffleEnabled != wantOn { player.toggleShuffle() }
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
            if let target, player.repeatMode != target { player.repeatMode = target }
            return .success
        }
    }

    private func bindPlayerObservers(player: PlayerService, center: MPRemoteCommandCenter) {
        playbackStateCancellables.removeAll()
        #if os(macOS)
        player.$queueOrder
            .map { $0 == .shuffled }
            .removeDuplicates()
            .sink { enabled in
                center.changeShuffleModeCommand.currentShuffleType = enabled ? .items : .off
            }
            .store(in: &playbackStateCancellables)
        #else
        player.$shuffleEnabled
            .removeDuplicates()
            .sink { enabled in
                center.changeShuffleModeCommand.currentShuffleType = enabled ? .items : .off
            }
            .store(in: &playbackStateCancellables)
        #endif

        player.$repeatMode
            .removeDuplicates()
            .sink { mode in
                center.changeRepeatModeCommand.currentRepeatType = switch mode {
                case .off: .off
                case .one: .one
                case .all: .all
                }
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
            .combineLatest(BluetoothAudioMonitor.shared.$isCarAudioConnected)
            .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshBluetoothLyricsState(immediate: true)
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

    func reassertRemoteCommands() {
        #if os(iOS)
        UIApplication.shared.beginReceivingRemoteControlEvents()
        #endif
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        center.likeCommand.isEnabled = true
    }

    func forceRefresh(player: PlayerService) {
        reassertRemoteCommands()
        guard let track = player.currentTrack else { return }
        let dur = player.duration > 0 ? player.duration : track.duration
        updateMetadata(for: track, duration: dur, elapsed: player.livePlaybackTime, rate: player.isPlaying ? Double(AudioStudioManager.shared.tuning.effectivePlaybackRate) : 0.0)
    }

    func updateMetadata(for track: Track, duration: TimeInterval,
                        elapsed: TimeInterval = 0.0, rate: Double = 1.0) {
        let safeDuration = duration.isFinite && duration > 0 ? duration : max(track.duration, 1)
        let safeElapsed = elapsed.isFinite && elapsed >= 0 ? min(elapsed, safeDuration) : 0
        let trackKey = "\(track.provider.rawValue):\(track.id):\(track.name)"
        let sameTrack = (baseTrackKey == trackKey)
        baseTrackKey = trackKey
        baseTrackTitle = track.name
        baseTrackArtist = track.artistNames.isEmpty ? "Coda" : track.artistNames
        baseTrackAlbum = track.album.name

        let settings = SettingsManager.shared
        let isCarPlay: Bool = {
            #if os(iOS)
            return CarPlayConnector.shared.isConnected
            #else
            return false
            #endif
        }()
        let isBluetoothOrCar = BluetoothAudioMonitor.shared.isRouteBluetoothOrCar
            || (isCarPlay && settings.carPlayNowPlayingLyricsEnabled)
        let effectiveCarLyricsEnabled = settings.enhancedFeaturesEnabled
            && (settings.carBluetoothLyricsEnabled || (isCarPlay && settings.carPlayNowPlayingLyricsEnabled))
        let effectiveLockLyricsEnabled = settings.enhancedFeaturesEnabled && settings.lockScreenLyricsEnabled
        let isPlaying = (player?.isPlaying ?? false) && rate > 0
        let liveCtx = resolveLiveLyricContext(playing: isPlaying, isBluetoothOrCar: isBluetoothOrCar, isCarPlay: isCarPlay)
        let display = Self.resolvedLiveLyricsDisplay(
            baseTitle: baseTrackTitle,
            baseArtist: baseTrackArtist,
            baseAlbum: baseTrackAlbum,
            lyricLine: liveCtx?.current,
            lockScreenEnabled: effectiveLockLyricsEnabled,
            lockScreenMode: settings.lockScreenLyricsMode,
            carBluetoothEnabled: effectiveCarLyricsEnabled,
            carBluetoothMode: settings.carBluetoothLyricsMode,
            isBluetoothOrCar: isBluetoothOrCar,
            isPlaying: isPlaying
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
        ]
        if let player {
            let count = max(player.queue.count, 1)
            let idx = min(max(0, player.currentIndex), count - 1)
            nextInfo[MPNowPlayingInfoPropertyPlaybackQueueIndex] = idx
            nextInfo[MPNowPlayingInfoPropertyPlaybackQueueCount] = count
        }
        if sameTrack, let existingArt = info[MPMediaItemPropertyArtwork] {
            nextInfo[MPMediaItemPropertyArtwork] = existingArt
            #if os(iOS)
            if #available(iOS 26.0, *) {
                if let a34 = info[MPNowPlayingInfoProperty3x4AnimatedArtwork] {
                    nextInfo[MPNowPlayingInfoProperty3x4AnimatedArtwork] = a34
                }
                if let a11 = info[MPNowPlayingInfoProperty1x1AnimatedArtwork] {
                    nextInfo[MPNowPlayingInfoProperty1x1AnimatedArtwork] = a11
                }
            }
            #endif
        } else {
            #if os(iOS)
            baseArtworkImage = nil
            appliedArtworkTrackKey = nil
            renderedArtworkLyricKey = nil
            coverRenderTask?.cancel()
            coverRenderTask = nil
            animatedArtworkTask?.cancel()
            animatedArtworkTask = nil
            #endif
        }
        info = nextInfo
        lastElapsedPushUptime = ProcessInfo.processInfo.systemUptime
        lastElapsedPushValue = safeElapsed
        lastElapsedPushRate = rate
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = rate > 0 ? .playing : .paused
        refreshLikeState()

        #if os(iOS)
        if !sameTrack, #available(iOS 26.0, *),
           settings.motionCoverEnabled,
           settings.lockScreenFullScreenArtworkEnabled,
           !settings.lowPowerMode {
            startAnimatedArtworkTask(for: track, expectedTrackKey: trackKey)
        }
        if sameTrack, baseArtworkImage != nil, appliedArtworkTrackKey == trackKey {
            updateLockScreenCoverLyricsIfNeeded(context: liveCtx, isPlaying: isPlaying)
            return
        }
        #else
        if sameTrack, info[MPMediaItemPropertyArtwork] != nil {
            return
        }
        #endif

        artworkTask?.cancel()
        // 1024px: the lock screen's tap-to-fullscreen artwork presentation requires high-res art.
        guard let url = track.album.picUrl?.resizedImageURL(1024) else { return }
        let expectedTrackKey = trackKey
        artworkTask = Task { [weak self] in
            var appliedOnce = false
            let apply: ImageCache.CachedImageHandler = { [weak self] image in
                guard let self, !Task.isCancelled, self.baseTrackKey == expectedTrackKey else { return }
                // Set MPMediaItemArtwork exactly ONCE per song so Dynamic Island never flickers.
                if appliedOnce { return }
                appliedOnce = true
                #if os(iOS)
                self.baseArtworkImage = image
                self.appliedArtworkTrackKey = expectedTrackKey
                self.renderedArtworkLyricKey = "plain:\(expectedTrackKey)"
                #endif
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.info[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = self.info
                #if os(iOS)
                let currentlyPlaying = (self.player?.isPlaying ?? false)
                    && ((self.info[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0) > 0)
                let carPlay = CarPlayConnector.shared.isConnected
                let ctx = self.resolveLiveLyricContext(
                    playing: currentlyPlaying,
                    isBluetoothOrCar: BluetoothAudioMonitor.shared.isRouteBluetoothOrCar || (carPlay && SettingsManager.shared.carPlayNowPlayingLyricsEnabled),
                    isCarPlay: carPlay
                )
                self.updateLockScreenCoverLyricsIfNeeded(context: ctx, isPlaying: currentlyPlaying)
                #endif
            }
            if let image = await ImageCache.shared.image(for: url, onCachedImage: apply) {
                apply(image)
            }
        }
    }

    // MARK: - Unified Single-Timer Boundary Scheduler

    private func resolveLiveLyricContext(playing: Bool, isBluetoothOrCar: Bool, isCarPlay: Bool = false) -> LiveLyricContext? {
        liveLyricBoundaryTask?.cancel()
        liveLyricBoundaryTask = nil

        let settings = SettingsManager.shared
        guard settings.enhancedFeaturesEnabled else { return nil }
        let carLyricsOn = settings.carBluetoothLyricsEnabled || (isCarPlay && settings.carPlayNowPlayingLyricsEnabled)
        let needsLiveLyric = playing && (
            (isBluetoothOrCar && carLyricsOn)
            || settings.lockScreenLyricsEnabled
            || (settings.lockScreenCoverLyricsEnabled && !settings.lowPowerMode)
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
        if isCarPlay && settings.carPlayNowPlayingLyricsEnabled && !BluetoothAudioMonitor.shared.isBluetoothConnected {
            // Wired/Wireless CarPlay renders via local display pipeline (~0.20s paint lag).
            advance = Self.lockScreenAdvance(manual: settings.carLyricOffset)
        } else if isBluetoothOrCar && carLyricsOn {
            advance = Self.carAdvance(manual: settings.carLyricOffset, outputLatency: outputLatency)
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

    /// Updates or restores the Lock Screen / Dynamic Island / Car Bluetooth AVRCP title/artist
    /// and optional Lock Screen 3-line cover artwork lyrics cleanly.
    func refreshBluetoothLyricsState(immediate: Bool = false) {
        guard !info.isEmpty, baseTrackKey != nil else { return }
        let settings = SettingsManager.shared
        let isCarPlay: Bool = {
            #if os(iOS)
            return CarPlayConnector.shared.isConnected
            #else
            return false
            #endif
        }()
        let isBluetoothOrCar = BluetoothAudioMonitor.shared.isRouteBluetoothOrCar
            || (isCarPlay && settings.carPlayNowPlayingLyricsEnabled)
        let effectiveCarLyricsEnabled = settings.enhancedFeaturesEnabled
            && (settings.carBluetoothLyricsEnabled || (isCarPlay && settings.carPlayNowPlayingLyricsEnabled))
        let effectiveLockLyricsEnabled = settings.enhancedFeaturesEnabled && settings.lockScreenLyricsEnabled
        let isPlaying = (player?.isPlaying ?? false)
            && ((info[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0) > 0)

        let lyricCtx = resolveLiveLyricContext(playing: isPlaying, isBluetoothOrCar: isBluetoothOrCar, isCarPlay: isCarPlay)
        let display = Self.resolvedLiveLyricsDisplay(
            baseTitle: baseTrackTitle,
            baseArtist: baseTrackArtist,
            baseAlbum: baseTrackAlbum,
            lyricLine: lyricCtx?.current,
            lockScreenEnabled: effectiveLockLyricsEnabled,
            lockScreenMode: settings.lockScreenLyricsMode,
            carBluetoothEnabled: effectiveCarLyricsEnabled,
            carBluetoothMode: settings.carBluetoothLyricsMode,
            isBluetoothOrCar: isBluetoothOrCar,
            isPlaying: isPlaying
        )

        #if os(iOS)
        updateLockScreenCoverLyricsIfNeeded(context: lyricCtx, isPlaying: isPlaying)
        if #available(iOS 26.0, *), (!settings.lockScreenFullScreenArtworkEnabled || !settings.motionCoverEnabled || settings.lowPowerMode) {
            if info[MPNowPlayingInfoProperty3x4AnimatedArtwork] != nil || info[MPNowPlayingInfoProperty1x1AnimatedArtwork] != nil {
                animatedArtworkTask?.cancel()
                animatedArtworkTask = nil
                info.removeValue(forKey: MPNowPlayingInfoProperty3x4AnimatedArtwork)
                info.removeValue(forKey: MPNowPlayingInfoProperty1x1AnimatedArtwork)
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
        #endif

        let currentTitle = info[MPMediaItemPropertyTitle] as? String ?? ""
        let currentArtist = info[MPMediaItemPropertyArtist] as? String ?? ""
        let currentAlbum = info[MPMediaItemPropertyAlbumTitle] as? String ?? ""
        guard currentTitle != display.title
                || currentArtist != display.artist
                || currentAlbum != display.album else {
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let elapsedSinceLast = now - lastLyricPushUptime
        if !immediate && elapsedSinceLast < Self.minDebounceInterval {
            let wait = Self.minDebounceInterval - elapsedSinceLast
            pendingLyricTask?.cancel()
            pendingLyricTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(wait))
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
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    #if os(iOS)
    private func updateLockScreenCoverLyricsIfNeeded(context: LiveLyricContext?, isPlaying: Bool) {
        guard let baseImage = baseArtworkImage, let trackKey = baseTrackKey else { return }
        let settings = SettingsManager.shared
        let shouldDraw = settings.enhancedFeaturesEnabled && settings.lockScreenCoverLyricsEnabled && !settings.lowPowerMode && isPlaying && context != nil

        guard shouldDraw, let context else {
            if renderedArtworkLyricKey != "plain:\(trackKey)" {
                coverRenderTask?.cancel()
                coverRenderTask = nil
                renderedArtworkLyricKey = "plain:\(trackKey)"
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: baseImage.size) { _ in baseImage }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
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
                MPNowPlayingInfoCenter.default().nowPlayingInfo = self.info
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

    @available(iOS 26.0, *)
    private static let cachedSupportedAnimatedArtworkKeys: Set<String> = Set(MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys)

    @available(iOS 26.0, *)
    private func startAnimatedArtworkTask(for track: Track, expectedTrackKey: String) {
        // Never invoke AVAssetImageGenerator / VideoToolbox while in background:
        // iOS terminates background GPU/Metal video decode work and spikes main-thread CPU.
        guard UIApplication.shared.applicationState != .background else { return }
        let supportedKeys = Self.cachedSupportedAnimatedArtworkKeys
        guard supportedKeys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork)
                || supportedKeys.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork) else {
            return
        }

        let cached = MotionCoverStore.shared.cached(for: track)
        animatedArtworkTask = Task { [weak self] in
            if cached == nil {
                // Skipping through songs should not trigger Apple Music lookups for each track.
                do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            }
            guard !Task.isCancelled, UIApplication.shared.applicationState != .background else { return }
            guard let videoURL = await MotionCoverStore.shared.video(for: track),
                  !Task.isCancelled,
                  UIApplication.shared.applicationState != .background else { return }

            // Perform all AVURLAsset inspection and frame generation off the MainActor.
            let prepared: (key: String, preview: UIImage?)? = await Task.detached(priority: .utility) {
                let asset = AVURLAsset(url: videoURL)
                guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
                      !Task.isCancelled else { return nil }
                let naturalSize = (try? await videoTrack.load(.naturalSize)) ?? .zero
                let transform = (try? await videoTrack.load(.preferredTransform)) ?? .identity
                let transformed = naturalSize.applying(transform)
                let width = abs(transformed.width)
                let height = abs(transformed.height)
                guard width > 0, height > 0 else { return nil }

                let isTall = height > width * 1.15
                let key = isTall ? MPNowPlayingInfoProperty3x4AnimatedArtwork : MPNowPlayingInfoProperty1x1AnimatedArtwork
                guard supportedKeys.contains(key) else { return nil }

                let isForeground = await MainActor.run { UIApplication.shared.applicationState != .background }
                guard isForeground, !Task.isCancelled else { return nil }

                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 512, height: 512)
                let previewCGImage = try? await generator.image(at: .zero).image
                guard !Task.isCancelled else { return nil }
                return (key, previewCGImage.map { UIImage(cgImage: $0) })
            }.value

            guard let self, let prepared, !Task.isCancelled, self.baseTrackKey == expectedTrackKey else { return }
            let previewImage = prepared.preview
            let artworkID = "\(track.album.id)-\(videoURL.lastPathComponent)"
            let animatedArtwork = MPMediaItemAnimatedArtwork(
                artworkID: artworkID,
                previewImageRequestHandler: { _, completion in
                    completion(previewImage)
                },
                videoAssetFileURLRequestHandler: { _, completion in
                    completion(FileManager.default.fileExists(atPath: videoURL.path) ? videoURL : nil)
                }
            )

            self.info[prepared.key] = animatedArtwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = self.info
        }
    }
    #endif

    func updateDuration(_ duration: TimeInterval) {
        guard !info.isEmpty, duration.isFinite, duration > 0 else { return }
        if let existing = info[MPMediaItemPropertyPlaybackDuration] as? TimeInterval,
           abs(existing - duration) < 0.5 {
            return
        }
        info[MPMediaItemPropertyPlaybackDuration] = duration
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func updateElapsed(_ elapsed: TimeInterval, rate: Double, force: Bool = false) {
        guard !info.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let shouldPush = Self.shouldPushElapsedUpdate(
            elapsed: elapsed,
            rate: rate,
            lastElapsed: lastElapsedPushValue,
            lastRate: lastElapsedPushRate,
            secondsSinceLastPush: now - lastElapsedPushUptime,
            force: force
        )
        guard shouldPush else { return }

        lastElapsedPushUptime = now
        lastElapsedPushValue = elapsed
        lastElapsedPushRate = rate

        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        info[MPNowPlayingInfoPropertyPlaybackRate] = rate
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = rate > 0 ? .playing : .paused
        if rate == 0 || BluetoothAudioMonitor.shared.isRouteBluetoothOrCar
            || SettingsManager.shared.lockScreenLyricsEnabled
            || SettingsManager.shared.lockScreenCoverLyricsEnabled {
            refreshBluetoothLyricsState(immediate: true)
        }
    }

    func clear() {
        liveLyricBoundaryTask?.cancel()
        liveLyricBoundaryTask = nil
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
        animatedArtworkTask?.cancel()
        animatedArtworkTask = nil
        baseArtworkImage = nil
        appliedArtworkTrackKey = nil
        renderedArtworkLyricKey = nil
        #endif
        baseTrackKey = nil
        baseTrackTitle = ""
        baseTrackArtist = ""
        baseTrackAlbum = ""
        info = [:]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        MPRemoteCommandCenter.shared().likeCommand.isActive = false
    }
}
