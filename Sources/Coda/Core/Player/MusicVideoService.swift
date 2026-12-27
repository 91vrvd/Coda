import AVFoundation
import Combine
import Foundation

/// Delegate protocol allowing the active Music Video's own audio track to drive Coda's
/// Now Playing controls, scrubber, volume slider, lock screen, and real-time synced lyrics.
@MainActor
protocol ExternalMVPlaybackTransport: AnyObject {
    var currentPlaybackTime: TimeInterval? { get }
    var isPlaying: Bool { get }
    var isWaitingForBuffer: Bool { get }
    var playbackRate: Float { get }
    func play()
    func pause()
    func seek(to seconds: TimeInterval)
    func setVolume(_ volume: Float)
    func muteExternalAudioImmediately()
    func stopAndMuteImmediately()
}

/// Strict title + artist + duration match scorer for cross-platform Music Video discovery.
/// Guarantees zero false-positive mismatches: if a track truly has no MV, returns `nil`
/// rather than playing a random unrelated song's MV.
enum MusicVideoMatchScorer {
    struct ScoredCandidate: Identifiable, Hashable, Sendable {
        var id: String { "\(hit.providerRaw):\(hit.id)" }
        let hit: MusicVideoSearchHit
        let score: Int
    }

    private static let mvNoiseTerms: [String] = [
        "official music video", "official video", "official mv", "music video",
        "官方完整版", "官方高清版", "官方版", "官方mv", "官方", "完整版", "高清版",
        "高画质", "超清", "音乐录影带", "mv版", "mv", "4k", "1080p", "720p", "hd",
    ]

    private static let coverSpamTerms: [String] = [
        "翻唱", "cover", "钢琴版", "吉他弹唱", "伴奏", "消音", "混剪", "舞蹈翻跳",
        "手势舞", "reaction", "教学", "教程", "扒谱", "唢呐版", "二胡版", "卡点",
        "预告", "teaser", "花絮", "making", "正售id", "专辑id",
    ]

    private static let liveStageTerms: [String] = [
        "live", "现场", "演唱会", "音乐节", "电影周", "跨年", "晚会", "巡演", "不插电", "acoustic",
    ]

    private static let storyCutTerms: [String] = [
        "剧情版", "微电影", "故事版",
    ]

    /// High-frequency Chinese artist English/stage aliases used by Spotify / Apple Music.
    private static let artistAliasMap: [String: String] = [
        "jaychou": "周杰伦",
        "easonchan": "陈奕迅",
        "jjlin": "林俊杰",
        "gem": "邓紫棋",
        "gemtang": "邓紫棋",
        "mayday": "五月天",
        "fayewong": "王菲",
        "andylau": "刘德华",
        "jackycheung": "张学友",
        "lesliecheung": "张国荣",
        "jokerxue": "薛之谦",
        "ericchou": "周兴哲",
        "leehomwang": "王力宏",
        "wangleehom": "王力宏",
        "stefaniesun": "孙燕姿",
        "amei": "张惠妹",
        "zhanghuimei": "张惠妹",
        "jolintsai": "蔡依林",
        "hebetien": "田馥甄",
        "yogalin": "林宥嘉",
        "ronghaoli": "李荣浩",
        "lironghao": "李荣浩",
        "davidtao": "陶喆",
        "khalilfong": "方大同",
        "silencewang": "汪苏泷",
        "huachenyu": "华晨宇",
        "zhouzhennan": "周震南",
        "zhoushen": "周深",
        "charliezhou": "周深",
        "tanyachua": "蔡健雅",
        "fishleong": "梁静茹",
        "karenmok": "莫文蔚",
        "aaronkwok": "郭富城",
        "leonlai": "黎明",
        "hackenlee": "李克勤",
        "miriamyeung": "杨千嬅",
        "joeyyung": "容祖儿",
        "hins": "张敬轩",
        "hinscheung": "张敬轩",
        "terencelam": "林家谦",
        "crowdlu": "卢广仲",
        "wubai": "伍佰",
        "wubaichinablue": "伍佰",
        "sodagreen": "苏打绿",
        "oaeen": "苏打绿",
        "accusefive": "告五人",
        "sunsetrollercoaster": "落日飞车",
        "decajoins": "decajoins",
    ]

    /// Converts Traditional Chinese characters (common in Spotify / Apple Music TW/HK catalogs)
    /// to Simplified Chinese using Apple's built-in ICU transform so titles and artists match
    /// mainland MV catalogs (e.g. "最偉大的作品" -> "最伟大的作品", "周杰倫" -> "周杰伦", "楓" -> "枫").
    nonisolated static func toSimplifiedChinese(_ raw: String) -> String {
        guard !raw.isEmpty else { return raw }
        return raw.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? raw
    }

    /// Resolves an artist display string to a mainland-search-friendly Simplified Chinese name when possible.
    nonisolated static func searchFriendlyArtist(_ raw: String) -> String {
        let simp = toSimplifiedChinese(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !simp.isEmpty else { return "" }
        let norm = normalizeAlnumCJK(simp)
        if let mapped = artistAliasMap[norm] {
            return mapped
        }
        return simp
    }

    /// Strips official MV noise suffixes & bracketed MV tags while keeping core song title intact.
    nonisolated static func coreTitle(_ raw: String) -> String {
        var s = toSimplifiedChinese(raw).lowercased()
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
        // Strip parenthesized MV/version tags like "(Official MV)", "（官方版）", "[HD]"
        let bracketPattern = #"[(\[（【][^)\]）】]*(mv|official|video|官方|完整|高清|超清|4k|1080p|hd)[^)\]）】]*[)\]）】]"#
        s = s.replacingOccurrences(of: bracketPattern, with: " ", options: .regularExpression)
        for term in mvNoiseTerms {
            s = s.replacingOccurrences(of: term, with: " ")
        }
        return normalizeAlnumCJK(s)
    }

    /// Strips ALL parenthetical suffixes (e.g. "(Live)", "(feat. X)") for secondary comparison.
    nonisolated static func baseTitleWithoutParens(_ raw: String) -> String {
        let stripped = toSimplifiedChinese(raw)
            .replacingOccurrences(of: #"[(\[（【][^)\]）】]*[)\]）】]"#, with: " ", options: .regularExpression)
        return coreTitle(stripped)
    }

    /// Extracts normalized full title + bilingual / subtitle segments split on `/`, `／`, `|`, ` - `
    /// so titles like `"最伟大的作品 / Greatest Works of Art"` or `"周杰伦 - 枫"` match cleanly.
    nonisolated static func titleSegments(_ raw: String, excludingArtistTokens artistSet: Set<String> = []) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        func appendIfValid(_ value: String) {
            guard !value.isEmpty, !artistSet.contains(value), seen.insert(value).inserted else { return }
            result.append(value)
        }
        let simplified = toSimplifiedChinese(raw)
        appendIfValid(coreTitle(simplified))
        appendIfValid(baseTitleWithoutParens(simplified))

        // Split bilingual / artist-prefixed titles on slash, pipe, or spaced hyphen.
        let splitPattern = #"\s*[/／|｜]\s*|\s+[-—–]\s+"#
        let replaced = simplified.replacingOccurrences(of: splitPattern, with: "\u{001F}", options: .regularExpression)
        let parts = replaced.components(separatedBy: "\u{001F}")
        if parts.count > 1 {
            for part in parts {
                appendIfValid(coreTitle(part))
                appendIfValid(baseTitleWithoutParens(part))
            }
        }
        return result
    }

    nonisolated static func artistTokens(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: "/、,&+×·;；|")
        let pre = toSimplifiedChinese(raw)
            .replacingOccurrences(of: " feat. ", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: " feat ", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: " ft. ", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: " vs ", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: " x ", with: "/", options: .caseInsensitive)
        var tokens: [String] = []
        var seen: Set<String> = []
        for part in pre.components(separatedBy: separators) {
            let norm = normalizeAlnumCJK(part)
            guard !norm.isEmpty else { continue }
            if seen.insert(norm).inserted {
                tokens.append(norm)
            }
            if let alias = artistAliasMap[norm], seen.insert(alias).inserted {
                tokens.append(alias)
            }
        }
        return tokens
    }

    nonisolated static func normalizeAlnumCJK(_ raw: String) -> String {
        toSimplifiedChinese(raw).lowercased()
            .unicodeScalars
            .filter {
                CharacterSet.alphanumerics.contains($0)
                    || (0x4E00...0x9FFF).contains($0.value)
                    || (0x3400...0x4DBF).contains($0.value)
                    || (0x3040...0x30FF).contains($0.value)
                    || (0xAC00...0xD7AF).contains($0.value)
            }
            .map(String.init)
            .joined()
    }

