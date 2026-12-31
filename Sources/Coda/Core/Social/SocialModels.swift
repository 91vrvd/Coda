import Foundation

// MARK: - Platforms & Capabilities

enum SocialPlatform: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case netease
    case qq
    case kugou
    case kuwo
    case migu
    case qishui

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .netease: return "网易云音乐"
        case .qq: return "QQ音乐"
        case .kugou: return "酷狗音乐"
        case .kuwo: return "酷我音乐"
        case .migu: return "咪咕音乐"
        case .qishui: return "汽水音乐"
        }
    }

    var shortName: String {
        switch self {
        case .netease: return "网易云"
        case .qq: return "QQ音乐"
        case .kugou: return "酷狗"
        case .kuwo: return "酷我"
        case .migu: return "咪咕"
        case .qishui: return "汽水"
        }
    }

    /// Brand hex accent color matching the platform's visual identity.
    var accentHex: String {
        switch self {
        case .netease: return "#E60026"
        case .qq: return "#31C27C"
        case .kugou: return "#2C9EFE"
        case .kuwo: return "#F5B400"
        case .migu: return "#E4007F"
        case .qishui: return "#00C8BE"
        }
    }

    var musicProvider: MusicProvider? {
        MusicProvider(rawValue: rawValue)
    }

    var capabilities: SocialPlatformCapabilities {
        switch self {
        case .netease:
            return SocialPlatformCapabilities(
                userSearch: true,
                ordinaryUserSearch: true,
                uidLookup: true,
                linkResolve: true,
                profileDetail: true,
                publicPlaylists: true,
                publicLikedSongs: true,
                listeningRank: true,
                userDynamics: true,
                recommendedFeed: true,
                followsList: true,
                fansList: true,
                publicComments: true,
                authorizedLike: true,
                authorizedComment: true,
                authorizedFollowSync: true,
                importFollows: true,
                note: "免登录支持搜索普通用户、主页资料、歌单、听歌排行、动态、关注列表与公开评论；粉丝列表与互动写入需登录网易云账号。"
            )
        case .qq:
            return SocialPlatformCapabilities(
                userSearch: true,
                ordinaryUserSearch: true,
                uidLookup: true,
                linkResolve: true,
                profileDetail: true,
                publicPlaylists: true,
                publicLikedSongs: true,
                listeningRank: true,
                userDynamics: true,
                recommendedFeed: true,
                followsList: true,
                fansList: true,
                publicComments: true,
                authorizedLike: false,
                authorizedComment: false,
                authorizedFollowSync: false,
                importFollows: true,
                note: "免登录支持搜索普通用户、主页资料、歌单、音乐基因报告、动态与公开评论；关注/粉丝列表与导入需登录 QQ 音乐账号。"
            )
        case .kugou:
            return SocialPlatformCapabilities(
                userSearch: true,
                ordinaryUserSearch: false,
                uidLookup: true,
                linkResolve: true,
                profileDetail: true,
                publicPlaylists: true,
                publicLikedSongs: false,
                listeningRank: false,
                userDynamics: false,
                recommendedFeed: false,
                followsList: false,
                fansList: false,
                publicComments: false,
                authorizedLike: false,
                authorizedComment: false,
                authorizedFollowSync: false,
                importFollows: true,
                note: "免登录支持入驻音乐人搜索及歌单创作者提取（含作品/专辑/MV/歌单）；普通无作品用户与公开动态暂未开放免登录接口。"
            )
        case .kuwo:
            return SocialPlatformCapabilities(
                userSearch: true,
                ordinaryUserSearch: false,
                uidLookup: true,
                linkResolve: true,
                profileDetail: true,
                publicPlaylists: true,
                publicLikedSongs: false,
                listeningRank: false,
                userDynamics: false,
                recommendedFeed: false,
                followsList: false,
                fansList: false,
                publicComments: false,
                authorizedLike: false,
                authorizedComment: false,
                authorizedFollowSync: false,
                importFollows: false,
                note: "支持歌手/歌单创作者搜索与公开歌单曲目读取；普通用户搜索与动态接口暂未开放。"
            )
        case .migu:
            return SocialPlatformCapabilities(
                userSearch: true,
                ordinaryUserSearch: false,
                uidLookup: true,
                linkResolve: true,
                profileDetail: true,
                publicPlaylists: false,
                publicLikedSongs: false,
                listeningRank: false,
                userDynamics: false,
                recommendedFeed: false,
                followsList: true,
                fansList: false,
                publicComments: false,
                authorizedLike: false,
                authorizedComment: false,
                authorizedFollowSync: false,
                importFollows: false,
                note: "支持音乐人搜索与公开关注接口；个人主页歌单与动态需授权登录态，未登录诚实降级。"
            )
        case .qishui:
            return SocialPlatformCapabilities(
                userSearch: false,
                ordinaryUserSearch: false,
                uidLookup: false,
                linkResolve: true,
                profileDetail: true,
                publicPlaylists: false,
                publicLikedSongs: false,
                listeningRank: false,
                userDynamics: false,
                recommendedFeed: false,
                followsList: false,
                fansList: false,
                publicComments: false,
                authorizedLike: false,
                authorizedComment: false,
                authorizedFollowSync: false,
                importFollows: false,
                note: "汽水音乐暂未开放免登录用户搜索与动态接口，支持粘贴用户分享链接直达识别基础资料。"
            )
        }
    }

    static func makeCompositeUserID(platform: SocialPlatform, uid: String) -> String {
        "\(platform.rawValue):\(uid)"
    }

    static func makeCompositePostID(platform: SocialPlatform, postID: String) -> String {
        "\(platform.rawValue):\(postID)"
    }
}

