import CryptoKit
import Foundation

/// KuGou Music social adapter.
/// Uses verified Android MD5 signing for `complexsearch.kugou.com` (authors + playlist creators)
/// and public `mobilecdnbj.kugou.com` endpoints for creator details, songs, albums, MVs, and playlists.
final class KuGouSocialAdapter: SocialPlatformAdapter, @unchecked Sendable {
    let platform: SocialPlatform = .kugou

    private static let appID = "1005"
    private static let clientVer = "20489"
    private static let androidSignSalt = "OIlwieks28dk2k092lksi2UIkp"
    private static let headers: [String: String] = [
        "User-Agent": SocialHTTPClient.androidKuGouUA,
    ]

    static func signAndroid(params: [String: String]) -> String {
        let joined = params.keys.sorted().map { "\($0)=\(params[$0] ?? "")" }.joined()
        let raw = androidSignSalt + joined + androidSignSalt
        return Insecure.MD5.hash(data: Data(raw.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func signedURL(path: String, extra: [String: String]) -> URL? {
        let mid = Insecure.MD5.hash(data: Data("coda-social-kugou".utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        var params: [String: String] = [
            "appid": appID,
            "clientver": clientVer,
            "clienttime": String(Int(Date().timeIntervalSince1970)),
            "mid": mid,
            "uuid": mid,
            "dfid": "-",
        ]
        for (k, v) in extra { params[k] = v }
        params["signature"] = signAndroid(params: params)
        var components = URLComponents(string: "https://complexsearch.kugou.com" + path)
        components?.queryItems = params.keys.sorted().map { URLQueryItem(name: $0, value: params[$0]) }
        return components?.url
    }

    // MARK: - Search Authors & Playlist Creators

    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        let pageSize = max(1, min(limit, 20))
        let page = max(1, (offset / pageSize) + 1)

        async let authorsTask = fetchAuthors(keyword: keyword, page: page, pageSize: pageSize)
        async let creatorsTask = fetchPlaylistCreators(keyword: keyword, page: page, pageSize: pageSize)

        let authors = (try? await authorsTask) ?? []
        let creators = (try? await creatorsTask) ?? []

        var merged: [SocialUser] = []
        var seen = Set<String>()
        for u in authors + creators where seen.insert(u.id).inserted {
            merged.append(u)
        }
        if merged.isEmpty && authors.isEmpty && creators.isEmpty {
            return ([], false)
        }
        return (Array(merged.prefix(pageSize)), authors.count >= pageSize || creators.count >= pageSize)
    }

    private func fetchAuthors(keyword: String, page: Int, pageSize: Int) async throws -> [SocialUser] {
        guard let url = Self.signedURL(path: "/v1/search/author", extra: [
            "keyword": keyword,
            "page": String(page),
            "pagesize": String(pageSize),
            "platform": "AndroidFilter",
        ]) else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: Self.headers, platform: platform)
        let lists = (json["data"] as? [String: Any])?["lists"] as? [[String: Any]] ?? []
        return lists.compactMap(Self.parseAuthor)
    }

    private func fetchPlaylistCreators(keyword: String, page: Int, pageSize: Int) async throws -> [SocialUser] {
        guard let url = Self.signedURL(path: "/v1/search/special", extra: [
            "keyword": keyword,
            "page": String(page),
            "pagesize": String(pageSize),
            "platform": "AndroidFilter",
        ]) else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: Self.headers, platform: platform)
        let lists = (json["data"] as? [String: Any])?["lists"] as? [[String: Any]] ?? []
        var seenSuid = Set<String>()
        var result: [SocialUser] = []
        for item in lists {
            let suid = Self.stringValue(item["suid"])
            let nick = (item["nickname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !suid.isEmpty, suid != "0", !nick.isEmpty else { continue }
            guard seenSuid.insert(suid).inserted else { continue }
            let plName = (item["specialname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let spID = Self.stringValue(item["specialid"])
            result.append(SocialUser(
                platform: .kugou,
                uid: "creator:\(suid)",
                nickname: nick,
                avatarURL: SocialFormatting.httpsURL(item["img"] as? String),
                bio: plName.isEmpty ? "酷狗歌单创作者" : "代表歌单：《\(plName)》",
                followerCount: nil,
                playlistCount: 1,
                verifiedTitle: "歌单创作者",
                entityKind: .creator,
                profileURL: nil,
                extra: spID.isEmpty ? ["searchHint": nick] : ["specialId": spID, "searchHint": nick]
            ))
        }
        return result
    }

    // MARK: - Profile

    func fetchUserProfile(uid: String, forceRefresh: Bool) async throws -> SocialUserProfile {
        if uid.hasPrefix("author:") || uid.allSatisfy(\.isNumber) {
            let singerID = uid.hasPrefix("author:") ? String(uid.dropFirst(7)) : uid
            return try await fetchAuthorProfile(singerID: singerID)
        }
        let rawID = uid.hasPrefix("creator:") ? String(uid.dropFirst(8)) : uid
        return await fetchCreatorProfile(suid: rawID)
    }

    private func fetchAuthorProfile(singerID: String) async throws -> SocialUserProfile {
        guard let infoURL = URL(string: "http://mobilecdnbj.kugou.com/api/v3/singer/info?singerid=\(singerID)") else {
            throw SocialAdapterError.invalidResponse(platform, "音乐人 ID 无效")
        }
        let infoJSON = try await SocialHTTPClient.shared.requestJSON(url: infoURL, platform: platform)
        let data = infoJSON["data"] as? [String: Any] ?? [:]
        let name = (data["singername"] as? String ?? "酷狗音乐人").trimmingCharacters(in: .whitespacesAndNewlines)
        let pic = SocialFormatting.httpsURL((data["imgurl"] as? String)?.replacingOccurrences(of: "{size}", with: "400"))
        let bio = (data["profile"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fans = Self.intValue(data["fanscount"])

        let user = SocialUser(
            platform: .kugou,
            uid: "author:\(singerID)",
            nickname: name,
            avatarURL: pic,
            bio: bio,
            followerCount: fans,
            verifiedTitle: "酷狗音乐人",
            entityKind: .artist,
            profileURL: "https://www.kugou.com/singer/\(singerID).html"
        )

        async let songsTask = (try? fetchAuthorSongs(singerID: singerID)) ?? []
        async let albumsTask = (try? fetchAuthorAlbums(singerID: singerID)) ?? []
        async let mvsTask = (try? fetchAuthorMVs(singerID: singerID)) ?? []
        async let playlistsTask = (try? searchSpecialPlaylists(keyword: name)) ?? []

        let (songs, albums, mvs, playlists) = await (songsTask, albumsTask, mvsTask, playlistsTask)
        var tabs: [SocialProfileTab] = []
        if !songs.isEmpty || !albums.isEmpty || !mvs.isEmpty { tabs.append(.works) }
        if !playlists.isEmpty { tabs.append(.playlists) }

        return SocialUserProfile(
            user: user,
            createdPlaylists: playlists,
            playRankingNotice: "酷狗未开放免登录他人听歌排行",
            sharedTracks: songs,
            sharedAlbums: albums,
            sharedVideos: mvs,
            supportedTabs: tabs.isEmpty ? [.works] : tabs,
            loadedAt: Date()
        )
    }

    private func fetchCreatorProfile(suid: String) async -> SocialUserProfile {
        let user = SocialUser(
            platform: .kugou,
            uid: "creator:\(suid)",
            nickname: "酷狗创作者 #\(suid)",
            bio: "酷狗音乐公开歌单创作者（酷狗未开放他人公开动态与粉丝列表接口）",
            verifiedTitle: "歌单创作者",
            entityKind: .creator
        )
        return SocialUserProfile(
            user: user,
            playRankingNotice: "酷狗暂未开放免登录普通用户听歌排行与动态接口",
            supportedTabs: [.playlists],
            loadedAt: Date()
        )
    }

    private func fetchAuthorSongs(singerID: String) async throws -> [SocialTrackItem] {
        guard let url = URL(string: "http://mobilecdnbj.kugou.com/api/v3/singer/song?singerid=\(singerID)&page=1&pagesize=20&sorttype=2") else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, platform: platform)
        let list = (json["data"] as? [String: Any])?["info"] as? [[String: Any]] ?? []
        return list.compactMap(Self.parseTrack)
    }

    private func fetchAuthorAlbums(singerID: String) async throws -> [SocialAlbumItem] {
        guard let url = URL(string: "http://mobilecdnbj.kugou.com/api/v3/singer/album?singerid=\(singerID)&page=1&pagesize=15") else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, platform: platform)
        let list = (json["data"] as? [String: Any])?["info"] as? [[String: Any]] ?? []
        return list.compactMap { dict in
            let id = Self.stringValue(dict["albumid"])
            let name = (dict["albumname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty else { return nil }
            let img = SocialFormatting.httpsURL((dict["imgurl"] as? String)?.replacingOccurrences(of: "{size}", with: "400"))
            return SocialAlbumItem(
                platform: .kugou, albumID: id, mid: nil, name: name,
                artist: dict["singername"] as? String ?? "",
                coverURL: img,
                publishDate: (dict["publishtime"] as? String).map { String($0.prefix(10)) },
                trackCount: Self.intValue(dict["songcount"])
            )
        }
    }

    private func fetchAuthorMVs(singerID: String) async throws -> [SocialVideoItem] {
        guard let url = URL(string: "http://mobilecdnbj.kugou.com/api/v3/singer/mv?singerid=\(singerID)&page=1&pagesize=12") else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, platform: platform)
        let list = (json["data"] as? [String: Any])?["info"] as? [[String: Any]] ?? []
        return list.compactMap { dict in
            let hash = Self.stringValue(dict["hash"])
            let title = (dict["filename"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !hash.isEmpty, !title.isEmpty else { return nil }
            let img = SocialFormatting.httpsURL((dict["imgurl"] as? String)?.replacingOccurrences(of: "{size}", with: "400"))
            return SocialVideoItem(
                platform: .kugou, videoID: hash, title: title,
                artist: dict["singername"] as? String ?? "",
                coverURL: img,
                durationSeconds: TimeInterval(max(0, Self.intValue(dict["duration"]) ?? 0)),
                playCount: Self.intValue(dict["historyheat"]),
                webURL: nil, isMV: true
            )
        }
    }

    private func searchSpecialPlaylists(keyword: String) async throws -> [SocialPlaylistSummary] {
        guard let url = Self.signedURL(path: "/v1/search/special", extra: [
            "keyword": keyword, "page": "1", "pagesize": "12", "platform": "AndroidFilter",
        ]) else { return [] }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: Self.headers, platform: platform)
        let lists = (json["data"] as? [String: Any])?["lists"] as? [[String: Any]] ?? []
        return lists.compactMap { dict in
            let id = Self.stringValue(dict["specialid"])
            let name = (dict["specialname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return SocialPlaylistSummary(
                platform: .kugou, playlistID: id, name: name,
                coverURL: SocialFormatting.httpsURL(dict["img"] as? String),
                description: (dict["intro"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                trackCount: Self.intValue(dict["song_count"]) ?? 0,
                playCount: Self.intValue(dict["play_count"]),
                creatorName: dict["nickname"] as? String,
                creatorUID: Self.stringValue(dict["suid"]).isEmpty ? nil : "creator:\(Self.stringValue(dict["suid"]))",
                isLikedList: false
            )
        }
    }

    func fetchPlaylistTracks(playlist: SocialPlaylistSummary) async throws -> [SocialTrackItem] {
        var collected: [SocialTrackItem] = []
        var seen = Set<String>()
        let pageSize = 100
        for page in 1...15 {
            guard let url = URL(string: "http://mobilecdnbj.kugou.com/api/v3/special/song?specialid=\(playlist.playlistID)&page=\(page)&pagesize=\(pageSize)&plat=2") else {
                if page == 1 { throw SocialAdapterError.invalidResponse(platform, "歌单 ID 无效") }
                break
            }
            let json = try await SocialHTTPClient.shared.requestJSON(url: url, platform: platform)
            let list = (json["data"] as? [String: Any])?["info"] as? [[String: Any]] ?? []
            if list.isEmpty { break }
            var added = 0
            for item in list.compactMap(Self.parseTrack) where seen.insert(item.trackID).inserted {
                collected.append(item)
                added += 1
            }
            if added == 0 || list.count < pageSize { break }
        }
        return collected
    }

    // MARK: - Parsers

    static func parseAuthor(_ dict: [String: Any]) -> SocialUser? {
        let id = stringValue(dict["AuthorId"])
        let name = (dict["AuthorName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !name.isEmpty else { return nil }
        let songs = intValue(dict["AudioCount"]) ?? 0
        let albums = intValue(dict["AlbumCount"]) ?? 0
        let settled = (intValue(dict["IsSettledAuthor"]) ?? 0) > 0
        return SocialUser(
            platform: .kugou,
            uid: "author:\(id)",
            nickname: name,
            avatarURL: SocialFormatting.httpsURL(dict["Avatar"] as? String),
            bio: "单曲 \(songs) · 专辑 \(albums)",
            followerCount: intValue(dict["FansNum"]),
            verifiedTitle: settled ? "入驻音乐人" : "酷狗歌手",
            entityKind: .artist,
            profileURL: "https://www.kugou.com/singer/\(id).html"
        )
    }

    static func parseTrack(_ dict: [String: Any]) -> SocialTrackItem? {
        let hash = stringValue(dict["hash"])
        let rawName = (dict["filename"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hash.isEmpty, !rawName.isEmpty else { return nil }
        let parts = rawName.components(separatedBy: " - ")
        let artists = parts.count >= 2 ? parts[0] : (dict["singername"] as? String ?? "")
        let title = parts.count >= 2 ? parts.dropFirst().joined(separator: " - ") : rawName
        let id = stringValue(dict["audio_id"]).isEmpty ? hash : stringValue(dict["audio_id"])
        return SocialTrackItem(
            platform: .kugou,
            trackID: id,
            mid: nil,
            hash: hash,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            artists: artists.trimmingCharacters(in: .whitespacesAndNewlines),
            album: (dict["remark"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            albumID: stringValue(dict["album_id"]).isEmpty ? nil : stringValue(dict["album_id"]),
            coverURL: nil,
            durationSeconds: TimeInterval(max(0, intValue(dict["duration"]) ?? 0)),
            fee: intValue(dict["privilege"]) ?? 0,
            mvID: stringValue(dict["mvhash"]).isEmpty ? nil : stringValue(dict["mvhash"])
        )
    }

    private static func stringValue(_ raw: Any?) -> String {
        if let s = raw as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = raw as? NSNumber { return n.stringValue }
        return ""
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let v = raw as? Int { return v }
        if let v = raw as? NSNumber { return v.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }
}
