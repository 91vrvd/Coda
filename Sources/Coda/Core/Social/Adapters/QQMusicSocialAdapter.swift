import Foundation

/// QQ Music social adapter powered by `u.y.qq.com/cgi-bin/musicu.fcg`.
/// Anonymous read works using the verified public placeholder credential; signed-in QQ credentials unlock follows/fans.
final class QQMusicSocialAdapter: SocialPlatformAdapter, @unchecked Sendable {
    let platform: SocialPlatform = .qq

    private static let musicuURL = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!
    private static let headers: [String: String] = [
        "Referer": "https://y.qq.com/",
        "Origin": "https://y.qq.com",
        "Content-Type": "application/json",
    ]

    /// Verified active public QQ Music accounts for the recommended square.
    private static let recommendedEUINs: [String] = ["owSFoivANKnioz**"]

    private struct QQSession: Sendable {
        let uin: String
        let authst: String
        let isRealLogin: Bool
    }

    private func currentSession() async -> QQSession {
        await MainActor.run {
            let live = MusicProvider.qq.platform.sessionCredentials
            let saved = MusicAccountManager.shared.accounts.first(where: { $0.provider == .qq })?.credentials ?? [:]
            let uin = nonEmpty(live["uin"]) ?? nonEmpty(saved["uin"]) ?? nonEmpty(live["p_uin"]) ?? nonEmpty(saved["p_uin"])
            let authst = nonEmpty(live["qqmusic_key"]) ?? nonEmpty(live["qm_keyst"]) ?? nonEmpty(saved["qqmusic_key"]) ?? nonEmpty(saved["qm_keyst"])
            if let uin, let authst {
                let cleanUin = uin.hasPrefix("o") ? String(uin.dropFirst()) : uin
                return QQSession(uin: cleanUin, authst: authst, isRealLogin: true)
            }
            return QQSession(uin: "1", authst: "placeholder-musickey", isRealLogin: false)
        }
    }