struct SocialPlatformCapabilities: Codable, Hashable, Sendable {
    var userSearch: Bool
    var ordinaryUserSearch: Bool
    var uidLookup: Bool
    var linkResolve: Bool
    var profileDetail: Bool
    var publicPlaylists: Bool
    var publicLikedSongs: Bool
    var listeningRank: Bool
    var userDynamics: Bool
    var recommendedFeed: Bool
    var followsList: Bool
    var fansList: Bool
    var publicComments: Bool
    var authorizedLike: Bool
    var authorizedComment: Bool
    var authorizedFollowSync: Bool
    var importFollows: Bool
    var note: String
}

enum SocialEntityKind: String, Codable, Hashable, Sendable {
    case user
    case creator
    case artist

    var badgeText: String {
        switch self {
        case .user: return "用户"
        case .creator: return "创作者"
        case .artist: return "音乐人"
        }
    }
}

// MARK: - Core Entities

struct SocialUser: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let uid: String
    var nickname: String
    var avatarURL: String?
    var backgroundURL: String?
    var bio: String
    var followerCount: Int?
    var followingCount: Int?
    var playlistCount: Int?
    var eventCount: Int?
    var listenSongsCount: Int?
    var level: Int?
    var verifiedTitle: String?
    var entityKind: SocialEntityKind
    var profileURL: String?
    var extra: [String: String]

    /// Composite key strictly prevents merging same-name users across platforms.
    var id: String {
        SocialPlatform.makeCompositeUserID(platform: platform, uid: uid)
    }

    init(
        platform: SocialPlatform,
        uid: String,
        nickname: String,
        avatarURL: String? = nil,
        backgroundURL: String? = nil,
        bio: String = "",
        followerCount: Int? = nil,
        followingCount: Int? = nil,
        playlistCount: Int? = nil,
        eventCount: Int? = nil,
        listenSongsCount: Int? = nil,
        level: Int? = nil,
        verifiedTitle: String? = nil,
        entityKind: SocialEntityKind = .user,
        profileURL: String? = nil,
        extra: [String: String] = [:]
    ) {
        self.platform = platform
        self.uid = uid
        self.nickname = nickname
        self.avatarURL = avatarURL
        self.backgroundURL = backgroundURL
        self.bio = bio
        self.followerCount = followerCount
        self.followingCount = followingCount
        self.playlistCount = playlistCount
        self.eventCount = eventCount
        self.listenSongsCount = listenSongsCount
        self.level = level
        self.verifiedTitle = verifiedTitle
        self.entityKind = entityKind
        self.profileURL = profileURL
        self.extra = extra
    }
}