    /// Scores one MV search hit against the target track. Returns `nil` when rejected.
    nonisolated static func score(
        hit: MusicVideoSearchHit,
        trackTitle: String,
        trackArtist: String,
        trackDuration: TimeInterval,
        trackProvider: MusicProvider
    ) -> Int? {
        let targetArtists = artistTokens(trackArtist)
        let candArtists = artistTokens(hit.artist)
        let artistTokenSet = Set(targetArtists + candArtists)

        let targetBase = baseTitleWithoutParens(trackTitle)
        let candBase = baseTitleWithoutParens(hit.title)
        guard !targetBase.isEmpty, !candBase.isEmpty else { return nil }

        // Reject ultra-short promotional bumper/ID clips (e.g. 13s album sales ID) for normal songs.
        if trackDuration > 60 && hit.duration > 0 && hit.duration < 45 && !hit.isOfficialDirect {
            return nil
        }

        let targetSegs = titleSegments(trackTitle, excludingArtistTokens: artistTokenSet)
        let candSegs = titleSegments(hit.title, excludingArtistTokens: artistTokenSet)
        let targetSegSet = Set(targetSegs)
        let candSegSet = Set(candSegs)

        // Exact match across full normalized titles OR bilingual/subtitle segments
        // (e.g. "最偉大的作品" matches "最伟大的作品 / Greatest Works of Art", "楓" matches "周杰伦 - 枫").
        let titleExact = !targetSegSet.isDisjoint(with: candSegSet)
        let titleContains: Bool = {
            if titleExact { return true }
            for ts in targetSegs {
                for cs in candSegs {
                    guard min(ts.count, cs.count) >= 2 else { continue }
                    let longer = max(ts.count, cs.count)
                    let shorter = min(ts.count, cs.count)
                    // Prevent a short 2-char song title like "好想你" from matching a totally different long title
                    // like "好想你和我们的以后" unless the lengths are reasonably close (<= 1.65x).
                    guard Double(longer) <= Double(shorter) * 1.65 else { continue }
                    if cs.contains(ts) || ts.contains(cs) {
                        return true
                    }
                }
            }
            return false
        }()

        // Reject cover/tutorial/reaction fan uploads unless the user's track itself contains that word.
        let lowerTrack = toSimplifiedChinese(trackTitle).lowercased()
        let lowerCand = toSimplifiedChinese(hit.title).lowercased()
        let isFanSpam = coverSpamTerms.contains { term in
            lowerCand.contains(term) && !lowerTrack.contains(term)
        }
        if isFanSpam && !hit.isOfficialDirect {
            return nil
        }

        // Artist verification (MANDATORY when track has artists)
        var artistMatched = false
        if !targetArtists.isEmpty {
            let normCandTitle = normalizeAlnumCJK(hit.title)
            for ta in targetArtists {
                for ca in candArtists {
                    if ta == ca || (min(ta.count, ca.count) >= 2 && (ta.contains(ca) || ca.contains(ta))) {
                        artistMatched = true
                        break
                    }
                }
                if artistMatched { break }
                // Sometimes platforms embed artist name inside MV title (e.g. "周杰伦 - 晴天 官方MV")
                if ta.count >= 2 && normCandTitle.contains(ta) {
                    artistMatched = true
                    break
                }
            }
        }

        let trackIsLive = liveStageTerms.contains { lowerTrack.contains($0) }
        let candIsLive = liveStageTerms.contains { lowerCand.contains($0) }
        let candIsStory = storyCutTerms.contains { lowerCand.contains($0) } && !storyCutTerms.contains { lowerTrack.contains($0) }

        var timelineAdjustment = 0
        if trackDuration > 30 && hit.duration > 30 {
            let diff = abs(hit.duration - trackDuration)
            if diff <= 4.0 {
                // Exact studio master duration match — LRC lyrics & MV video align 1:1!
                timelineAdjustment += 32
            } else if diff <= 12.0 {
                timelineAdjustment += 16
            } else if diff <= 26.0 {
                timelineAdjustment += 4
            } else if diff > 150.0 {
                timelineAdjustment -= 28
            } else if diff > 55.0 {
                // Official cinematic MVs often include 30–90s story intros/outros; mildly prefer studio cuts
                // without rejecting genuine official MVs like "最伟大的作品" (306s vs 244s).
                timelineAdjustment -= 10
            }
        }
        if trackIsLive != candIsLive {
            timelineAdjustment -= 36
        }
        if candIsStory {
            timelineAdjustment -= 20
        }

        if hit.isOfficialDirect {
            var directScore = 128 + timelineAdjustment
            if titleExact { directScore += 20 }
            if artistMatched { directScore += 15 }
            if hit.providerRaw == trackProvider.rawValue { directScore += 8 }
            // Even an official direct link must not point to a wildly unrelated song title if artist mismatches.
            if !titleExact && !titleContains && !artistMatched { return nil }
            return directScore >= 80 ? directScore : 80
        }

        // For search hits, BOTH title AND artist MUST match!
        guard titleExact || titleContains else { return nil }
        if !targetArtists.isEmpty && !artistMatched {
            return nil
        }

        var score = timelineAdjustment
        if titleExact {
            score += 65
        } else {
            score += 38
        }
        if artistMatched {
            score += 45
        } else if targetArtists.isEmpty && titleExact && targetBase.count >= 3 {
            score += 20
        }

        if lowerCand.contains("official") || lowerCand.contains("官方") {
            score += 10
        }
        if hit.providerRaw == trackProvider.rawValue {
            score += 8
        }

        return score >= 80 ? score : nil
    }

    /// Filters, ranks, and deduplicates MV candidates across platforms.
    nonisolated static func rankCandidates(
        _ hits: [MusicVideoSearchHit],
        trackTitle: String,
        trackArtist: String,
        trackDuration: TimeInterval,
        trackProvider: MusicProvider
    ) -> [ScoredCandidate] {
        var bestByID: [String: ScoredCandidate] = [:]
        for hit in hits {
            guard let s = score(
                hit: hit,
                trackTitle: trackTitle,
                trackArtist: trackArtist,
                trackDuration: trackDuration,
                trackProvider: trackProvider
            ) else { continue }
            let key = "\(hit.providerRaw):\(hit.id)"
            if let existing = bestByID[key], existing.score >= s { continue }
            bestByID[key] = ScoredCandidate(hit: hit, score: s)
        }
        return bestByID.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.hit.isOfficialDirect != rhs.hit.isOfficialDirect { return lhs.hit.isOfficialDirect }
            return lhs.hit.title < rhs.hit.title
        }
    }
}

/// Built-in stateless multi-platform Music Video fallback resolver (NetEase, QQ Music, KuGou).
///
/// Public builds ship without bundled third-party plugins, and community plugins do not implement
/// the custom `media.mv@1` extension. When no installed plugin advertises `media.mv@1` for a given
/// platform (or a plugin returns empty), this resolver queries the public MV search & stream
/// endpoints directly so MV playback works out of the box on clean installs.
enum NativeMusicVideoFallbackResolver {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 7.0
        cfg.timeoutIntervalForResource = 10.0
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    nonisolated static let supportedProviders: [MusicProvider] = [.netease, .qq, .kugou]

    nonisolated static func supports(_ provider: MusicProvider) -> Bool {
        supportedProviders.contains(provider)
    }

    nonisolated static func stripEmphasisTags(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"</?em>"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func secureHTTPS(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http://") {
            return "https://" + trimmed.dropFirst("http://".count)
        }
        return trimmed
    }

