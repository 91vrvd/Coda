import CommonCrypto
import CryptoKit
import Foundation

// MARK: - Models

struct NeteasePodcastRadio: Identifiable, Hashable, Codable, Sendable {
    let id: Int
    let name: String
    let picURL: String?
    let desc: String
    let category: String
    let programCount: Int
    let subCount: Int
    let djName: String
    let djUserID: Int
    let djAvatarURL: String?
    let lastProgramName: String?
    var isSubscribed: Bool
}

struct NeteasePodcastEpisode: Identifiable, Hashable, Codable, Sendable {
    let id: Int
    let mainSongID: Int
    let name: String
    let description: String
    let coverURL: String?
    let durationMS: Int
    let listenerCount: Int
    let likedCount: Int
    let createTimeMS: Int64
    let serialNum: Int
    let djName: String
    let djUserID: Int
    let radioID: Int
    let radioName: String

    var durationSeconds: TimeInterval {
        TimeInterval(max(0, durationMS)) / 1000.0
    }

    var createdDate: Date? {
        guard createTimeMS > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(createTimeMS) / 1000.0)
    }

    /// Maps this podcast episode into a native NetEase `Track` using `mainSongID`,
    /// allowing playback through Coda's standard NetEase audio pipeline, queue,
    /// CarPlay, Lock Screen, and sleep timer.
    @MainActor
    func makeTrack(radioCoverURL: String? = nil) -> Track {
        let coverString = coverURL ?? radioCoverURL
        let cover = coverString.flatMap(URL.init(string:))
        let resolvedDJ = djName.isEmpty ? radioName : djName
        let song = ProviderSong(
            id: mainSongID,
            name: name,
            artists: resolvedDJ,
            album: radioName,
            coverURL: cover,
            duration: durationSeconds,
            reference: .plugin(.netease, [
                PluginData.handleKey: .string(String(mainSongID)),
                "kind": .string("podcast")
            ]),
            fee: 0
        )
        if let registered = try? PlatformCatalogStore.shared.register(song) {
            return registered
        }
        return Track(
            id: mainSongID,
            song: song,
            artists: [ArtistRef(id: djUserID, name: resolvedDJ)],
            album: AlbumRef(id: radioID, name: radioName, picUrl: coverString)
        )
    }
}

// MARK: - NetEase WeAPI Podcast Client

enum NeteasePodcastAPIError: LocalizedError {
    case notSignedIn
    case invalidResponse
    case serverError(Int, String?)

    var errorDescription: String? {
        switch self {
        case .notSignedIn:
            return String(localized: "请先登录网易云音乐账号以读取个人播客")
        case .invalidResponse:
            return String(localized: "网易云播客数据解析失败，请稍后重试")
        case .serverError(let code, let message):
            if let message, !message.isEmpty { return message }
            return String(localized: "网易云播客接口返回错误（\(code)）")
        }
    }
}

enum NeteasePodcastClient {
    private static let weapiBaseURL = "https://music.163.com/weapi"
    private static let eapiBaseURL = "https://interface.music.163.com/eapi"
    private static let webUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36"
    private static let eapiUA = "NeteaseMusic 9.0.90/5038 (iPhone; iOS 16.2; zh_CN)"
    private static let eapiKey = "e82ckenh8dichen8"
    private static let eapiSeparator = "-36cd479b6b5-"
    private static let weapiPresetKey = "0CoJUm6Qyw8W8jud"
    private static let weapiIV = "0102030405060708"
    private static let weapiSecretKey = "kumone2026abcDEF"
    private static let weapiEncSecKey =
        "38cef2efdbcc1cfd6a44d81620dae5d23091f50ef27e01a1b1bb7e998e0fde2d" +
        "7ab6002a9e79a3c195f661cbde80e21e6245997b11b54d28407115822f95d447" +
        "7cc06b5a77de46fab6568410abf1229abef81b4c8588f386149010d190bb0b04" +
        "f064be330bd877a4d4b99514febbdb4335b10744b13d9f7ee24d314d6e62cdc9"

    struct Session: Sendable {
        let musicU: String
        let csrf: String
        let userID: String?
    }