struct SocialTrackItem: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let trackID: String
    var mid: String?
    var hash: String?
    var title: String
    var artists: String
    var album: String
    var albumID: String?
    var coverURL: String?
    var durationSeconds: TimeInterval
    var fee: Int
    var mvID: String?

    var id: String { "\(platform.rawValue):\(trackID)" }

    /// Converts this social track into a Coda `Track` for playback/like/download.
    @MainActor
    func makeCodaTrack() -> Track {
        let numericID = Int(trackID) ?? abs(id.hashValue % 2_000_000_000)
        let safeID = numericID > 0 ? numericID : abs(id.hashValue % 1_900_000_000) + 1000
        let cover = coverURL.flatMap(URL.init(string:))
        let provider: MusicProvider = platform.musicProvider ?? .netease
        let reference: PlatformTrackReference
        switch platform {
        case .netease:
            reference = .netease
        case .qq:
            reference = .qq(.init(mid: mid, mediaMid: mid, albumMID: albumID, artists: nil))
        case .kugou:
            reference = .kugou(.init(hash: hash, albumAudioID: nil, mixSongID: nil, albumID: albumID, qualityHashes: nil, cloud: nil))
        default:
            reference = .plugin(provider, [PluginData.handleKey: .string(trackID)])
        }
        let song = ProviderSong(
            id: safeID,
            name: title,
            artists: artists,
            album: album,
            coverURL: cover,
            duration: max(0, durationSeconds),
            reference: reference,
            fee: fee
        )
        if let registered = try? PlatformCatalogStore.shared.register(song) {
            return registered
        }
        return Track(
            id: safeID,
            song: song,
            artists: artists
                .split(separator: "/")
                .map { ArtistRef(id: 0, name: $0.trimmingCharacters(in: .whitespaces)) },
            album: AlbumRef(id: Int(albumID ?? "") ?? 0, name: album, picUrl: coverURL)
        )
    }
}

struct SocialPlaylistSummary: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let playlistID: String
    var name: String
    var coverURL: String?
    var description: String
    var trackCount: Int
    var playCount: Int?
    var creatorName: String?
    var creatorUID: String?
    var isLikedList: Bool

    var id: String { "\(platform.rawValue):\(playlistID)" }
}

struct SocialAlbumItem: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let albumID: String
    var mid: String?
    var name: String
    var artist: String
    var coverURL: String?
    var publishDate: String?
    var trackCount: Int?

    var id: String { "\(platform.rawValue):\(albumID)" }
}

struct SocialVideoItem: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let videoID: String
    var title: String
    var artist: String
    var coverURL: String?
    var durationSeconds: TimeInterval
    var playCount: Int?
    var webURL: String?
    var isMV: Bool

    var id: String { "\(platform.rawValue):\(videoID)" }
}

struct SocialRankTrack: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(rank):\(track.id)" }
    let rank: Int
    let track: SocialTrackItem
    let score: Int?
    let playCount: Int?
}

enum SocialProfileTab: String, Codable, Hashable, Identifiable, Sendable {
    case dynamics = "动态"
    case playlists = "歌单"
    case listening = "听歌"
    case works = "作品"
    case follows = "关注"
    case fans = "粉丝"

    var id: String { rawValue }
}

