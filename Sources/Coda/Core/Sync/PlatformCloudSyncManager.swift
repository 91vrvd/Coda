import Foundation

/// Honest per-platform cloud synchronization capability declaration.
/// Coda never fakes cloud uploads for platforms whose APIs do not permit them.
struct PlatformCloudSyncCapability: Equatable, Identifiable, Sendable {
    let provider: MusicProvider
    let uploadsPlaybackLog: Bool
    let uploadsRecentPlay: Bool
    let syncsFavoritesAndPlaylists: Bool
    let pullsListeningHistory: Bool
    let pullsRankingsAndStats: Bool
    let usesNativeNeteaseFallback: Bool
    let limitationNote: String?

    var id: String { provider.rawValue }

    var uploadLevelTitle: String {
        if uploadsPlaybackLog {
            return "真实时长上报"
        }
        if uploadsRecentPlay {
            return "最近播放上报"
        }
        return "暂不支持上报"
    }

    static func capability(for provider: MusicProvider) -> PlatformCloudSyncCapability {
        switch provider.rawValue {
        case "netease":
            return PlatformCloudSyncCapability(
                provider: .netease,
                uploadsPlaybackLog: true,
                uploadsRecentPlay: true,
                syncsFavoritesAndPlaylists: true,
                pullsListeningHistory: true,
                pullsRankingsAndStats: true,
                usesNativeNeteaseFallback: true,
                limitationNote: "支持插件优先 + 原生 weblog 兜底真实写入网易云听歌记录、排行与最近播放"
            )
        case "kugou":
            return PlatformCloudSyncCapability(
                provider: .kugou,
                uploadsPlaybackLog: true,
                uploadsRecentPlay: true,
                syncsFavoritesAndPlaylists: true,
                pullsListeningHistory: true,
                pullsRankingsAndStats: true,
                usesNativeNeteaseFallback: false,
                limitationNote: "依赖插件 reports@1 (CSCC) 上报播放记录；拉取与收藏双向同步"
            )
        case "bodian":
            return PlatformCloudSyncCapability(
                provider: .bodian,
                uploadsPlaybackLog: false,
                uploadsRecentPlay: true,
                syncsFavoritesAndPlaylists: true,
                pullsListeningHistory: true,
                pullsRankingsAndStats: false,
                usesNativeNeteaseFallback: false,
                limitationNote: "平台接口仅支持「最近播放」写入，不含精确秒数上报"
            )
        case "qishui":
            return PlatformCloudSyncCapability(
                provider: .qishui,
                uploadsPlaybackLog: false,
                uploadsRecentPlay: true,
                syncsFavoritesAndPlaylists: true,
                pullsListeningHistory: true,
                pullsRankingsAndStats: false,
                usesNativeNeteaseFallback: false,
                limitationNote: "平台接口仅支持「最近播放」写入，不含精确秒数上报"
            )
        case "youtube-music":
            return PlatformCloudSyncCapability(
                provider: provider,
                uploadsPlaybackLog: true,
                uploadsRecentPlay: true,
                syncsFavoritesAndPlaylists: true,
                pullsListeningHistory: true,
                pullsRankingsAndStats: false,
                usesNativeNeteaseFallback: false,
                limitationNote: "依赖插件 reports@1 汇报播放记录"
            )
        case "qq":
            return PlatformCloudSyncCapability(
                provider: .qq,
                uploadsPlaybackLog: false,
                uploadsRecentPlay: false,
                syncsFavoritesAndPlaylists: true,
                pullsListeningHistory: true,
                pullsRankingsAndStats: true,
                usesNativeNeteaseFallback: false,
                limitationNote: "支持收藏/歌单与拉取多周期听歌榜；听歌行为上传受 QQ 协议限制暂不支持"
            )
        case "spotify":
            return PlatformCloudSyncCapability(
                provider: provider,
                uploadsPlaybackLog: false,
                uploadsRecentPlay: false,
                syncsFavoritesAndPlaylists: true,
                pullsListeningHistory: false,
                pullsRankingsAndStats: false,
                usesNativeNeteaseFallback: false,
                limitationNote: "支持收藏/歌单同步；听歌历史建议通过 Spotify 官方导出 JSON 导入"
            )
        default:
            return PlatformCloudSyncCapability(
                provider: provider,
                uploadsPlaybackLog: false,
                uploadsRecentPlay: false,
                syncsFavoritesAndPlaylists: false,
                pullsListeningHistory: false,
                pullsRankingsAndStats: false,
                usesNativeNeteaseFallback: false,
                limitationNote: "仅保留本机听歌统计，不支持云端回写"
            )
        }
    }

