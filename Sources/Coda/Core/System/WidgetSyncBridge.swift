import Combine
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
import WidgetKit
#endif

// MARK: - Shared Widget Preference Types (cross-platform)

enum WidgetBackgroundMode: Int, CaseIterable, Identifiable, Sendable {
    case system = 0
    case dark = 1
    case light = 2
    case blend = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .dark: return "深色模式"
        case .light: return "浅色模式"
        case .blend: return "融色模式"
        }
    }
}

/// Stored raw values match CodaWidget.swift exactly: 0=关闭, 2=常规(默认), 1=稍快.
enum WidgetSpinMode: Int, CaseIterable, Identifiable, Sendable {
    case off = 0
    case regular = 2
    case faster = 1

    var id: Int { rawValue }

    var shortTitle: String {
        switch self {
        case .off: return "关闭"
        case .regular: return "常规"
        case .faster: return "稍快"
        }
    }

    func detailTitle(regularSeconds: Int, fasterSeconds: Int) -> String {
        switch self {
        case .off: return "关闭"
        case .regular: return "常规（\(regularSeconds) 秒一圈）"
        case .faster: return "稍快（\(fasterSeconds) 秒一圈）"
        }
    }
}

// MARK: - Native Widget Sync Bridge

@MainActor
public final class WidgetSyncBridge: ObservableObject {
    public static let shared = WidgetSyncBridge()
    static let defaultGroupID = "group.wow.caicai.coda"
    static let widgetKind = "CodaPlayerWidget"
    static let darwinToggleNotification = "coda.widget.toggle"

    private enum Keys {
        static let backgroundMode = "widgetBackgroundMode"
        static let smallSpinMode = "widgetSpinMode"
        static let mediumSpinMode = "widgetMediumSpinMode"
        static let mediumSquareCover = "widgetMediumSquareCover"
        static let largeSpinMode = "widgetLargeSpinMode"
        static let lyricsEnabled = "widgetLyricsEnabled"
        static let logEnabled = "widgetLogEnabled"
    }

    @Published var backgroundMode: WidgetBackgroundMode {
        didSet {
            guard oldValue != backgroundMode else { return }
            persistPreference(backgroundMode.rawValue, forKey: Keys.backgroundMode)
            triggerReload(reason: "pref-bg", delay: 0.1)
        }
    }

    @Published var smallSpinMode: WidgetSpinMode {
        didSet {
            guard oldValue != smallSpinMode else { return }
            persistPreference(smallSpinMode.rawValue, forKey: Keys.smallSpinMode)
            triggerReload(reason: "pref-spin-s", delay: 0.1)
        }
    }

    @Published var mediumSpinMode: WidgetSpinMode {
        didSet {
            guard oldValue != mediumSpinMode else { return }
            persistPreference(mediumSpinMode.rawValue, forKey: Keys.mediumSpinMode)
            triggerReload(reason: "pref-spin-m", delay: 0.1)
        }
    }

    @Published var mediumSquareCover: Bool {
        didSet {
            guard oldValue != mediumSquareCover else { return }
            persistPreference(mediumSquareCover, forKey: Keys.mediumSquareCover)
            triggerReload(reason: "pref-sq", delay: 0.1)
        }
    }

    @Published var largeSpinMode: WidgetSpinMode {
        didSet {
            guard oldValue != largeSpinMode else { return }
            persistPreference(largeSpinMode.rawValue, forKey: Keys.largeSpinMode)
            triggerReload(reason: "pref-spin-l", delay: 0.1)
        }
    }

    @Published var lyricsEnabled: Bool {
        didSet {
            guard oldValue != lyricsEnabled else { return }
            persistPreference(lyricsEnabled, forKey: Keys.lyricsEnabled)
            #if os(iOS)
            pushCurrentState(forceReload: true, reason: "pref-lyrics")
            #endif
        }
    }

    @Published var logEnabled: Bool {
        didSet {
            guard oldValue != logEnabled else { return }
            persistPreference(logEnabled, forKey: Keys.logEnabled)
        }
    }

    @Published private(set) var resolvedGroupIDValue: String
    @Published private(set) var resolvedGroupSource: String

    var spinSummary: String {
        "小 \(smallSpinMode.shortTitle) · 中 \(mediumSpinMode.shortTitle) · 大 \(largeSpinMode.shortTitle)"
    }

