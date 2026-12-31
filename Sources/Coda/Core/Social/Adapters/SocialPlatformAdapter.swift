import Foundation

protocol SocialPlatformAdapter: Sendable {
    var platform: SocialPlatform { get }

    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool)
    func fetchUserProfile(uid: String, forceRefresh: Bool) async throws -> SocialUserProfile
    func fetchPlaylistTracks(playlist: SocialPlaylistSummary) async throws -> [SocialTrackItem]
    func fetchUserPosts(uid: String, cursor: String?, limit: Int) async throws -> (posts: [SocialPost], nextCursor: String?, hasMore: Bool)
    func fetchFollows(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool)
    func fetchFans(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool)
    func fetchComments(post: SocialPost, limit: Int, offset: Int) async throws -> SocialCommentsPage
    func toggleLike(post: SocialPost, like: Bool) async throws
    func sendComment(post: SocialPost, content: String) async throws -> SocialComment?
    func setPlatformFollow(uid: String, follow: Bool) async throws
    func fetchRecommendedPosts(limit: Int) async throws -> [SocialPost]
    func importMyFollows(limit: Int) async throws -> [SocialUser]
}

extension SocialPlatformAdapter {
    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        throw SocialAdapterError.unsupported(platform, "暂不支持公开用户搜索")
    }

    func fetchPlaylistTracks(playlist: SocialPlaylistSummary) async throws -> [SocialTrackItem] {
        throw SocialAdapterError.unsupported(platform, "暂不支持读取该平台歌单曲目")
    }

    func fetchUserPosts(uid: String, cursor: String?, limit: Int) async throws -> (posts: [SocialPost], nextCursor: String?, hasMore: Bool) {
        return ([], nil, false)
    }

    func fetchFollows(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        throw SocialAdapterError.unsupported(platform, "暂不支持读取公开关注列表")
    }

    func fetchFans(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        throw SocialAdapterError.unsupported(platform, "暂不支持读取公开粉丝列表")
    }

    func fetchComments(post: SocialPost, limit: Int, offset: Int) async throws -> SocialCommentsPage {
        throw SocialAdapterError.unsupported(platform, "暂不支持查看该平台动态评论")
    }

    func toggleLike(post: SocialPost, like: Bool) async throws {
        throw SocialAdapterError.unsupported(platform, "暂不支持该平台动态点赞")
    }

    func sendComment(post: SocialPost, content: String) async throws -> SocialComment? {
        throw SocialAdapterError.unsupported(platform, "暂不支持该平台发表评论")
    }

    func setPlatformFollow(uid: String, follow: Bool) async throws {
        throw SocialAdapterError.unsupported(platform, "暂不支持同步关注到该平台")
    }

    func fetchRecommendedPosts(limit: Int) async throws -> [SocialPost] {
        return []
    }

    func importMyFollows(limit: Int) async throws -> [SocialUser] {
        throw SocialAdapterError.unsupported(platform, "暂不支持从该平台导入关注列表")
    }
}

/// Central registry & parallel aggregator for all independent music social adapters.
final class SocialAdapterRegistry: Sendable {
    static let shared = SocialAdapterRegistry()

    private let adapters: [SocialPlatform: any SocialPlatformAdapter]

    init(adapters: [any SocialPlatformAdapter]? = nil) {
        let list = adapters ?? [
            NeteaseSocialAdapter(),
            QQMusicSocialAdapter(),
            KuGouSocialAdapter(),
            KuWoSocialAdapter(),
            MiguSocialAdapter(),
            QishuiSocialAdapter(),
        ]
        var map: [SocialPlatform: any SocialPlatformAdapter] = [:]
        for adapter in list { map[adapter.platform] = adapter }
        self.adapters = map
    }

    func adapter(for platform: SocialPlatform) -> any SocialPlatformAdapter {
        adapters[platform] ?? QishuiSocialAdapter()
    }

    /// Parallel cross-platform user search. Never merges same-name users across platforms.
    func searchUsers(
        keyword: String,
        platforms: [SocialPlatform] = SocialPlatform.allCases,
        limitPerPlatform: Int = 12,
        offset: Int = 0
    ) async -> SocialSearchResponse {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SocialSearchResponse(users: [], hasMore: false, nextOffset: offset, notices: [])
        }

