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
    public struct LiveActivitySnapshot: Equatable, Sendable {
        public let isEnabled: Bool
        public let title: String
        public let artist: String
        public let playlistTitle: String
        public let isPlaying: Bool
        public let playbackModeRaw: String
        public let playbackModeShortTitle: String
        public let playbackModeSymbol: String
        public let liked: Bool
        public let elapsed: Double
        public let duration: Double
    }

    public var onLiveActivitySnapshot: (@MainActor (LiveActivitySnapshot) -> Void)?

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
        // Player clock compares `elapsed + offset` against `line.time`, which is equivalent to
        // shifting scheduled line timestamps to `line.time - offset` (+0.5s leads 0.5s earlier).
        let pairs: [[Any]] = lines
            .compactMap { line -> (Double, String)? in
                let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                let time = max(0, line.time - offset)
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

    /// Deterministic 64-bit FNV-1a filename so cover cache survives app relaunches
    /// and can be pre-warmed for upcoming tracks without colliding across sessions.
    nonisolated static func stableCoverFileName(for urlString: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in urlString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(format: "art-%016llx.jpg", hash)
    }

    nonisolated static func predictAdjacentTracks(
        queue: [Track],
        currentIndex: Int,
        playbackMode: PlaybackMode,
        playNextList: [Track] = []
    ) -> (prev: Track?, next: Track?, repeatModeCode: Int) {
        let code: Int = switch playbackMode {
        case .singleLoop: 2
        case .listLoop, .shuffle: 1
        default: 0
        }
        guard !queue.isEmpty, queue.indices.contains(currentIndex) else {
            if playbackMode != .singleLoop, let inserted = playNextList.first {
                return (nil, inserted, code)
            }
            return (nil, nil, code)
        }
        // `queue` passed from WidgetSyncBridge is `player.activeQueue` (already shuffled
        // when in `.shuffle` and pre-seeded when in `.roaming`), so adjacent tracks are exact.
        let repeatMode: RepeatMode = switch playbackMode {
        case .singleLoop: .one
        case .listLoop, .shuffle: .all
        case .sequential, .roaming: .off
        }
        let base = predictAdjacentTracks(
            queue: queue,
            currentIndex: currentIndex,
            repeatMode: repeatMode,
            queueOrder: .listed
        )
        if playbackMode != .singleLoop, let inserted = playNextList.first {
            return (base.prev, inserted, base.repeatModeCode)
        }
        return base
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

    public func forceRefreshNow(reason: String = "manual-restore") {
        #if os(iOS)
        writeHeartbeat()
        pushCurrentState(forceReload: true, reason: reason)
        #else
        _ = reason
        #endif
    }

    // MARK: - iOS Runtime Engine

    #if os(iOS)
    private var started = false
    private var cancellables: Set<AnyCancellable> = []
    private var backgroundRenewTimer: Timer?
    private var lastBackgroundRenewAt: TimeInterval = 0
    private var handledStamp: Double = 0
    private var lastPublishedTrackID: Int?
    private var lastPublishedPlaying: Bool?
    private var lastFetchedCoverURL: String?
    private var lastFetchedNextCoverURL: String?
    private var lastFetchedPrevCoverURL: String?
    private var lastLyricScheduleTrackID: Int?
    private var lastLyricScheduleOffset: TimeInterval = 0
    private var lyricsClearedInShared = false
    private var hasInstalledWidgets = true
    private var pushScheduled = false
    private var pendingForceReload = false
    private var pendingPushReason = ""
    private var coverSlotGeneration: [String: UInt64] = [:]
    private var coverColorCache: [String: (Double, Double, Double)] = [:]
    private static let coverIOQueue = DispatchQueue(label: "wow.caicai.coda.widget-cover.io", qos: .utility)
    private static let ioQueue = DispatchQueue(label: "wow.caicai.coda.widget-io", qos: .utility)

    public func start() {
        guard !started else { return }
        started = true
        syncAllPreferencesToShared()
        loadHandledStamp()
        registerDarwinObserver()
        observePlayer()
        observeLifecycle()
        refreshInstalledWidgetPresence()
        startHeartbeatTimer()
        pushCurrentState(forceReload: true, reason: "launch")
        appendLog("started group=\(resolvedGroupIDValue) src=\(resolvedGroupSource)")
    }

    private func refreshInstalledWidgetPresence() {
        WidgetCenter.shared.getCurrentConfigurations { [weak self] result in
            guard case .success(let infos) = result else { return }
            let installed = !infos.isEmpty
            Task { @MainActor [weak self] in
                guard let self else { return }
                let becameInstalled = installed && !self.hasInstalledWidgets
                self.hasInstalledWidgets = installed
                if becameInstalled {
                    self.writeHeartbeat()
                    self.schedulePushCurrentState(forceReload: true, reason: "widget-installed")
                }
            }
        }
    }

    private func schedulePushCurrentState(forceReload: Bool, reason: String) {
        if forceReload { pendingForceReload = true }
        pendingPushReason = reason
        guard !pushScheduled else { return }
        pushScheduled = true
        // Defer past Combine `@Published` `willSet` so Live Activity & widgets always see latest values.
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pushScheduled = false
            let force = self.pendingForceReload
            let finalReason = self.pendingPushReason
            self.pendingForceReload = false
            self.pendingPushReason = ""
            self.pushCurrentState(forceReload: force, reason: finalReason)
        }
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
        if action == "toggle" {
            player.togglePlayPause()
            return
        }
        if action == "prev" {
            player.previous()
            return
        }
        if action == "next" {
            player.next()
            return
        }
        if action == "like" {
            if let track = player.currentTrack {
                Task { @MainActor in
                    await AccountStore.shared.toggleLike(track: track)
                }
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
                self?.schedulePushCurrentState(forceReload: true, reason: "song-change")
            }
            .store(in: &cancellables)

        player.$isPlaying
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.schedulePushCurrentState(forceReload: true, reason: "state-flip")
            }
            .store(in: &cancellables)

        player.$duration
            .removeDuplicates()
            .throttle(for: .milliseconds(500), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in
                self?.schedulePushCurrentState(forceReload: false, reason: "duration")
            }
            .store(in: &cancellables)

        Publishers.CombineLatest4(
            player.$queue.map { $0.count },
            player.$currentIndex,
            player.$playbackMode,
            player.$playNextList.map { $0.map(\.id) }
        )
        .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
        .sink { [weak self] _ in
            guard let self, self.hasInstalledWidgets else { return }
            self.pushAdjacentTracks()
        }
        .store(in: &cancellables)

        player.$playbackMode
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.schedulePushCurrentState(forceReload: true, reason: "mode-change")
            }
            .store(in: &cancellables)

        player.$activePlaylist
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.schedulePushCurrentState(forceReload: true, reason: "playlist-change")
            }
            .store(in: &cancellables)

        AccountStore.shared.$likedTrackIDs
            .sink { [weak self] _ in
                self?.schedulePushCurrentState(forceReload: true, reason: "like-change")
            }
            .store(in: &cancellables)

        player.lyricsCursor.$seekRevision
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.schedulePushCurrentState(forceReload: true, reason: "seek")
            }
            .store(in: &cancellables)

        SettingsManager.shared.$lockScreenLiveActivityControlsEnabled
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.schedulePushCurrentState(forceReload: false, reason: "live-activity-pref")
            }
            .store(in: &cancellables)

        player.$lyrics
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.lyricsEnabled, self.hasInstalledWidgets else { return }
                    self.pushLyrics(force: true)
                }
            }
            .store(in: &cancellables)

        player.lyricsCursor.$activeIndex
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.lyricsEnabled, self.hasInstalledWidgets else { return }
                    self.pushLyrics(force: false)
                }
            }
            .store(in: &cancellables)
    }

    private func observeLifecycle() {
        let nc = NotificationCenter.default
        nc.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.stopBackgroundRenewTimer()
                self.refreshInstalledWidgetPresence()
                if self.hasInstalledWidgets {
                    self.writeHeartbeat()
                }
                self.consumePendingCommandIfAny()
                self.schedulePushCurrentState(forceReload: false, reason: "active")
            }
            .store(in: &cancellables)

        nc.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.hasInstalledWidgets {
                    self.writeHeartbeat()
                    self.startBackgroundRenewTimer()
                }
                self.pushCurrentState(forceReload: self.hasInstalledWidgets, reason: "background")
            }
            .store(in: &cancellables)
    }

    private func startHeartbeatTimer() {
        // Avoid running a 1Hz `.common` timer on the main thread during 120Hz scrolling.
        // Foreground updates are event-driven (Darwin notifications + player state + lifecycle);
        // background renewal uses a gentle 15s `.default` timer only while playing.
        stopBackgroundRenewTimer()
        if hasInstalledWidgets {
            writeHeartbeat()
            if UIApplication.shared.applicationState == .background {
                startBackgroundRenewTimer()
            }
        }
    }

    private func startBackgroundRenewTimer() {
        stopBackgroundRenewTimer()
        let timer = Timer(timeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.hasInstalledWidgets,
                      UIApplication.shared.applicationState == .background else {
                    self?.stopBackgroundRenewTimer()
                    return
                }
                self.writeHeartbeat()
                self.consumePendingCommandIfAny()
                if PlayerService.shared.isPlaying {
                    self.lastBackgroundRenewAt = Date().timeIntervalSince1970
                    self.pushCurrentState(forceReload: false, reason: "heartbeat-renew")
                    WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
                }
            }
        }
        timer.tolerance = 2.0
        RunLoop.main.add(timer, forMode: .default)
        backgroundRenewTimer = timer
    }

    private func stopBackgroundRenewTimer() {
        backgroundRenewTimer?.invalidate()
        backgroundRenewTimer = nil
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
        let targetURL = dir.appendingPathComponent("heartbeat.txt")
        Self.ioQueue.async {
            try? content.write(to: targetURL, atomically: true, encoding: .utf8)
        }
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
        let text = String(format: "%.3f", handledStamp)
        Self.ioQueue.async {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func consumePendingCommandIfAny() {
        guard let dir = sharedContainerURL() else { return }
        let cmdURL = dir.appendingPathComponent("command.txt")
        let ackURL = dir.appendingPathComponent("ack.txt")
        let knownStamp = handledStamp
        Self.ioQueue.async { [weak self] in
            guard let raw = try? String(contentsOf: cmdURL, encoding: .utf8) else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = trimmed.split(separator: " ")
            guard parts.count >= 2, let stamp = Double(parts[0]) else { return }
            guard stamp > knownStamp else {
                try? FileManager.default.removeItem(at: cmdURL)
                return
            }
            let action = String(parts[1])
            try? String(format: "%.3f", stamp).write(to: ackURL, atomically: true, encoding: .utf8)
            if let cur = try? String(contentsOf: cmdURL, encoding: .utf8), cur == raw {
                try? FileManager.default.removeItem(at: cmdURL)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyWidgetCommand(action: action, stamp: stamp)
            }
        }
    }

    private func applyWidgetCommand(action: String, stamp: Double) {
        guard stamp > handledStamp else { return }
        saveHandledStamp(stamp)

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
        case "cycle-playlist":
            player.cycleQuickPlaylist()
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
            onLiveActivitySnapshot?(LiveActivitySnapshot(
                isEnabled: false,
                title: "",
                artist: "",
                playlistTitle: "",
                isPlaying: false,
                playbackModeRaw: mode.rawValue,
                playbackModeShortTitle: mode.shortTitle,
                playbackModeSymbol: mode.symbolName,
                liked: false,
                elapsed: 0,
                duration: 0
            ))
            return
        }

        let trackChanged = lastPublishedTrackID != track.id
        let playChanged = lastPublishedPlaying != player.isPlaying
        lastPublishedTrackID = track.id
        lastPublishedPlaying = player.isPlaying

        let duration = player.duration > 0 ? player.duration : track.duration
        let liveElapsed = max(0, player.livePlaybackTime)
        let clampedElapsed = duration > 0 ? min(liveElapsed, duration) : liveElapsed
        let isLiked = AccountStore.shared.isLiked(track.id)
        sd.set(track.name, forKey: "title")
        sd.set(track.artistNames, forKey: "artist")
        sd.set(track.album.name, forKey: "album")
        sd.set(clampedElapsed, forKey: "elapsed")
        sd.set(max(0, duration), forKey: "duration")
        sd.set(player.isPlaying, forKey: "playing")
        sd.set(player.isPlaying, forKey: "desiredPlaying")
        sd.set(isLiked, forKey: "liked")
        sd.set(now, forKey: "stamp")
        sd.set(false, forKey: "tapLink")
        sd.synchronize()

        onLiveActivitySnapshot?(LiveActivitySnapshot(
            isEnabled: SettingsManager.shared.lockScreenLiveActivityControlsEnabled,
            title: track.name,
            artist: track.artistNames,
            playlistTitle: player.activePlaylist?.title ?? "",
            isPlaying: player.isPlaying,
            playbackModeRaw: mode.rawValue,
            playbackModeShortTitle: mode.shortTitle,
            playbackModeSymbol: mode.symbolName,
            liked: isLiked,
            elapsed: clampedElapsed,
            duration: max(0, duration)
        ))

        guard hasInstalledWidgets || reason == "manual-restore" else { return }

        if trackChanged {
            let syncHit = resolveAndWriteCoverAtomically(urlString: track.album.picUrl, defaultsKey: "coverName")
            pushAdjacentTracks()
            pushLyrics(force: true)
            if !syncHit {
                fetchAndSaveCover(urlString: track.album.picUrl, targetPrefix: "cover", defaultsKey: "coverName")
            }
        } else if lyricsEnabled {
            pushLyrics(force: false)
        }

        if forceReload && (trackChanged || playChanged || reason == "launch" || reason == "background" || reason == "pref-lyrics" || reason == "seek" || reason == "mode-change" || reason == "like-change" || reason == "playlist-change" || reason == "manual-restore" || reason.hasPrefix("cmd-")) {
            let delay = trackChanged ? 0.05 : (reason == "seek" || reason == "mode-change" || reason == "like-change" || reason == "manual-restore" || reason.hasPrefix("cmd-") ? 0.05 : 0.35)
            triggerReload(reason: reason, delay: delay)
        }
    }

    /// Main-thread fast path: only commits cached filenames & RGB values when already in memory.
    /// Any disk read, image decode, color extraction, JPEG encode, or cache prune runs off main thread.
    private func resolveAndWriteCoverAtomically(urlString: String?, defaultsKey: String) -> Bool {
        guard let sd = sharedDefaults(),
              let urlString,
              let container = sharedContainerURL() else {
            return false
        }
        let fileName = Self.stableCoverFileName(for: urlString)
        let destURL = container.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            lastFetchedCoverURL = urlString
            sd.set(fileName, forKey: defaultsKey)
            if let rgb = coverColorCache[urlString] {
                sd.set(rgb.0, forKey: "coverBlendR")
                sd.set(rgb.1, forKey: "coverBlendG")
                sd.set(rgb.2, forKey: "coverBlendB")
                sd.set(true, forKey: "hasCoverBlend")
                sd.synchronize()
                return true
            }
            sd.synchronize()
            let gen = nextCoverGeneration(for: "cover")
            let groupID = resolvedGroupIDValue
            Self.coverIOQueue.async { [weak self] in
                guard let data = try? Data(contentsOf: destURL),
                      let img = UIImage(data: data) else { return }
                let rgb = Self.dominantRGB(of: img)
                Task { @MainActor [weak self] in
                    guard let self,
                          self.coverSlotGeneration["cover"] == gen,
                          self.lastFetchedCoverURL == urlString else { return }
                    self.coverColorCache[urlString] = rgb
                    if let d = UserDefaults(suiteName: groupID) {
                        d.set(rgb.0, forKey: "coverBlendR")
                        d.set(rgb.1, forKey: "coverBlendG")
                        d.set(rgb.2, forKey: "coverBlendB")
                        d.set(true, forKey: "hasCoverBlend")
                        d.synchronize()
                    }
                    self.triggerReload(reason: "cover-color-ready", delay: 0.0)
                }
            }
            return true
        }
        return false
    }

    private func nextCoverGeneration(for slot: String) -> UInt64 {
        let next = (coverSlotGeneration[slot] ?? 0) &+ 1
        coverSlotGeneration[slot] = next
        return next
    }

    nonisolated private static func dominantRGB(of img: UIImage) -> (Double, Double, Double) {
        guard let cg = img.cgImage else { return (0.85, 0.55, 0.55) }
        let n = 16
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(
            data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (0.85, 0.55, 0.55) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var r = 0.0, g = 0.0, b = 0.0, ws = 0.0
        for i in 0..<(n * n) {
            let cr = Double(px[i * 4]) / 255
            let cg2 = Double(px[i * 4 + 1]) / 255
            let cb = Double(px[i * 4 + 2]) / 255
            let wgt = 0.25 + (max(cr, cg2, cb) - min(cr, cg2, cb)) * 2.0
            r += cr * wgt; g += cg2 * wgt; b += cb * wgt; ws += wgt
        }
        return ws > 0 ? (r / ws, g / ws, b / ws) : (0.85, 0.55, 0.55)
    }

    nonisolated private static func downsampleJPEG(_ image: UIImage) -> Data? {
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
        return finalImage.jpegData(compressionQuality: 0.82)
    }

    nonisolated private static func pruneCoverCache(in container: URL, keeping currentName: String) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: container,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let cached = files.filter { $0.lastPathComponent.hasPrefix("art-") && $0.lastPathComponent.hasSuffix(".jpg") }
        guard cached.count > 20 else { return }
        let sorted = cached.sorted { lhs, rhs in
            let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return d1 > d2
        }
        for stale in sorted.dropFirst(20) where stale.lastPathComponent != currentName {
            try? FileManager.default.removeItem(at: stale)
        }
    }

    private func pushAdjacentTracks() {
        guard let sd = sharedDefaults() else { return }
        let player = PlayerService.shared
        let activeQueue = player.activeQueue
        let adj = Self.predictAdjacentTracks(
            queue: activeQueue,
            currentIndex: player.currentIndex,
            playbackMode: player.playbackMode,
            playNextList: player.playNextList
        )
        sd.set(adj.repeatModeCode, forKey: "repeatMode")

        // Pre-warm current+2 cover as well so rapid double-skips hit local disk immediately.
        let lookaheadIdx = player.currentIndex + 2
        if activeQueue.indices.contains(lookaheadIdx),
           let lookaheadURL = activeQueue[lookaheadIdx].album.picUrl {
            fetchAndSaveCover(urlString: lookaheadURL, targetPrefix: "lookahead", defaultsKey: "lookaheadCoverName")
        }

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
        if !lyricsEnabled {
            if !lyricsClearedInShared || force {
                lyricsClearedInShared = true
                lastLyricScheduleTrackID = nil
                sd.set("", forKey: "lyricLine")
                sd.set("", forKey: "lyricSchedule")
                sd.removeObject(forKey: "lyricScheduleForTitle")
                sd.removeObject(forKey: "lyricScheduleForDuration")
            }
            return
        }
        lyricsClearedInShared = false
        let player = PlayerService.shared
        guard let track = player.currentTrack else {
            sd.set("", forKey: "lyricLine")
            sd.set("", forKey: "lyricSchedule")
            return
        }
        let lines = player.lyrics?.lines ?? []
        let activeLine: String = {
            guard player.isPlaying,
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
        if targetPrefix != "lookahead", urlString == lastFetched, urlString != nil { return }

        let gen = nextCoverGeneration(for: targetPrefix)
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
        let fileName = Self.stableCoverFileName(for: urlString)
        let destURL = container.appendingPathComponent(fileName)

        if FileManager.default.fileExists(atPath: destURL.path) {
            if let sd = UserDefaults(suiteName: groupID), targetPrefix != "lookahead" {
                sd.set(fileName, forKey: defaultsKey)
                sd.synchronize()
            }
            return
        }

        let priority: TaskPriority = targetPrefix == "cover" ? .userInitiated : .utility
        Task.detached(priority: priority) { [weak self] in
            var loadedImage: UIImage?
            if let cached = ImageCache.shared.cachedImage(for: url) {
                loadedImage = cached
            } else if let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = UIImage(data: data) {
                loadedImage = image
            }
            guard let image = loadedImage, let jpeg = Self.downsampleJPEG(image) else { return }
            do {
                try jpeg.write(to: destURL, options: .atomic)
            } catch {
                return
            }
            let rgb = Self.dominantRGB(of: image)
            Self.pruneCoverCache(in: container, keeping: fileName)
            guard targetPrefix != "lookahead" else { return }
            await MainActor.run { [weak self] in
                guard let self, self.coverSlotGeneration[targetPrefix] == gen else { return }
                switch targetPrefix {
                case "cover": self.lastFetchedCoverURL = urlString
                case "next": self.lastFetchedNextCoverURL = urlString
                default: self.lastFetchedPrevCoverURL = urlString
                }
                self.coverColorCache[urlString] = rgb
                guard let sd = UserDefaults(suiteName: groupID) else { return }
                sd.set(fileName, forKey: defaultsKey)
                if targetPrefix == "cover" {
                    sd.set(rgb.0, forKey: "coverBlendR")
                    sd.set(rgb.1, forKey: "coverBlendG")
                    sd.set(rgb.2, forKey: "coverBlendB")
                    sd.set(true, forKey: "hasCoverBlend")
                }
                sd.synchronize()
                if targetPrefix == "cover" {
                    self.triggerReload(reason: "cover-ready", delay: 0.0)
                }
            }
        }
    }
    #endif
}
