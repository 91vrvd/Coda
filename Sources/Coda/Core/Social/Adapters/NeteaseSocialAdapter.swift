import Foundation

/// NetEase Cloud Music social adapter.
/// Reuses `NeteasePodcastClient` WeAPI encryption & session when signed in; public endpoints work anonymously.
final class NeteaseSocialAdapter: SocialPlatformAdapter, @unchecked Sendable {
    let platform: SocialPlatform = .netease

    private static let publicHeaders: [String: String] = [
        "Referer": "https://music.163.com/",
        "Origin": "https://music.163.com",
    ]

    /// Verified active public accounts used to populate the real-time recommended square.
    private static let recommendedOfficialUIDs: [String] = ["1", "9003", "32953014"]

    // MARK: - Search Users (type=1002, supports ordinary users anonymously)

    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        guard let url = URL(string: "https://music.163.com/api/cloudsearch/pc") else {
            throw SocialAdapterError.invalidResponse(platform, "URL 无效")
        }
        var headers = Self.publicHeaders
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        let encoded = Self.formEncode([
            "s": keyword,
            "type": "1002",
            "limit": "\(max(1, min(limit, 50)))",
            "offset": "\(max(0, offset))",
        ])
        let json = try await SocialHTTPClient.shared.requestJSON(
            url: url, method: "POST", headers: headers, body: Data(encoded.utf8), platform: platform
        )
        guard Self.intValue(json["code"]) == 200 else {
            throw SocialAdapterError.serverError(platform, Self.intValue(json["code"]) ?? -1, json["msg"] as? String)
        }
        let result = json["result"] as? [String: Any]
        let list = result?["userprofiles"] as? [[String: Any]] ?? []
        let total = Self.intValue(result?["userprofileCount"]) ?? 0
        let users = list.compactMap(Self.parseUser)
        return (users, offset + users.count < total && !users.isEmpty)
    }

    // MARK: - User Profile

    func fetchUserProfile(uid: String, forceRefresh: Bool) async throws -> SocialUserProfile {
        let cleanUID = uid.hasPrefix("artist:") ? String(uid.dropFirst(7)) : uid
        if uid.hasPrefix("artist:") {
            return try await fetchArtistFallbackProfile(artistID: cleanUID)
        }
        guard let detailURL = URL(string: "https://music.163.com/api/v1/user/detail/\(cleanUID)") else {
            throw SocialAdapterError.invalidResponse(platform, "UID 无效")
        }
        let detailJSON = try await SocialHTTPClient.shared.requestJSON(
            url: detailURL, headers: Self.publicHeaders, platform: platform
        )
        guard Self.intValue(detailJSON["code"]) == 200,
              let profileDict = detailJSON["profile"] as? [String: Any],
              var user = Self.parseUser(profileDict) else {
            throw SocialAdapterError.serverError(platform, Self.intValue(detailJSON["code"]) ?? -1, detailJSON["message"] as? String ?? "用户不存在或已注销")
        }
        user.level = Self.intValue(detailJSON["level"])
        user.listenSongsCount = Self.intValue(detailJSON["listenSongs"])
        user.profileURL = "https://music.163.com/#/user/home?id=\(user.uid)"

        // Parallel fetch: playlists + play records (all & week)
        async let playlistsTask = (try? fetchPlaylists(uid: cleanUID)) ?? (nil, [], [])
        async let rankAllTask = try? fetchPlayRecords(uid: cleanUID, week: false)
        async let rankWeekTask = try? fetchPlayRecords(uid: cleanUID, week: true)

        let (likedList, created, collected) = await playlistsTask
        let rankAllResult = await rankAllTask
        let rankWeekResult = await rankWeekTask

        let rankAll = rankAllResult ?? []
        let rankWeek = rankWeekResult ?? []
        let rankNotice: String? = (rankAll.isEmpty && rankWeek.isEmpty) ? "该用户已隐藏听歌排行或暂无公开听歌记录" : nil

        // Load preview liked songs when liked playlist is public
        var likedSongs: [SocialTrackItem] = []
        var likedNotice: String?
        if let likedList {
            if let tracks = try? await fetchPlaylistTracks(playlist: likedList, maxTracks: 50) {
                likedSongs = tracks
                if likedSongs.isEmpty { likedNotice = "该用户喜欢的音乐列表为空或未公开" }
            } else {
                likedNotice = "该用户喜欢的音乐暂不可访问"
            }
        } else {
            likedNotice = "该用户未公开喜欢的音乐"
        }

        var tabs: [SocialProfileTab] = [.dynamics, .playlists, .listening, .follows]
        if await currentSession() != nil {
            tabs.append(.fans)
        }
        return SocialUserProfile(
            user: user,
            likedPlaylist: likedList,
            createdPlaylists: created,
            collectedPlaylists: collected,
            likedSongs: likedSongs,
            likedSongsPrivacyNotice: likedNotice,
            playRankingAll: rankAll,
            playRankingWeek: rankWeek,
            playRankingNotice: rankNotice,
            listeningSummaryText: user.listenSongsCount.map { "累计听歌 \($0) 首" },
            sharedTracks: [],
            sharedAlbums: [],
            sharedVideos: [],
            supportedTabs: tabs,
            loadedAt: Date()
        )
    }

    private func fetchArtistFallbackProfile(artistID: String) async throws -> SocialUserProfile {
        guard let url = URL(string: "https://music.163.com/api/v1/artist/\(artistID)") else {
            throw SocialAdapterError.invalidResponse(platform, "歌手 ID 无效")
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: Self.publicHeaders, platform: platform)
        let artist = json["artist"] as? [String: Any] ?? [:]
        let name = artist["name"] as? String ?? "网易云歌手"
        let pic = SocialFormatting.httpsURL(artist["picUrl"] as? String ?? artist["img1v1Url"] as? String)
        let brief = (artist["briefDesc"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let accountID = Self.intValue(artist["accountId"]).map(String.init)
        if let accountID, accountID != "0" {
            return try await fetchUserProfile(uid: accountID, forceRefresh: false)
        }
        let user = SocialUser(
            platform: .netease, uid: "artist:\(artistID)", nickname: name, avatarURL: pic, bio: brief,
            verifiedTitle: "网易云歌手", entityKind: .artist,
            profileURL: "https://music.163.com/#/artist?id=\(artistID)"
        )
        let hotSongs = (json["hotSongs"] as? [[String: Any]] ?? []).compactMap(Self.parseTrack)
        return SocialUserProfile(user: user, sharedTracks: hotSongs, supportedTabs: [.works], loadedAt: Date())
    }

    private func fetchPlaylists(uid: String) async throws -> (liked: SocialPlaylistSummary?, created: [SocialPlaylistSummary], collected: [SocialPlaylistSummary]) {
        var headers = Self.publicHeaders
        if let session = await currentSession() {
            headers["Cookie"] = Self.cookieHeader(session)
        }
        var liked: SocialPlaylistSummary?
        var created: [SocialPlaylistSummary] = []
        var collected: [SocialPlaylistSummary] = []
        var seenIDs = Set<String>()
        let pageSize = 100
        var offset = 0
        for _ in 0..<10 {
            guard let url = URL(string: "https://music.163.com/api/user/playlist?uid=\(uid)&limit=\(pageSize)&offset=\(offset)") else {
                break
            }
            let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: headers, platform: platform)
            guard Self.intValue(json["code"]) == 200 else { break }
            let list = json["playlist"] as? [[String: Any]] ?? []
            if list.isEmpty { break }
            var added = 0
            for dict in list {
                guard let pl = Self.parsePlaylist(dict), seenIDs.insert(pl.playlistID).inserted else { continue }
                added += 1
                let creatorID = (dict["creator"] as? [String: Any]).flatMap { Self.int64Value($0["userId"]).map(String.init) } ?? ""
                let isMine = creatorID == uid
                if pl.isLikedList && isMine && liked == nil {
                    liked = pl
                } else if isMine {
                    created.append(pl)
                } else {
                    collected.append(pl)
                }
            }
            let more = (json["more"] as? Bool) ?? (list.count >= pageSize)
            if !more || added == 0 { break }
            offset += list.count
        }
        return (liked, created, collected)
    }

    private func fetchPlayRecords(uid: String, week: Bool) async throws -> [SocialRankTrack] {
        let type = week ? 1 : 0
        guard let url = URL(string: "https://music.163.com/api/v1/play/record?uid=\(uid)&type=\(type)") else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: Self.publicHeaders, platform: platform)
        guard Self.intValue(json["code"]) == 200 else { return [] }
        let key = week ? "weekData" : "allData"
        let rows = json[key] as? [[String: Any]] ?? []
        return rows.enumerated().compactMap { idx, row in
            guard let songDict = row["song"] as? [String: Any],
                  let track = Self.parseTrack(songDict) else { return nil }
            return SocialRankTrack(
                rank: idx + 1,
                track: track,
                score: Self.intValue(row["score"]),
                playCount: Self.intValue(row["playCount"])
            )
        }
    }

    // MARK: - Playlist Tracks (hydrates full `trackIds` via `/api/v3/song/detail`)

    static func extractTrackIDs(from playlistDict: [String: Any]) -> [Int64] {
        var ids: [Int64] = []
        var seen = Set<Int64>()
        if let rawIDs = playlistDict["trackIds"] as? [[String: Any]] {
            for item in rawIDs {
                if let id = int64Value(item["id"]), id > 0, seen.insert(id).inserted {
                    ids.append(id)
                }
            }
        }
        if ids.isEmpty, let tracks = playlistDict["tracks"] as? [[String: Any]] {
            for item in tracks {
                if let id = int64Value(item["id"]), id > 0, seen.insert(id).inserted {
                    ids.append(id)
                }
            }
        }
        return ids
    }

    static func mergeOrderedTracks(
        trackIDs: [Int64],
        hydrated: [Int64: SocialTrackItem],
        fallback: [SocialTrackItem]
    ) -> [SocialTrackItem] {
        if !trackIDs.isEmpty {
            var ordered: [SocialTrackItem] = []
            var seen = Set<String>()
            for id in trackIDs {
                if let track = hydrated[id], seen.insert(track.trackID).inserted {
                    ordered.append(track)
                }
            }
            if !ordered.isEmpty { return ordered }
        }
        var deduped: [SocialTrackItem] = []
        var seen = Set<String>()
        for track in fallback where seen.insert(track.trackID).inserted {
            deduped.append(track)
        }
        return deduped
    }

    func fetchPlaylistTracks(playlist: SocialPlaylistSummary) async throws -> [SocialTrackItem] {
        try await fetchPlaylistTracks(playlist: playlist, maxTracks: nil)
    }

    func fetchPlaylistTracks(playlist: SocialPlaylistSummary, maxTracks: Int?) async throws -> [SocialTrackItem] {
        guard let url = URL(string: "https://music.163.com/api/v6/playlist/detail") else {
            throw SocialAdapterError.invalidResponse(platform, "URL 无效")
        }
        var headers = Self.publicHeaders
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        if let session = await currentSession() {
            headers["Cookie"] = Self.cookieHeader(session)
        }
        let body = Self.formEncode(["id": playlist.playlistID, "n": "1000", "s": "0"])
        let json = try await SocialHTTPClient.shared.requestJSON(
            url: url, method: "POST", headers: headers, body: Data(body.utf8), platform: platform
        )
        guard Self.intValue(json["code"]) == 200 else {
            throw SocialAdapterError.serverError(platform, Self.intValue(json["code"]) ?? -1, json["message"] as? String)
        }
        let pl = json["playlist"] as? [String: Any] ?? [:]
        let initialTracks = (pl["tracks"] as? [[String: Any]] ?? []).compactMap(Self.parseTrack)
        var hydrated: [Int64: SocialTrackItem] = [:]
        for item in initialTracks {
            if let numericID = Int64(item.trackID) {
                hydrated[numericID] = item
            }
        }
        let cap = min(maxTracks ?? 2000, 2000)
        let targetIDs = Array(Self.extractTrackIDs(from: pl).prefix(cap))
        let missingIDs = targetIDs.filter { hydrated[$0] == nil }

        // Anonymous/ordinary user playlists only inline the first 6-10 tracks in `playlist.tracks`;
        // hydrate the remaining `trackIds` in batches of 400 via `/api/v3/song/detail`.
        if !missingIDs.isEmpty, let detailURL = URL(string: "https://music.163.com/api/v3/song/detail") {
            let chunkSize = 400
            for start in stride(from: 0, to: missingIDs.count, by: chunkSize) {
                let end = min(start + chunkSize, missingIDs.count)
                let slice = missingIDs[start..<end]
                let cArray = slice.map { ["id": $0] }
                guard let cData = try? JSONSerialization.data(withJSONObject: cArray),
                      let cString = String(data: cData, encoding: .utf8) else { continue }
                let detailBody = Self.formEncode(["c": cString])
                if let detailJSON = try? await SocialHTTPClient.shared.requestJSON(
                    url: detailURL, method: "POST", headers: headers, body: Data(detailBody.utf8), platform: platform
                ), Self.intValue(detailJSON["code"]) == 200 {
                    let songs = (detailJSON["songs"] as? [[String: Any]] ?? []).compactMap(Self.parseTrack)
                    for song in songs {
                        if let numericID = Int64(song.trackID) {
                            hydrated[numericID] = song
                        }
                    }
                }
            }
        }

        let merged = Self.mergeOrderedTracks(trackIDs: targetIDs, hydrated: hydrated, fallback: initialTracks)
        return maxTracks.map { Array(merged.prefix($0)) } ?? merged
    }

    // MARK: - Dynamics / Events

    func fetchUserPosts(uid: String, cursor: String?, limit: Int) async throws -> (posts: [SocialPost], nextCursor: String?, hasMore: Bool) {
        let timeParam = (cursor?.isEmpty == false) ? cursor! : "-1"
        guard let url = URL(string: "https://music.163.com/api/event/get/\(uid)?limit=\(max(1, min(limit, 30)))&time=\(timeParam)") else {
            throw SocialAdapterError.invalidResponse(platform, "URL 无效")
        }
        var headers = Self.publicHeaders
        if let session = await currentSession() {
            headers["Cookie"] = Self.cookieHeader(session)
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: headers, platform: platform)
        guard Self.intValue(json["code"]) == 200 else {
            throw SocialAdapterError.serverError(platform, Self.intValue(json["code"]) ?? -1, json["message"] as? String)
        }
        let events = json["events"] as? [[String: Any]] ?? []
        let posts = events.compactMap { Self.parseEvent($0, depth: 0) }
        let lasttime = Self.int64Value(json["lasttime"])
        let more = (json["more"] as? Bool) ?? false
        return (posts, lasttime.map(String.init), more && !posts.isEmpty)
    }

    func fetchRecommendedPosts(limit: Int) async throws -> [SocialPost] {
        var collected: [SocialPost] = []
        var seen = Set<String>()

        // If user is signed in to NetEase, include their real personal following event timeline first
        if let session = await currentSession(),
           let timeline = try? await postWeapi(path: "/v1/event/get", payload: ["pagesize": 15, "lasttime": -1], session: session) {
            let events = timeline["event"] as? [[String: Any]] ?? []
            for ev in events {
                if let post = Self.parseEvent(ev, depth: 0), seen.insert(post.id).inserted {
                    collected.append(post)
                }
            }
        }

        // Complement with live public events from verified active NetEase official/music accounts
        let perAccount = max(4, limit / max(1, Self.recommendedOfficialUIDs.count))
        await withTaskGroup(of: [SocialPost].self) { group in
            for uid in Self.recommendedOfficialUIDs {
                group.addTask {
                    (try? await self.fetchUserPosts(uid: uid, cursor: nil, limit: perAccount).posts) ?? []
                }
            }
            for await posts in group {
                for post in posts where seen.insert(post.id).inserted {
                    collected.append(post)
                }
            }
        }
        collected.sort { $0.publishedAtMS > $1.publishedAtMS }
        return Array(collected.prefix(limit))
    }

    // MARK: - Follows & Fans

    func fetchFollows(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        guard let url = URL(string: "https://music.163.com/api/user/getfollows/\(uid)?limit=\(max(1, min(limit, 50)))&offset=\(max(0, offset))") else {
            throw SocialAdapterError.invalidResponse(platform, "URL 无效")
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: Self.publicHeaders, platform: platform)
        guard Self.intValue(json["code"]) == 200 else {
            throw SocialAdapterError.serverError(platform, Self.intValue(json["code"]) ?? -1, json["message"] as? String)
        }
        let users = (json["follow"] as? [[String: Any]] ?? []).compactMap(Self.parseUser)
        let more = (json["more"] as? Bool) ?? (users.count >= limit)
        return (users, more)
    }

    func fetchFans(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        guard let session = await currentSession() else {
            throw SocialAdapterError.requiresLogin(.netease, "网易云粉丝列表接口需登录账号后查看")
        }
        let json = try await postWeapi(
            path: "/user/getfolloweds/\(uid)",
            payload: ["userId": uid, "limit": max(1, min(limit, 50)), "offset": max(0, offset), "getcounts": true],
            session: session
        )
        let users = (json["followeds"] as? [[String: Any]] ?? []).compactMap(Self.parseUser)
        let more = (json["more"] as? Bool) ?? (users.count >= limit)
        return (users, more)
    }

    func importMyFollows(limit: Int) async throws -> [SocialUser] {
        guard let session = await currentSession(), let uid = session.userID, !uid.isEmpty else {
            throw SocialAdapterError.requiresLogin(.netease, "请先在 Coda 内登录网易云音乐账号")
        }
        return try await fetchFollows(uid: uid, limit: limit, offset: 0).users
    }

    // MARK: - Comments & Authorized Interactions

    func fetchComments(post: SocialPost, limit: Int, offset: Int) async throws -> SocialCommentsPage {
        guard let threadID = post.commentThreadID, !threadID.isEmpty,
              let encoded = threadID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://music.163.com/api/v1/resource/comments/\(encoded)?limit=\(max(1, min(limit, 50)))&offset=\(max(0, offset))") else {
            throw SocialAdapterError.unsupported(.netease, "该动态暂无公开评论通道")
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: Self.publicHeaders, platform: platform)
        guard Self.intValue(json["code"]) == 200 else {
            throw SocialAdapterError.serverError(platform, Self.intValue(json["code"]) ?? -1, json["message"] as? String)
        }
        let list = json["comments"] as? [[String: Any]] ?? []
        let total = Self.intValue(json["total"]) ?? list.count
        let more = (json["more"] as? Bool) ?? (offset + list.count < total)
        let comments = list.compactMap(Self.parseComment)
        return SocialCommentsPage(comments: comments, total: total, hasMore: more)
    }

    func toggleLike(post: SocialPost, like: Bool) async throws {
        guard let session = await currentSession() else {
            throw SocialAdapterError.requiresLogin(.netease, "请先登录网易云音乐账号后再点赞")
        }
        guard let threadID = post.commentThreadID, !threadID.isEmpty else {
            throw SocialAdapterError.unsupported(.netease, "该动态不支持点赞")
        }
        let path = like ? "/resource/like" : "/resource/unlike"
        _ = try await postWeapi(path: path, payload: ["threadId": threadID], session: session)
    }

    func sendComment(post: SocialPost, content: String) async throws -> SocialComment? {
        guard let session = await currentSession() else {
            throw SocialAdapterError.requiresLogin(.netease, "请先登录网易云音乐账号后再发表评论")
        }
        guard let threadID = post.commentThreadID, !threadID.isEmpty else {
            throw SocialAdapterError.unsupported(.netease, "该动态不支持评论")
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let json = try await postWeapi(
            path: "/resource/comments/add",
            payload: ["threadId": threadID, "content": trimmed],
            session: session
        )
        if let commentDict = json["comment"] as? [String: Any] {
            return Self.parseComment(commentDict)
        }
        return nil
    }

    func setPlatformFollow(uid: String, follow: Bool) async throws {
        guard let session = await currentSession() else {
            throw SocialAdapterError.requiresLogin(.netease, "请先登录网易云音乐账号以同步关注")
        }
        let cleanUID = uid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanUID.allSatisfy(\.isNumber), !cleanUID.isEmpty else {
            throw SocialAdapterError.unsupported(.netease, "仅支持同步普通网易云数字 UID 用户")
        }
        let path = follow ? "/user/follow/\(cleanUID)" : "/user/delfollow/\(cleanUID)"
        _ = try await postWeapi(path: path, payload: [:], session: session)
    }

    // MARK: - WeAPI Helper (reuses NeteasePodcastClient encryption)

    private func currentSession() async -> NeteasePodcastClient.Session? {
        await MainActor.run { NeteasePodcastClient.currentSession() }
    }

    private func postWeapi(path: String, payload: [String: Any], session: NeteasePodcastClient.Session) async throws -> [String: Any] {
        var bodyMap = payload
        bodyMap["csrf_token"] = session.csrf
        let data = try JSONSerialization.data(withJSONObject: bodyMap, options: [])
        guard let text = String(data: data, encoding: .utf8),
              let form = NeteasePodcastClient.encryptWeapiForm(jsonText: text) else {
            throw SocialAdapterError.invalidResponse(platform, "请求加密失败")
        }
        var urlStr = "https://music.163.com/weapi" + path
        if !session.csrf.isEmpty {
            urlStr += (urlStr.contains("?") ? "&" : "?") + "csrf_token=" + Self.rfc3986(session.csrf)
        }
        guard let url = URL(string: urlStr) else {
            throw SocialAdapterError.invalidResponse(platform, "URL 无效")
        }
        var headers = Self.publicHeaders
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        headers["Cookie"] = Self.cookieHeader(session)
        let encoded = "params=\(Self.rfc3986(form.params))&encSecKey=\(Self.rfc3986(form.encSecKey))"
        let json = try await SocialHTTPClient.shared.requestJSON(
            url: url, method: "POST", headers: headers, body: Data(encoded.utf8), platform: platform
        )
        let code = Self.intValue(json["code"]) ?? 200
        if code == 301 || code == 20001 {
            throw SocialAdapterError.requiresLogin(.netease, "网易云登录已失效，请重新登录")
        }
        if code != 200 {
            throw SocialAdapterError.serverError(platform, code, json["msg"] as? String ?? json["message"] as? String)
        }
        return json
    }

    private static func cookieHeader(_ session: NeteasePodcastClient.Session) -> String {
        var parts = ["MUSIC_U=\(session.musicU)", "os=pc", "appver=3.1.17"]
        if !session.csrf.isEmpty { parts.append("__csrf=\(session.csrf)") }
        return parts.joined(separator: "; ")
    }

    // MARK: - JSON Parsers

    static func parseUser(_ dict: [String: Any]) -> SocialUser? {
        guard let uidNum = int64Value(dict["userId"]), uidNum > 0 else { return nil }
        let uid = String(uidNum)
        let nickname = (dict["nickname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nickname.isEmpty else { return nil }
        let avatar = SocialFormatting.httpsURL(dict["avatarUrl"] as? String)
        let bg = SocialFormatting.httpsURL(dict["backgroundUrl"] as? String)
        let bio = (dict["signature"] as? String ?? dict["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let authStatus = intValue(dict["authStatus"]) ?? 0
        let userType = intValue(dict["userType"]) ?? 0
        let verified = (dict["detailDescription"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (authStatus > 0 ? "网易云认证音乐人" : nil)
        let kind: SocialEntityKind = (authStatus > 0 || userType == 4) ? .artist : (userType > 0 ? .creator : .user)
        return SocialUser(
            platform: .netease,
            uid: uid,
            nickname: nickname,
            avatarURL: avatar,
            backgroundURL: bg,
            bio: bio,
            followerCount: intValue(dict["followeds"]),
            followingCount: intValue(dict["follows"]),
            playlistCount: intValue(dict["playlistCount"]),
            eventCount: intValue(dict["eventCount"]),
            listenSongsCount: nil,
            level: nil,
            verifiedTitle: verified,
            entityKind: kind,
            profileURL: "https://music.163.com/#/user/home?id=\(uid)"
        )
    }

    static func parsePlaylist(_ dict: [String: Any]) -> SocialPlaylistSummary? {
        guard let idNum = int64Value(dict["id"]), idNum > 0 else { return nil }
        let name = (dict["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let creator = dict["creator"] as? [String: Any]
        let creatorUID = creator.flatMap { int64Value($0["userId"]).map(String.init) }
        let creatorName = creator?["nickname"] as? String
        let specialType = intValue(dict["specialType"]) ?? 0
        return SocialPlaylistSummary(
            platform: .netease,
            playlistID: String(idNum),
            name: name,
            coverURL: SocialFormatting.httpsURL(dict["coverImgUrl"] as? String ?? dict["picUrl"] as? String),
            description: (dict["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            trackCount: intValue(dict["trackCount"]) ?? 0,
            playCount: intValue(dict["playCount"]),
            creatorName: creatorName,
            creatorUID: creatorUID,
            isLikedList: specialType == 5
        )
    }

    static func parseTrack(_ dict: [String: Any]) -> SocialTrackItem? {
        guard let idNum = int64Value(dict["id"]), idNum > 0 else { return nil }
        let title = (dict["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artistsArr = (dict["ar"] as? [[String: Any]]) ?? (dict["artists"] as? [[String: Any]]) ?? []
        let artists = artistsArr.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }.joined(separator: " / ")
        let albumDict = (dict["al"] as? [String: Any]) ?? (dict["album"] as? [String: Any])
        let album = albumDict?["name"] as? String ?? ""
        let albumID = albumDict.flatMap { int64Value($0["id"]).map(String.init) }
        let cover = SocialFormatting.httpsURL(albumDict?["picUrl"] as? String ?? dict["picUrl"] as? String)
        let durMS = intValue(dict["dt"]) ?? intValue(dict["duration"]) ?? 0
        let mvID = int64Value(dict["mv"] ?? dict["mvid"]).flatMap { $0 > 0 ? String($0) : nil }
        return SocialTrackItem(
            platform: .netease,
            trackID: String(idNum),
            mid: nil,
            hash: nil,
            title: title,
            artists: artists,
            album: album,
            albumID: albumID,
            coverURL: cover,
            durationSeconds: TimeInterval(max(0, durMS)) / 1000.0,
            fee: intValue(dict["fee"]) ?? 0,
            mvID: mvID
        )
    }

    static func parseAlbum(_ dict: [String: Any]) -> SocialAlbumItem? {
        guard let idNum = int64Value(dict["id"]), idNum > 0 else { return nil }
        let name = (dict["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let artistName = (dict["artist"] as? [String: Any])?["name"] as? String
            ?? ((dict["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: " / ") ?? "")
        return SocialAlbumItem(
            platform: .netease,
            albumID: String(idNum),
            mid: nil,
            name: name,
            artist: artistName,
            coverURL: SocialFormatting.httpsURL(dict["picUrl"] as? String ?? dict["blurPicUrl"] as? String),
            publishDate: nil,
            trackCount: intValue(dict["size"])
        )
    }

    static func parseVideo(_ dict: [String: Any], isMV: Bool) -> SocialVideoItem? {
        let vid = (dict["vid"] as? String) ?? int64Value(dict["id"]).map(String.init) ?? ""
        guard !vid.isEmpty else { return nil }
        let title = (dict["title"] as? String ?? dict["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artist = (dict["artistName"] as? String)
            ?? ((dict["creator"] as? [String: Any])?["nickname"] as? String)
            ?? ((dict["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: " / ") ?? "")
        let durMS = intValue(dict["durationms"] ?? dict["duration"]) ?? 0
        return SocialVideoItem(
            platform: .netease,
            videoID: vid,
            title: title,
            artist: artist,
            coverURL: SocialFormatting.httpsURL(dict["coverUrl"] as? String ?? dict["cover"] as? String ?? dict["imgurl"] as? String),
            durationSeconds: TimeInterval(max(0, durMS)) / 1000.0,
            playCount: intValue(dict["playTime"] ?? dict["playCount"]),
            webURL: isMV ? "https://music.163.com/#/mv?id=\(vid)" : nil,
            isMV: isMV
        )
    }

    static func parseEvent(_ dict: [String: Any], depth: Int) -> SocialPost? {
        guard let eventID = int64Value(dict["id"]), eventID > 0 else { return nil }
        guard let userDict = dict["user"] as? [String: Any],
              let author = parseUser(userDict) else { return nil }

        let eventType = intValue(dict["type"]) ?? 35
        let timeMS = int64Value(dict["eventTime"]) ?? int64Value(dict["showTime"]) ?? 0
        let picsRaw = dict["pics"] as? [[String: Any]] ?? []
        let images = picsRaw.compactMap { SocialFormatting.httpsURL($0["originUrl"] as? String ?? $0["pcSquareUrl"] as? String ?? $0["squareUrl"] as? String) }

        var payload: [String: Any] = [:]
        if let jsonStr = dict["json"] as? String, let data = jsonStr.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            payload = parsed
        }
        var text = (payload["msg"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var track: SocialTrackItem?
        var playlist: SocialPlaylistSummary?
        var album: SocialAlbumItem?
        var video: SocialVideoItem?
        var reposted: SocialRepostPayload?
        var kind: SocialPostKind = .text

        if let songDict = payload["song"] as? [String: Any] {
            track = parseTrack(songDict)
            kind = .song
        } else if let plDict = payload["playlist"] as? [String: Any] {
            playlist = parsePlaylist(plDict)
            kind = .playlist
        } else if let alDict = payload["album"] as? [String: Any] {
            album = parseAlbum(alDict)
            kind = .album
        } else if let mvDict = payload["mv"] as? [String: Any] {
            video = parseVideo(mvDict, isMV: true)
            kind = .mv
        } else if let vidDict = payload["video"] as? [String: Any] {
            video = parseVideo(vidDict, isMV: false)
            kind = .video
        } else if eventType == 22, depth == 0, let nested = payload["event"] as? [String: Any],
                  let orig = parseEvent(nested, depth: 1) {
            kind = .repost
            reposted = SocialRepostPayload(
                platform: orig.platform,
                postID: orig.postID,
                author: orig.author,
                text: orig.text,
                images: orig.images,
                track: orig.track,
                playlist: orig.playlist,
                album: orig.album,
                video: orig.video,
                publishedAtMS: orig.publishedAtMS
            )
        } else if let resDict = payload["resource"] as? [String: Any] {
            kind = .resource
            if text.isEmpty, let title = resDict["title"] as? String {
                text = title
            }
            if let sub = resDict["subTitle"] as? String, !sub.isEmpty, !text.contains(sub) {
                text = text.isEmpty ? sub : "\(text)\n\(sub)"
            }
        }

        let info = dict["info"] as? [String: Any]
        let threadID = info?["threadId"] as? String
        return SocialPost(
            platform: .netease,
            postID: String(eventID),
            author: author,
            publishedAtMS: timeMS,
            kind: kind,
            text: text,
            images: images,
            track: track,
            playlist: playlist,
            album: album,
            video: video,
            reposted: reposted,
            likeCount: intValue(info?["likedCount"]) ?? 0,
            commentCount: intValue(info?["commentCount"]) ?? 0,
            shareCount: intValue(info?["shareCount"]) ?? 0,
            isLiked: (info?["liked"] as? Bool) ?? false,
            commentThreadID: threadID,
            canLike: threadID != nil,
            canComment: threadID != nil,
            canViewComments: threadID != nil
        )
    }

    static func parseComment(_ dict: [String: Any]) -> SocialComment? {
        guard let cid = int64Value(dict["commentId"]),
              let userDict = dict["user"] as? [String: Any],
              let author = parseUser(userDict) else { return nil }
        let content = (dict["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return nil }
        let beReplied = (dict["beReplied"] as? [[String: Any]])?.first
        let replyTo = (beReplied?["user"] as? [String: Any])?["nickname"] as? String
        return SocialComment(
            platform: .netease,
            commentID: String(cid),
            author: author,
            content: content,
            publishedAtMS: int64Value(dict["time"]) ?? 0,
            likeCount: intValue(dict["likedCount"]) ?? 0,
            replyToAuthor: replyTo
        )
    }

    private static func formEncode(_ map: [String: String]) -> String {
        map.map { "\(rfc3986($0.key))=\(rfc3986($0.value))" }.joined(separator: "&")
    }

    private static func rfc3986(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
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