        let cacheKey = "search:\(platforms.map(\.rawValue).joined(separator: ",")):\(offset):\(limitPerPlatform):\(trimmed)"
        if let cached: (users: [SocialUser], hasMore: Bool, notices: [SocialPlatformNotice]) = await SocialResponseCache.shared.get(cacheKey) {
            return SocialSearchResponse(users: cached.users, hasMore: cached.hasMore, nextOffset: offset + limitPerPlatform, notices: cached.notices)
        }

        let targetPlatforms = platforms.filter { $0.capabilities.userSearch }
        var notices: [SocialPlatformNotice] = []
        for p in platforms where !p.capabilities.userSearch {
            notices.append(SocialPlatformNotice(platform: p, message: p.capabilities.note, isError: false))
        }

        var bucketByPlatform: [SocialPlatform: [SocialUser]] = [:]
        var anyMore = false

        await withTaskGroup(of: (SocialPlatform, Result<([SocialUser], Bool), Error>).self) { group in
            for platform in targetPlatforms {
                let adapter = self.adapter(for: platform)
                group.addTask {
                    do {
                        let res = try await adapter.searchUsers(keyword: trimmed, limit: limitPerPlatform, offset: offset)
                        return (platform, .success(res))
                    } catch {
                        return (platform, .failure(error))
                    }
                }
            }
            for await (platform, result) in group {
                switch result {
                case .success(let (users, hasMore)):
                    bucketByPlatform[platform] = users
                    if hasMore { anyMore = true }
                    if !platform.capabilities.ordinaryUserSearch {
                        notices.append(SocialPlatformNotice(platform: platform, message: "仅返回可公开检索的音乐人/歌单创作者（非全部普通用户）", isError: false))
                    }
                case .failure(let error):
                    notices.append(SocialPlatformNotice(platform: platform, message: error.localizedDescription, isError: true))
                }
            }
        }

        // Interleave results across platforms while strictly keeping composite IDs distinct
        var merged: [SocialUser] = []
        var seenIDs = Set<String>()
        let maxLen = bucketByPlatform.values.map(\.count).max() ?? 0
        for idx in 0..<maxLen {
            for p in targetPlatforms {
                if let list = bucketByPlatform[p], idx < list.count {
                    let user = list[idx]
                    if seenIDs.insert(user.id).inserted {
                        merged.append(user)
                    }
                }
            }
        }