    @MainActor
    static func currentSession() -> Session? {
        let live = MusicProvider.netease.platform.sessionCredentials
        let saved = MusicAccountManager.shared.accounts.first(where: { $0.provider == .netease })?.credentials ?? [:]
        let musicU = nonEmpty(live["MUSIC_U"]) ?? nonEmpty(saved["MUSIC_U"])
        guard let musicU else { return nil }
        let csrf = nonEmpty(live["__csrf"]) ?? nonEmpty(saved["__csrf"]) ?? ""
        let liveUID = AccountStore.shared.provider == .netease ? AccountStore.shared.profile.map { String($0.userId) } : nil
        let aggUID = AggregateMode.shared.userID(of: .netease)
        let userID = nonEmpty(live["userid"]) ?? nonEmpty(liveUID) ?? nonEmpty(aggUID) ?? nonEmpty(saved["userid"])
        return Session(musicU: musicU, csrf: csrf, userID: userID)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    // MARK: - Endpoints

    static func fetchSubscribedRadios(session: Session, limit: Int = 100, offset: Int = 0) async throws -> [NeteasePodcastRadio] {
        let payload: [String: Any] = ["limit": limit, "offset": offset, "total": true]
        let json = try await postEapiWithWeapiFallback(path: "/djradio/get/subed", payload: payload, session: session)
        let list = (json["djRadios"] as? [[String: Any]]) ?? (json["data"] as? [[String: Any]]) ?? []
        return list.compactMap { parseRadio($0, defaultSubscribed: true) }
    }

    static func fetchCreatedRadios(session: Session, userID: Int) async throws -> [NeteasePodcastRadio] {
        let json = try await postEapiWithWeapiFallback(
            path: "/dj/radio/get",
            payload: ["userId": userID],
            session: session
        )
        let list = (json["djRadios"] as? [[String: Any]]) ?? []
        return list.compactMap { parseRadio($0, defaultSubscribed: false) }
    }

    static func fetchRecommendedRadios(session: Session, limit: Int = 12) async throws -> [NeteasePodcastRadio] {
        let candidates: [(path: String, payload: [String: Any])] = [
            ("/djradio/personalize/rcmd", ["limit": limit]),
            ("/djradio/recommend/v1", [:]),
            ("/djradio/hot/v1", ["limit": limit, "offset": 0])
        ]
        for candidate in candidates {
            if let json = try? await postEapiWithWeapiFallback(path: candidate.path, payload: candidate.payload, session: session) {
                let list = (json["djRadios"] as? [[String: Any]]) ?? (json["data"] as? [[String: Any]]) ?? []
                let parsed = list.compactMap { parseRadio($0, defaultSubscribed: false) }
                if !parsed.isEmpty { return Array(parsed.prefix(limit)) }
            }
        }
        return []
    }

    static func fetchEpisodes(
        radioID: Int,
        session: Session,
        limit: Int = 100,
        offset: Int = 0,
        asc: Bool = false
    ) async throws -> (episodes: [NeteasePodcastEpisode], total: Int, hasMore: Bool) {
        let json = try await postEapiWithWeapiFallback(
            path: "/dj/program/byradio",
            payload: ["radioId": radioID, "limit": limit, "offset": offset, "asc": asc],
            session: session
        )
        let rawList = (json["programs"] as? [[String: Any]]) ?? []
        let episodes = rawList.compactMap { parseEpisode($0, fallbackRadioID: radioID) }
        let total = intValue(json["count"]) ?? episodes.count
        let hasMore = (json["more"] as? Bool) ?? false
        return (episodes, total, hasMore)
    }

    static func setSubscribed(radioID: Int, subscribe: Bool, session: Session) async throws {
        _ = try await postEapiWithWeapiFallback(
            path: subscribe ? "/djradio/sub" : "/djradio/unsub",
            payload: ["id": radioID],
            session: session
        )
    }

    static func searchPodcasts(keyword: String, session: Session, limit: Int = 30) async throws -> [NeteasePodcastRadio] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let json = try await postEapiWithWeapiFallback(
            path: "/search/get",
            payload: ["s": trimmed, "type": 1009, "limit": limit, "offset": 0],
            session: session
        )
        let result = json["result"] as? [String: Any]
        let list = (result?["djRadios"] as? [[String: Any]]) ?? []
        return list.compactMap { parseRadio($0, defaultSubscribed: false) }
    }

    // MARK: - EAPI + WeAPI Transport & Encryption

