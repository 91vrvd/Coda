import Foundation

// MARK: - KuWo Music Adapter (Artists & Playlist Creators)

final class KuWoSocialAdapter: SocialPlatformAdapter, @unchecked Sendable {
    let platform: SocialPlatform = .kuwo

    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let pageSize = max(1, min(limit, 20))
        let page = max(0, offset / pageSize)

        async let artistsTask = fetchArtists(encoded: encoded, page: page, pageSize: pageSize)
        async let playlistsTask = fetchPlaylistCreators(encoded: encoded, page: page, pageSize: pageSize)

        let artists = (try? await artistsTask) ?? []
        let creators = (try? await playlistsTask) ?? []
        var merged: [SocialUser] = []
        var seen = Set<String>()
        for u in artists + creators where seen.insert(u.id).inserted {
            merged.append(u)
        }
        return (Array(merged.prefix(pageSize)), artists.count >= pageSize || creators.count >= pageSize)
    }

    private func fetchArtists(encoded: String, page: Int, pageSize: Int) async throws -> [SocialUser] {
        guard let url = URL(string: "https://search.kuwo.cn/r.s?client=kt&all=\(encoded)&pn=\(page)&rn=\(pageSize)&ft=artist&rformat=json&encoding=utf8") else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, platform: platform)
        let list = json["abslist"] as? [[String: Any]] ?? []
        let basePic = (json["BASEPICPATH"] as? String) ?? "https://img1.kuwo.cn/star/starheads/"
        return list.compactMap { dict in
            let id = (dict["ARTISTID"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = SocialFormatting.stripHTMLTags(dict["ARTIST"] as? String)
            guard !id.isEmpty, !name.isEmpty else { return nil }
            let picPart = (dict["hts_PICPATH"] as? String) ?? (dict["PICPATH"] as? String) ?? ""
            let pic = picPart.isEmpty ? nil : SocialFormatting.httpsURL(picPart.hasPrefix("http") ? picPart : basePic + picPart)
            let songs = (dict["SONGNUM"] as? String) ?? ""
            return SocialUser(
                platform: .kuwo,
                uid: "artist:\(id)",
                nickname: name,
                avatarURL: pic,
                bio: songs.isEmpty ? "酷我音乐人" : "歌曲 \(songs) 首",
                verifiedTitle: "酷我音乐人",
                entityKind: .artist,
                profileURL: "https://www.kuwo.cn/singer_detail/\(id)"
            )
        }
    }

    private func fetchPlaylistCreators(encoded: String, page: Int, pageSize: Int) async throws -> [SocialUser] {
        guard let url = URL(string: "https://search.kuwo.cn/r.s?client=kt&all=\(encoded)&pn=\(page)&rn=\(pageSize)&ft=playlist&rformat=json&encoding=utf8") else {
            return []
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, platform: platform)
        let list = json["abslist"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        return list.compactMap { dict in
            let plID = (dict["playlistid"] as? String ?? dict["DC_TARGETID"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = SocialFormatting.stripHTMLTags(dict["name"] as? String)
            let nick = SocialFormatting.stripHTMLTags(dict["nickname"] as? String)
            let key = nick.isEmpty ? plID : nick
            guard !plID.isEmpty, !key.isEmpty, seen.insert(key).inserted else { return nil }
            return SocialUser(
                platform: .kuwo,
                uid: "pl:\(plID)",
                nickname: nick.isEmpty ? name : nick,
                avatarURL: SocialFormatting.httpsURL(dict["hts_pic"] as? String ?? dict["pic"] as? String),
                bio: name.isEmpty ? "酷我歌单创作者" : "歌单：《\(name)》",
                verifiedTitle: "歌单创作者",
                entityKind: .creator,
                profileURL: "https://www.kuwo.cn/playlist_detail/\(plID)",
                extra: ["playlistId": plID, "playlistName": name]
            )
        }
    }

    func fetchUserProfile(uid: String, forceRefresh: Bool) async throws -> SocialUserProfile {
        if uid.hasPrefix("pl:") {
            let plID = String(uid.dropFirst(3))
            let pl = SocialPlaylistSummary(platform: .kuwo, playlistID: plID, name: "酷我公开歌单", description: "", trackCount: 0, isLikedList: false)
            let tracks = (try? await fetchPlaylistTracks(playlist: pl)) ?? []
            let user = SocialUser(
                platform: .kuwo, uid: uid, nickname: "酷我歌单创作者",
                bio: "酷我音乐未开放普通用户主页与动态接口，已展示关联公开歌单。",
                verifiedTitle: "歌单创作者", entityKind: .creator,
                profileURL: "https://www.kuwo.cn/playlist_detail/\(plID)"
            )
            return SocialUserProfile(user: user, createdPlaylists: [pl], sharedTracks: tracks, supportedTabs: [.playlists, .works], loadedAt: Date())
        }
        let artistID = uid.hasPrefix("artist:") ? String(uid.dropFirst(7)) : uid
        let user = SocialUser(
            platform: .kuwo, uid: "artist:\(artistID)", nickname: "酷我音乐人 #\(artistID)",
            bio: "酷我音乐暂未开放公开动态与关注/粉丝列表接口。",
            verifiedTitle: "酷我音乐人", entityKind: .artist,
            profileURL: "https://www.kuwo.cn/singer_detail/\(artistID)"
        )
        return SocialUserProfile(user: user, playRankingNotice: "酷我音乐暂未开放他人听歌排行", supportedTabs: [.works], loadedAt: Date())
    }

    func fetchPlaylistTracks(playlist: SocialPlaylistSummary) async throws -> [SocialTrackItem] {
        var collected: [SocialTrackItem] = []
        var seen = Set<String>()
        let pageSize = 100
        for pageIndex in 0..<15 {
            guard let url = URL(string: "https://nplserver.kuwo.cn/pl.svc?op=getlistinfo&pid=\(playlist.playlistID)&pn=\(pageIndex)&rn=\(pageSize)&encode=utf8&keyset=pl2012&identity=kuwo&pcmp4=1&vipver=MUSIC_9.0.5.0_W1&newver=1") else {
                if pageIndex == 0 { throw SocialAdapterError.invalidResponse(platform, "歌单 ID 无效") }
                break
            }
            let json = try await SocialHTTPClient.shared.requestJSON(url: url, platform: platform)
            let list = json["musiclist"] as? [[String: Any]] ?? []
            if list.isEmpty { break }
            var added = 0
            for dict in list {
                let rid = (dict["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let name = SocialFormatting.stripHTMLTags(dict["name"] as? String)
                guard !rid.isEmpty, !name.isEmpty, seen.insert(rid).inserted else { continue }
                let dur = Int(dict["duration"] as? String ?? "0") ?? 0
                collected.append(SocialTrackItem(
                    platform: .kuwo, trackID: rid, mid: nil, hash: nil, title: name,
                    artists: SocialFormatting.stripHTMLTags(dict["artist"] as? String),
                    album: SocialFormatting.stripHTMLTags(dict["album"] as? String),
                    albumID: dict["albumid"] as? String,
                    coverURL: nil,
                    durationSeconds: TimeInterval(max(0, dur)),
                    fee: 0, mvID: nil
                ))
                added += 1
            }
            if added == 0 || list.count < pageSize { break }
        }
        return collected
    }
}

// MARK: - Migu Music Adapter (Artists & Public Follow List)

final class MiguSocialAdapter: SocialPlatformAdapter, @unchecked Sendable {
    let platform: SocialPlatform = .migu

    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let pageSize = max(1, min(limit, 20))
        let pageNo = max(1, (offset / pageSize) + 1)
        let switchJSON = "%7B%22song%22%3A0%2C%22album%22%3A0%2C%22singer%22%3A1%2C%22tagSong%22%3A0%2C%22mvSong%22%3A0%2C%22songlist%22%3A0%2C%22bestShow%22%3A0%7D"
        guard let url = URL(string: "https://pd.musicapp.migu.cn/MIGUM3.0/v1.0/content/search_all.do?text=\(encoded)&pageNo=\(pageNo)&pageSize=\(pageSize)&searchSwitch=\(switchJSON)") else {
            return ([], false)
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: ["Referer": "https://music.migu.cn/"], platform: platform)
        let singerData = json["singerResultData"] as? [String: Any]
        let list = singerData?["result"] as? [[String: Any]] ?? []
        let users = list.compactMap { dict -> SocialUser? in
            let id = (dict["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = SocialFormatting.stripHTMLTags(dict["name"] as? String)
            guard !id.isEmpty, !name.isEmpty else { return nil }
            let picArr = dict["imgItems"] as? [[String: Any]]
            let pic = SocialFormatting.httpsURL(picArr?.first?["img"] as? String)
            return SocialUser(
                platform: .migu, uid: id, nickname: name, avatarURL: pic,
                bio: "咪咕音乐人", verifiedTitle: "咪咕音乐人", entityKind: .artist,
                profileURL: "https://music.migu.cn/v3/music/artist/\(id)"
            )
        }
        return (Array(users.prefix(pageSize)), users.count >= pageSize)
    }

    func fetchUserProfile(uid: String, forceRefresh: Bool) async throws -> SocialUserProfile {
        let user = SocialUser(
            platform: .migu, uid: uid, nickname: "咪咕音乐人 #\(uid)",
            bio: "咪咕个人主页歌单与动态需授权登录态（pacmtoken），当前已诚实降级。",
            verifiedTitle: "咪咕音乐人", entityKind: .artist,
            profileURL: "https://music.migu.cn/v3/music/artist/\(uid)"
        )
        return SocialUserProfile(user: user, playRankingNotice: "咪咕音乐暂未开放免登录听歌排行", supportedTabs: [.follows], loadedAt: Date())
    }

    func fetchFollows(uid: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        let pageSize = max(1, min(limit, 30))
        let pageNo = max(1, (offset / pageSize) + 1)
        guard let url = URL(string: "https://app.c.nf.migu.cn/MIGUM2.0/v1.0/user/followingSingers.do?pageNo=\(pageNo)&pageSize=\(pageSize)&userId=\(uid)&userType=2") else {
            return ([], false)
        }
        let json = try await SocialHTTPClient.shared.requestJSON(url: url, headers: ["Referer": "https://music.migu.cn/"], platform: platform)
        let list = json["followsFromUser"] as? [[String: Any]] ?? []
        let users = list.compactMap { dict -> SocialUser? in
            let id = (dict["userId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (dict["nickname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return SocialUser(platform: .migu, uid: id, nickname: name, avatarURL: SocialFormatting.httpsURL(dict["avatar"] as? String))
        }
        return (Array(users.prefix(pageSize)), users.count >= pageSize)
    }
}

// MARK: - Qishui Music Adapter (Share Link Resolver & Honest Degradation)

final class QishuiSocialAdapter: SocialPlatformAdapter, @unchecked Sendable {
    let platform: SocialPlatform = .qishui

    func searchUsers(keyword: String, limit: Int, offset: Int) async throws -> (users: [SocialUser], hasMore: Bool) {
        throw SocialAdapterError.unsupported(.qishui, "汽水音乐未开放免登录用户昵称搜索，支持粘贴分享链接直达识别")
    }

    func fetchUserProfile(uid: String, forceRefresh: Bool) async throws -> SocialUserProfile {
        let user = SocialUser(
            platform: .qishui,
            uid: uid,
            nickname: "汽水音乐用户",
            bio: "汽水音乐暂未开放公开主页歌单、听歌排行与动态接口，仅支持通过分享链接识别基础信息。",
            entityKind: .user,
            profileURL: uid.hasPrefix("http") ? uid : nil
        )
        return SocialUserProfile(
            user: user,
            likedSongsPrivacyNotice: "汽水音乐暂未开放免登录喜欢曲目接口",
            playRankingNotice: "汽水音乐暂未开放免登录听歌排行接口",
            supportedTabs: [],
            loadedAt: Date()
        )
    }
}
