import Foundation

/// Parses user profile links, share links, short URLs, and raw UIDs across all supported platforms.
enum SocialLinkParser {
    static let allowedHosts: Set<String> = [
        "music.163.com",
        "interface.music.163.com",
        "y.music.163.com",
        "163cn.tv",
        "u.y.qq.com",
        "c.y.qq.com",
        "c6.y.qq.com",
        "y.qq.com",
        "i.y.qq.com",
        "i2.y.qq.com",
        "complexsearch.kugou.com",
        "mobilecdnbj.kugou.com",
        "gateway.kugou.com",
        "relationuser.kugou.com",
        "t.kugou.com",
        "www.kugou.com",
        "m.kugou.com",
        "search.kuwo.cn",
        "nplserver.kuwo.cn",
        "www.kuwo.cn",
        "m.kuwo.cn",
        "pd.musicapp.migu.cn",
        "app.c.nf.migu.cn",
        "app.u.nf.migu.cn",
        "music.migu.cn",
        "m.music.migu.cn",
        "qishui.douyin.com",
        "music.douyin.com",
    ]

    static func isAllowedHost(_ host: String?) -> Bool {
        guard let lower = host?.lowercased(), !lower.isEmpty else { return false }
        if allowedHosts.contains(lower) { return true }
        return allowedHosts.contains { lower.hasSuffix("." + $0) }
    }