    // MARK: - Pure testable helpers

    nonisolated static func resolvedGroupID(
        fallback: String = defaultGroupID,
        altAppGroups: Any?,
        profileGroups: [String]?
    ) -> (id: String, source: String) {
        if let arr = altAppGroups as? [String],
           let found = arr.first(where: { $0.hasPrefix("group.") }) {
            return (found, "alt")
        }
        if let single = altAppGroups as? String, single.hasPrefix("group.") {
            return (single, "alt")
        }
        if let groups = profileGroups, !groups.isEmpty {
            if groups.contains(fallback) { return (fallback, "profile") }
            if let first = groups.first(where: { $0.hasPrefix("group.") }) {
                return (first, "profile")
            }
        }
        return (fallback, "fallback")
    }

    nonisolated static func encodeLyricScheduleJSON(lines: [LyricLine], offset: TimeInterval = 0) -> String {
        let pairs: [[Any]] = lines
            .compactMap { line -> (Double, String)? in
                let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                let time = max(0, line.time + offset)
                return (time, text)
            }
            .sorted { $0.0 < $1.0 }
            .map { [($0.0 * 100).rounded() / 100, $0.1] }
        guard !pairs.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: pairs, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return ""
        }
        return json
    }

    nonisolated static func predictAdjacentTracks(
        queue: [Track],
        currentIndex: Int,
        playbackMode: PlaybackMode
    ) -> (prev: Track?, next: Track?, repeatModeCode: Int) {
        let code: Int = switch playbackMode {
        case .singleLoop: 2
        case .listLoop: 1
        default: 0
        }
        guard !queue.isEmpty, queue.indices.contains(currentIndex) else {
            return (nil, nil, code)
        }
        if playbackMode.usesShuffledOrder || playbackMode == .roaming {
            return (nil, nil, code)
        }
        if playbackMode == .stopAfterCurrent {
            let prevIndex = currentIndex > 0 ? currentIndex - 1 : nil
            return (prevIndex.map { queue[$0] }, nil, 0)
        }
        let repeatMode = playbackMode.legacyRepeatMode
        return predictAdjacentTracks(
            queue: queue,
            currentIndex: currentIndex,
            repeatMode: repeatMode,
            queueOrder: .listed
        )
    }

    nonisolated static func predictAdjacentTracks(
        queue: [Track],
        currentIndex: Int,
        repeatMode: RepeatMode,
        queueOrder: QueueOrder
    ) -> (prev: Track?, next: Track?, repeatModeCode: Int) {
        let code: Int = switch repeatMode {
        case .off: 0
        case .all: 1
        case .one: 2
        }
        guard !queue.isEmpty, queue.indices.contains(currentIndex) else {
            return (nil, nil, code)
        }
        if queueOrder == .shuffled {
            // Shuffle order isn't predictable in advance; let widget avoid guessing wrong tracks.
            return (nil, nil, code)
        }
        let prevIndex: Int?
        if currentIndex > 0 {
            prevIndex = currentIndex - 1
        } else if repeatMode == .all, queue.count > 1 {
            prevIndex = queue.count - 1
        } else {
            prevIndex = nil
        }

        let nextIndex: Int?
        if repeatMode == .one {
            nextIndex = currentIndex
        } else if currentIndex + 1 < queue.count {
            nextIndex = currentIndex + 1
        } else if repeatMode == .all, queue.count > 1 {
            nextIndex = 0
        } else {
            nextIndex = nil
        }
        return (prevIndex.map { queue[$0] }, nextIndex.map { queue[$0] }, code)
    }

    // MARK: - Init

    private init() {
        let alt = Bundle.main.infoDictionary?["ALTAppGroups"]
        let profile = Self.readProfileAppGroups()
        let resolved = Self.resolvedGroupID(fallback: Self.defaultGroupID, altAppGroups: alt, profileGroups: profile)
        self.resolvedGroupIDValue = resolved.id
        self.resolvedGroupSource = resolved.source

        let std = UserDefaults.standard
        let bgRaw = std.object(forKey: Keys.backgroundMode) as? Int ?? WidgetBackgroundMode.blend.rawValue
        let sRaw = std.object(forKey: Keys.smallSpinMode) as? Int ?? WidgetSpinMode.regular.rawValue
        let mRaw = std.object(forKey: Keys.mediumSpinMode) as? Int ?? WidgetSpinMode.off.rawValue
        let mSq = std.object(forKey: Keys.mediumSquareCover) as? Bool ?? true
        let lRaw = std.object(forKey: Keys.largeSpinMode) as? Int ?? WidgetSpinMode.regular.rawValue
        let lyr = std.object(forKey: Keys.lyricsEnabled) as? Bool ?? false
        let log = std.object(forKey: Keys.logEnabled) as? Bool ?? false

        self.backgroundMode = WidgetBackgroundMode(rawValue: bgRaw) ?? .blend
        self.smallSpinMode = WidgetSpinMode(rawValue: sRaw) ?? .regular
        self.mediumSpinMode = WidgetSpinMode(rawValue: mRaw) ?? .off
        self.mediumSquareCover = mSq
        self.largeSpinMode = WidgetSpinMode(rawValue: lRaw) ?? .regular
        self.lyricsEnabled = lyr
        self.logEnabled = log
    }

    private func sharedDefaults() -> UserDefaults? {
        #if os(iOS)
        return UserDefaults(suiteName: resolvedGroupIDValue)
        #else
        return nil
        #endif
    }

    private func sharedContainerURL() -> URL? {
        #if os(iOS)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: resolvedGroupIDValue)
        #else
        return nil
        #endif
    }

    private func persistPreference(_ value: Any, forKey key: String) {
        UserDefaults.standard.set(value, forKey: key)
        if let sd = sharedDefaults() {
            sd.set(value, forKey: key)
            sd.synchronize()
        }
    }

    private func syncAllPreferencesToShared() {
        guard let sd = sharedDefaults() else { return }
        sd.set(backgroundMode.rawValue, forKey: Keys.backgroundMode)
        sd.set(smallSpinMode.rawValue, forKey: Keys.smallSpinMode)
        sd.set(mediumSpinMode.rawValue, forKey: Keys.mediumSpinMode)
        sd.set(mediumSquareCover, forKey: Keys.mediumSquareCover)
        sd.set(largeSpinMode.rawValue, forKey: Keys.largeSpinMode)
        sd.set(lyricsEnabled, forKey: Keys.lyricsEnabled)
        sd.set(logEnabled, forKey: Keys.logEnabled)
        sd.synchronize()
    }

    private static func readProfileAppGroups() -> [String]? {
        let bundleURL = Bundle.main.bundleURL
        let candidates = [
            bundleURL.appendingPathComponent("embedded.mobileprovision"),
            bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("embedded.mobileprovision")
        ]
        for url in candidates {
            guard let raw = try? Data(contentsOf: url),
                  let start = raw.range(of: Data("<?xml".utf8)),
                  let end = raw.range(of: Data("</plist>".utf8), options: .backwards) else {
                continue
            }
            let plist = raw.subdata(in: start.lowerBound..<end.upperBound)
            guard let root = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil) as? [String: Any],
                  let ent = root["Entitlements"] as? [String: Any],
                  let groups = ent["com.apple.security.application-groups"] as? [String],
                  !groups.isEmpty else {
                continue
            }
            return groups
        }
        return nil
    }

    // MARK: - Reload & Logs

    private var pendingReloadTask: Task<Void, Never>?

    func reloadNow() {
        #if os(iOS)
        syncAllPreferencesToShared()
        pushCurrentState(forceReload: false, reason: "manual-reload")
        sharedDefaults()?.set(Date().timeIntervalSince1970, forKey: "reloadFireStamp")
        WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
        appendLog("reloadNow group=\(resolvedGroupIDValue) src=\(resolvedGroupSource)")
        #endif
    }

    private func triggerReload(reason: String, delay: TimeInterval) {
        #if os(iOS)
        pendingReloadTask?.cancel()
        pendingReloadTask = Task { @MainActor [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard !Task.isCancelled, let self else { return }
            self.sharedDefaults()?.set(Date().timeIntervalSince1970, forKey: "reloadFireStamp")
            WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
            self.appendLog("reload reason=\(reason)")
        }
        #endif
    }

    var isAppGroupContainerAccessible: Bool {
        sharedContainerURL() != nil
    }

    func readLog() -> String {
        guard let url = sharedContainerURL()?.appendingPathComponent("bridge-log.txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return text
    }

    func clearLog() {
        guard let url = sharedContainerURL()?.appendingPathComponent("bridge-log.txt") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func appendLog(_ message: String) {
        guard logEnabled, let dir = sharedContainerURL() else { return }
        let line = "\(Date().timeIntervalSince1970) bridge \(message)\n"
        let url = dir.appendingPathComponent("bridge-log.txt")
        if let data = line.data(using: .utf8) {
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                handle.write(data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    // MARK: - iOS Runtime Engine

    #if os(iOS)
    private var started = false
    private var cancellables: Set<AnyCancellable> = []
    private var heartbeatTimer: Timer?
    private var lastBackgroundRenewAt: TimeInterval = 0
    private var handledStamp: Double = 0
    private var lastPublishedTrackID: Int?
    private var lastPublishedPlaying: Bool?
    private var lastFetchedCoverURL: String?
    private var lastFetchedNextCoverURL: String?
    private var lastFetchedPrevCoverURL: String?
    private var lastLyricScheduleTrackID: Int?
    private var lastLyricScheduleOffset: TimeInterval = 0

    public func start() {
        guard !started else { return }
        started = true
        syncAllPreferencesToShared()
        loadHandledStamp()
        registerDarwinObserver()
        observePlayer()
        observeLifecycle()
        startHeartbeatTimer()
        pushCurrentState(forceReload: true, reason: "launch")
        appendLog("started group=\(resolvedGroupIDValue) src=\(resolvedGroupSource)")
    }

    public func handleWidgetOpenURL(_ url: URL) {
        guard url.scheme?.lowercased() == "coda-widget" else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let action = components?.queryItems?.first(where: { $0.name == "action" })?.value?.lowercased()
        let wantsPlay = components?.queryItems?.first(where: { $0.name == "play" })?.value == "1"
        appendLog("openURL action=\(action ?? "") wantsPlay=\(wantsPlay) url=\(url.absoluteString)")
        let player = PlayerService.shared
        if action == "playlists" {
            player.showNowPlaying = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                player.requestOpenPlaylistSwitcher()
            }
            return
        }
        if action == "modes" {
            player.showNowPlaying = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                player.requestOpenPlaybackModeSheet()
            }
            return
        }
        guard wantsPlay else { return }
        guard !player.isPlaying, player.currentTrack != nil else { return }
        player.resumePlaybackReliably(reason: "widget-open-play")
    }

    private func registerDarwinObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, observerPtr, _, _, _ in
                guard let observerPtr else { return }
                let bridge = Unmanaged<WidgetSyncBridge>.fromOpaque(observerPtr).takeUnretainedValue()
                Task { @MainActor in
                    bridge.consumePendingCommandIfAny()
                }
            },
            Self.darwinToggleNotification as CFString,
            nil,
            .deliverImmediately
        )
    }

    private func observePlayer() {
        let player = PlayerService.shared
        player.$currentTrack
            .removeDuplicates { $0?.id == $1?.id }
            .sink { [weak self] _ in
                self?.pushCurrentState(forceReload: true, reason: "song-change")
            }
            .store(in: &cancellables)

        player.$isPlaying
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.pushCurrentState(forceReload: true, reason: "state-flip")
            }
            .store(in: &cancellables)

        player.$duration
            .removeDuplicates()
            .throttle(for: .milliseconds(500), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in
                self?.pushCurrentState(forceReload: false, reason: "duration")
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(player.$queue.map { $0.count }, player.$currentIndex, player.$playbackMode)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.pushAdjacentTracks()
            }
            .store(in: &cancellables)

        player.$playbackMode
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.pushCurrentState(forceReload: true, reason: "mode-change")
            }
            .store(in: &cancellables)

        player.$activePlaylist
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.pushCurrentState(forceReload: true, reason: "playlist-change")
            }
            .store(in: &cancellables)

        AccountStore.shared.$likedTrackIDs
            .sink { [weak self] _ in
                self?.pushCurrentState(forceReload: true, reason: "like-change")
            }
            .store(in: &cancellables)

        player.lyricsCursor.$seekRevision
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.pushCurrentState(forceReload: true, reason: "seek")
            }
            .store(in: &cancellables)

        player.$lyrics
            .sink { [weak self] _ in
                self?.pushLyrics(force: true)
            }
            .store(in: &cancellables)

        player.lyricsCursor.$activeIndex
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.pushLyrics(force: false)
            }
            .store(in: &cancellables)
    }

    private func observeLifecycle() {
        let nc = NotificationCenter.default
        nc.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.writeHeartbeat()
                self.consumePendingCommandIfAny()
                self.pushCurrentState(forceReload: false, reason: "active")
            }
            .store(in: &cancellables)

        nc.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.writeHeartbeat()
                self.pushCurrentState(forceReload: true, reason: "background")
            }
            .store(in: &cancellables)
    }

    private func startHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        writeHeartbeat()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.writeHeartbeat()
                self.consumePendingCommandIfAny()
                let now = Date().timeIntervalSince1970
                if UIApplication.shared.applicationState == .background,
                   PlayerService.shared.isPlaying,
                   now - self.lastBackgroundRenewAt >= 15.0 {
                    self.lastBackgroundRenewAt = now
                    self.pushCurrentState(forceReload: false, reason: "heartbeat-renew")
                    WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    private func writeHeartbeat() {
        guard let dir = sharedContainerURL() else { return }
        let state: String = switch UIApplication.shared.applicationState {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "active"
        }
        let content = String(format: "%.3f %@", Date().timeIntervalSince1970, state)
        try? content.write(to: dir.appendingPathComponent("heartbeat.txt"), atomically: true, encoding: .utf8)
    }

    private func loadHandledStamp() {
        guard let url = sharedContainerURL()?.appendingPathComponent("handled-stamp.txt"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let val = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return
        }
        handledStamp = max(handledStamp, val)
    }

    private func saveHandledStamp(_ stamp: Double) {
        handledStamp = max(handledStamp, stamp)
        guard let url = sharedContainerURL()?.appendingPathComponent("handled-stamp.txt") else { return }
        try? String(format: "%.3f", handledStamp).write(to: url, atomically: true, encoding: .utf8)
    }

    private func consumePendingCommandIfAny() {
        guard let dir = sharedContainerURL() else { return }
        let cmdURL = dir.appendingPathComponent("command.txt")
        guard let raw = try? String(contentsOf: cmdURL, encoding: .utf8) else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: " ")
        guard parts.count >= 2, let stamp = Double(parts[0]) else { return }
        guard stamp > handledStamp else {
            // Already handled before relaunch; remove stale command file.
            try? FileManager.default.removeItem(at: cmdURL)
            return
        }
        let action = String(parts[1])
        saveHandledStamp(stamp)
        // Acknowledge immediately so TogglePlayIntent sees the host alive.
        try? String(format: "%.3f", stamp).write(to: dir.appendingPathComponent("ack.txt"), atomically: true, encoding: .utf8)
        if let cur = try? String(contentsOf: cmdURL, encoding: .utf8), cur == raw {
            try? FileManager.default.removeItem(at: cmdURL)
        }

        let player = PlayerService.shared
        appendLog("command action=\(action) stamp=\(stamp)")
        switch action {
        case "1":
            if !player.isPlaying { player.resumePlaybackReliably(reason: "widget-play") }
        case "0":
            if player.isPlaying { player.pause() }
        case "next":
            player.next()
        case "prev":
            player.previous()
        case "cycle-mode":
            player.cyclePlaybackModeForExternalControl()
        case "toggle-like":
            if let track = player.currentTrack {
                Task { @MainActor [weak self] in
                    await AccountStore.shared.toggleLike(track: track)
                    NowPlayingManager.shared.refreshLikeState()
                    self?.pushCurrentState(forceReload: true, reason: "cmd-toggle-like")
                }
            }
        default:
            break
        }
        pushCurrentState(forceReload: true, reason: "cmd-\(action)")
    }

    private func pushCurrentState(forceReload: Bool, reason: String) {
        guard let sd = sharedDefaults() else { return }
        let player = PlayerService.shared
        let now = Date().timeIntervalSince1970
        let mode = player.playbackMode
        sd.set(mode.rawValue, forKey: "playbackMode")
        sd.set(mode.shortTitle, forKey: "playbackModeTitle")
        sd.set(mode.symbolName, forKey: "playbackModeSymbol")
        sd.set(player.activePlaylist?.title ?? "", forKey: "activePlaylistTitle")

        guard let track = player.currentTrack else {
            sd.set("暂无播放", forKey: "title")
            sd.set("Coda", forKey: "artist")
            sd.set("", forKey: "album")
            sd.set(0.0, forKey: "elapsed")
            sd.set(0.0, forKey: "duration")
            sd.set(false, forKey: "playing")
            sd.set(false, forKey: "desiredPlaying")
            sd.set(false, forKey: "liked")
            sd.set(now, forKey: "stamp")
            sd.set("", forKey: "lyricLine")
            sd.synchronize()
            return
        }

        let trackChanged = lastPublishedTrackID != track.id
        let playChanged = lastPublishedPlaying != player.isPlaying
        lastPublishedTrackID = track.id
        lastPublishedPlaying = player.isPlaying

        let duration = player.duration > 0 ? player.duration : track.duration
        let liveElapsed = max(0, player.livePlaybackTime)
        sd.set(track.name, forKey: "title")
        sd.set(track.artistNames, forKey: "artist")
        sd.set(track.album.name, forKey: "album")
        sd.set(duration > 0 ? min(liveElapsed, duration) : liveElapsed, forKey: "elapsed")
        sd.set(max(0, duration), forKey: "duration")
        sd.set(player.isPlaying, forKey: "playing")
        sd.set(player.isPlaying, forKey: "desiredPlaying")
        sd.set(AccountStore.shared.isLiked(track.id), forKey: "liked")
        sd.set(now, forKey: "stamp")
        sd.set(false, forKey: "tapLink")
        sd.synchronize()

        if trackChanged {
            fetchAndSaveCover(urlString: track.album.picUrl, targetPrefix: "cover", defaultsKey: "coverName")
            pushAdjacentTracks()
            pushLyrics(force: true)
        } else {
            pushLyrics(force: false)
        }

        if forceReload && (trackChanged || playChanged || reason == "launch" || reason == "background" || reason == "pref-lyrics" || reason == "seek" || reason == "mode-change" || reason == "like-change" || reason == "playlist-change" || reason.hasPrefix("cmd-")) {
            let delay = trackChanged ? 0.65 : (reason == "seek" || reason == "mode-change" || reason == "like-change" || reason.hasPrefix("cmd-") ? 0.12 : 0.45)
            triggerReload(reason: reason, delay: delay)
        }
    }

    private func pushAdjacentTracks() {
        guard let sd = sharedDefaults() else { return }
        let player = PlayerService.shared
        let adj = Self.predictAdjacentTracks(
            queue: player.activeQueue,
            currentIndex: player.currentIndex,
            playbackMode: player.playbackMode
        )
        sd.set(adj.repeatModeCode, forKey: "repeatMode")

        let curTitle = player.currentTrack?.name ?? ""
        let curDur = player.duration > 0 ? player.duration : (player.currentTrack?.duration ?? 0)

        if let next = adj.next {
            sd.set(next.name, forKey: "nextTitle")
            sd.set(next.artistNames, forKey: "nextArtist")
            sd.set(next.album.name, forKey: "nextAlbum")
            sd.set(next.duration, forKey: "nextDuration")
            sd.set(curTitle, forKey: "nextForTitle")
            sd.set(curDur, forKey: "nextForDuration")
            fetchAndSaveCover(urlString: next.album.picUrl, targetPrefix: "next", defaultsKey: "nextCoverName")
        } else {
            for k in ["nextTitle", "nextArtist", "nextAlbum", "nextCoverName", "nextForTitle"] { sd.removeObject(forKey: k) }
            sd.removeObject(forKey: "nextDuration")
            sd.removeObject(forKey: "nextForDuration")
        }

        if let prev = adj.prev {
            sd.set(prev.name, forKey: "prevTitle")
            sd.set(prev.artistNames, forKey: "prevArtist")
            sd.set(prev.album.name, forKey: "prevAlbum")
            sd.set(prev.duration, forKey: "prevDuration")
            sd.set(curTitle, forKey: "prevForTitle")
            sd.set(curDur, forKey: "prevForDuration")
            fetchAndSaveCover(urlString: prev.album.picUrl, targetPrefix: "prev", defaultsKey: "prevCoverName")
        } else {
            for k in ["prevTitle", "prevArtist", "prevAlbum", "prevCoverName", "prevForTitle"] { sd.removeObject(forKey: k) }
            sd.removeObject(forKey: "prevDuration")
            sd.removeObject(forKey: "prevForDuration")
        }
        sd.synchronize()
    }

    private func pushLyrics(force: Bool) {
        guard let sd = sharedDefaults() else { return }
        let player = PlayerService.shared
        guard let track = player.currentTrack else {
            sd.set("", forKey: "lyricLine")
            sd.set("", forKey: "lyricSchedule")
            return
        }
        let lines = player.lyrics?.lines ?? []
        let activeLine: String = {
            guard lyricsEnabled, player.isPlaying,
                  let idx = player.lyricsCursor.activeIndex,
                  lines.indices.contains(idx) else {
                return ""
            }
            return lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        }()
        sd.set(activeLine, forKey: "lyricLine")

        let offset = player.lyricsTimeOffset
        if force || lastLyricScheduleTrackID != track.id || abs(lastLyricScheduleOffset - offset) > 0.05 {
            lastLyricScheduleTrackID = track.id
            lastLyricScheduleOffset = offset
            let json = Self.encodeLyricScheduleJSON(lines: lines, offset: offset)
            sd.set(json, forKey: "lyricSchedule")
            sd.set(track.name, forKey: "lyricScheduleForTitle")
            sd.set(player.duration > 0 ? player.duration : track.duration, forKey: "lyricScheduleForDuration")
        }
    }

    private func fetchAndSaveCover(urlString: String?, targetPrefix: String, defaultsKey: String) {
        let lastFetched: String? = switch targetPrefix {
        case "cover": lastFetchedCoverURL
        case "next": lastFetchedNextCoverURL
        default: lastFetchedPrevCoverURL
        }
        if urlString == lastFetched, urlString != nil { return }

        guard let urlString,
              let url = urlString.resizedImageURL(360),
              let container = sharedContainerURL() else {
            if targetPrefix == "cover" {
                lastFetchedCoverURL = nil
                sharedDefaults()?.removeObject(forKey: defaultsKey)
            }
            return
        }
        let groupID = resolvedGroupIDValue
        let hash = String(urlString.hashValue, radix: 16, uppercase: false)
            .replacingOccurrences(of: "-", with: "n")
        let fileName = "\(targetPrefix)-\(hash).jpg"
        let destURL = container.appendingPathComponent(fileName)

        Task.detached(priority: .utility) { [weak self] in
            var loadedImage: UIImage?
            if let cached = ImageCache.shared.cachedImage(for: url) {
                loadedImage = cached
            } else if let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = UIImage(data: data) {
                loadedImage = image
            }
            guard let image = loadedImage else { return }
            let maxPx: CGFloat = 240
            let px = max(image.size.width, image.size.height) * image.scale
            let finalImage: UIImage
            if px > maxPx {
                let s = maxPx / px
                let sz = CGSize(width: image.size.width * s, height: image.size.height * s)
                finalImage = UIGraphicsImageRenderer(size: sz).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: sz))
                }
            } else {
                finalImage = image
            }
            guard let jpeg = finalImage.jpegData(compressionQuality: 0.82) else { return }
            do {
                try jpeg.write(to: destURL, options: .atomic)
            } catch {
                return
            }
            // Prune stale files with the same prefix.
            if let files = try? FileManager.default.contentsOfDirectory(at: container, includingPropertiesForKeys: nil) {
                for f in files where f.lastPathComponent.hasPrefix("\(targetPrefix)-") && f.lastPathComponent != fileName {
                    try? FileManager.default.removeItem(at: f)
                }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                switch targetPrefix {
                case "cover": self.lastFetchedCoverURL = urlString
                case "next": self.lastFetchedNextCoverURL = urlString
                default: self.lastFetchedPrevCoverURL = urlString
                }
                guard let sd = UserDefaults(suiteName: groupID) else { return }
                sd.set(fileName, forKey: defaultsKey)
                sd.synchronize()
                if targetPrefix == "cover" {
                    self.triggerReload(reason: "cover-ready", delay: 0.25)
                }
            }
        }
    }
    #endif
}