    nonisolated static func unwrapJSONP(_ data: Data) -> Data {
        guard let str = String(data: data, encoding: .utf8) else { return data }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") { return data }
        if let start = trimmed.firstIndex(of: "("), let end = trimmed.lastIndex(of: ")"), start < end {
            let inner = String(trimmed[trimmed.index(after: start)..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if inner.hasPrefix("{") || inner.hasPrefix("[") {
                return Data(inner.utf8)
            }
        }
        return data
    }

    private nonisolated static func fetchJSON(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil
    ) async -> [String: Any]? {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 7.0
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        req.httpBody = body
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        let clean = unwrapJSONP(data)
        return (try? JSONSerialization.jsonObject(with: clean)) as? [String: Any]
    }

    private nonisolated static func encodeQuery(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private nonisolated static func intValue(_ any: Any?) -> Int {
        if let v = any as? Int { return v }
        if let v = any as? Double { return Int(v) }
        if let s = any as? String, let v = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
        return 0
    }

    private nonisolated static func doubleValue(_ any: Any?) -> Double {
        if let v = any as? Double { return v }
        if let v = any as? Int { return Double(v) }
        if let s = any as? String, let v = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
        return 0
    }

    private nonisolated static func stringValue(_ any: Any?) -> String {
        if let s = any as? String { return s }
        if let v = any as? Int { return String(v) }
        return ""
    }

    private nonisolated static func qualityLabel(for resolution: Int) -> String {
        if resolution >= 1080 { return "1080P 超清" }
        if resolution >= 720 { return "720P 高清" }
        return "480P 流畅"
    }

    // MARK: - Search

    nonisolated static func search(
        provider: MusicProvider,
        keyword: String,
        artist: String?,
        track: Track?,
        limit: Int = 8
    ) async -> [MusicVideoSearchHit] {
        let simpTitle = MusicVideoMatchScorer.toSimplifiedChinese(keyword)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let simpArtist = MusicVideoMatchScorer.searchFriendlyArtist(artist ?? "")
        let q = [simpTitle, simpArtist]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !q.isEmpty else { return [] }

        switch provider {
        case .netease:
            return await searchNetEase(query: q, track: track, limit: limit)
        case .qq:
            return await searchQQ(query: q, limit: limit)
        case .kugou:
            return await searchKugou(query: q, limit: limit)
        default:
            return []
        }
    }

    // MARK: - Resolve Stream

    nonisolated static func resolveStream(
        provider: MusicProvider,
        mvID: String,
        title: String,
        artist: String,
        coverURL: String?,
        duration: TimeInterval
    ) async -> MusicVideoStream? {
        let cleanID = mvID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else { return nil }
        switch provider {
        case .netease:
            return await resolveNetEaseStream(mvID: cleanID, title: title, artist: artist, coverURL: coverURL, duration: duration)
        case .qq:
            return await resolveQQStream(vid: cleanID, title: title, artist: artist, coverURL: coverURL, duration: duration)
        case .kugou:
            return await resolveKugouStream(hash: cleanID, title: title, artist: artist, coverURL: coverURL, duration: duration)
        default:
            return nil
        }
    }

    // MARK: - NetEase Fallback

    private nonisolated static func fetchNetEaseSearch(query: String, type: Int, limit: Int) async -> [String: Any]? {
        let encoded = encodeQuery(query)
        if let url = URL(string: "https://music.163.com/api/search/get?s=\(encoded)&type=\(type)&limit=\(limit)&offset=0"),
           let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]) {
            if let result = json["result"] as? [String: Any], !result.isEmpty {
                return json
            }
        }
        // Some ISP routes require POST form body with desktop os/appver cookies on music.163.com/api/search/get.
        guard let postURL = URL(string: "https://music.163.com/api/search/get") else { return nil }
        let form = "s=\(encoded)&type=\(type)&limit=\(limit)&offset=0"
        return await fetchJSON(
            url: postURL,
            method: "POST",
            headers: [
                "Referer": "https://music.163.com/",
                "Content-Type": "application/x-www-form-urlencoded",
                "Cookie": "os=pc; appver=2.9.7",
            ],
            body: Data(form.utf8)
        )
    }

    private nonisolated static func searchNetEase(query: String, track: Track?, limit: Int) async -> [MusicVideoSearchHit] {
        var out: [MusicVideoSearchHit] = []
        var seen: Set<String> = []

        if let track, track.provider == .netease, track.mvID <= 0, track.id > 0,
           let detURL = URL(string: "https://music.163.com/api/song/detail?ids=[\(track.id)]"),
           let detJSON = await fetchJSON(url: detURL, headers: ["Referer": "https://music.163.com/"]),
           let songs = detJSON["songs"] as? [[String: Any]],
           let first = songs.first {
            let directMVID = intValue(first["mvid"] ?? first["mv"])
            if directMVID > 0 {
                let idStr = String(directMVID)
                seen.insert(idStr)
                out.append(MusicVideoSearchHit(
                    id: idStr,
                    providerRaw: MusicProvider.netease.rawValue,
                    title: track.name,
                    artist: track.artistNames,
                    coverURL: track.album.picUrl,
                    duration: track.duration,
                    isOfficialDirect: true
                ))
            }
        }

        async let songSearchJSON = fetchNetEaseSearch(query: query, type: 1, limit: 5)
        async let mvSearchJSON = fetchNetEaseSearch(query: query, type: 1004, limit: max(5, limit))

        if let sJSON = await songSearchJSON {
            for hit in parseNetEaseSongSearchHits(sJSON) where seen.insert(hit.id).inserted {
                out.append(hit)
            }
        }
        if let mJSON = await mvSearchJSON {
            for hit in parseNetEaseMVSearchHits(mJSON) where seen.insert(hit.id).inserted {
                out.append(hit)
            }
        }
        return out
    }

    nonisolated static func parseNetEaseSongSearchHits(_ json: [String: Any]) -> [MusicVideoSearchHit] {
        guard let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else {
            return []
        }
        var out: [MusicVideoSearchHit] = []
        for s in songs {
            let mvid = intValue(s["mvid"] ?? s["mv"])
            guard mvid > 0 else { continue }
            let title = stringValue(s["name"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let artistList = (s["artists"] as? [[String: Any]] ?? s["ar"] as? [[String: Any]] ?? [])
                .compactMap { stringValue($0["name"]).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let album = s["album"] as? [String: Any] ?? s["al"] as? [String: Any]
            let coverRaw = stringValue(album?["picUrl"])
            let durMS = doubleValue(s["duration"] ?? s["dt"])
            out.append(MusicVideoSearchHit(
                id: String(mvid),
                providerRaw: MusicProvider.netease.rawValue,
                title: title,
                artist: artistList.joined(separator: " / "),
                coverURL: coverRaw.isEmpty ? nil : secureHTTPS(coverRaw),
                duration: durMS > 1000 ? durMS / 1000.0 : durMS,
                isOfficialDirect: true
            ))
        }
        return out
    }

    nonisolated static func parseNetEaseMVSearchHits(_ json: [String: Any]) -> [MusicVideoSearchHit] {
        guard let result = json["result"] as? [String: Any],
              let mvs = result["mvs"] as? [[String: Any]] else {
            return []
        }
        var out: [MusicVideoSearchHit] = []
        for m in mvs {
            let id = intValue(m["id"])
            guard id > 0 else { continue }
            let title = stringValue(m["name"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let artistList = (m["artists"] as? [[String: Any]] ?? [])
                .compactMap { stringValue($0["name"]).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let artist = artistList.isEmpty ? stringValue(m["artistName"]) : artistList.joined(separator: " / ")
            let coverRaw = stringValue(m["cover"])
            let durMS = doubleValue(m["duration"])
            out.append(MusicVideoSearchHit(
                id: String(id),
                providerRaw: MusicProvider.netease.rawValue,
                title: title,
                artist: artist,
                coverURL: coverRaw.isEmpty ? nil : secureHTTPS(coverRaw),
                duration: durMS > 1000 ? durMS / 1000.0 : durMS,
                isOfficialDirect: false
            ))
        }
        return out
    }

    nonisolated static func parseNetEaseMVDetailStream(
        _ json: [String: Any],
        mvID: String,
        fallbackTitle: String,
        fallbackArtist: String,
        fallbackCoverURL: String?,
        fallbackDuration: TimeInterval
    ) -> MusicVideoStream? {
        guard let data = json["data"] as? [String: Any] else { return nil }
        let title = {
            let n = stringValue(data["name"]).trimmingCharacters(in: .whitespacesAndNewlines)
            return n.isEmpty ? fallbackTitle : n
        }()
        let artist = {
            let a = stringValue(data["artistName"]).trimmingCharacters(in: .whitespacesAndNewlines)
            return a.isEmpty ? fallbackArtist : a
        }()
        let coverRaw = stringValue(data["cover"])
        let cover = coverRaw.isEmpty ? fallbackCoverURL : secureHTTPS(coverRaw)
        let durMS = doubleValue(data["duration"])
        let duration = durMS > 1000 ? durMS / 1000.0 : (durMS > 0 ? durMS : fallbackDuration)

        let brs = data["brs"] as? [String: Any] ?? [:]
        var variants: [MusicVideoVariant] = []
        var seenURLs: Set<String> = []
        for res in [1080, 720, 480, 240] {
            let raw = stringValue(brs[String(res)])
            guard raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") else { continue }
            let safe = secureHTTPS(raw)
            guard seenURLs.insert(safe).inserted, let url = URL(string: safe) else { continue }
            variants.append(MusicVideoVariant(
                resolution: res,
                label: qualityLabel(for: res),
                url: url,
                headers: ["Referer": "https://music.163.com/"]
            ))
        }
        guard !variants.isEmpty else { return nil }
        return MusicVideoStream(
            id: mvID,
            providerRaw: MusicProvider.netease.rawValue,
            title: title,
            artist: artist,
            coverURL: cover,
            duration: duration,
            variants: variants
        )
    }

    private nonisolated static func resolveNetEaseStream(
        mvID: String,
        title: String,
        artist: String,
        coverURL: String?,
        duration: TimeInterval
    ) async -> MusicVideoStream? {
        let encodedID = encodeQuery(mvID)
        if let detailURL = URL(string: "https://music.163.com/api/mv/detail?id=\(encodedID)&type=mp4"),
           let json = await fetchJSON(url: detailURL, headers: ["Referer": "https://music.163.com/"]),
           let stream = parseNetEaseMVDetailStream(
               json,
               mvID: mvID,
               fallbackTitle: title,
               fallbackArtist: artist,
               fallbackCoverURL: coverURL,
               fallbackDuration: duration
           ) {
            return stream
        }

        // Secondary NetEase MV URL endpoint fallback if `brs` is absent.
        var variants: [MusicVideoVariant] = []
        var seenURLs: Set<String> = []
        for res in [1080, 720, 480] {
            guard let u = URL(string: "https://music.163.com/api/song/enhance/play/mv/url?id=\(encodedID)&r=\(res)"),
                  let json = await fetchJSON(url: u, headers: ["Referer": "https://music.163.com/"]),
                  let data = json["data"] as? [String: Any] else { continue }
            let raw = stringValue(data["url"])
            guard raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") else { continue }
            let safe = secureHTTPS(raw)
            guard seenURLs.insert(safe).inserted, let streamURL = URL(string: safe) else { continue }
            let actualR = max(240, intValue(data["r"]) > 0 ? intValue(data["r"]) : res)
            variants.append(MusicVideoVariant(
                resolution: actualR,
                label: qualityLabel(for: actualR),
                url: streamURL,
                headers: ["Referer": "https://music.163.com/"]
            ))
        }
        guard !variants.isEmpty else { return nil }
        return MusicVideoStream(
            id: mvID,
            providerRaw: MusicProvider.netease.rawValue,
            title: title,
            artist: artist,
            coverURL: coverURL,
            duration: duration,
            variants: variants
        )
    }

    // MARK: - QQ Music Fallback (Guest-Safe `client_search_cp?t=12` + `musicu.fcg`)

    private nonisolated static func searchQQ(query: String, limit: Int) async -> [MusicVideoSearchHit] {
        let encoded = encodeQuery(query)
        guard let url = URL(string: "https://c.y.qq.com/soso/fcgi-bin/client_search_cp?p=1&n=\(max(5, limit))&w=\(encoded)&format=json&t=12"),
              let json = await fetchJSON(url: url, headers: ["Referer": "https://y.qq.com/"]) else {
            return []
        }
        return parseQQMVSearchHits(json)
    }

    nonisolated static func parseQQMVSearchHits(_ json: [String: Any]) -> [MusicVideoSearchHit] {
        guard let data = json["data"] as? [String: Any],
              let mv = data["mv"] as? [String: Any],
              let list = mv["list"] as? [[String: Any]] else {
            return []
        }
        var out: [MusicVideoSearchHit] = []
        var seen: Set<String> = []
        for item in list {
            let vid = stringValue(item["v_id"] ?? item["vid"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !vid.isEmpty, seen.insert(vid).inserted else { continue }
            let title = stripEmphasisTags(stringValue(item["mv_name"] ?? item["name"]))
            guard !title.isEmpty else { continue }
            let singer = stripEmphasisTags(stringValue(item["singer_name"] ?? item["singerName"]))
            let picRaw = stringValue(item["mv_pic_url"])
            let durSec = doubleValue(item["duration"])
            out.append(MusicVideoSearchHit(
                id: vid,
                providerRaw: MusicProvider.qq.rawValue,
                title: title,
                artist: singer,
                coverURL: picRaw.isEmpty ? nil : secureHTTPS(picRaw),
                duration: durSec,
                isOfficialDirect: false
            ))
        }
        return out
    }

    nonisolated static func parseQQMVUrlsStream(
        _ json: [String: Any],
        vid: String,
        fallbackTitle: String,
        fallbackArtist: String,
        fallbackCoverURL: String?,
        fallbackDuration: TimeInterval
    ) -> MusicVideoStream? {
        guard let getMvUrl = json["getMvUrl"] as? [String: Any],
              let dataMap = getMvUrl["data"] as? [String: Any],
              let entry = dataMap[vid] as? [String: Any],
              let mp4List = entry["mp4"] as? [[String: Any]] else {
            return nil
        }
        let tiers: [(types: [Int], resolution: Int, label: String)] = [
            ([40, 50], 1080, "1080P 超清"),
            ([30], 720, "720P 高清"),
            ([20], 480, "480P 标清"),
            ([10], 360, "360P 流畅"),
        ]
        var variants: [MusicVideoVariant] = []
        var seenRes: Set<Int> = []
        for tier in tiers {
            guard !seenRes.contains(tier.resolution) else { continue }
            for item in mp4List {
                let ft = intValue(item["filetype"])
                guard tier.types.contains(ft) else { continue }
                let urls = (item["freeflow_url"] as? [String] ?? [])
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.lowercased().hasPrefix("http://") || $0.lowercased().hasPrefix("https://") }
                // Prefer native HTTPS mirror when offered; otherwise preserve original HTTP protocol
                // so HTTP-only CDN nodes never fail TLS handshake.
                guard let chosen = urls.first(where: { $0.lowercased().hasPrefix("https://") }) ?? urls.first,
                      let streamURL = URL(string: chosen) else { continue }
                seenRes.insert(tier.resolution)
                variants.append(MusicVideoVariant(
                    resolution: tier.resolution,
                    label: tier.label,
                    url: streamURL,
                    headers: ["Referer": "https://y.qq.com/"]
                ))
                break
            }
        }
        guard !variants.isEmpty else { return nil }
        return MusicVideoStream(
            id: vid,
            providerRaw: MusicProvider.qq.rawValue,
            title: fallbackTitle,
            artist: fallbackArtist,
            coverURL: fallbackCoverURL,
            duration: fallbackDuration,
            variants: variants
        )
    }

    private nonisolated static func resolveQQStream(
        vid: String,
        title: String,
        artist: String,
        coverURL: String?,
        duration: TimeInterval
    ) async -> MusicVideoStream? {
        guard let url = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg") else { return nil }
        let payload: [String: Any] = [
            "comm": ["ct": 24, "cv": 4747474],
            "getMvUrl": [
                "module": "gosrf.Stream.MvUrlProxy",
                "method": "GetMvUrls",
                "param": ["vids": [vid], "request_typet": 10001],
            ],
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let json = await fetchJSON(
                  url: url,
                  method: "POST",
                  headers: [
                      "Content-Type": "application/json",
                      "Referer": "https://y.qq.com/",
                  ],
                  body: body
              ) else {
            return nil
        }
        return parseQQMVUrlsStream(
            json,
            vid: vid,
            fallbackTitle: title,
            fallbackArtist: artist,
            fallbackCoverURL: coverURL,
            fallbackDuration: duration
        )
    }

    // MARK: - KuGou Fallback (Preserves Original HTTP CDN Protocol)

    private nonisolated static func searchKugou(query: String, limit: Int) async -> [MusicVideoSearchHit] {
        let encoded = encodeQuery(query)
        guard let url = URL(string: "https://mvsearch.kugou.com/mv_search?keyword=\(encoded)&page=1&pagesize=\(max(5, limit))&platform=WebFilter"),
              let json = await fetchJSON(url: url, headers: ["Referer": "https://www.kugou.com/"]) else {
            return []
        }
        return parseKugouMVSearchHits(json)
    }

    nonisolated static func parseKugouMVSearchHits(_ json: [String: Any]) -> [MusicVideoSearchHit] {
        guard let data = json["data"] as? [String: Any],
              let lists = data["lists"] as? [[String: Any]] else {
            return []
        }
        var out: [MusicVideoSearchHit] = []
        var seen: Set<String> = []
        for item in lists {
            let hash = stringValue(item["MvHash"] ?? item["Hash"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !hash.isEmpty, seen.insert(hash.uppercased()).inserted else { continue }
            let title = stripEmphasisTags(stringValue(item["MvName"]))
            guard !title.isEmpty else { continue }
            let singer = stripEmphasisTags(stringValue(item["SingerName"]))
            let picRaw = stringValue(item["Pic"]).replacingOccurrences(of: "{size}", with: "400")
            let durSec = doubleValue(item["Duration"])
            out.append(MusicVideoSearchHit(
                id: hash,
                providerRaw: MusicProvider.kugou.rawValue,
                title: title,
                artist: singer,
                coverURL: picRaw.isEmpty ? nil : secureHTTPS(picRaw),
                duration: durSec,
                isOfficialDirect: false
            ))
        }
        return out
    }

    nonisolated static func parseKugouMVDetailStream(
        _ json: [String: Any],
        hash: String,
        fallbackTitle: String,
        fallbackArtist: String,
        fallbackCoverURL: String?,
        fallbackDuration: TimeInterval
    ) -> MusicVideoStream? {
        guard let mvdata = json["mvdata"] as? [String: Any] else { return nil }
        // IMPORTANT: Keep original `http://` protocol for KuGou MV CDNs (e.g. fsmvpc.kugou.com).
        // Rewriting to `https://` triggers TLS cert mismatch errors!
        // Note: KuGou often serves `rq` (1080P), `sq` (720P when rq exists, else 1080P), and `le` (480P).
        let hasRQ = (mvdata["rq"] as? [String: Any]).flatMap { node -> Bool? in
            let u = stringValue(node["downurl"]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (u.lowercased().hasPrefix("http://") || u.lowercased().hasPrefix("https://")) ? true : nil
        } ?? false
        let mapping: [(key: String, resolution: Int, label: String)] = [
            ("rq", 1080, "1080P 超清"),
            ("sq", hasRQ ? 720 : 1080, hasRQ ? "720P 高清" : "1080P 超清"),
            ("hd", 720, "720P 高清"),
            ("sd", 480, "480P 流畅"),
            ("le", 480, "480P 流畅"),
        ]
        var variants: [MusicVideoVariant] = []
        var seenRes: Set<Int> = []
        for entry in mapping {
            guard !seenRes.contains(entry.resolution),
                  let node = mvdata[entry.key] as? [String: Any] else { continue }
            let primary = stringValue(node["downurl"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let backups = (node["backupdownurl"] as? [String] ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let candidates = ([primary] + backups).filter {
                $0.lowercased().hasPrefix("http://") || $0.lowercased().hasPrefix("https://")
            }
            guard let chosen = candidates.first, let streamURL = URL(string: chosen) else { continue }
            seenRes.insert(entry.resolution)
            variants.append(MusicVideoVariant(
                resolution: entry.resolution,
                label: entry.label,
                url: streamURL,
                headers: ["Referer": "https://www.kugou.com/"]
            ))
        }
        guard !variants.isEmpty else { return nil }
        let title = {
            let n = stringValue(json["songname"]).trimmingCharacters(in: .whitespacesAndNewlines)
            return fallbackTitle.isEmpty ? n : fallbackTitle
        }()
        let artist = {
            let a = stringValue(json["singer"]).trimmingCharacters(in: .whitespacesAndNewlines)
            return fallbackArtist.isEmpty ? a : fallbackArtist
        }()
        return MusicVideoStream(
            id: hash,
            providerRaw: MusicProvider.kugou.rawValue,
            title: title,
            artist: artist,
            coverURL: fallbackCoverURL,
            duration: fallbackDuration,
            variants: variants
        )
    }

    private nonisolated static func resolveKugouStream(
        hash: String,
        title: String,
        artist: String,
        coverURL: String?,
        duration: TimeInterval
    ) async -> MusicVideoStream? {
        let encoded = encodeQuery(hash)
        guard let url = URL(string: "https://m.kugou.com/app/i/mv.php?cmd=100&hash=\(encoded)&ismp3=1&ext=mp4"),
              let json = await fetchJSON(url: url, headers: ["Referer": "https://www.kugou.com/"]) else {
            return nil
        }
        return parseKugouMVDetailStream(
            json,
            hash: hash,
            fallbackTitle: title,
            fallbackArtist: artist,
            fallbackCoverURL: coverURL,
            fallbackDuration: duration
        )
    }
}

/// Unified multi-platform Music Video resolver & cache (`media.mv@1` plugin-first + built-in fallback).
///
/// Discovers ALL strictly verified matching MVs concurrently across NetEase, QQ Music, and Kugou,
/// returns them ranked by match confidence so users can pick any MV / platform version, and
/// returns empty ("暂无官方 MV") when no genuine match exists.
@MainActor
final class MusicVideoService: ObservableObject {
    static let shared = MusicVideoService()

    private struct CandidateCacheItem {
        let candidates: [MusicVideoMatchScorer.ScoredCandidate]
        let cachedAt: Date
    }

    private struct StreamCacheItem {
        let stream: MusicVideoStream?
        let cachedAt: Date
    }

    private var candidateCache: [String: CandidateCacheItem] = [:]
    private var streamCache: [String: StreamCacheItem] = [:]
    private let positiveTTL: TimeInterval = 20 * 60
    private let negativeTTL: TimeInterval = 3 * 60

    private init() {}

    nonisolated static func cacheKey(for track: Track) -> String {
        let title = track.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist = track.artistNames.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(track.provider.rawValue):\(track.id):\(track.mvID):\(title)|\(artist)"
    }

    nonisolated static func selectVariant(
        from variants: [MusicVideoVariant],
        preferred: MVPreferredQuality
    ) -> MusicVideoVariant? {
        guard !variants.isEmpty else { return nil }
        let sorted = variants.sorted { $0.resolution > $1.resolution }
        let target = preferred.resolutionValue
        if let exact = sorted.first(where: { $0.resolution == target }) {
            return exact
        }
        if let atOrBelow = sorted.first(where: { $0.resolution <= target }) {
            return atOrBelow
        }
        return sorted.last
    }

    /// Computes the exact synchronized MV timestamp matching the song's live playback position.
    /// Wraps cleanly only for short teaser clips (`mvDuration < songDuration - 15s`);
    /// full-length MVs stay 1:1 locked to `songTime`.
    nonisolated static func syncedTargetTime(
        songTime: TimeInterval,
        songDuration: TimeInterval,
        mvDuration: TimeInterval?
    ) -> TimeInterval {
        guard songTime.isFinite, songTime >= 0 else { return 0 }
        guard let mvDur = mvDuration, mvDur.isFinite, mvDur > 2 else { return songTime }
        if songDuration > mvDur + 15, songTime >= mvDur {
            return songTime.truncatingRemainder(dividingBy: mvDur)
        }
        return min(songTime, max(0, mvDur - 0.15))
    }

    nonisolated static func shouldPlayMVBackground(
        mvFeatureEnabled: Bool,
        mvBackgroundEnabled: Bool,
        lowPowerMode: Bool,
        foliaEnabled: Bool,
        sceneActive: Bool,
        isPlaying: Bool,
        hasVideo: Bool
    ) -> Bool {
        mvFeatureEnabled
            && mvBackgroundEnabled
            && !lowPowerMode
            && !foliaEnabled
            && sceneActive
            && isPlaying
            && hasVideo
    }

    /// Returns human-friendly platform badge names even when the corresponding platform plugin is not installed.
    nonisolated static func providerDisplayName(for providerRaw: String) -> String {
        if let provider = MusicProvider(rawValue: providerRaw), provider.isAvailable {
            return provider.shortName
        }
        switch providerRaw.lowercased() {
        case MusicProvider.netease.rawValue: return "网易云"
        case MusicProvider.qq.rawValue: return "QQ音乐"
        case MusicProvider.kugou.rawValue: return "酷狗"
        case MusicProvider.qishui.rawValue: return "汽水"
        case MusicProvider.bodian.rawValue: return "波点"
        default: return providerRaw
        }
    }

    private func pluginMVProviders() -> Set<MusicProvider> {
        Set(MusicProvider.allCases.filter { provider in
            provider.supports(.musicVideo) && provider.platform is any PlatformMusicVideo
        })
    }

    func availableMVProviders(prioritizing own: MusicProvider) -> [MusicProvider] {
        var enabled = Array(pluginMVProviders())
        for fallback in NativeMusicVideoFallbackResolver.supportedProviders where !enabled.contains(fallback) {
            enabled.append(fallback)
        }
        let preferredOrder: [MusicProvider] = [own, .netease, .qq, .kugou]
        var ordered: [MusicProvider] = []
        for p in preferredOrder where enabled.contains(p) && !ordered.contains(p) {
            ordered.append(p)
        }
        for p in enabled where !ordered.contains(p) {
            ordered.append(p)
        }
        return ordered
    }

    /// Concurrently searches ALL enabled MV platforms (NetEase, QQ, Kugou) using installed `media.mv@1`
    /// plugins first and built-in native fallback resolvers when plugins lack `media.mv@1` or return empty.
    func searchMatchingMVs(
        for track: Track,
        forceRefresh: Bool = false
    ) async -> [MusicVideoMatchScorer.ScoredCandidate] {
        let key = Self.cacheKey(for: track)
        if !forceRefresh, let cached = candidateCache[key] {
            let ttl = cached.candidates.isEmpty ? negativeTTL : positiveTTL
            if Date().timeIntervalSince(cached.cachedAt) < ttl {
                return cached.candidates
            }
        }

        let pluginCapable = pluginMVProviders()
        let providers = availableMVProviders(prioritizing: track.provider)
        guard !providers.isEmpty else { return [] }

        let primaryArtist = track.artists.first?.name ?? track.artistNames
        var allHits: [MusicVideoSearchHit] = []

        // If the track already carries an explicit official NetEase mvID, include it immediately.
        if track.provider == .netease && track.mvID > 0 {
            allHits.append(MusicVideoSearchHit(
                id: String(track.mvID),
                providerRaw: MusicProvider.netease.rawValue,
                title: track.name,
                artist: track.artistNames,
                coverURL: track.album.picUrl,
                duration: track.duration,
                isOfficialDirect: true
            ))
        }

        // Fan out search across all enabled MV platforms concurrently so any platform track
        // (including public builds without `media.mv@1` plugins) discovers NetEase + QQ + Kugou MVs.
        await withTaskGroup(of: [MusicVideoSearchHit].self) { group in
            for provider in providers {
                let hasPluginMV = pluginCapable.contains(provider)
                group.addTask { @MainActor in
                    var collected: [MusicVideoSearchHit] = []
                    if hasPluginMV, let mvPlatform = provider.platform as? any PlatformMusicVideo {
                        // 1. If this is the track's own platform, try direct official song-to-MV lookup first.
                        if provider == track.provider {
                            if let directStream = try? await MusicProviderContext.scope(provider, {
                                try await mvPlatform.musicVideo(for: track, preferredResolution: 1080)
                            }) {
                                let streamKey = "\(provider.rawValue):\(directStream.id)"
                                self.streamCache[streamKey] = StreamCacheItem(stream: directStream, cachedAt: Date())
                                collected.append(MusicVideoSearchHit(
                                    id: directStream.id,
                                    providerRaw: provider.rawValue,
                                    title: directStream.title,
                                    artist: directStream.artist,
                                    coverURL: directStream.coverURL,
                                    duration: directStream.duration,
                                    isOfficialDirect: true
                                ))
                            }
                        }
                        // 2. Search MV catalog on this platform for additional / cross-platform versions.
                        if let hits = try? await MusicProviderContext.scope(provider, {
                            try await mvPlatform.searchMusicVideos(keyword: track.name, artist: primaryArtist, limit: 10)
                        }) {
                            collected.append(contentsOf: hits)
                        }
                    }

                    // 3. Built-in stateless fallback when no plugin declares `media.mv@1` (public builds)
                    //    or when a plugin search returned empty (e.g. guest QQ search_type=4).
                    if collected.isEmpty, NativeMusicVideoFallbackResolver.supports(provider) {
                        let fallbackHits = await NativeMusicVideoFallbackResolver.search(
                            provider: provider,
                            keyword: track.name,
                            artist: primaryArtist,
                            track: provider == track.provider ? track : nil,
                            limit: 8
                        )
                        collected.append(contentsOf: fallbackHits)
                    }
                    return collected
                }
            }
            for await batch in group {
                allHits.append(contentsOf: batch)
            }
        }

        let ranked = MusicVideoMatchScorer.rankCandidates(
            allHits,
            trackTitle: track.name,
            trackArtist: track.artistNames,
            trackDuration: track.duration,
            trackProvider: track.provider
        )
        let providerList = providers.map(\.rawValue).joined(separator: ",")
        RunLog.info(.playback, "MV 匹配《\(track.name)》(\(track.artistNames)) providers=[\(providerList)] raw=\(allHits.count) ranked=\(ranked.count)")
        candidateCache[key] = CandidateCacheItem(candidates: ranked, cachedAt: Date())
        return ranked
    }

    /// Resolves playable 480P/720P/1080P stream URLs for one specific verified MV candidate.
    func resolveStream(
        for candidate: MusicVideoMatchScorer.ScoredCandidate,
        preferredQuality: MVPreferredQuality? = nil,
        forceRefresh: Bool = false
    ) async -> MusicVideoStream? {
        let effectiveQuality = preferredQuality ?? SettingsManager.shared.mvPreferredQuality
        let streamKey = candidate.id
        if !forceRefresh, let cached = streamCache[streamKey] {
            let ttl = cached.stream != nil ? positiveTTL : negativeTTL
            if Date().timeIntervalSince(cached.cachedAt) < ttl {
                return cached.stream
            }
        }
        guard let provider = candidate.hit.provider else {
            return nil
        }

        if provider.supports(.musicVideo), let mvPlatform = provider.platform as? any PlatformMusicVideo {
            do {
                let stream = try await MusicProviderContext.scope(provider) {
                    try await mvPlatform.musicVideo(
                        byID: candidate.hit.id,
                        title: candidate.hit.title,
                        artist: candidate.hit.artist,
                        coverURL: candidate.hit.coverURL,
                        duration: candidate.hit.duration,
                        preferredResolution: effectiveQuality.resolutionValue
                    )
                }
                if let stream, !stream.variants.isEmpty {
                    streamCache[streamKey] = StreamCacheItem(stream: stream, cachedAt: Date())
                    return stream
                }
            } catch {}
        }

        if NativeMusicVideoFallbackResolver.supports(provider) {
            if let fallbackStream = await NativeMusicVideoFallbackResolver.resolveStream(
                provider: provider,
                mvID: candidate.hit.id,
                title: candidate.hit.title,
                artist: candidate.hit.artist,
                coverURL: candidate.hit.coverURL,
                duration: candidate.hit.duration
            ), !fallbackStream.variants.isEmpty {
                RunLog.info(.playback, "MV 原生解析 \(provider.rawValue):\(candidate.hit.id) -> \(fallbackStream.variants.count) 档清晰度")
                streamCache[streamKey] = StreamCacheItem(stream: fallbackStream, cachedAt: Date())
                return fallbackStream
            }
        }

        RunLog.warning(.playback, "MV 解析失败 \(provider.rawValue):\(candidate.hit.id) 无可用清晰度流")
        streamCache[streamKey] = StreamCacheItem(stream: nil, cachedAt: Date())
        return nil
    }

    func cachedStream(for track: Track) -> MusicVideoStream? {
        let key = Self.cacheKey(for: track)
        guard let cand = candidateCache[key]?.candidates.first,
              let item = streamCache[cand.id],
              let stream = item.stream,
              Date().timeIntervalSince(item.cachedAt) < positiveTTL else {
            return nil
        }
        return stream
    }

    /// Convenience helper resolving the highest-confidence strictly verified MV stream (used by MV background).
    func resolveMV(
        for track: Track,
        preferredQuality: MVPreferredQuality? = nil,
        forceRefresh: Bool = false
    ) async -> MusicVideoStream? {
        let candidates = await searchMatchingMVs(for: track, forceRefresh: forceRefresh)
        for candidate in candidates.prefix(3) {
            if Task.isCancelled { return nil }
            if let stream = await resolveStream(for: candidate, preferredQuality: preferredQuality, forceRefresh: forceRefresh) {
                return stream
            }
        }
        return nil
    }

    func clearCache() {
        candidateCache = [:]
        streamCache = [:]
    }
}

/// Global presenter so track rows, browsing pages, and Now Playing can open the native HD MV player cleanly.
@MainActor
final class MusicVideoPresentationController: ObservableObject {
    static let shared = MusicVideoPresentationController()
    @Published var presentedTrack: Track?
    @Published var startInFullScreen: Bool = false

    private init() {}

    func open(for track: Track, startInFullScreen: Bool = false) {
        self.startInFullScreen = startInFullScreen
        self.presentedTrack = track
    }

    func close() {
        presentedTrack = nil
        startInFullScreen = false
    }
}

/// Isolated observable loading/buffering state for MV badges, preventing buffer flickers
/// from re-rendering the entire 3,800-line `NowPlayingView` tree.
@MainActor
final class MVLoadingStatus: ObservableObject {
    @Published fileprivate(set) var isResolving: Bool = false
    @Published fileprivate(set) var isBuffering: Bool = false

    var isLoading: Bool { isResolving || isBuffering }
}

/// Unified zero-lag synchronized MV controller for Now Playing.
/// - Portrait: renders full-screen vertical MV behind live synced lyrics.
/// - Landscape / iPad / macOS: embeds clean widescreen MV stage directly in the Right (Lyrics) column.
/// - Uses fast keyframe seeking on explicit user scrub + gentle hardware rate-slew (`0.94x–1.06x`)
///   for drift correction (zero 500ms HTTP seek thrashing!) and strict audio mutual exclusion.
@MainActor
final class NowPlayingMVController: ObservableObject, ExternalMVPlaybackTransport {
    static let shared = NowPlayingMVController()

    /// Whether the user explicitly toggled inline MV ON on the Now Playing screen.
    @Published var isInlineMVActive: Bool = false
    @Published private(set) var activeTrackID: Int?
    @Published private(set) var candidates: [MusicVideoMatchScorer.ScoredCandidate] = []
    @Published private(set) var activeCandidateID: String?
    @Published private(set) var activeStream: MusicVideoStream?
    @Published private(set) var activeVariant: MusicVideoVariant?
    @Published private(set) var isVideoReady: Bool = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isControllingPlayerAudio: Bool = false
    @Published private(set) var currentTrackMVOffset: TimeInterval = 0

    let loadingStatus = MVLoadingStatus()

    /// Lazily allocated ONLY while an MV is actively playing; destroyed (`nil`) the moment
    /// MV is turned off, track switches with `mvAutoFollowNextTrack == false`, or master switch is disabled.
    private var _videoPlayer: AVPlayer?
    var activeVideoPlayer: AVPlayer? { _videoPlayer }

    private var loadTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var periodicTimeObserver: Any?
    private var isSeekingVideo = false
    private var lastLoadedTrackKey: String?
    private var lastActiveSurfaceVisible = false
    private var lastPreferHighQuality = false
    private var isExternalFullscreenHoldingPlayer = false
    private var failedCandidateIDs: Set<String> = []
    private var autoFailoverCount: Int = 0

    private init() {}

    private func ensureVideoPlayer() -> AVPlayer {
        if let existing = _videoPlayer { return existing }
        let p = AVPlayer()
        p.allowsExternalPlayback = true
        p.preventsDisplaySleepDuringVideoPlayback = false
        p.automaticallyWaitsToMinimizeStalling = true
        p.isMuted = true
        p.volume = 0
        _videoPlayer = p
        timeControlObservation = p.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate && self.activeVariant != nil
                if self.loadingStatus.isBuffering != waiting {
                    self.loadingStatus.isBuffering = waiting
                }
            }
        }
        return p
    }

    private func destroyVideoPlayer() {
        removePeriodicClockObserver()
        timeControlObservation = nil
        statusObservation = nil
        removeEndObserver()
        if let p = _videoPlayer {
            p.isMuted = true
            p.volume = 0
            p.pause()
            p.currentItem?.cancelPendingSeeks()
            p.replaceCurrentItem(with: nil)
        }
        _videoPlayer = nil
    }

    /// Invoked when the user turns OFF the master `mvFeatureEnabled` switch in Settings:
    /// immediately tears down every MV resource & AVPlayer instance for zero RAM & zero heat.
    func teardownCompletely(player: PlayerService) {
        isInlineMVActive = false
        stopAndRelease(player: player, resumeSongAudioIfControlling: isControllingPlayerAudio)
    }

    // MARK: - Per-Track MV Video Timing Offset (Solves Story/Live Intro Mismatch)

    private static func offsetKey(for trackID: Int) -> String {
        "mv.videoOffset.\(trackID)"
    }

    func savedMVOffset(for trackID: Int?) -> TimeInterval {
        guard let trackID else { return 0 }
        let val = UserDefaults.standard.double(forKey: Self.offsetKey(for: trackID))
        return val.isFinite ? min(max(val, -60), 60) : 0
    }

    func adjustMVOffset(by deltaSeconds: TimeInterval, for track: Track?, player: PlayerService) {
        guard let track else { return }
        let next = min(max((savedMVOffset(for: track.id) + deltaSeconds * 10).rounded() / 10, -60), 60)
        if abs(next) < 0.05 {
            UserDefaults.standard.removeObject(forKey: Self.offsetKey(for: track.id))
            currentTrackMVOffset = 0
            ToastCenter.shared.show("MV 画面时间已还原为默认对齐")
        } else {
            UserDefaults.standard.set(next, forKey: Self.offsetKey(for: track.id))
            currentTrackMVOffset = next
            let sign = next > 0 ? "+" : ""
            ToastCenter.shared.show("MV 画面已微调 \(sign)\(String(format: "%.1f", next)) 秒")
        }
        syncVideoClock(to: player, forceSeek: true, fastScrub: true)
    }

    func resetMVOffset(for track: Track?, player: PlayerService) {
        guard let track else { return }
        UserDefaults.standard.removeObject(forKey: Self.offsetKey(for: track.id))
        currentTrackMVOffset = 0
        ToastCenter.shared.show("MV 画面时间已还原")
        syncVideoClock(to: player, forceSeek: true, fastScrub: true)
    }

    // MARK: - ExternalMVPlaybackTransport

    var currentPlaybackTime: TimeInterval? {
        guard let t = _videoPlayer?.currentTime(), t.isValid && t.isNumeric else { return nil }
        let sec = CMTimeGetSeconds(t)
        return sec.isFinite ? max(0, sec) : nil
    }

    var isPlaying: Bool {
        (_videoPlayer?.rate ?? 0) > 0.01
    }

    var isWaitingForBuffer: Bool {
        _videoPlayer?.timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    var playbackRate: Float {
        max(0.25, Float(AudioStudioManager.shared.tuning.effectivePlaybackRate))
    }

    func play() {
        guard let vp = _videoPlayer else { return }
        let rate = playbackRate
        if abs(rate - 1.0) > 0.01 {
            vp.playImmediately(atRate: rate)
        } else {
            vp.play()
        }
    }

    func pause() {
        _videoPlayer?.pause()
    }

    func seek(to seconds: TimeInterval) {
        guard let vp = _videoPlayer else { return }
        vp.currentItem?.cancelPendingSeeks()
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let tolerance = CMTime(seconds: 0.15, preferredTimescale: 600)
        isSeekingVideo = true
        vp.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isSeekingVideo = false
            }
        }
    }

    func setVolume(_ volume: Float) {
        guard let vp = _videoPlayer else { return }
        guard isControllingPlayerAudio else {
            vp.isMuted = true
            vp.volume = 0
            return
        }
        vp.volume = min(max(0, volume), 1)
    }

    func muteExternalAudioImmediately() {
        removePeriodicClockObserver()
        isControllingPlayerAudio = false
        _videoPlayer?.isMuted = true
        _videoPlayer?.volume = 0
    }

    func stopAndMuteImmediately() {
        stopSyncLoop()
        isControllingPlayerAudio = false
        destroyVideoPlayer()
    }

    // MARK: - Synchronous Track-Switch Hook (Eliminates Dual Audio 100%)

    /// Invoked synchronously by `PlayerService.currentTrack.didSet` and `startPlaying` BEFORE any new
    /// track starts (including AutoMix / Gapless / Lock Screen / CarPlay / mini-player skips).
    /// Immediately mutes, pauses, cancels pending resolution, and unloads/destroys the old MV player.
    /// When `mvAutoFollowNextTrack` is OFF (default), turns off inline MV & frees 100% of AVPlayer memory.
    func handlePlayerTrackDidChange(to newTrack: Track?) {
        let newID = newTrack?.id
        if newID == nil || activeTrackID != newID {
            loadTask?.cancel()
            loadTask = nil
            stopSyncLoop()
            isControllingPlayerAudio = false
            destroyVideoPlayer()
            activeTrackID = nil
            activeVariant = nil
            activeStream = nil
            activeCandidateID = nil
            candidates = []
            isVideoReady = false
            errorMessage = nil
            loadingStatus.isResolving = false
            loadingStatus.isBuffering = false
            lastLoadedTrackKey = nil
        }
        if newTrack == nil || !SettingsManager.shared.mvAutoFollowNextTrack {
            if isInlineMVActive {
                isInlineMVActive = false
            }
        }
    }

    /// Invoked directly by `PlayerService.seek(to:)` on explicit user scrub / chorus jump.
    /// Fires ONCE per user seek (never 4x from lyricsResync!) with `cancelPendingSeeks()`.
    func handlePlayerExplicitSeek(to targetSeconds: TimeInterval, player: PlayerService) {
        guard activeVariant != nil, !isControllingPlayerAudio, !isExternalFullscreenHoldingPlayer else { return }
        guard SettingsManager.shared.mvSyncWithLyricsAndProgress else { return }
        syncVideoClock(to: player, explicitTargetSeconds: targetSeconds, forceSeek: true, fastScrub: true)
    }

    // MARK: - Lifecycle & Track Binding

    func isReady(for track: Track?) -> Bool {
        guard let track else { return false }
        return activeTrackID == track.id && activeVariant != nil && isVideoReady
    }

    func update(
        track: Track?,
        player: PlayerService,
        shouldRun: Bool,
        surfaceVisible: Bool,
        preferHighQuality: Bool
    ) {
        lastActiveSurfaceVisible = surfaceVisible
        lastPreferHighQuality = preferHighQuality
        guard shouldRun, let track else {
            stopAndRelease(player: player, resumeSongAudioIfControlling: isControllingPlayerAudio && !isExternalFullscreenHoldingPlayer)
            return
        }

        currentTrackMVOffset = savedMVOffset(for: track.id)
        let trackKey = MusicVideoService.cacheKey(for: track)
        if lastLoadedTrackKey != trackKey || activeTrackID != track.id {
            lastLoadedTrackKey = trackKey
            load(for: track, player: player, preferHighQuality: preferHighQuality, forceRefresh: false)
            return
        }

        applyAudioSourceMode(player: player, surfaceVisible: surfaceVisible)
        syncPlaybackState(player: player, surfaceVisible: surfaceVisible, forceSeek: false)
    }

    func toggleInlineMV(for track: Track?, player: PlayerService, preferHighQuality: Bool) {
        guard track != nil else { return }
        let turningOff = isInlineMVActive
        isInlineMVActive.toggle()
        if turningOff {
            // Turning MV off explicitly also clears any sticky background-MV flag so nothing keeps
            // preloading in the background when the user wants pure normal playback!
            if SettingsManager.shared.mvAsDynamicBackgroundEnabled {
                SettingsManager.shared.mvAsDynamicBackgroundEnabled = false
            }
            stopAndRelease(player: player, resumeSongAudioIfControlling: isControllingPlayerAudio)
        } else if let track {
            currentTrackMVOffset = savedMVOffset(for: track.id)
            if activeTrackID != track.id || activeVariant == nil {
                lastLoadedTrackKey = MusicVideoService.cacheKey(for: track)
                load(for: track, player: player, preferHighQuality: preferHighQuality, forceRefresh: false)
            }
        }
    }

    func setInlineMV(_ active: Bool, track: Track?, player: PlayerService, preferHighQuality: Bool = true) {
        guard isInlineMVActive != active else { return }
        toggleInlineMV(for: track, player: player, preferHighQuality: preferHighQuality)
    }

    func reload(for track: Track?, player: PlayerService) {
        guard let track else { return }
        lastLoadedTrackKey = MusicVideoService.cacheKey(for: track)
        load(for: track, player: player, preferHighQuality: lastPreferHighQuality, forceRefresh: true)
    }

    func selectCandidate(_ candidate: MusicVideoMatchScorer.ScoredCandidate, player: PlayerService) {
        loadTask?.cancel()
        loadingStatus.isResolving = true
        loadingStatus.isBuffering = true
        errorMessage = nil
        let targetTrackID = activeTrackID ?? player.currentTrack?.id
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let quality = self.effectiveQuality
            guard let resolved = await MusicVideoService.shared.resolveStream(
                for: candidate,
                preferredQuality: quality,
                forceRefresh: false
            ),
                  !Task.isCancelled,
                  let variant = MusicVideoService.selectVariant(from: resolved.variants, preferred: quality) else {
                self.loadingStatus.isResolving = false
                self.loadingStatus.isBuffering = false
                ToastCenter.shared.show("该 MV 源暂时无法播放，请尝试其他版本")
                return
            }
            self.installStream(
                resolved,
                variant: variant,
                candidateID: candidate.id,
                trackID: targetTrackID,
                player: player
            )
        }
    }

    func selectVariant(_ variant: MusicVideoVariant, player: PlayerService) {
        guard variant.id != activeVariant?.id, let stream = activeStream, let cid = activeCandidateID else { return }
        installStream(stream, variant: variant, candidateID: cid, trackID: activeTrackID, player: player)
        ToastCenter.shared.show("MV 清晰度已切换为 \(variant.label)")
    }

    func setAudioSourceMode(_ mode: MVAudioSourceMode, player: PlayerService) {
        SettingsManager.shared.mvAudioSourceMode = mode
        applyAudioSourceMode(player: player, surfaceVisible: lastActiveSurfaceVisible)
        if mode == .mvOriginalAudio {
            ToastCenter.shared.show("已切换为直接使用 MV 原声音轨")
        } else {
            ToastCenter.shared.show("已切换为跟随歌曲音源（MV 静音实时同步）")
        }
    }

    func setExternalFullscreenActive(_ active: Bool, player: PlayerService) {
        isExternalFullscreenHoldingPlayer = active
        if active {
            if isControllingPlayerAudio {
                let current = currentPlaybackTime
                detachMVAudio(player: player, resumeSongAudio: false, seekTo: current)
            }
            _videoPlayer?.isMuted = true
            _videoPlayer?.volume = 0
            _videoPlayer?.pause()
            stopSyncLoop()
        } else if activeVariant != nil {
            applyAudioSourceMode(player: player, surfaceVisible: lastActiveSurfaceVisible)
            syncPlaybackState(player: player, surfaceVisible: lastActiveSurfaceVisible, forceSeek: true)
        }
    }

    func onPlayerStateChanged(player: PlayerService, surfaceVisible: Bool) {
        lastActiveSurfaceVisible = surfaceVisible
        guard activeVariant != nil, !isExternalFullscreenHoldingPlayer else { return }
        syncPlaybackState(player: player, surfaceVisible: surfaceVisible, forceSeek: false)
    }

    // MARK: - Internal Resolution & Zero-Lag Sync

    private var effectiveQuality: MVPreferredQuality {
        let userPref = SettingsManager.shared.mvPreferredQuality
        if lastPreferHighQuality { return userPref }
        // Vertical background behind translucent scrim & lyrics: 720P cuts bandwidth & GPU heat by >50%!
        return userPref == .p480 ? .p480 : .p720
    }

    private func load(for track: Track, player: PlayerService, preferHighQuality: Bool, forceRefresh: Bool) {
        loadTask?.cancel()
        loadTask = nil
        stopSyncLoop()
        if isControllingPlayerAudio {
            detachMVAudio(player: player, resumeSongAudio: false, seekTo: nil)
        }
        destroyVideoPlayer()

        activeTrackID = track.id
        currentTrackMVOffset = savedMVOffset(for: track.id)
        candidates = []
        activeCandidateID = nil
        activeStream = nil
        activeVariant = nil
        failedCandidateIDs = []
        autoFailoverCount = 0
        isVideoReady = false
        errorMessage = nil
        loadingStatus.isResolving = true
        loadingStatus.isBuffering = false

        let trackID = track.id
        let preferredQuality = preferHighQuality
            ? SettingsManager.shared.mvPreferredQuality
            : (SettingsManager.shared.mvPreferredQuality == .p480 ? .p480 : .p720)

        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let matched = await MusicVideoService.shared.searchMatchingMVs(for: track, forceRefresh: forceRefresh)
            guard !Task.isCancelled, self.activeTrackID == trackID, player.currentTrack?.id == trackID else { return }
            self.candidates = matched
            guard !matched.isEmpty else {
                self.loadingStatus.isResolving = false
                self.loadingStatus.isBuffering = false
                self.reportPlaybackFailure("暂无《\(track.name)》的官方 MV", dismissPortraitInline: true)
                return
            }

            for candidate in matched.prefix(4) {
                if Task.isCancelled || self.activeTrackID != trackID || player.currentTrack?.id != trackID { return }
                if let resolved = await MusicVideoService.shared.resolveStream(
                    for: candidate,
                    preferredQuality: preferredQuality,
                    forceRefresh: forceRefresh
                ),
                   let variant = MusicVideoService.selectVariant(from: resolved.variants, preferred: preferredQuality) {
                    guard !Task.isCancelled, self.activeTrackID == trackID, player.currentTrack?.id == trackID else { return }
                    self.installStream(
                        resolved,
                        variant: variant,
                        candidateID: candidate.id,
                        trackID: trackID,
                        player: player
                    )
                    return
                }
            }

            guard !Task.isCancelled, self.activeTrackID == trackID else { return }
            self.loadingStatus.isResolving = false
            self.loadingStatus.isBuffering = false
            self.reportPlaybackFailure("暂无《\(track.name)》的可播放官方 MV", dismissPortraitInline: true)
        }
    }

    private func reportPlaybackFailure(_ message: String, dismissPortraitInline: Bool) {
        errorMessage = message
        // Portrait iPhone renders NowPlayingView without an inline error card; show a toast and
        // reset the active pill so tapping MV never silently fails with a stuck highlighted button.
        if !lastPreferHighQuality {
            ToastCenter.shared.show(message)
            if dismissPortraitInline && isInlineMVActive {
                isInlineMVActive = false
            }
        }
    }

    private func tryNextCandidateAfterFailure(failedCandidateID: String?, trackID: Int?, player: PlayerService) {
        if let failedCandidateID {
            failedCandidateIDs.insert(failedCandidateID)
        }
        guard autoFailoverCount < 2,
              let trackID,
              activeTrackID == trackID,
              player.currentTrack?.id == trackID,
              let nextCandidate = candidates.first(where: { !failedCandidateIDs.contains($0.id) }) else {
            reportPlaybackFailure("MV 视频流加载失败，请切换其他版本重试", dismissPortraitInline: true)
            return
        }
        autoFailoverCount += 1
        let quality = effectiveQuality
        loadingStatus.isResolving = true
        loadingStatus.isBuffering = true
        loadTask?.cancel()
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let resolved = await MusicVideoService.shared.resolveStream(
                for: nextCandidate,
                preferredQuality: quality,
                forceRefresh: true
            ),
               !Task.isCancelled,
               self.activeTrackID == trackID,
               player.currentTrack?.id == trackID,
               let variant = MusicVideoService.selectVariant(from: resolved.variants, preferred: quality) {
                self.installStream(
                    resolved,
                    variant: variant,
                    candidateID: nextCandidate.id,
                    trackID: trackID,
                    player: player
                )
            } else if !Task.isCancelled, self.activeTrackID == trackID {
                self.loadingStatus.isResolving = false
                self.loadingStatus.isBuffering = false
                self.tryNextCandidateAfterFailure(failedCandidateID: nextCandidate.id, trackID: trackID, player: player)
            }
        }
    }

    private func installStream(
        _ resolved: MusicVideoStream,
        variant: MusicVideoVariant,
        candidateID: String,
        trackID: Int?,
        player: PlayerService
    ) {
        // Guard against race if user switched tracks right as stream finished resolving!
        if let trackID, let currentID = player.currentTrack?.id, trackID != currentID {
            return
        }

        activeTrackID = trackID
        activeCandidateID = candidateID
        activeStream = resolved
        activeVariant = variant
        errorMessage = nil
        loadingStatus.isResolving = false
        isVideoReady = false
        loadingStatus.isBuffering = true
        let vp = ensureVideoPlayer()
        vp.preventsDisplaySleepDuringVideoPlayback = lastPreferHighQuality
        vp.isMuted = true
        vp.volume = 0

        let item: AVPlayerItem
        if variant.headers.isEmpty {
            item = AVPlayerItem(url: variant.url)
        } else {
            item = AVPlayerItem(asset: AVURLAsset(url: variant.url, options: ["AVURLAssetHTTPHeaderFieldsKey": variant.headers]))
        }
        item.preferredForwardBufferDuration = 5

        statusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self, let vp = self._videoPlayer, vp.currentItem === observedItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    let firstReady = !self.isVideoReady
                    self.isVideoReady = true
                    self.loadingStatus.isBuffering = vp.timeControlStatus == .waitingToPlayAtSpecifiedRate
                    if firstReady && SettingsManager.shared.mvSyncWithLyricsAndProgress && !self.isControllingPlayerAudio {
                        self.syncVideoClock(to: player, forceSeek: true, fastScrub: true)
                    }
                    self.applyAudioSourceMode(player: player, surfaceVisible: self.lastActiveSurfaceVisible)
                    self.syncPlaybackState(player: player, surfaceVisible: self.lastActiveSurfaceVisible, forceSeek: false)
                case .failed:
                    self.isVideoReady = false
                    self.loadingStatus.isBuffering = false
                    self.tryNextCandidateAfterFailure(failedCandidateID: candidateID, trackID: trackID, player: player)
                default:
                    self.loadingStatus.isBuffering = true
                }
            }
        }

        removeEndObserver()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isControllingPlayerAudio {
                    player.advanceFromExternalMVEnd()
                } else if !SettingsManager.shared.mvSyncWithLyricsAndProgress {
                    self._videoPlayer?.seek(to: .zero)
                    if player.isPlaying && self.lastActiveSurfaceVisible {
                        self.play()
                    }
                }
            }
        }

        vp.replaceCurrentItem(with: item)
    }

    private func applyAudioSourceMode(player: PlayerService, surfaceVisible: Bool) {
        guard let vp = _videoPlayer, activeVariant != nil, isVideoReady, !isExternalFullscreenHoldingPlayer else { return }
        guard activeTrackID == player.currentTrack?.id else {
            stopAndMuteImmediately()
            return
        }

        let wantsMVAudio = SettingsManager.shared.mvAudioSourceMode == .mvOriginalAudio
            && (isInlineMVActive || SettingsManager.shared.mvAsDynamicBackgroundEnabled)

        if wantsMVAudio {
            if !isControllingPlayerAudio {
                let startAt = player.livePlaybackTime
                let shouldPlay = player.isPlaying
                player.attachExternalMVTransport(self)
                isControllingPlayerAudio = true
                vp.isMuted = false
                vp.volume = player.volume
                stopSyncLoop()
                installPeriodicClockObserver(player: player)
                if SettingsManager.shared.mvSyncWithLyricsAndProgress, startAt > 0.4 {
                    seek(to: startAt)
                }
                if shouldPlay {
                    play()
                }
            } else {
                vp.isMuted = false
                vp.volume = player.volume
            }
        } else {
            if isControllingPlayerAudio {
                let handoffTime = currentPlaybackTime
                let wasPlaying = isPlaying || player.isPlaying
                detachMVAudio(player: player, resumeSongAudio: wasPlaying, seekTo: handoffTime)
            }
            vp.isMuted = true
            vp.volume = 0
            if surfaceVisible && player.isPlaying {
                startGentleSyncLoop(player: player)
            } else {
                stopSyncLoop()
            }
        }
    }

    private func detachMVAudio(player: PlayerService, resumeSongAudio: Bool, seekTo time: TimeInterval?) {
        removePeriodicClockObserver()
        isControllingPlayerAudio = false
        _videoPlayer?.isMuted = true
        _videoPlayer?.volume = 0
        player.detachExternalMVTransport(resumeAudio: resumeSongAudio, seekTo: time)
    }

    private func syncPlaybackState(player: PlayerService, surfaceVisible: Bool, forceSeek: Bool) {
        guard let vp = _videoPlayer, activeVariant != nil, isVideoReady, !isExternalFullscreenHoldingPlayer else { return }
        guard activeTrackID == player.currentTrack?.id else {
            stopAndMuteImmediately()
            return
        }

        if isControllingPlayerAudio {
            vp.isMuted = false
            vp.volume = player.volume
            if player.isPlaying && vp.rate < 0.01 {
                play()
            } else if !player.isPlaying && vp.rate > 0.01 {
                vp.pause()
            }
            return
        }

        // Strict guarantee: whenever song audio owns playback, MV video is 100% muted!
        vp.isMuted = true
        vp.volume = 0

        guard surfaceVisible else {
            vp.pause()
            stopSyncLoop()
            return
        }

        if forceSeek && SettingsManager.shared.mvSyncWithLyricsAndProgress {
            syncVideoClock(to: player, forceSeek: true, fastScrub: true)
        }

        if player.isPlaying {
            if vp.rate < 0.01 {
                play()
            }
            startGentleSyncLoop(player: player)
        } else {
            vp.pause()
            stopSyncLoop()
        }
    }

    private func currentMVDuration() -> TimeInterval? {
        if let itemDur = _videoPlayer?.currentItem?.duration, itemDur.isValid && itemDur.isNumeric {
            let s = CMTimeGetSeconds(itemDur)
            if s.isFinite && s > 2 { return s }
        }
        if let streamDur = activeStream?.duration, streamDur > 2 {
            return streamDur
        }
        return nil
    }

    private func syncVideoClock(
        to player: PlayerService,
        explicitTargetSeconds: TimeInterval? = nil,
        forceSeek: Bool,
        fastScrub: Bool
    ) {
        guard let vp = _videoPlayer, !isControllingPlayerAudio, activeVariant != nil, isVideoReady else { return }
        guard SettingsManager.shared.mvSyncWithLyricsAndProgress else { return }

        let baseSongTime = explicitTargetSeconds ?? player.livePlaybackTime
        let shiftedSongTime = max(0, baseSongTime + currentTrackMVOffset)
        let target = MusicVideoService.syncedTargetTime(
            songTime: shiftedSongTime,
            songDuration: player.duration,
            mvDuration: currentMVDuration()
        )
        let current = currentPlaybackTime ?? 0
        let delta = target - current
        let absDrift = abs(delta)

        if !forceSeek {
            let baseRate = playbackRate
            if absDrift <= 0.28 {
                if player.isPlaying && abs(vp.rate - baseRate) > 0.015 {
                    vp.rate = baseRate
                }
                return
            } else if absDrift <= 2.2, player.isPlaying, !player.isBuffering {
                let factor = Float(1.0 + min(max(delta * 0.055, -0.075), 0.075))
                vp.rate = baseRate * factor
                return
            }
        }

        vp.currentItem?.cancelPendingSeeks()
        let cmTarget = CMTime(seconds: target, preferredTimescale: 600)
        let tolSeconds = fastScrub ? 0.28 : 0.45
        let tolerance = CMTime(seconds: tolSeconds, preferredTimescale: 600)
        isSeekingVideo = true
        let shouldResumePlay = player.isPlaying && lastActiveSurfaceVisible
        vp.seek(to: cmTarget, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSeekingVideo = false
                if finished && shouldResumePlay && !self.isControllingPlayerAudio && (self._videoPlayer?.rate ?? 0) < 0.01 {
                    self.play()
                }
            }
        }
    }

    private func startGentleSyncLoop(player: PlayerService) {
        guard syncTask == nil else { return }
        syncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2000))
                guard !Task.isCancelled, let self, let vp = self._videoPlayer else { break }
                guard !self.isControllingPlayerAudio,
                      !self.isExternalFullscreenHoldingPlayer,
                      self.lastActiveSurfaceVisible,
                      self.activeVariant != nil,
                      self.isVideoReady else {
                    break
                }
                guard self.activeTrackID == player.currentTrack?.id else {
                    self.stopAndMuteImmediately()
                    break
                }
                if player.isPlaying {
                    if !self.isSeekingVideo {
                        if vp.rate < 0.01 {
                            self.play()
                        }
                        self.syncVideoClock(to: player, forceSeek: false, fastScrub: false)
                    }
                } else {
                    vp.pause()
                }
            }
            self?.syncTask = nil
        }
    }

    private func stopSyncLoop() {
        syncTask?.cancel()
        syncTask = nil
    }

    private func installPeriodicClockObserver(player: PlayerService) {
        removePeriodicClockObserver()
        guard let vp = _videoPlayer else { return }
        let interval = CMTime(seconds: 0.12, preferredTimescale: 600)
        periodicTimeObserver = vp.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.isControllingPlayerAudio, let vp = self._videoPlayer else { return }
                guard self.activeTrackID == player.currentTrack?.id else {
                    self.stopAndMuteImmediately()
                    return
                }
                let sec = CMTimeGetSeconds(time)
                guard sec.isFinite && sec >= 0 else { return }
                player.updateExternalMVClock(
                    time: sec,
                    duration: self.currentMVDuration(),
                    isPlaying: vp.rate > 0.01,
                    rate: Double(max(0.25, vp.rate))
                )
            }
        }
    }

    private func removePeriodicClockObserver() {
        if let observer = periodicTimeObserver, let vp = _videoPlayer {
            vp.removeTimeObserver(observer)
        }
        periodicTimeObserver = nil
    }

    private func removeEndObserver() {
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
    }

    func stopAndRelease(player: PlayerService, resumeSongAudioIfControlling: Bool) {
        loadTask?.cancel()
        loadTask = nil
        stopSyncLoop()
        let handoffTime = currentPlaybackTime
        if isControllingPlayerAudio {
            detachMVAudio(player: player, resumeSongAudio: resumeSongAudioIfControlling, seekTo: handoffTime)
        }
        destroyVideoPlayer()
        activeTrackID = nil
        candidates = []
        activeCandidateID = nil
        activeStream = nil
        activeVariant = nil
        loadingStatus.isResolving = false
        loadingStatus.isBuffering = false
        isVideoReady = false
        errorMessage = nil
        lastLoadedTrackKey = nil
    }
}