    /// Resolves honest runtime capability against the currently installed script plugin,
    /// so platforms like Qishui automatically unlock duration reporting if a plugin adds
    /// `reports@1.reportPlayback` without falsely claiming support beforehand.
    @MainActor
    static func liveCapability(for provider: MusicProvider) -> PlatformCloudSyncCapability {
        let base = capability(for: provider)
        guard let scriptPlatform = provider.platform as? ScriptPlatform else {
            return base
        }
        let supportsReport = scriptPlatform.has("reports@1", "reportPlayback")
        let supportsRecent = scriptPlatform.has("reports@1", "recentPlay")
        if provider.rawValue == "qishui" {
            return PlatformCloudSyncCapability(
                provider: base.provider,
                uploadsPlaybackLog: supportsReport,
                uploadsRecentPlay: supportsRecent || base.uploadsRecentPlay,
                syncsFavoritesAndPlaylists: base.syncsFavoritesAndPlaylists,
                pullsListeningHistory: base.pullsListeningHistory,
                pullsRankingsAndStats: base.pullsRankingsAndStats,
                usesNativeNeteaseFallback: base.usesNativeNeteaseFallback,
                limitationNote: supportsReport
                    ? "当前汽水音乐插件支持 reports@1.reportPlayback，可进行真实时长上报"
                    : base.limitationNote
            )
        }
        if base.provider.rawValue != "netease" && supportsReport != base.uploadsPlaybackLog {
            return PlatformCloudSyncCapability(
                provider: base.provider,
                uploadsPlaybackLog: supportsReport,
                uploadsRecentPlay: supportsRecent || base.uploadsRecentPlay,
                syncsFavoritesAndPlaylists: base.syncsFavoritesAndPlaylists,
                pullsListeningHistory: base.pullsListeningHistory,
                pullsRankingsAndStats: base.pullsRankingsAndStats,
                usesNativeNeteaseFallback: base.usesNativeNeteaseFallback,
                limitationNote: supportsReport
                    ? "当前插件支持 reports@1.reportPlayback，可进行真实时长上报"
                    : base.limitationNote
            )
        }
        return base
    }
}

/// Persistent pending cloud scrobble / recent-play item queued for offline & retry resilience.
struct CloudSyncOutboxItem: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case playbackLog
        case recentPlay
    }

    let eventID: UUID
    let kind: Kind
    let providerRaw: String
    /// Strict account isolation: never submit an item if the active account changed.
    let accountUserID: String
    let trackID: Int
    let trackName: String
    let sourceID: Int
    let heardSeconds: Int
    let durationSeconds: Int
    let completed: Bool
    let playedAt: Date
    var attempts: Int = 0
    var nextRetryAt: Date
    var lastError: String?

    var id: UUID { eventID }
    var provider: MusicProvider? { MusicProvider(rawValue: providerRaw) }
}

/// Native NetEase Cloud Music `/feedback/weblog` fallback client.
/// Reuses the authenticated session and EAPI/WeAPI transport from `NeteasePodcastClient` so
/// public builds without a bundled `reports@1` plugin can still record real listening history.
enum NeteaseCloudScrobbleClient {
    struct WeblogPayload: Equatable, Sendable {
        let songID: Int
        let sourceID: Int
        let heardSeconds: Int
        let completed: Bool
        let isWifi: Bool

        func makeLogsJSON() throws -> String {
            let entry: [String: Any] = [
                "action": "play",
                "json": [
                    "download": 0,
                    "end": completed ? "playend" : "ui",
                    "id": songID,
                    "sourceId": sourceID > 0 ? "\(sourceID)" : "",
                    "time": max(1, heardSeconds),
                    "type": "song",
                    "wifi": isWifi ? 1 : 0,
                ],
            ]
            let data = try JSONSerialization.data(withJSONObject: [entry], options: [])
            return String(data: data, encoding: .utf8) ?? "[]"
        }
    }

