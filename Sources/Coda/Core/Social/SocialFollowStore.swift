import Combine
import Foundation

// MARK: - Synced Social Follow Item (plugs into CollectionSync)

struct SyncedSocialFollow: SyncedItem {
    let platform: SocialPlatform
    let uid: String
    var nickname: String
    var avatarURL: String?
    var bio: String
    var verifiedTitle: String?
    var followerCount: Int?
    var entityKind: SocialEntityKind
    var followedAt: Date

    var id: String { SocialPlatform.makeCompositeUserID(platform: platform, uid: uid) }

    var contentDigest: String {
        Self.digest(of: [platform.rawValue, uid, String(Int64(followedAt.timeIntervalSince1970))])
    }

    func yields(to remote: Self) -> Bool {
        remote.followedAt >= followedAt
    }

    init(record: SocialFollowRecord) {
        self.platform = record.platform
        self.uid = record.uid
        self.nickname = record.nickname
        self.avatarURL = record.avatarURL
        self.bio = record.bio
        self.verifiedTitle = record.verifiedTitle
        self.followerCount = record.followerCount
        self.entityKind = record.entityKind
        self.followedAt = record.followedAt
    }

    var asRecord: SocialFollowRecord {
        SocialFollowRecord(
            user: SocialUser(
                platform: platform,
                uid: uid,
                nickname: nickname,
                avatarURL: avatarURL,
                bio: bio,
                followerCount: followerCount,
                verifiedTitle: verifiedTitle,
                entityKind: entityKind
            ),
            followedAt: followedAt
        )
    }
}

extension SyncSource where Value == SyncedSocialFollow {
    static func socialFollows(_ store: @escaping @MainActor () -> SocialFollowStore) -> Self {
        Self(
            items: {
                let s = store()
                var map: [String: SyncedSocialFollow] = [:]
                for rec in s.follows {
                    map[rec.id] = SyncedSocialFollow(record: rec)
                }
                return map
            },
            apply: { _, item, _ in
                store().applySyncedFollow(item)
                return .applied
            },
            remove: { id in
                store().removeSyncedFollow(id: id)
                return .applied
            }
        )
    }
}

// MARK: - Social Follow Store

@MainActor
final class SocialFollowStore: ObservableObject {
    static let shared = SocialFollowStore()

    @Published private(set) var follows: [SocialFollowRecord] = []
    @Published private(set) var isRefreshingUnread = false
    @Published private(set) var lastUnreadCheckAt: Date?

    private let fileURL: URL
    private let registry: SocialAdapterRegistry
    private let defaults: UserDefaults
    private var pendingRemovals = Set<String>()

    var totalUnreadCount: Int {
        follows.reduce(0) { $0 + max(0, $1.unreadCount) }
    }

    init(fileURL: URL? = nil, registry: SocialAdapterRegistry = .shared, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL ?? CodaDirectories.applicationSupport("Coda").appendingPathComponent("social_follows.json")
        self.registry = registry
        self.defaults = defaults
        loadFromDisk()
    }

    func reloadFromDisk() {
        loadFromDisk()
    }

    func isFollowed(id: String) -> Bool {
        follows.contains { $0.id == id }
    }

    func isFollowed(_ user: SocialUser) -> Bool {
        isFollowed(id: user.id)
    }

    @discardableResult
    func toggleFollow(_ user: SocialUser) -> Bool {
        if isFollowed(user) {
            unfollow(id: user.id)
            return false
        } else {
            follow(user)
            return true
        }
    }

    func follow(_ user: SocialUser, syncedToPlatform: Bool = false) {
        if let idx = follows.firstIndex(where: { $0.id == user.id }) {
            follows[idx].nickname = user.nickname
            follows[idx].avatarURL = user.avatarURL ?? follows[idx].avatarURL
            if !user.bio.isEmpty { follows[idx].bio = user.bio }
            if let verified = user.verifiedTitle { follows[idx].verifiedTitle = verified }
            if let fans = user.followerCount { follows[idx].followerCount = fans }
            if syncedToPlatform { follows[idx].syncedToPlatform = true }
            follows[idx].updatedAt = Date()
        } else {
            let rec = SocialFollowRecord(user: user, syncedToPlatform: syncedToPlatform)
            follows.insert(rec, at: 0)
        }
        pendingRemovals.remove(user.id)
        saveToDisk()
    }

    func unfollow(id: String) {
        let before = follows.count
        follows.removeAll { $0.id == id }
        if follows.count != before {
            pendingRemovals.insert(id)
            SyncService.shared.recordSocialRemoval(id)
            saveToDisk()
        }
    }

    func applySyncedFollow(_ item: SyncedSocialFollow) {
        if let idx = follows.firstIndex(where: { $0.id == item.id }) {
            follows[idx].nickname = item.nickname
            follows[idx].avatarURL = item.avatarURL ?? follows[idx].avatarURL
            if !item.bio.isEmpty { follows[idx].bio = item.bio }
            if item.followedAt > follows[idx].followedAt {
                follows[idx].followedAt = item.followedAt
            }
            follows[idx].updatedAt = Date()
        } else {
            follows.append(item.asRecord)
        }
        follows.sort { $0.followedAt > $1.followedAt }
        saveToDisk()
    }