        await SocialResponseCache.shared.set(cacheKey, value: (merged, anyMore, notices), ttl: 180)
        return SocialSearchResponse(users: merged, hasMore: anyMore, nextOffset: offset + limitPerPlatform, notices: notices)
    }

    /// Aggregates posts from followed users in parallel (up to 4 concurrent), deduplicated & sorted newest first.
    func fetchFollowingFeed(
        follows: [SocialFollowRecord],
        cursors: [SocialPlatform: String] = [:],
        filterPlatform: SocialPlatform? = nil,
        filterUserID: String? = nil,
        limitPerUser: Int = 10,
        forceRefresh: Bool = false
    ) async -> SocialFeedPage {
        let targets = follows.filter { rec in
            if let filterPlatform, rec.platform != filterPlatform { return false }
            if let filterUserID, rec.id != filterUserID { return false }
            return true
        }
        guard !targets.isEmpty else {
            return SocialFeedPage(posts: [], hasMore: false, cursorByPlatform: [:], notices: [])
        }

        let supported = targets.filter { $0.platform.capabilities.userDynamics }
        let unsupportedPlatforms = Set(targets.filter { !$0.platform.capabilities.userDynamics }.map(\.platform))
        var notices: [SocialPlatformNotice] = unsupportedPlatforms.sorted { $0.rawValue < $1.rawValue }.map {
            SocialPlatformNotice(platform: $0, message: "暂不支持拉取该平台公开动态（仅保留在关注列表中）", isError: false)
        }

        var collected: [SocialPost] = []
        var seenPostIDs = Set<String>()
        var nextCursors: [SocialPlatform: String] = [:]
        var anyMore = false

        // Chunk concurrency to at most 4 in-flight requests
        let chunkSize = 4
        for start in stride(from: 0, to: supported.count, by: chunkSize) {
            let chunk = Array(supported[start..<min(start + chunkSize, supported.count)])
            await withTaskGroup(of: (SocialFollowRecord, Result<([SocialPost], String?, Bool), Error>).self) { group in
                for rec in chunk {
                    let adapter = self.adapter(for: rec.platform)
                    let cursor = filterUserID == rec.id ? cursors[rec.platform] : nil
                    group.addTask {
                        let key = "posts:\(rec.id):\(cursor ?? "head"):\(limitPerUser)"
                        if !forceRefresh, let cached: ([SocialPost], String?, Bool) = await SocialResponseCache.shared.get(key) {
                            return (rec, .success(cached))
                        }
                        do {
                            let res = try await adapter.fetchUserPosts(uid: rec.uid, cursor: cursor, limit: limitPerUser)
                            await SocialResponseCache.shared.set(key, value: res, ttl: 120)
                            return (rec, .success(res))
                        } catch {
                            return (rec, .failure(error))
                        }
                    }
                }
                for await (rec, result) in group {
                    switch result {
                    case .success(let (posts, nextCursor, hasMore)):
                        for post in posts where seenPostIDs.insert(post.id).inserted {
                            collected.append(post)
                        }
                        if hasMore { anyMore = true }
                        if let nextCursor, !nextCursor.isEmpty {
                            nextCursors[rec.platform] = nextCursor
                        }
                    case .failure(let error):
                        notices.append(SocialPlatformNotice(platform: rec.platform, message: "\(rec.nickname)：\(error.localizedDescription)", isError: true))
                    }
                }
            }
        }

        collected.sort { lhs, rhs in
            if lhs.publishedAtMS != rhs.publishedAtMS { return lhs.publishedAtMS > rhs.publishedAtMS }
            return lhs.id < rhs.id
        }
        return SocialFeedPage(posts: collected, hasMore: anyMore, cursorByPlatform: nextCursors, notices: notices)
    }

    /// Live recommended square feed pulling real public posts from verified active accounts across NetEase & QQ.
    func fetchRecommendedFeed(
        filterPlatform: SocialPlatform? = nil,
        limit: Int = 24,
        forceRefresh: Bool = false
    ) async -> SocialFeedPage {
        let platforms: [SocialPlatform]
        if let filterPlatform {
            platforms = [filterPlatform]
        } else {
            platforms = SocialPlatform.allCases.filter { $0.capabilities.recommendedFeed }
        }
        let cacheKey = "rcmd:\(platforms.map(\.rawValue).joined(separator: ",")):\(limit)"
        if !forceRefresh, let cached: ([SocialPost], [SocialPlatformNotice]) = await SocialResponseCache.shared.get(cacheKey) {
            return SocialFeedPage(posts: cached.0, hasMore: false, cursorByPlatform: [:], notices: cached.1)
        }

        var collected: [SocialPost] = []
        var seen = Set<String>()
        var notices: [SocialPlatformNotice] = []

        await withTaskGroup(of: (SocialPlatform, Result<[SocialPost], Error>).self) { group in
            for platform in platforms {
                if !platform.capabilities.recommendedFeed {
                    notices.append(SocialPlatformNotice(platform: platform, message: "暂不支持公开推荐动态", isError: false))
                    continue
                }
                let adapter = self.adapter(for: platform)
                group.addTask {
                    do {
                        let posts = try await adapter.fetchRecommendedPosts(limit: limit)
                        return (platform, .success(posts))
                    } catch {
                        return (platform, .failure(error))
                    }
                }
            }
            for await (platform, result) in group {
                switch result {
                case .success(let posts):
                    for post in posts where seen.insert(post.id).inserted {
                        collected.append(post)
                    }
                case .failure(let error):
                    notices.append(SocialPlatformNotice(platform: platform, message: error.localizedDescription, isError: true))
                }
            }
        }

        collected.sort { lhs, rhs in
            if lhs.publishedAtMS != rhs.publishedAtMS { return lhs.publishedAtMS > rhs.publishedAtMS }
            return lhs.id < rhs.id
        }
        await SocialResponseCache.shared.set(cacheKey, value: (collected, notices), ttl: 120)
        return SocialFeedPage(posts: collected, hasMore: false, cursorByPlatform: [:], notices: notices)
    }

    func fetchUserProfile(_ user: SocialUser, forceRefresh: Bool = false) async throws -> SocialUserProfile {
        let key = "profile:\(user.id)"
        if !forceRefresh, let cached: SocialUserProfile = await SocialResponseCache.shared.get(key) {
            return cached
        }
        let profile = try await adapter(for: user.platform).fetchUserProfile(uid: user.uid, forceRefresh: forceRefresh)
        await SocialResponseCache.shared.set(key, value: profile, ttl: 300)
        return profile
    }
}