    static func report(
        songID: Int,
        sourceID: Int,
        heardSeconds: Int,
        completed: Bool,
        isWifi: Bool,
        session: NeteasePodcastClient.Session
    ) async throws {
        guard songID > 0, heardSeconds >= 5 else { return }
        let logs = try WeblogPayload(
            songID: songID,
            sourceID: sourceID,
            heardSeconds: heardSeconds,
            completed: completed,
            isWifi: isWifi
        ).makeLogsJSON()
        _ = try await NeteasePodcastClient.postEapiWithWeapiFallback(
            path: "/feedback/weblog",
            payload: ["logs": logs],
            session: session
        )
    }
}

/// Per-platform live sync telemetry displayed inside Settings and Listening Report.
struct PlatformCloudSyncStatus: Equatable, Identifiable, Sendable {
    let provider: MusicProvider
    let isLoggedIn: Bool
    let capability: PlatformCloudSyncCapability
    var pendingCount: Int
    var uploadedCount: Int
    var lastSyncedAt: Date?
    var lastPulledAt: Date?
    var lastError: String?
    var authPaused: Bool

    var id: String { provider.rawValue }
}

/// Coordinates real bidirectional cloud sync across music platforms:
/// - Local → Cloud: outbox persistence, deduplication by event UUID, account isolation,
///   exponential backoff retry, auth-expiry pausing, and native NetEase weblog fallback.
/// - Cloud → Local: incremental pull into `ListeningHistoryImporter` & `ListeningLog`.
@MainActor
final class PlatformCloudSyncManager: ObservableObject {
    static let shared = PlatformCloudSyncManager()

    nonisolated static let maxOutboxItems = 500
    nonisolated static let outboxRetentionSeconds: TimeInterval = 7 * 86_400
    nonisolated static let autoPullCooldownSeconds: TimeInterval = 6 * 3_600
    nonisolated static let minimumScrobbleSeconds = 5

    @Published private(set) var outbox: [CloudSyncOutboxItem] = []
    @Published private(set) var isFlushing = false
    @Published private(set) var isBidirectionalSyncing = false
    @Published private(set) var lastSyncSummary: String?
    @Published private(set) var uploadedCounts: [String: Int] = [:]
    @Published private(set) var lastUploadedAt: [String: Date] = [:]
    @Published private(set) var lastPulledAt: [String: Date] = [:]
    @Published private(set) var platformErrors: [String: String] = [:]
    @Published private(set) var authPausedProviders: Set<String> = []

    private let fileURL: URL
    private let defaults: UserDefaults
    private var flushTask: Task<Void, Never>?
    private var lastAutoPullAttemptAt: Date?

    var totalPendingCount: Int { outbox.count }
    var totalUploadedCount: Int { uploadedCounts.values.reduce(0, +) }
    var hasErrors: Bool { !platformErrors.isEmpty || !authPausedProviders.isEmpty }

    init(fileURL: URL? = nil, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL ?? CodaDirectories.applicationSupport("cloud_sync_outbox.json")
        self.defaults = defaults
        load()
    }

    // MARK: - Pure Retry & Deduplication Helpers (Unit-Testable)

    nonisolated static func backoffDelay(forAttempt attempt: Int) -> TimeInterval {
        let clamped = max(1, min(attempt, 8))
        return min(3_600, 30 * pow(2, Double(clamped - 1)))
    }

    nonisolated static func isAuthFailureMessage(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("auth-required")
            || lower.contains("not signed in")
            || lower.contains("未登录")
            || lower.contains("登录已失效")
            || lower.contains("需要登录")
            || lower.contains("code 301")
            || lower.contains("（301）")
            || lower.contains("(301)")
            || lower.contains("401")
    }

    nonisolated static func isDuplicateOutboxItem(_ incoming: CloudSyncOutboxItem, in existing: [CloudSyncOutboxItem]) -> Bool {
        if existing.contains(where: { $0.eventID == incoming.eventID }) { return true }
        return existing.contains { item in
            item.kind == incoming.kind
                && item.providerRaw == incoming.providerRaw
                && item.accountUserID == incoming.accountUserID
                && item.trackID == incoming.trackID
                && abs(item.playedAt.timeIntervalSince(incoming.playedAt)) <= 10
        }
    }

    nonisolated static func canSubmit(item: CloudSyncOutboxItem, activeAccountUserID: String?) -> Bool {
        guard let active = activeAccountUserID, !active.isEmpty else { return false }
        return active == item.accountUserID
    }

    // MARK: - Enqueue & Status Recording