    func removeSyncedFollow(id: String) {
        follows.removeAll { $0.id == id }
        saveToDisk()
    }

    func filteredFollows(platform: SocialPlatform? = nil, query: String = "") -> [SocialFollowRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return follows.filter { rec in
            if let platform, rec.platform != platform { return false }
            if !trimmed.isEmpty {
                let hay = "\(rec.nickname) \(rec.bio) \(rec.uid) \(rec.platform.displayName)".lowercased()
                return hay.contains(trimmed)
            }
            return true
        }
    }

    func updateLatestEventTimestamp(userID: String, latestTimeMS: Int64) {
        guard latestTimeMS > 0, let idx = follows.firstIndex(where: { $0.id == userID }) else { return }
        if latestTimeMS > follows[idx].lastKnownEventTimeMS {
            let previousSeen = follows[idx].lastSeenEventTimeMS
            follows[idx].lastKnownEventTimeMS = latestTimeMS
            if previousSeen > 0 && latestTimeMS > previousSeen {
                follows[idx].unreadCount = max(1, follows[idx].unreadCount)
            } else if previousSeen == 0 {
                follows[idx].lastSeenEventTimeMS = latestTimeMS
            }
            follows[idx].updatedAt = Date()
            saveToDisk()
        }
    }

    func markUserRead(id: String) {
        guard let idx = follows.firstIndex(where: { $0.id == id }) else { return }
        let newest = max(follows[idx].lastKnownEventTimeMS, follows[idx].lastSeenEventTimeMS)
        if follows[idx].unreadCount > 0 || follows[idx].lastSeenEventTimeMS < newest {
            follows[idx].lastSeenEventTimeMS = newest
            follows[idx].unreadCount = 0
            follows[idx].updatedAt = Date()
            saveToDisk()
        }
    }

    func markAllRead() {
        var changed = false
        for i in follows.indices {
            let newest = max(follows[i].lastKnownEventTimeMS, follows[i].lastSeenEventTimeMS)
            if follows[i].unreadCount > 0 || follows[i].lastSeenEventTimeMS < newest {
                follows[i].lastSeenEventTimeMS = newest
                follows[i].unreadCount = 0
                follows[i].updatedAt = Date()
                changed = true
            }
        }
        if changed { saveToDisk() }
    }

    func refreshUnreadUpdates() async {
        guard SettingsManager.shared.socialDiscoveryEnabled, !isRefreshingUnread else { return }
        let dynamicTargets = follows.filter { $0.platform.capabilities.userDynamics }
        guard !dynamicTargets.isEmpty else { return }
        isRefreshingUnread = true
        defer { isRefreshingUnread = false; lastUnreadCheckAt = Date() }

        let page = await registry.fetchFollowingFeed(follows: dynamicTargets, limitPerUser: 5, forceRefresh: true)
        var newestByUser: [String: (ms: Int64, countNew: Int)] = [:]
        let seenMap = Dictionary(uniqueKeysWithValues: follows.map { ($0.id, $0.lastSeenEventTimeMS) })
        for post in page.posts {
            let uid = post.author.id
            let seen = seenMap[uid] ?? 0
            var entry = newestByUser[uid] ?? (ms: 0, countNew: 0)
            if post.publishedAtMS > entry.ms { entry.ms = post.publishedAtMS }
            if seen > 0 && post.publishedAtMS > seen { entry.countNew += 1 }
            newestByUser[uid] = entry
        }

        var changed = false
        for i in follows.indices {
            let id = follows[i].id
            guard let info = newestByUser[id], info.ms > 0 else { continue }
            if follows[i].lastSeenEventTimeMS == 0 {
                follows[i].lastSeenEventTimeMS = info.ms
                follows[i].lastKnownEventTimeMS = info.ms
                changed = true
            } else if info.ms > follows[i].lastKnownEventTimeMS {
                follows[i].lastKnownEventTimeMS = info.ms
                follows[i].unreadCount = max(1, info.countNew)
                follows[i].updatedAt = Date()
                changed = true
            }
        }
        if changed { saveToDisk() }
    }

    /// Imports existing follows from a signed-in platform when explicitly requested by the user.
    func importFromSignedInPlatform(_ platform: SocialPlatform) async throws -> Int {
        let imported = try await registry.adapter(for: platform).importMyFollows(limit: 50)
        var added = 0
        for user in imported {
            if !isFollowed(user) {
                added += 1
            }
            follow(user, syncedToPlatform: true)
        }
        return added
    }

    /// Syncs a single follow/unfollow action back to the origin platform when user explicitly opts in.
    func syncFollowToPlatform(_ user: SocialUser, follow: Bool) async throws {
        try await registry.adapter(for: user.platform).setPlatformFollow(uid: user.uid, follow: follow)
        if follow {
            self.follow(user, syncedToPlatform: true)
        } else {
            unfollow(id: user.id)
        }
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let loaded = try? decoder.decode([SocialFollowRecord].self, from: data) {
            follows = loaded.sorted { $0.followedAt > $1.followedAt }
        }
    }

    private func saveToDisk() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(follows)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            RunLog.warning(.library, "保存社交关注列表失败：\(error.localizedDescription)")
        }
    }
}