    private func nonEmpty(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    private func callMusicu(_ requests: [String: (module: String, method: String, param: [String: Any])], session: QQSession) async throws -> [String: Any] {
        var payload: [String: Any] = [
            "comm": [
                "ct": "11",
                "cv": "13020508",
                "v": "13020508",
                "tmeAppID": "qqmusic",
                "format": "json",
                "inCharset": "utf-8",
                "outCharset": "utf-8",
                "uid": "3931641530",
                "uin": session.uin,
                "authst": session.authst,
                "loginType": 1,
            ]
        ]
        for (key, spec) in requests {
            payload[key] = [
                "module": spec.module,
                "method": spec.method,
                "param": spec.param,
            ]
        }
        let body = try JSONSerialization.data(withJSONObject: payload, options: [])
        return try await SocialHTTPClient.shared.requestJSON(
            url: Self.musicuURL, method: "POST", headers: Self.headers, body: body, platform: platform
        )
    }

    // MARK: - Search Users (search_type = 8, supports ordinary users anonymously)

    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        let session = await currentSession()
        let perPage = max(1, min(limit, 30))
        let page = max(1, (offset / perPage) + 1)
        let body: [String: Any] = [
            "comm": ["ct": "19", "cv": "1859", "uin": session.isRealLogin ? session.uin : "0"],
            "req": [
                "module": "music.search.SearchCgiService",
                "method": "DoSearchForQQMusicDesktop",
                "param": [
                    "grp": 1,
                    "num_per_page": perPage,
                    "page_num": page,
                    "query": keyword,
                    "search_type": 8,
                ],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: body, options: [])
        let json = try await SocialHTTPClient.shared.requestJSON(
            url: Self.musicuURL, method: "POST", headers: Self.headers, body: data, platform: platform
        )
        let req = json["req"] as? [String: Any]
        guard Self.intValue(req?["code"]) == 0 else {
            throw SocialAdapterError.serverError(platform, Self.intValue(req?["code"]) ?? -1, "搜索接口异常")
        }
        let bodyObj = (req?["data"] as? [String: Any])?["body"] as? [String: Any]
        let userObj = bodyObj?["user"] as? [String: Any]
        let list = userObj?["list"] as? [[String: Any]] ?? []
        let users = list.compactMap(Self.parseSearchUser)
        let total = Self.intValue((req?["data"] as? [String: Any])?["meta"].flatMap { ($0 as? [String: Any])?["sum"] }) ?? 0
        return (users, users.count >= perPage && (total == 0 || offset + users.count < total))
    }

    // MARK: - User Profile

    func fetchUserProfile(uid: String, forceRefresh: Bool) async throws -> SocialUserProfile {
        let session = await currentSession()
        // If bare numeric QQ UIN was passed, try searching to resolve encrypt_uin
        var euin = uid
        if uid.allSatisfy(\.isNumber), !uid.isEmpty,
           let matched = try? await searchUsers(keyword: uid, limit: 3, offset: 0).users.first {
            euin = matched.uid
        }

        let response = try await callMusicu([
            "header": ("music.UnifiedHomepage.UnifiedHomepageSrv", "GetHomepageHeader", ["uin": euin, "IsQueryTabDetail": 1]),
            "report": ("music.recommend.UserProfileSettingSvr", "GetProfileReport", ["VisitAccount": euin]),
            "disc": ("music.UnifiedHomepage.UnifiedHomepageSrv", "GetHomepageTabDetail", ["uin": euin, "TabID": "disc", "PageSize": 30, "Order": 0]),
            "favSong": ("music.srfDissInfo.DissInfo", "CgiGetDiss", [
                "disstid": 0, "dirid": 201, "tag": true, "song_begin": 0, "song_num": 30,
                "userinfo": true, "orderlist": true, "enc_host_uin": euin,
            ]),
            "favList": ("music.musicasset.PlaylistFavRead", "CgiGetPlaylistFavInfo", ["uin": euin, "offset": 0, "size": 30]),
            "songTab": ("music.UnifiedHomepage.UnifiedHomepageSrv", "GetHomepageTabDetail", ["uin": euin, "TabID": "song_sing", "PageSize": 20, "Order": 0]),
            "videoTab": ("music.UnifiedHomepage.UnifiedHomepageSrv", "GetHomepageTabDetail", ["uin": euin, "TabID": "video", "PageSize": 20, "Order": 0]),
        ], session: session)

        let headerData = (response["header"] as? [String: Any])?["data"] as? [String: Any]
        let info = headerData?["Info"] as? [String: Any] ?? [:]
        let base = info["BaseInfo"] as? [String: Any] ?? [:]
        let name = (base["Name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let reportData = (response["report"] as? [String: Any])?["data"] as? [String: Any] ?? [:]
        let infoCard = reportData["UserInfoCard"] as? [String: Any] ?? [:]
        let resolvedName = name.isEmpty ? ((infoCard["NickName"] as? String) ?? euin) : name
        let avatar = SocialFormatting.httpsURL((base["Avatar"] as? String) ?? (infoCard["HeadUrl"] as? String))
        let bg = SocialFormatting.httpsURL(base["BackgroundImage"] as? String)
        let bio = (infoCard["Signature"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fansNum = Self.intValue((info["FansNum"] as? [String: Any])?["Num"])
        let followNum = Self.intValue((info["FollowNum"] as? [String: Any])?["Num"])
        let certTitle = ((info["Certificate"] as? [String: Any])?["Info"] as? [String: Any])?["Title"] as? String
        let isSinger = (Self.intValue(base["IsSinger"]) ?? 0) > 0

        let tabList = (headerData?["TabDetail"] as? [String: Any])?["TabList"] as? [[String: Any]] ?? []
        let discTabCount = tabList.first { ($0["TabID"] as? String) == "disc" }.flatMap { Self.intValue($0["Count"]) }

        let user = SocialUser(
            platform: .qq,
            uid: euin,
            nickname: resolvedName,
            avatarURL: avatar,
            backgroundURL: bg,
            bio: bio,
            followerCount: fansNum,
            followingCount: followNum,
            playlistCount: discTabCount,
            verifiedTitle: certTitle?.isEmpty == false ? certTitle : nil,
            entityKind: isSinger ? .artist : (certTitle?.isEmpty == false ? .creator : .user),
            profileURL: "https://y.qq.com/n/ryqq/profile?uin=\(euin)"
        )

        // Created playlists (TabDetail + legacy paginated fallback when incomplete)
        var createdPlaylists: [SocialPlaylistSummary] = []
        var seenCreated = Set<String>()
        let discItems = (((response["disc"] as? [String: Any])?["data"] as? [String: Any])?["DiscTab"] as? [String: Any])?["List"] as? [[String: Any]] ?? []
        for pl in discItems.compactMap({ Self.parseTabPlaylist($0, creatorName: resolvedName, creatorUID: euin) }) {
            if seenCreated.insert(pl.playlistID).inserted {
                createdPlaylists.append(pl)
            }
        }
        if createdPlaylists.isEmpty || (discTabCount.map { createdPlaylists.count < $0 } ?? false) {
            let legacy = (try? await fetchLegacyCreatedPlaylists(euin: euin)) ?? []
            for pl in legacy where seenCreated.insert(pl.playlistID).inserted {
                createdPlaylists.append(pl)
            }
        }

        // Collected playlists (paginate when `hasmore == 1` or `total > count`)
        let favListData = (response["favList"] as? [String: Any])?["data"] as? [String: Any] ?? [:]
        var collectedPlaylists: [SocialPlaylistSummary] = []
        var seenCollected = Set<String>()
        let initialFav = (favListData["v_list"] as? [[String: Any]] ?? []).compactMap(Self.parseFavPlaylist)
        for pl in initialFav where seenCollected.insert(pl.playlistID).inserted {
            collectedPlaylists.append(pl)
        }
        let favTotal = Self.intValue(favListData["total"]) ?? initialFav.count
        var favHasMore = ((Self.intValue(favListData["hasmore"]) ?? 0) != 0) || collectedPlaylists.count < favTotal
        var favOffset = initialFav.count
        for _ in 0..<10 {
            guard favHasMore, favOffset > 0 else { break }
            guard let moreResp = try? await callMusicu([
                "favList": ("music.musicasset.PlaylistFavRead", "CgiGetPlaylistFavInfo", ["uin": euin, "offset": favOffset, "size": 30])
            ], session: session) else { break }
            let moreData = (moreResp["favList"] as? [String: Any])?["data"] as? [String: Any] ?? [:]
            let moreRaw = moreData["v_list"] as? [[String: Any]] ?? []
            if moreRaw.isEmpty { break }
            var added = 0
            for pl in moreRaw.compactMap(Self.parseFavPlaylist) where seenCollected.insert(pl.playlistID).inserted {
                collectedPlaylists.append(pl)
                added += 1
            }
            let nextTotal = Self.intValue(moreData["total"]) ?? favTotal
            favOffset += moreRaw.count
            favHasMore = (((Self.intValue(moreData["hasmore"]) ?? 0) != 0) || collectedPlaylists.count < nextTotal) && added > 0
        }

        // Liked songs (dirid=201)
        let favSongData = (response["favSong"] as? [String: Any])?["data"] as? [String: Any] ?? [:]
        let dirInfo = favSongData["dirinfo"] as? [String: Any] ?? [:]
        let dirTitle = (dirInfo["title"] as? String ?? "")
        let likedRaw = favSongData["songlist"] as? [[String: Any]] ?? []
        let likedSongs = likedRaw.compactMap(Self.parseSong)
        var likedNotice: String?
        if likedSongs.isEmpty {
            likedNotice = dirTitle.contains("隐私") ? "该用户已将「喜欢的音乐」设为隐私" : "该用户暂无公开的喜欢歌曲"
        }

        // Listening report / Music Gene
        var summaryParts: [String] = []
        if let reportItems = (reportData["ListeningReport"] as? [String: Any])?["Report"] as? [[String: Any]] {
            let recentTotal = reportItems.compactMap { Self.intValue($0["Num"]) }.reduce(0, +)
            if recentTotal > 0 { summaryParts.append("近月活跃听歌指数：\(recentTotal)") }
        }
        if let ages = reportData["Ages"] as? [[String: Any]],
           let ageTitle = (ages.first?["Base"] as? [String: Any])?["TypeTitle"] as? String, !ageTitle.isEmpty {
            summaryParts.append("音乐年龄：\(ageTitle)")
        }
        if let singers = reportData["Singers"] as? [[String: Any]],
           let favSinger = (singers.first?["Base"] as? [String: Any])?["TypeTitle"] as? String, !favSinger.isEmpty {
            summaryParts.append("常听歌手：\(favSinger)")
        }
        let listeningSummary = summaryParts.isEmpty ? nil : summaryParts.joined(separator: " · ")

        // Shared songs & videos
        let songTabItems = (((response["songTab"] as? [String: Any])?["data"] as? [String: Any])?["SongTab"] as? [String: Any])?["List"] as? [[String: Any]] ?? []
        let sharedTracks = songTabItems.compactMap(Self.parseSong)

        let videoTabObj = ((response["videoTab"] as? [String: Any])?["data"] as? [String: Any])?["VideoTab"] as? [String: Any]
        let videoItems = (videoTabObj?["VideoList"] as? [[String: Any]] ?? []).compactMap(Self.parseVideo)

        let hasMomentTab = tabList.contains { ($0["TabID"] as? String) == "moment" && (Self.intValue($0["Count"]) ?? 0) > 0 }
        var tabs: [SocialProfileTab] = []
        if hasMomentTab { tabs.append(.dynamics) }
        tabs.append(.playlists)
        tabs.append(.listening)
        if !sharedTracks.isEmpty || !videoItems.isEmpty { tabs.append(.works) }
        if session.isRealLogin {
            tabs.append(.follows)
            tabs.append(.fans)
        }

        return SocialUserProfile(
            user: user,
            likedPlaylist: nil,
            createdPlaylists: createdPlaylists,
            collectedPlaylists: collectedPlaylists,
            likedSongs: likedSongs,
            likedSongsPrivacyNotice: likedNotice,
            playRankingAll: [],
            playRankingWeek: [],
            playRankingNotice: listeningSummary == nil ? "QQ音乐未开放他人完整听歌排行明细" : "QQ音乐公开接口提供音乐基因概览（完整排行仅本人可见）",
            listeningSummaryText: listeningSummary,
            sharedTracks: sharedTracks,
            sharedAlbums: [],
            sharedVideos: videoItems,
            supportedTabs: tabs,
            loadedAt: Date()
        )
    }

    private func fetchLegacyCreatedPlaylists(euin: String) async throws -> [SocialPlaylistSummary] {
        guard let encoded = euin.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return []
        }
        var results: [SocialPlaylistSummary] = []
        var seen = Set<String>()
        let pageSize = 100
        var sin = 0
        for _ in 0..<5 {
            guard let url = URL(string: "https://c.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss?format=json&hostuin=\(encoded)&sin=\(sin)&size=\(pageSize)") else {
                break
            }
            let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: ["Referer": "https://y.qq.com/"], platform: platform)
            let dataObj = json["data"] as? [String: Any] ?? [:]
            let list = dataObj["disslist"] as? [[String: Any]] ?? []
            if list.isEmpty { break }
            var added = 0
            for dict in list {
                let tid = Self.int64Value(dict["tid"]).map(String.init) ?? ""
                guard !tid.isEmpty, tid != "0", seen.insert(tid).inserted else { continue }
                added += 1
                results.append(SocialPlaylistSummary(
                    platform: .qq,
                    playlistID: tid,
                    name: (dict["diss_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    coverURL: SocialFormatting.httpsURL(dict["diss_cover"] as? String),
                    description: "",
                    trackCount: Self.intValue(dict["song_cnt"]) ?? 0,
                    playCount: Self.intValue(dict["listen_num"]),
                    creatorName: nil,
                    creatorUID: euin,
                    isLikedList: false
                ))
            }
            let total = Self.intValue(dataObj["sum"]) ?? 0
            sin += list.count
            if added == 0 || list.count < pageSize || (total > 0 && sin >= total) { break }
        }
        return results
    }

    // MARK: - Playlist Tracks (paginated up to 2000 tracks)

    func fetchPlaylistTracks(playlist: SocialPlaylistSummary) async throws -> [SocialTrackItem] {
        guard let disstid = Int64(playlist.playlistID), disstid > 0 else {
            throw SocialAdapterError.invalidResponse(platform, "歌单 ID 无效")
        }
        let session = await currentSession()
        var collected: [SocialTrackItem] = []
        var seen = Set<String>()
        let pageSize = 100
        var begin = 0
        for _ in 0..<20 {
            let resp = try await callMusicu([
                "diss": ("music.srfDissInfo.DissInfo", "CgiGetDiss", [
                    "disstid": disstid,
                    "tag": true,
                    "song_begin": begin,
                    "song_num": pageSize,
                    "userinfo": begin == 0,
                    "orderlist": true,
                ])
            ], session: session)
            let data = (resp["diss"] as? [String: Any])?["data"] as? [String: Any] ?? [:]
            let list = data["songlist"] as? [[String: Any]] ?? []
            if list.isEmpty { break }
            var added = 0
            for item in list.compactMap(Self.parseSong) where seen.insert(item.trackID).inserted {
                collected.append(item)
                added += 1
            }
            let total = Self.intValue(data["total_song_num"]) ?? 0
            begin += list.count
            if added == 0 || list.count < pageSize || (total > 0 && begin >= total) { break }
        }
        return collected
    }

    // MARK: - Moments / Dynamics

    func fetchUserPosts(uid: String, cursor: String?, limit: Int) async throws -> (posts: [SocialPost], nextCursor: String?, hasMore: Bool) {
        let session = await currentSession()
        let resp = try await callMusicu([
            "moment": ("music.UnifiedHomepage.UnifiedHomepageSrv", "GetHomepageTabDetail", [
                "uin": uid,
                "TabID": "moment",
                "PageSize": max(1, min(limit, 20)),
                "Order": 0,
            ])
        ], session: session)
        let momentTab = ((resp["moment"] as? [String: Any])?["data"] as? [String: Any])?["MomentTab"] as? [String: Any]
        let groups = momentTab?["List"] as? [[String: Any]] ?? []
        var posts: [SocialPost] = []
        for group in groups {
            let fallbackEUIN = group["encrypt_uin"] as? String ?? uid
            for feed in group["v_feed"] as? [[String: Any]] ?? [] {
                if let post = Self.parseFeed(feed, fallbackEUIN: fallbackEUIN) {
                    posts.append(post)
                }
            }
        }
        return (posts, nil, false)
    }

    func fetchRecommendedPosts(limit: Int) async throws -> [SocialPost] {
        var collected: [SocialPost] = []
        var seen = Set<String>()
        for euin in Self.recommendedEUINs {
            if let page = try? await fetchUserPosts(uid: euin, cursor: nil, limit: limit) {
                for post in page.posts where seen.insert(post.id).inserted {
                    collected.append(post)
                }
            }
        }
        collected.sort { $0.publishedAtMS > $1.publishedAtMS }
        return Array(collected.prefix(limit))
    }

    // MARK: - Follows & Fans (requires QQ login)

    func fetchFollows(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        let session = await currentSession()
        guard session.isRealLogin else {
            throw SocialAdapterError.requiresLogin(.qq, "QQ音乐关注列表需登录后查看")
        }
        let resp = try await callMusicu([
            "req": ("music.concern.RelationList", "GetFollowUserList", ["HostUin": uid, "From": offset, "Size": limit])
        ], session: session)
        let req = resp["req"] as? [String: Any]
        guard Self.intValue(req?["code"]) == 0 else {
            throw SocialAdapterError.requiresLogin(.qq, (req?["data"] as? [String: Any])?["Msg"] as? String ?? "QQ音乐登录态无效")
        }
        let data = req?["data"] as? [String: Any] ?? [:]
        let list = data["List"] as? [[String: Any]] ?? []
        let users = list.compactMap(Self.parseRelationUser)
        return (users, (data["HasMore"] as? Bool) ?? false)
    }

    func fetchFans(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        let session = await currentSession()
        guard session.isRealLogin else {
            throw SocialAdapterError.requiresLogin(.qq, "QQ音乐粉丝列表需登录后查看")
        }
        let resp = try await callMusicu([
            "req": ("music.concern.RelationList", "GetFansList", ["HostUin": uid, "From": offset, "Size": limit])
        ], session: session)
        let req = resp["req"] as? [String: Any]
        guard Self.intValue(req?["code"]) == 0 else {
            throw SocialAdapterError.requiresLogin(.qq, (req?["data"] as? [String: Any])?["Msg"] as? String ?? "QQ音乐登录态无效")
        }
        let data = req?["data"] as? [String: Any] ?? [:]
        let list = data["List"] as? [[String: Any]] ?? []
        let users = list.compactMap(Self.parseRelationUser)
        return (users, (data["HasMore"] as? Bool) ?? false)
    }

    func importMyFollows(limit: Int) async throws -> [SocialUser] {
        let session = await currentSession()
        guard session.isRealLogin else {
            throw SocialAdapterError.requiresLogin(.qq, "请先在 Coda 内登录 QQ 音乐账号")
        }
        return try await fetchFollows(uid: session.uin, limit: limit, offset: 0).users
    }

    // MARK: - Public Moment Comments

    func fetchComments(post: SocialPost, limit: Int, offset: Int) async throws -> SocialCommentsPage {
        let session = await currentSession()
        let pageSize = max(1, min(limit, 30))
        let pageNum = max(0, offset / pageSize)
        let resp = try await callMusicu([
            "cmt": ("music.globalComment.CommentRead", "GetNewCommentList", [
                "BizType": 5,
                "BizId": post.postID,
                "PageNum": pageNum,
                "PageSize": pageSize,
            ])
        ], session: session)
        let cmtObj = (resp["cmt"] as? [String: Any])?["data"] as? [String: Any] ?? [:]
        let listObj = cmtObj["CommentList"] as? [String: Any] ?? [:]
        let rawList = listObj["Comments"] as? [[String: Any]] ?? []
        let total = Self.intValue(listObj["Total"]) ?? rawList.count
        let comments = rawList.compactMap(Self.parseComment)
        return SocialCommentsPage(comments: comments, total: total, hasMore: offset + comments.count < total)
    }

    // MARK: - JSON Parsers

    static func parseSearchUser(_ dict: [String: Any]) -> SocialUser? {
        let euin = (dict["encrypt_uin"] as? String ?? dict["docid"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !euin.isEmpty else { return nil }
        let title = SocialFormatting.stripHTMLTags(dict["title"] as? String)
        guard !title.isEmpty else { return nil }
        let identify = (dict["identify_title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let gedan = (dict["gedan_title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return SocialUser(
            platform: .qq,
            uid: euin,
            nickname: title,
            avatarURL: SocialFormatting.httpsURL(dict["pic"] as? String),
            bio: [identify, gedan].filter { !$0.isEmpty }.joined(separator: " · "),
            followerCount: intValue(dict["fans_num"]),
            playlistCount: intValue(dict["diss_num"]),
            verifiedTitle: identify.isEmpty ? nil : identify,
            entityKind: identify.isEmpty ? .user : .creator,
            profileURL: "https://y.qq.com/n/ryqq/profile?uin=\(euin)"
        )
    }

    private static func parseRelationUser(_ dict: [String: Any]) -> SocialUser? {
        let euin = (dict["EncUin"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !euin.isEmpty else { return nil }
        return SocialUser(
            platform: .qq,
            uid: euin,
            nickname: (dict["Name"] as? String ?? euin).trimmingCharacters(in: .whitespacesAndNewlines),
            avatarURL: SocialFormatting.httpsURL(dict["AvatarUrl"] as? String),
            bio: (dict["Desc"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            followerCount: intValue(dict["FanNum"]),
            entityKind: .user,
            profileURL: "https://y.qq.com/n/ryqq/profile?uin=\(euin)"
        )
    }

    private static func parseTabPlaylist(_ dict: [String: Any], creatorName: String, creatorUID: String) -> SocialPlaylistSummary? {
        let tid = int64Value(dict["Dissid"] ?? dict["tid"]).map(String.init) ?? ""
        guard !tid.isEmpty, tid != "0" else { return nil }
        let title = (dict["Title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return SocialPlaylistSummary(
            platform: .qq,
            playlistID: tid,
            name: title,
            coverURL: SocialFormatting.httpsURL(dict["Picurl"] as? String),
            description: (dict["Subtitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            trackCount: intValue(dict["SongNum"]) ?? 0,
            playCount: intValue(dict["PlayCnt"]),
            creatorName: creatorName,
            creatorUID: creatorUID,
            isLikedList: intValue(dict["Dirid"]) == 201
        )
    }

    private static func parseFavPlaylist(_ dict: [String: Any]) -> SocialPlaylistSummary? {
        let tid = int64Value(dict["id"] ?? dict["tid"]).map(String.init) ?? ""
        guard !tid.isEmpty, tid != "0" else { return nil }
        return SocialPlaylistSummary(
            platform: .qq,
            playlistID: tid,
            name: (dict["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            coverURL: SocialFormatting.httpsURL(dict["picurl"] as? String),
            description: (dict["desc"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            trackCount: intValue(dict["songnum"]) ?? 0,
            playCount: nil,
            creatorName: dict["nickname"] as? String,
            creatorUID: dict["uin"] as? String,
            isLikedList: false
        )
    }

    static func parseSong(_ dict: [String: Any]) -> SocialTrackItem? {
        let id = int64Value(dict["id"]).map(String.init) ?? (dict["mid"] as? String ?? "")
        guard !id.isEmpty, id != "0" else { return nil }
        let title = (dict["title"] as? String ?? dict["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let singers = (dict["singer"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " / ")
        let albumObj = dict["album"] as? [String: Any]
        let albumMID = albumObj?["mid"] as? String
        let cover = albumMID.flatMap { !$0.isEmpty ? "https://y.gtimg.cn/music/photo_new/T002R300x300M000\($0).jpg" : nil }
        return SocialTrackItem(
            platform: .qq,
            trackID: id,
            mid: dict["mid"] as? String,
            hash: nil,
            title: title,
            artists: singers,
            album: (albumObj?["name"] as? String ?? albumObj?["title"] as? String ?? ""),
            albumID: albumMID,
            coverURL: cover,
            durationSeconds: TimeInterval(max(0, intValue(dict["interval"]) ?? 0)),
            fee: intValue((dict["pay"] as? [String: Any])?["pay_play"]) ?? 0,
            mvID: (dict["mv"] as? [String: Any]).flatMap { ($0["vid"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        )
    }

    static func parseVideo(_ dict: [String: Any]) -> SocialVideoItem? {
        let vid = (dict["vid"] as? String) ?? int64Value(dict["mvid"]).map(String.init) ?? ""
        guard !vid.isEmpty else { return nil }
        let title = (dict["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return SocialVideoItem(
            platform: .qq,
            videoID: vid,
            title: title,
            artist: "",
            coverURL: SocialFormatting.httpsURL(dict["picurl"] as? String),
            durationSeconds: TimeInterval(max(0, intValue(dict["duration"]) ?? 0)),
            playCount: intValue(dict["playcnt"]),
            webURL: "https://y.qq.com/n/ryqq/mv/\(vid)",
            isMV: (intValue(dict["type"]) ?? 0) == 0
        )
    }

    static func parseFeed(_ dict: [String: Any], fallbackEUIN: String) -> SocialPost? {
        let feedID = int64Value(dict["id"]).map(String.init) ?? (dict["id"] as? String ?? "")
        guard !feedID.isEmpty else { return nil }
        let cells = dict["v_cell"] as? [[String: Any]] ?? []
        var author = SocialUser(platform: .qq, uid: fallbackEUIN, nickname: "QQ音乐用户")
        var publishedMS: Int64 = 0
        var texts: [String] = []
        var images: [String] = []
        var playlist: SocialPlaylistSummary?
        var track: SocialTrackItem?
        var video: SocialVideoItem?
        var likeCount = 0
        var commentCount = 0
        var kind: SocialPostKind = .text

        for cell in cells {
            let cellType = intValue(cell["cell_type"]) ?? 0
            if cellType == 10, let creator = cell["creator"] as? [String: Any] {
                let euin = (creator["encrypt_uin"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackEUIN
                let nick = (creator["nick"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                author = SocialUser(
                    platform: .qq,
                    uid: euin,
                    nickname: nick.isEmpty ? "QQ音乐用户" : nick,
                    avatarURL: SocialFormatting.httpsURL(creator["avatar"] as? String),
                    entityKind: .creator,
                    profileURL: "https://y.qq.com/n/ryqq/profile?uin=\(euin)"
                )
                if let t = int64Value(creator["time"]), t > 0 {
                    publishedMS = t > 10_000_000_000 ? t : t * 1000
                }
            } else if cellType == 20, let textObj = cell["text"] as? [String: Any] {
                let content = (textObj["content2"] as? String ?? textObj["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !content.isEmpty { texts.append(content) }
            } else if cellType == 21, let boldObj = cell["text_bold"] as? [String: Any] {
                let content = (boldObj["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !content.isEmpty && !texts.contains(content) { texts.append(content) }
            } else if cellType == 120, let plObj = cell["playlist"] as? [String: Any] {
                let plID = (plObj["mid"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? int64Value(plObj["id"]).map(String.init) ?? ""
                if !plID.isEmpty {
                    playlist = SocialPlaylistSummary(
                        platform: .qq,
                        playlistID: plID,
                        name: (plObj["title"] as? String ?? "QQ音乐歌单").trimmingCharacters(in: .whitespacesAndNewlines),
                        coverURL: SocialFormatting.httpsURL(plObj["cover"] as? String),
                        description: (plObj["subtitle1"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        trackCount: 0,
                        playCount: nil,
                        creatorName: plObj["author"] as? String,
                        creatorUID: nil,
                        isLikedList: false
                    )
                    kind = .playlist
                }
            } else if cellType == 80, let vidObj = cell["video"] as? [String: Any] {
                let cover = (vidObj["cover"] as? [String: Any])?["picstr"] as? String
                let vidID = (vidObj["vid"] as? String) ?? feedID
                video = SocialVideoItem(
                    platform: .qq,
                    videoID: vidID,
                    title: texts.last ?? "QQ音乐视频动态",
                    artist: author.nickname,
                    coverURL: SocialFormatting.httpsURL(cover),
                    durationSeconds: TimeInterval(max(0, intValue(vidObj["duration"]) ?? 0)),
                    playCount: nil,
                    webURL: "https://y.qq.com/n/ryqq/mv/\(vidID)",
                    isMV: false
                )
                kind = .video
            } else if let songObj = cell["song"] as? [String: Any] {
                track = parseSong(songObj)
                kind = .song
            } else if let pics = cell["v_pic"] as? [[String: Any]] {
                for pic in pics {
                    if let url = SocialFormatting.httpsURL(pic["picstr"] as? String ?? pic["url"] as? String) {
                        images.append(url)
                    }
                }
            } else if cellType == 60, let stat = cell["stat"] as? [String: Any] {
                likeCount = intValue(stat["fav_cnt"]) ?? 0
                commentCount = intValue(stat["comment_cnt"]) ?? 0
            }
        }

        let joinedText = texts.joined(separator: "\n")
        return SocialPost(
            platform: .qq,
            postID: feedID,
            author: author,
            publishedAtMS: publishedMS,
            kind: kind,
            text: joinedText,
            images: images,
            track: track,
            playlist: playlist,
            album: nil,
            video: video,
            reposted: nil,
            likeCount: likeCount,
            commentCount: commentCount,
            shareCount: 0,
            isLiked: false,
            commentThreadID: feedID,
            canLike: false,
            canComment: false,
            canViewComments: true
        )
    }

    private static func parseComment(_ dict: [String: Any]) -> SocialComment? {
        let cid = (dict["CmId"] as? String) ?? int64Value(dict["CommentId"]).map(String.init) ?? ""
        let content = (dict["Content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty, !content.isEmpty else { return nil }
        let nick = (dict["Nick"] as? String ?? "QQ音乐用户").trimmingCharacters(in: .whitespacesAndNewlines)
        let euin = (dict["EncryptUin"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let timeSec = int64Value(dict["PubTime"]) ?? 0
        return SocialComment(
            platform: .qq,
            commentID: cid,
            author: SocialUser(
                platform: .qq,
                uid: euin.isEmpty ? "anon:\(cid)" : euin,
                nickname: nick,
                avatarURL: SocialFormatting.httpsURL(dict["Avatar"] as? String)
            ),
            content: content,
            publishedAtMS: timeSec > 10_000_000_000 ? timeSec : timeSec * 1000,
            likeCount: intValue(dict["PraiseNum"]) ?? 0,
            replyToAuthor: nil
        )
    }

    static func intValue(_ raw: Any?) -> Int? {
        if let v = raw as? Int { return v }
        if let v = raw as? NSNumber { return v.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    static func int64Value(_ raw: Any?) -> Int64? {
        if let v = raw as? Int64 { return v }
        if let v = raw as? Int { return Int64(v) }
        if let v = raw as? NSNumber { return v.int64Value }
        if let s = raw as? String { return Int64(s) }
        return nil
    }
}