    static func encryptEapiParams(apiPath: String, jsonText: String) -> String? {
        let md5Input = "nobody\(apiPath)use\(jsonText)md5forencrypt"
        let digest = Insecure.MD5.hash(data: Data(md5Input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let plain = "\(apiPath)\(eapiSeparator)\(jsonText)\(eapiSeparator)\(digest)"
        return aes128ECBEncryptHex(plain: Data(plain.utf8), key: eapiKey)?.uppercased()
    }

    static func encryptWeapiForm(jsonText: String) -> (params: String, encSecKey: String)? {
        guard let first = aes128CBCEncryptBase64(plain: Data(jsonText.utf8), key: weapiPresetKey, iv: weapiIV),
              let second = aes128CBCEncryptBase64(plain: Data(first.utf8), key: weapiSecretKey, iv: weapiIV) else {
            return nil
        }
        return (second, weapiEncSecKey)
    }

    private static func aes128ECBEncryptHex(plain: Data, key: String) -> String? {
        let keyData = Data(key.utf8)
        guard keyData.count == kCCKeySizeAES128 else { return nil }
        let outCapacity = plain.count + kCCBlockSizeAES128
        var outBytes = [UInt8](repeating: 0, count: outCapacity)
        var outLength: size_t = 0
        let status = plain.withUnsafeBytes { plainBuf in
            keyData.withUnsafeBytes { keyBuf in
                CCCrypt(
                    CCOperation(kCCEncrypt),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
                    keyBuf.baseAddress,
                    kCCKeySizeAES128,
                    nil,
                    plainBuf.baseAddress,
                    plain.count,
                    &outBytes,
                    outCapacity,
                    &outLength
                )
            }
        }
        guard status == kCCSuccess else { return nil }
        return outBytes.prefix(outLength).map { String(format: "%02X", $0) }.joined()
    }

    private static func aes128CBCEncryptBase64(plain: Data, key: String, iv: String) -> String? {
        let keyData = Data(key.utf8)
        let ivData = Data(iv.utf8)
        guard keyData.count == kCCKeySizeAES128, ivData.count == kCCBlockSizeAES128 else { return nil }
        let outCapacity = plain.count + kCCBlockSizeAES128
        var outBytes = [UInt8](repeating: 0, count: outCapacity)
        var outLength: size_t = 0
        let status = plain.withUnsafeBytes { plainBuf in
            keyData.withUnsafeBytes { keyBuf in
                ivData.withUnsafeBytes { ivBuf in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBuf.baseAddress,
                        kCCKeySizeAES128,
                        ivBuf.baseAddress,
                        plainBuf.baseAddress,
                        plain.count,
                        &outBytes,
                        outCapacity,
                        &outLength
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(outBytes.prefix(outLength)).base64EncodedString()
    }

    private static func rfc3986Encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func postEapiWithWeapiFallback(path: String, payload: [String: Any], session: Session) async throws -> [String: Any] {
        do {
            return try await postEapi(path: path, payload: payload, session: session)
        } catch {
            return try await postWeapi(path: path, payload: payload, session: session)
        }
    }

    private static func postEapi(path: String, payload: [String: Any], session: Session) async throws -> [String: Any] {
        let nowMS = Int64(Date().timeIntervalSince1970 * 1000)
        let requestID = "\(nowMS)_\(String(format: "%04d", Int.random(in: 0..<10000)))"
        let buildVer = String(nowMS / 1000)
        let header: [String: Any] = [
            "os": "ios",
            "appver": "9.0.90",
            "osver": "16.2",
            "versioncode": "140",
            "mobilename": "",
            "buildver": buildVer,
            "resolution": "1920x1080",
            "channel": "distribution",
            "requestId": requestID,
            "__csrf": session.csrf,
            "MUSIC_U": session.musicU
        ]
        var bodyMap = payload
        bodyMap["header"] = header
        bodyMap["e_r"] = false

        let jsonData = try JSONSerialization.data(withJSONObject: bodyMap, options: [])
        guard let jsonText = String(data: jsonData, encoding: .utf8),
              let params = encryptEapiParams(apiPath: "/api" + path, jsonText: jsonText),
              let url = URL(string: eapiBaseURL + path) else {
            throw NeteasePodcastAPIError.invalidResponse
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(eapiUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var cookieParts = [
            "MUSIC_U=\(session.musicU)",
            "os=ios",
            "appver=9.0.90",
            "osver=16.2",
            "versioncode=140",
            "buildver=\(buildVer)",
            "resolution=1920x1080",
            "channel=distribution",
            "requestId=\(requestID)"
        ]
        if !session.csrf.isEmpty { cookieParts.append("__csrf=\(session.csrf)") }
        request.setValue(cookieParts.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        request.httpBody = Data("params=\(rfc3986Encode(params))".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NeteasePodcastAPIError.invalidResponse
        }
        if let code = intValue(json["code"]), code != 200 {
            throw NeteasePodcastAPIError.serverError(code, json["message"] as? String ?? json["msg"] as? String)
        }
        return json
    }

    private static func postWeapi(path: String, payload: [String: Any], session: Session) async throws -> [String: Any] {
        var bodyMap = payload
        bodyMap["csrf_token"] = session.csrf
        let jsonData = try JSONSerialization.data(withJSONObject: bodyMap, options: [])
        guard let jsonText = String(data: jsonData, encoding: .utf8),
              let form = encryptWeapiForm(jsonText: jsonText) else {
            throw NeteasePodcastAPIError.invalidResponse
        }

        var urlString = weapiBaseURL + path
        if !session.csrf.isEmpty {
            urlString += (urlString.contains("?") ? "&" : "?") + "csrf_token=" + rfc3986Encode(session.csrf)
        }
        guard let url = URL(string: urlString) else { throw NeteasePodcastAPIError.invalidResponse }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(webUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var cookieParts = ["MUSIC_U=\(session.musicU)", "os=pc", "appver=3.1.17"]
        if !session.csrf.isEmpty { cookieParts.append("__csrf=\(session.csrf)") }
        request.setValue(cookieParts.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        let encodedBody = "params=\(rfc3986Encode(form.params))&encSecKey=\(rfc3986Encode(form.encSecKey))"
        request.httpBody = Data(encodedBody.utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NeteasePodcastAPIError.invalidResponse
        }
        if let code = intValue(json["code"]), code != 200 {
            throw NeteasePodcastAPIError.serverError(code, json["message"] as? String ?? json["msg"] as? String)
        }
        return json
    }

    // MARK: - JSON Parsing

    static func parseRadio(_ dict: [String: Any], defaultSubscribed: Bool) -> NeteasePodcastRadio? {
        guard let id = intValue(dict["id"]), id > 0 else { return nil }
        let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return nil }
        let dj = dict["dj"] as? [String: Any]
        let djName = (dj?["nickname"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let djUID = intValue(dj?["userId"]) ?? 0
        let djAvatar = httpsURL(dj?["avatarUrl"] as? String)
        let pic = httpsURL(dict["picUrl"] as? String ?? dict["intervenePicUrl"] as? String)
        let desc = (dict["desc"] as? String ?? dict["rcmdText"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let category = (dict["category"] as? String ?? dict["secondCategory"] as? String ?? "播客").trimmingCharacters(in: .whitespacesAndNewlines)
        let programCount = intValue(dict["programCount"]) ?? 0
        let subCount = intValue(dict["subCount"]) ?? 0
        let lastProgramName = (dict["lastProgramName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let subscribed = (dict["subed"] as? Bool) ?? defaultSubscribed
        return NeteasePodcastRadio(
            id: id,
            name: name,
            picURL: pic,
            desc: desc,
            category: category.isEmpty ? "播客" : category,
            programCount: programCount,
            subCount: subCount,
            djName: djName,
            djUserID: djUID,
            djAvatarURL: djAvatar,
            lastProgramName: lastProgramName?.isEmpty == false ? lastProgramName : nil,
            isSubscribed: subscribed
        )
    }

    static func parseEpisode(_ dict: [String: Any], fallbackRadioID: Int) -> NeteasePodcastEpisode? {
        guard let id = intValue(dict["id"]), id > 0 else { return nil }
        let mainSong = dict["mainSong"] as? [String: Any]
        let mainSongID = intValue(mainSong?["id"]) ?? intValue(dict["mainTrackId"]) ?? 0
        guard mainSongID > 0 else { return nil }
        let name = (dict["name"] as? String ?? mainSong?["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let dj = dict["dj"] as? [String: Any]
        let radio = dict["radio"] as? [String: Any]
        let durationMS = intValue(dict["duration"]) ?? intValue(mainSong?["duration"]) ?? 0
        let cover = httpsURL(dict["coverUrl"] as? String ?? (mainSong?["album"] as? [String: Any])?["picUrl"] as? String ?? radio?["picUrl"] as? String)
        let createTime = int64Value(dict["createTime"]) ?? 0
        return NeteasePodcastEpisode(
            id: id,
            mainSongID: mainSongID,
            name: name,
            description: (dict["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            coverURL: cover,
            durationMS: durationMS,
            listenerCount: intValue(dict["listenerCount"]) ?? 0,
            likedCount: intValue(dict["likedCount"]) ?? 0,
            createTimeMS: createTime,
            serialNum: intValue(dict["serialNum"]) ?? 0,
            djName: (dj?["nickname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            djUserID: intValue(dj?["userId"]) ?? 0,
            radioID: intValue(radio?["id"]) ?? fallbackRadioID,
            radioName: (radio?["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let v = raw as? Int { return v }
        if let v = raw as? NSNumber { return v.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func int64Value(_ raw: Any?) -> Int64? {
        if let v = raw as? Int64 { return v }
        if let v = raw as? Int { return Int64(v) }
        if let v = raw as? NSNumber { return v.int64Value }
        if let s = raw as? String { return Int64(s) }
        return nil
    }

    private static func httpsURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst("http://".count) }
        return trimmed
    }
}

// MARK: - Observable Store

@MainActor
final class NeteasePodcastStore: ObservableObject {
    static let shared = NeteasePodcastStore()

    @Published private(set) var subscribedRadios: [NeteasePodcastRadio] = []
    @Published private(set) var createdRadios: [NeteasePodcastRadio] = []
    @Published private(set) var recommendedRadios: [NeteasePodcastRadio] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var lastLoadedAt: Date?
    private var lastSessionKey: String?
    private let cacheLifetime: TimeInterval = 300

    private init() {}

    var isSignedIn: Bool {
        NeteasePodcastClient.currentSession() != nil
    }

    var allPersonalRadios: [NeteasePodcastRadio] {
        var seen = Set<Int>()
        var merged: [NeteasePodcastRadio] = []
        for item in subscribedRadios + createdRadios {
            if seen.insert(item.id).inserted {
                merged.append(item)
            }
        }
        return merged
    }

    func refresh(force: Bool = false) async {
        guard let session = NeteasePodcastClient.currentSession() else {
            subscribedRadios = []
            createdRadios = []
            recommendedRadios = []
            errorMessage = nil
            lastSessionKey = nil
            lastLoadedAt = nil
            return
        }
        let sessionKey = "\(session.userID ?? ""):\(session.musicU.prefix(12))"
        if !force, lastSessionKey == sessionKey, let lastLoadedAt,
           Date().timeIntervalSince(lastLoadedAt) < cacheLifetime,
           (!subscribedRadios.isEmpty || !createdRadios.isEmpty || !recommendedRadios.isEmpty) {
            return
        }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            async let subTask = NeteasePodcastClient.fetchSubscribedRadios(session: session)
            async let rcmdTask: [NeteasePodcastRadio] = (try? await NeteasePodcastClient.fetchRecommendedRadios(session: session)) ?? []
            async let createdTask: [NeteasePodcastRadio] = {
                if let uidStr = session.userID, let uid = Int(uidStr), uid > 0 {
                    return (try? await NeteasePodcastClient.fetchCreatedRadios(session: session, userID: uid)) ?? []
                }
                return []
            }()

            let (subs, rcmd, created) = try await (subTask, rcmdTask, createdTask)
            let subIDs = Set(subs.map(\.id))
            subscribedRadios = subs
            createdRadios = created.map { radio in
                var copy = radio
                copy.isSubscribed = subIDs.contains(radio.id)
                return copy
            }
            recommendedRadios = rcmd.map { radio in
                var copy = radio
                copy.isSubscribed = subIDs.contains(radio.id)
                return copy
            }
            lastSessionKey = sessionKey
            lastLoadedAt = Date()
            RunLog.info(.library, "网易云播客已加载：订阅 \(subs.count) 个，创建 \(created.count) 个，推荐 \(rcmd.count) 个")
        } catch {
            errorMessage = error.localizedDescription
            RunLog.warning(.library, "网易云播客加载失败：\(RunLog.describe(error))")
        }
    }

    func toggleSubscribe(_ radio: NeteasePodcastRadio) async -> Bool {
        guard let session = NeteasePodcastClient.currentSession() else {
            ToastCenter.shared.show(NeteasePodcastAPIError.notSignedIn.localizedDescription)
            return radio.isSubscribed
        }
        let nextState = !radio.isSubscribed
        do {
            try await NeteasePodcastClient.setSubscribed(radioID: radio.id, subscribe: nextState, session: session)
            if nextState {
                var updated = radio
                updated.isSubscribed = true
                if !subscribedRadios.contains(where: { $0.id == radio.id }) {
                    subscribedRadios.insert(updated, at: 0)
                }
            } else {
                subscribedRadios.removeAll { $0.id == radio.id }
            }
            for i in recommendedRadios.indices where recommendedRadios[i].id == radio.id {
                recommendedRadios[i].isSubscribed = nextState
            }
            for i in createdRadios.indices where createdRadios[i].id == radio.id {
                createdRadios[i].isSubscribed = nextState
            }
            ToastCenter.shared.show(nextState ? "已订阅播客「\(radio.name)」" : "已取消订阅「\(radio.name)」")
            return nextState
        } catch {
            ToastCenter.shared.show(error.localizedDescription)
            return radio.isSubscribed
        }
    }
}