    /// Extracts the first HTTP(S) URL embedded in share copy text (e.g. "分享XX的主页 https://163cn.tv/xxx").
    static func extractFirstURL(from text: String) -> String? {
        let pattern = #"https?://[^\s<>"'\u3000，。；！？、（）()]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              let swiftRange = Range(match.range, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    /// Synchronous recognition of profile links, short links, and explicit UID formats.
    static func parse(_ rawInput: String, preferredPlatform: SocialPlatform? = nil) -> SocialLinkTarget? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Explicit URL inside input text
        if let urlString = extractFirstURL(from: trimmed), let url = URL(string: urlString) {
            return parseURL(url, rawInput: trimmed)
        }

        // 2. Prefixed UID: uid:32953014 / ne:32953014 / qq:oKEA... / kg:author:3520
        let lowered = trimmed.lowercased()
        if let colon = trimmed.firstIndex(of: ":") {
            let prefix = lowered[..<colon].trimmingCharacters(in: .whitespaces)
            let value = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty else { return nil }
            switch prefix {
            case "uid", "id":
                if value.allSatisfy(\.isNumber), value.count >= 4 {
                    let targetPlatform = preferredPlatform ?? .netease
                    return SocialLinkTarget(platform: targetPlatform, uid: value, entityKind: .user, rawInput: trimmed,
                                            isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                            displayHint: "直达 \(targetPlatform.shortName) UID \(value)")
                }
            case "ne", "netease", "163":
                if value.allSatisfy(\.isNumber) {
                    return SocialLinkTarget(platform: .netease, uid: value, entityKind: .user, rawInput: trimmed,
                                            isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                            displayHint: "直达网易云用户 \(value)")
                }
            case "qq":
                return SocialLinkTarget(platform: .qq, uid: value, entityKind: .user, rawInput: trimmed,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达 QQ音乐用户 \(value)")
            case "kg", "kugou":
                let isAuthor = value.hasPrefix("author:")
                return SocialLinkTarget(platform: .kugou, uid: value, entityKind: isAuthor ? .artist : .creator, rawInput: trimmed,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达酷狗\(isAuthor ? "音乐人" : "创作者") \(value)")
            case "kw", "kuwo":
                return SocialLinkTarget(platform: .kuwo, uid: value, entityKind: .artist, rawInput: trimmed,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达酷我创作者 \(value)")
            case "mg", "migu":
                return SocialLinkTarget(platform: .migu, uid: value, entityKind: .artist, rawInput: trimmed,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达咪咕音乐人 \(value)")
            default:
                break
            }
        }

        // 3. QQ Music encrypt_uin (typically 12-18 base64-ish chars ending in `*`)
        if trimmed.count >= 8, trimmed.count <= 28, trimmed.hasSuffix("*"),
           trimmed.range(of: #"^[A-Za-z0-9_\-+=*]+$"#, options: .regularExpression) != nil {
            return SocialLinkTarget(platform: .qq, uid: trimmed, entityKind: .user, rawInput: trimmed,
                                    isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                    displayHint: "直达 QQ音乐用户主页")
        }

        // 4. Bare numeric UID (5-12 digits)
        if trimmed.count >= 5, trimmed.count <= 12, trimmed.allSatisfy(\.isNumber) {
            let platform = preferredPlatform ?? .netease
            let uid = platform == .kugou ? "creator:\(trimmed)" : trimmed
            return SocialLinkTarget(platform: platform, uid: uid, entityKind: platform == .kugou ? .creator : .user,
                                    rawInput: trimmed, isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                    displayHint: "按 UID 查找 \(platform.shortName) 用户 \(trimmed)")
        }

        return nil
    }

    static func parseURL(_ url: URL, rawInput: String? = nil) -> SocialLinkTarget? {
        let host = url.host?.lowercased() ?? ""
        let full = url.absoluteString
        let raw = rawInput ?? full

        // Query parameters from both regular query and hash fragment (#/user/home?id=...)
        var params: [String: String] = [:]
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            for item in components.queryItems ?? [] {
                if let val = item.value { params[item.name.lowercased()] = val }
            }
            if let fragment = components.fragment, let qIdx = fragment.firstIndex(of: "?") {
                let fragQuery = String(fragment[fragment.index(after: qIdx)...])
                if let fComp = URLComponents(string: "https://x/?" + fragQuery) {
                    for item in fComp.queryItems ?? [] {
                        if let val = item.value { params[item.name.lowercased()] = val }
                    }
                }
            }
        }

        // NetEase Cloud Music
        if host.contains("163cn.tv") {
            return SocialLinkTarget(platform: .netease, uid: nil, entityKind: .user, rawInput: raw,
                                    isShortLink: true, isPlaylistLink: false, playlistID: nil,
                                    displayHint: "解析网易云音乐分享短链")
        }
        if host.contains("music.163.com") {
            if full.contains("/user/home") || full.contains("/m/user"), let id = params["id"], !id.isEmpty {
                return SocialLinkTarget(platform: .netease, uid: id, entityKind: .user, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达网易云用户 \(id)")
            }
            if full.contains("/artist"), let id = params["id"], !id.isEmpty {
                return SocialLinkTarget(platform: .netease, uid: "artist:\(id)", entityKind: .artist, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "识别网易云歌手 \(id)")
            }
            if full.contains("/playlist"), let id = params["id"], !id.isEmpty {
                return SocialLinkTarget(platform: .netease, uid: nil, entityKind: .user, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: true, playlistID: id,
                                        displayHint: "打开网易云歌单 \(id)")
            }
        }

        // QQ Music
        if host == "c6.y.qq.com" && url.path.contains("/base/fcgi-bin/u") {
            return SocialLinkTarget(platform: .qq, uid: nil, entityKind: .user, rawInput: raw,
                                    isShortLink: true, isPlaylistLink: false, playlistID: nil,
                                    displayHint: "解析 QQ音乐分享短链")
        }
        if host.contains("y.qq.com") {
            if let uin = params["uin"] ?? params["hosteuin"] ?? params["euin"] ?? params["encrypt_uin"], !uin.isEmpty,
               (full.contains("profile") || full.contains("homepage") || full.contains("singer") || full.contains("hosteuin")) {
                return SocialLinkTarget(platform: .qq, uid: uin, entityKind: .user, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达 QQ音乐用户主页")
            }
            if let mid = firstMatch(in: url.path, pattern: #"/playlist/([0-9]+)"#) ?? params["id"] {
                if full.contains("playlist") || full.contains("playsquare") {
                    return SocialLinkTarget(platform: .qq, uid: nil, entityKind: .user, rawInput: raw,
                                            isShortLink: false, isPlaylistLink: true, playlistID: mid,
                                            displayHint: "打开 QQ音乐歌单 \(mid)")
                }
            }
        }

        // KuGou
        if host == "t.kugou.com" {
            return SocialLinkTarget(platform: .kugou, uid: nil, entityKind: .creator, rawInput: raw,
                                    isShortLink: true, isPlaylistLink: false, playlistID: nil,
                                    displayHint: "解析酷狗分享短链")
        }
        if host.contains("kugou.com") {
            if let singerID = firstMatch(in: url.path, pattern: #"/singer/(\d+)\.html"#) {
                return SocialLinkTarget(platform: .kugou, uid: "author:\(singerID)", entityKind: .artist, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达酷狗音乐人 \(singerID)")
            }
            if full.contains("share/user"), let id = params["id"] ?? params["userid"] {
                return SocialLinkTarget(platform: .kugou, uid: "creator:\(id)", entityKind: .creator, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "识别酷狗用户 \(id)")
            }
        }

        // KuWo
        if host.contains("kuwo.cn") {
            if let artistID = firstMatch(in: url.path, pattern: #"/singer_detail/(\d+)"#) {
                return SocialLinkTarget(platform: .kuwo, uid: "artist:\(artistID)", entityKind: .artist, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达酷我音乐人 \(artistID)")
            }
            if let plID = firstMatch(in: url.path, pattern: #"/playlist_detail/(\d+)"#) {
                return SocialLinkTarget(platform: .kuwo, uid: nil, entityKind: .creator, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: true, playlistID: plID,
                                        displayHint: "打开酷我歌单 \(plID)")
            }
        }

        // Migu
        if host.contains("migu.cn") {
            if let artistID = firstMatch(in: url.path, pattern: #"/artist/([A-Za-z0-9]+)"#) {
                return SocialLinkTarget(platform: .migu, uid: artistID, entityKind: .artist, rawInput: raw,
                                        isShortLink: false, isPlaylistLink: false, playlistID: nil,
                                        displayHint: "直达咪咕音乐人 \(artistID)")
            }
        }

        // Qishui
        if host == "qishui.douyin.com" || host == "music.douyin.com" {
            let isShort = host == "qishui.douyin.com" && url.path.hasPrefix("/s/")
            let uid = params["user_id"] ?? params["sec_uid"] ?? params["uid"]
            return SocialLinkTarget(platform: .qishui, uid: uid, entityKind: .user, rawInput: raw,
                                    isShortLink: isShort, isPlaylistLink: full.contains("playlist"),
                                    playlistID: params["playlist_id"],
                                    displayHint: isShort ? "解析汽水音乐分享短链" : "识别汽水音乐用户主页")
        }

        return nil
    }

    /// Resolves allow-listed short music share URLs with up to 3 manual redirect hops.
    static func resolveShortLink(_ target: SocialLinkTarget, client: SocialHTTPClient = .shared) async throws -> SocialLinkTarget {
        guard target.isShortLink,
              let urlStr = extractFirstURL(from: target.rawInput),
              var currentURL = URL(string: urlStr) else {
            return target
        }

        for _ in 0..<3 {
            guard isAllowedHost(currentURL.host) else {
                throw SocialAdapterError.blockedHost(currentURL.host ?? "")
            }
            let location = try await client.peekRedirectLocation(url: currentURL)
            guard let location, !location.isEmpty else { break }
            let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL
            guard let nextURL, isAllowedHost(nextURL.host) else {
                throw SocialAdapterError.blockedHost(nextURL?.host ?? location)
            }
            if let parsed = parseURL(nextURL, rawInput: target.rawInput), !parsed.isShortLink {
                return parsed
            }
            currentURL = nextURL
        }
        return parseURL(currentURL, rawInput: target.rawInput) ?? target
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let swiftRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }
}