struct SocialUserProfile: Codable, Hashable, Sendable {
    var user: SocialUser
    var likedPlaylist: SocialPlaylistSummary?
    var createdPlaylists: [SocialPlaylistSummary] = []
    var collectedPlaylists: [SocialPlaylistSummary] = []
    var likedSongs: [SocialTrackItem] = []
    var likedSongsPrivacyNotice: String?
    var playRankingAll: [SocialRankTrack] = []
    var playRankingWeek: [SocialRankTrack] = []
    var playRankingNotice: String?
    var listeningSummaryText: String?
    var sharedTracks: [SocialTrackItem] = []
    var sharedAlbums: [SocialAlbumItem] = []
    var sharedVideos: [SocialVideoItem] = []
    var supportedTabs: [SocialProfileTab] = []
    var loadedAt: Date = Date()
}

// MARK: - Feed Posts & Comments

enum SocialPostKind: String, Codable, Hashable, Sendable {
    case text
    case song
    case playlist
    case album
    case video
    case mv
    case repost
    case resource

    var label: String {
        switch self {
        case .text: return "动态"
        case .song: return "分享单曲"
        case .playlist: return "分享歌单"
        case .album: return "分享专辑"
        case .video: return "分享视频"
        case .mv: return "分享 MV"
        case .repost: return "转发"
        case .resource: return "音乐推荐"
        }
    }
}

struct SocialRepostPayload: Codable, Hashable, Sendable {
    let platform: SocialPlatform
    let postID: String
    var author: SocialUser
    var text: String
    var images: [String]
    var track: SocialTrackItem?
    var playlist: SocialPlaylistSummary?
    var album: SocialAlbumItem?
    var video: SocialVideoItem?
    var publishedAtMS: Int64
}

struct SocialPost: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let postID: String
    var author: SocialUser
    var publishedAtMS: Int64
    var kind: SocialPostKind
    var text: String
    var images: [String]
    var track: SocialTrackItem?
    var playlist: SocialPlaylistSummary?
    var album: SocialAlbumItem?
    var video: SocialVideoItem?
    var reposted: SocialRepostPayload?
    var likeCount: Int
    var commentCount: Int
    var shareCount: Int
    var isLiked: Bool
    var commentThreadID: String?
    var canLike: Bool
    var canComment: Bool
    var canViewComments: Bool

    var id: String { SocialPlatform.makeCompositePostID(platform: platform, postID: postID) }
    var publishedAt: Date { Date(timeIntervalSince1970: TimeInterval(max(0, publishedAtMS)) / 1000.0) }
}

struct SocialComment: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let commentID: String
    var author: SocialUser
    var content: String
    var publishedAtMS: Int64
    var likeCount: Int
    var replyToAuthor: String?

    var id: String { "\(platform.rawValue):\(commentID)" }
    var publishedAt: Date { Date(timeIntervalSince1970: TimeInterval(max(0, publishedAtMS)) / 1000.0) }
}

// MARK: - Follow Record

struct SocialFollowRecord: Codable, Hashable, Identifiable, Sendable {
    let platform: SocialPlatform
    let uid: String
    var nickname: String
    var avatarURL: String?
    var bio: String
    var verifiedTitle: String?
    var followerCount: Int?
    var entityKind: SocialEntityKind
    var followedAt: Date
    var lastKnownEventTimeMS: Int64
    var lastSeenEventTimeMS: Int64
    var unreadCount: Int
    var syncedToPlatform: Bool
    var updatedAt: Date

    var id: String { SocialPlatform.makeCompositeUserID(platform: platform, uid: uid) }