    func recordUploadSuccess(provider: MusicProvider) {
        let key = provider.rawValue
        uploadedCounts[key, default: 0] += 1
        lastUploadedAt[key] = Date()
        platformErrors.removeValue(forKey: key)
        authPausedProviders.remove(key)
        defaults.set(lastUploadedAt[key]?.timeIntervalSince1970, forKey: "cloudSync.lastUpload.\(key)")
        defaults.set(uploadedCounts[key], forKey: "cloudSync.uploadedCount.\(key)")
    }

    func recordUploadFailure(provider: MusicProvider, message: String) {
        let key = provider.rawValue
        platformErrors[key] = message
        if Self.isAuthFailureMessage(message) {
            authPausedProviders.insert(key)
        }
    }

    func clearAuthPause(for provider: MusicProvider) {
        authPausedProviders.remove(provider.rawValue)
        platformErrors.removeValue(forKey: provider.rawValue)
    }

    @discardableResult
    func enqueuePlaybackLog(
        eventID: UUID = UUID(),
        provider: MusicProvider,
        accountUserID: String,
        trackID: Int,
        trackName: String,
        sourceID: Int,
        heardSeconds: Int,
        durationSeconds: Int,
        completed: Bool,
        playedAt: Date = Date(),
        lastError: String? = nil
    ) -> Bool {
        guard heardSeconds >= Self.minimumScrobbleSeconds, !accountUserID.isEmpty else { return false }
        let cap = PlatformCloudSyncCapability.liveCapability(for: provider)
        guard cap.uploadsPlaybackLog else { return false }
        let item = CloudSyncOutboxItem(
            eventID: eventID,
            kind: .playbackLog,
            providerRaw: provider.rawValue,
            accountUserID: accountUserID,
            trackID: trackID,
            trackName: trackName,
            sourceID: sourceID,
            heardSeconds: heardSeconds,
            durationSeconds: durationSeconds,
            completed: completed,
            playedAt: playedAt,
            attempts: lastError == nil ? 0 : 1,
            nextRetryAt: lastError == nil ? Date() : Date().addingTimeInterval(Self.backoffDelay(forAttempt: 1)),
            lastError: lastError
        )
        return appendUnique(item)
    }

    @discardableResult
    func enqueueRecentPlay(
        eventID: UUID = UUID(),
        provider: MusicProvider,
        accountUserID: String,
        trackID: Int,
        trackName: String,
        playedAt: Date = Date(),
        lastError: String? = nil
    ) -> Bool {
        guard !accountUserID.isEmpty else { return false }
        let cap = PlatformCloudSyncCapability.liveCapability(for: provider)
        guard cap.uploadsRecentPlay else { return false }
        let item = CloudSyncOutboxItem(
            eventID: eventID,
            kind: .recentPlay,
            providerRaw: provider.rawValue,
            accountUserID: accountUserID,
            trackID: trackID,
            trackName: trackName,
            sourceID: 0,
            heardSeconds: 0,
            durationSeconds: 0,
            completed: false,
            playedAt: playedAt,
            attempts: lastError == nil ? 0 : 1,
            nextRetryAt: lastError == nil ? Date() : Date().addingTimeInterval(Self.backoffDelay(forAttempt: 1)),
            lastError: lastError
        )
        return appendUnique(item)
    }

    private func appendUnique(_ item: CloudSyncOutboxItem) -> Bool {
        pruneExpired()
        guard !Self.isDuplicateOutboxItem(item, in: outbox) else { return false }
        outbox.append(item)
        if outbox.count > Self.maxOutboxItems {
            outbox.removeFirst(outbox.count - Self.maxOutboxItems)
        }
        save()
        return true
    }

    private func pruneExpired(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Self.outboxRetentionSeconds)
        outbox.removeAll { $0.playedAt < cutoff }
    }

    // MARK: - Current Account ID Resolution

    func currentAccountUserID(for provider: MusicProvider) -> String? {
        if provider == .netease, let uid = NeteasePodcastClient.currentSession()?.userID, !uid.isEmpty {
            return uid
        }
        if let aggUID = AggregateMode.shared.userID(of: provider), !aggUID.isEmpty {
            return aggUID
        }
        if AccountStore.shared.provider == provider, let uid = AccountStore.shared.profile?.userId, uid > 0 {
            return String(uid)
        }
        return nil
    }

    // MARK: - Native NetEase Fallback Submission

    func submitNeteaseFallbackIfPossible(
        track: Track,
        sourceID: Int,
        heardSeconds: Int,
        completed: Bool
    ) async -> Bool {
        guard track.provider == .netease,
              heardSeconds >= Self.minimumScrobbleSeconds,
              let session = NeteasePodcastClient.currentSession(),
              let uid = session.userID ?? currentAccountUserID(for: .netease) else {
            return false
        }
        let isWifi = DownloadManager.shared.network.connected && !DownloadManager.shared.network.expensive
        do {
            try await NeteaseCloudScrobbleClient.report(
                songID: track.id,
                sourceID: sourceID,
                heardSeconds: heardSeconds,
                completed: completed,
                isWifi: isWifi,
                session: session
            )
            recordUploadSuccess(provider: .netease)
            return true
        } catch {
            let msg = error.localizedDescription
            recordUploadFailure(provider: .netease, message: msg)
            enqueuePlaybackLog(
                provider: .netease,
                accountUserID: uid,
                trackID: track.id,
                trackName: track.name,
                sourceID: sourceID,
                heardSeconds: heardSeconds,
                durationSeconds: Int(max(0, track.duration)),
                completed: completed,
                lastError: msg
            )
            return false
        }
    }

    // MARK: - Flush Outbox

    func scheduleFlushIfNeeded() {
        guard SettingsManager.shared.platformCloudSyncEnabled, !outbox.isEmpty, flushTask == nil else { return }
        flushTask = Task { @MainActor [weak self] in
            await self?.flushOutbox(forceRetryAll: false)
            self?.flushTask = nil
        }
    }

    @discardableResult
    func flushOutbox(forceRetryAll: Bool = false) async -> (sent: Int, failed: Int, skipped: Int) {
        guard !isFlushing, !outbox.isEmpty else { return (0, 0, 0) }
        guard SettingsManager.shared.platformCloudSyncEnabled else { return (0, 0, outbox.count) }
        isFlushing = true
        defer { isFlushing = false }

        pruneExpired()
        let now = Date()
        var remaining: [CloudSyncOutboxItem] = []
        var sent = 0
        var failed = 0
        var skipped = 0

        for var item in outbox {
            guard let provider = item.provider else {
                skipped += 1
                continue
            }
            if !forceRetryAll && (item.nextRetryAt > now || authPausedProviders.contains(provider.rawValue)) {
                remaining.append(item)
                skipped += 1
                continue
            }
            let activeUID = currentAccountUserID(for: provider)
            guard Self.canSubmit(item: item, activeAccountUserID: activeUID) else {
                // Keep item intact if logged out; drop only when user explicitly switched to another account.
                if activeUID != nil && activeUID != item.accountUserID {
                    skipped += 1
                } else {
                    remaining.append(item)
                    skipped += 1
                }
                continue
            }

            do {
                try await dispatchOutboxItem(item, provider: provider)
                recordUploadSuccess(provider: provider)
                sent += 1
            } catch {
                let message = error.localizedDescription
                item.attempts += 1
                item.lastError = message
                item.nextRetryAt = Date().addingTimeInterval(Self.backoffDelay(forAttempt: item.attempts))
                recordUploadFailure(provider: provider, message: message)
                if item.attempts < 8 {
                    remaining.append(item)
                }
                failed += 1
            }
        }

        outbox = remaining
        save()
        return (sent, failed, skipped)
    }

    private func dispatchOutboxItem(_ item: CloudSyncOutboxItem, provider: MusicProvider) async throws {
        if item.kind == .playbackLog,
           provider == .netease,
           let session = NeteasePodcastClient.currentSession() {
            let isWifi = DownloadManager.shared.network.connected && !DownloadManager.shared.network.expensive
            try await NeteaseCloudScrobbleClient.report(
                songID: item.trackID,
                sourceID: item.sourceID,
                heardSeconds: max(Self.minimumScrobbleSeconds, item.heardSeconds),
                completed: item.completed,
                isWifi: isWifi,
                session: session
            )
            return
        }
        if item.kind == .playbackLog,
           let scriptPlatform = provider.platform as? ScriptPlatform,
           scriptPlatform.has("reports@1", "reportPlayback"),
           let song = try? PlatformCatalogStore.shared.song(item.trackID),
           song.source == provider {
            let heard = TimeInterval(max(Self.minimumScrobbleSeconds, item.heardSeconds))
            let effectiveDuration = TimeInterval(max(0, item.durationSeconds))
            _ = try await scriptPlatform.call("reports@1", "reportPlayback", [
                "type": "end",
                "song": PluginModels.json(song),
                "position": .number(heard),
                "progress": .number(heard),
                "duration": .number(effectiveDuration),
                "completed": .bool(item.completed),
            ])
            return
        }
        if item.kind == .recentPlay,
           let logging = provider.platform as? any PlatformRecentPlayLogging,
           let track = try? PlatformCatalogStore.shared.register(PlatformCatalogStore.shared.song(item.trackID)),
           let entry = logging.recentPlay(of: track) {
            try await entry.send()
            return
        }
        throw MusicProviderError.unsupported
    }

    // MARK: - Bidirectional Sync Orchestration

    func autoPullIfStale() {
        guard SettingsManager.shared.platformCloudSyncEnabled else { return }
        if let last = lastAutoPullAttemptAt, Date().timeIntervalSince(last) < Self.autoPullCooldownSeconds {
            return
        }
        lastAutoPullAttemptAt = Date()
        Task { @MainActor [weak self] in
            await self?.syncAllBidirectional(forcePull: false)
        }
    }

    @discardableResult
    func syncAllBidirectional(log: ListeningLog? = nil, forcePull: Bool = true) async -> String {
        guard !isBidirectionalSyncing else { return "正在同步中，请稍候" }
        isBidirectionalSyncing = true
        defer { isBidirectionalSyncing = false }

        let flushResult = await flushOutbox(forceRetryAll: forcePull)
        let importer = ListeningHistoryImporter.shared
        let summary = await importer.importAllSignedInPlatforms(log: log)

        let now = Date()
        for provider in MusicProvider.allCases where AccountStore.shared.isLoggedIn(on: provider) {
            if summary.succeededPlatforms.contains(provider.name) {
                lastPulledAt[provider.rawValue] = now
                defaults.set(now.timeIntervalSince1970, forKey: "cloudSync.lastPull.\(provider.rawValue)")
            }
        }

        var parts: [String] = []
        if flushResult.sent > 0 { parts.append("上传补传 \(flushResult.sent) 条") }
        if !summary.succeededPlatforms.isEmpty {
            parts.append("拉取 \(summary.succeededPlatforms.joined(separator: "、"))（\(summary.totalRecentEventsImported) 条最近 / \(summary.totalTopSongsImported) 首常听）")
        }
        if !outbox.isEmpty { parts.append("待重试 \(outbox.count) 条") }
        if !summary.failedPlatforms.isEmpty {
            parts.append("失败 \(summary.failedPlatforms.keys.sorted().joined(separator: "、"))")
        }
        let text = parts.isEmpty ? "当前已登录平台均已最新，暂无新增数据" : parts.joined(separator: " · ")
        lastSyncSummary = text
        return text
    }

    func statuses() -> [PlatformCloudSyncStatus] {
        let providers: [MusicProvider] = [
            .netease, .kugou, .bodian, .qishui, .qq,
            MusicProvider(rawValue: "youtube-music"),
            MusicProvider(rawValue: "spotify"),
        ].compactMap { $0 }
        return providers.map { provider in
            let key = provider.rawValue
            return PlatformCloudSyncStatus(
                provider: provider,
                isLoggedIn: AccountStore.shared.isLoggedIn(on: provider),
                capability: .liveCapability(for: provider),
                pendingCount: outbox.filter { $0.providerRaw == key }.count,
                uploadedCount: uploadedCounts[key] ?? 0,
                lastSyncedAt: lastUploadedAt[key],
                lastPulledAt: lastPulledAt[key],
                lastError: platformErrors[key],
                authPaused: authPausedProviders.contains(key)
            )
        }
    }

    func clearOutbox() {
        outbox = []
        save()
    }

    // MARK: - Persistence

    private func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([CloudSyncOutboxItem].self, from: data) {
            outbox = decoded
            pruneExpired()
        }
        for provider in MusicProvider.allCases {
            let key = provider.rawValue
            let count = defaults.integer(forKey: "cloudSync.uploadedCount.\(key)")
            if count > 0 { uploadedCounts[key] = count }
            let up = defaults.double(forKey: "cloudSync.lastUpload.\(key)")
            if up > 0 { lastUploadedAt[key] = Date(timeIntervalSince1970: up) }
            let pull = defaults.double(forKey: "cloudSync.lastPull.\(key)")
            if pull > 0 { lastPulledAt[key] = Date(timeIntervalSince1970: pull) }
        }
    }

    private func save() {
        let parent = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(outbox) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}