    init(
        user: SocialUser,
        followedAt: Date = Date(),
        lastKnownEventTimeMS: Int64 = 0,
        lastSeenEventTimeMS: Int64 = 0,
        unreadCount: Int = 0,
        syncedToPlatform: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.platform = user.platform
        self.uid = user.uid
        self.nickname = user.nickname
        self.avatarURL = user.avatarURL
        self.bio = user.bio
        self.verifiedTitle = user.verifiedTitle
        self.followerCount = user.followerCount
        self.entityKind = user.entityKind
        self.followedAt = followedAt
        self.lastKnownEventTimeMS = lastKnownEventTimeMS
        self.lastSeenEventTimeMS = lastSeenEventTimeMS
        self.unreadCount = unreadCount
        self.syncedToPlatform = syncedToPlatform
        self.updatedAt = updatedAt
    }

    var asSocialUser: SocialUser {
        SocialUser(
            platform: platform,
            uid: uid,
            nickname: nickname,
            avatarURL: avatarURL,
            bio: bio,
            followerCount: followerCount,
            verifiedTitle: verifiedTitle,
            entityKind: entityKind
        )
    }
}

// MARK: - Search / Feed Responses & Errors

struct SocialLinkTarget: Codable, Hashable, Sendable {
    let platform: SocialPlatform
    let uid: String?
    let entityKind: SocialEntityKind
    let rawInput: String
    let isShortLink: Bool
    let isPlaylistLink: Bool
    let playlistID: String?
    let displayHint: String
}

struct SocialPlatformNotice: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(platform.rawValue):\(message)" }
    let platform: SocialPlatform
    let message: String
    let isError: Bool
}

struct SocialSearchResponse: Sendable {
    var users: [SocialUser]
    var hasMore: Bool
    var nextOffset: Int
    var notices: [SocialPlatformNotice]
}

struct SocialFeedPage: Sendable {
    var posts: [SocialPost]
    var hasMore: Bool
    var cursorByPlatform: [SocialPlatform: String]
    var notices: [SocialPlatformNotice]
}

struct SocialCommentsPage: Sendable {
    var comments: [SocialComment]
    var total: Int
    var hasMore: Bool
}

enum SocialAdapterError: LocalizedError, Sendable {
    case unsupported(SocialPlatform, String)
    case requiresLogin(SocialPlatform, String)
    case invalidResponse(SocialPlatform, String)
    case network(SocialPlatform, String)
    case rateLimited(SocialPlatform)
    case serverError(SocialPlatform, Int, String?)
    case blockedHost(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let p, let msg): return "\(p.shortName)：\(msg)"
        case .requiresLogin(let p, let msg): return "\(p.shortName)：\(msg)"
        case .invalidResponse(let p, let msg): return "\(p.shortName)数据解析失败（\(msg)）"
        case .network(let p, let msg): return "\(p.shortName)网络异常（\(msg)）"
        case .rateLimited(let p): return "\(p.shortName)请求过于频繁，请稍后再试"
        case .serverError(let p, let code, let msg):
            if let msg, !msg.isEmpty { return "\(p.shortName)：\(msg)" }
            return "\(p.shortName)接口返回错误（\(code)）"
        case .blockedHost(let host): return "已拦截非白名单域名跳转：\(host)"
        }
    }
}

// MARK: - Formatting Helpers

enum SocialFormatting {
    static func count(_ value: Int?) -> String {
        guard let value, value >= 0 else { return "" }
        if value >= 100_000_000 {
            return String(format: "%.1f亿", Double(value) / 100_000_000.0)
        }
        if value >= 10_000 {
            return String(format: "%.1f万", Double(value) / 10_000.0)
        }
        return "\(value)"
    }

    static func relativeTime(fromMS ms: Int64, now: Date = Date()) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
        let delta = max(0, now.timeIntervalSince(date))
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta / 60)) 分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600)) 小时前" }
        if delta < 86400 * 7 { return "\(Int(delta / 86400)) 天前" }
        let calendar = Calendar.current
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "M月d日" : "yyyy年M月d日"
        return fmt.string(from: date)
    }

    static func httpsURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("//") { return "https:" + trimmed }
        if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst(7) }
        return trimmed
    }

    static func stripHTMLTags(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        return raw
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
