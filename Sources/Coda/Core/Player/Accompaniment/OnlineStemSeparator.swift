import AVFoundation
import Foundation
import Security

/// How AI stems are produced (ported natively from Linwf2004/Coda CodaAIStems v1.0.2).
/// Local CoreML HTDemucs is the default; the cloud methods upload the audio on explicit
/// user tap and download vocals + accompaniment into the exact same StemCache directory
/// so dual-track playback & Karaoke Studio work identically across all 4 methods.
enum SeparationMethod: String, CaseIterable, Identifiable, Sendable {
    case local
    case replicate
    case huggingFace
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .local: return "本地 HTDemucs"
        case .replicate: return "Replicate 在线"
        case .huggingFace: return "HuggingFace 免费"
        case .custom: return "自定义 API"
        }
    }

    var summary: String {
        switch self {
        case .local: return "离线 CoreML GPU/ANE 推理，隐私安全、零费用（需先下载模型）"
        case .replicate: return "云端 GPU 极速分轨（需自备 Replicate Token，按秒计费）"
        case .huggingFace: return "免费社区 Gradio Space 在线分轨（免模型，高峰期可能排队）"
        case .custom: return "接入自建 Demucs HTTP 接口（支持同步/异步轮询）"
        }
    }
}

/// Non-secret settings in UserDefaults; tokens/keys stored exclusively in Keychain
/// (never written to plist, never logged).
enum SeparationSettings {
    private static let defaults = UserDefaults.standard

    static var method: SeparationMethod {
        get {
            SeparationMethod(rawValue: defaults.string(forKey: "aistems.method") ?? "") ?? .local
        }
        set {
            defaults.set(newValue.rawValue, forKey: "aistems.method")
        }
    }

    static var replicateModel: String {
        get { defaults.string(forKey: "aistems.replicateModel") ?? "ryan5453/demucs" }
        set { defaults.set(newValue, forKey: "aistems.replicateModel") }
    }

    static var huggingFaceSpace: String {
        get { defaults.string(forKey: "aistems.hfSpace") ?? "owiedotch/demucs-stem-separation" }
        set { defaults.set(newValue, forKey: "aistems.hfSpace") }
    }

    static var customAPIURL: String {
        get { defaults.string(forKey: "aistems.customAPIURL") ?? "" }
        set { defaults.set(newValue, forKey: "aistems.customAPIURL") }
    }

    static var customModel: String {
        get { defaults.string(forKey: "aistems.customModel") ?? "htdemucs" }
        set { defaults.set(newValue, forKey: "aistems.customModel") }
    }

    static var replicateToken: String? {
        get { AIStemsKeychainStore.read(account: "replicate-token") }
        set { AIStemsKeychainStore.write(newValue, account: "replicate-token") }
    }

    static var huggingFaceToken: String? {
        get { AIStemsKeychainStore.read(account: "huggingface-token") }
        set { AIStemsKeychainStore.write(newValue, account: "huggingface-token") }
    }

    static var customAPIKey: String? {
        get { AIStemsKeychainStore.read(account: "custom-api-key") }
        set { AIStemsKeychainStore.write(newValue, account: "custom-api-key") }
    }
}

enum AIStemsKeychainStore {
    private static let service = "wow.caicai.coda.aistems"

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    static func write(_ value: String?, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }
}

enum OnlineSeparationError: LocalizedError {
    case missingConfiguration(String)
    case http(Int, String)
    case serviceFailed(String)
    case badResponse(String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .missingConfiguration(let detail):
            return "在线分轨配置不完整：\(detail)（请在「AI 本地分轨」设置中填写，或切回本地分轨）"
        case .http(let code, let detail):
            return "在线分轨请求失败（HTTP \(code)）\(detail.isEmpty ? "" : "：\(detail)")"
        case .serviceFailed(let detail):
            return "在线分轨失败：\(detail)"
        case .badResponse(let detail):
            return "在线分轨响应无法解析：\(detail)"
        case .timeout:
            return "在线分轨超时（15 分钟），可重试或切换本地分轨"
        }
    }
}

/// Cloud stem separation supporting Replicate, HuggingFace Gradio Space, and Custom API.
enum OnlineStemSeparator {
    typealias Progress = @Sendable (Double, String) -> Void

    static func separate(
        audioURL: URL,
        trackKey: String,
        cacheRoot: URL,
        method: SeparationMethod,
        onProgress: @escaping Progress
    ) async throws -> (result: SeparatedStemsResult, directory: URL) {
        let stemURLs: [String: URL]
        switch method {
        case .local:
            throw OnlineSeparationError.badResponse("本地方式不应走在线通道")
        case .replicate:
            stemURLs = try await replicate(audioURL: audioURL, onProgress: onProgress)
        case .huggingFace:
            stemURLs = try await huggingFace(audioURL: audioURL, onProgress: onProgress)
        case .custom:
            stemURLs = try await custom(audioURL: audioURL, onProgress: onProgress)
        }
        return try await storeStems(
            stemURLs,
            trackKey: trackKey,
            cacheRoot: cacheRoot,
            method: method,
            onProgress: onProgress
        )
    }

    // MARK: - Replicate

    private static func replicate(audioURL: URL, onProgress: @escaping Progress) async throws -> [String: URL] {
        guard let token = SeparationSettings.replicateToken else {
            throw OnlineSeparationError.missingConfiguration("未填 Replicate API Token")
        }
        let model = SeparationSettings.replicateModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            throw OnlineSeparationError.missingConfiguration("未填 Replicate 模型名")
        }
        let headers = ["Authorization": "Bearer \(token)"]

        onProgress(0.05, "正在上传歌曲到 Replicate…")
        let fileURL = try await uploadReplicateFile(audioURL, headers: headers, onProgress: onProgress)

        let version: String
        if let colon = model.lastIndex(of: ":") {
            version = String(model[model.index(after: colon)...])
        } else {
            guard let infoURL = URL(string: "https://api.replicate.com/v1/models/\(model)") else {
                throw OnlineSeparationError.badResponse("Replicate 模型地址无效")
            }
            let info = try await jsonRequest(url: infoURL, method: "GET", headers: headers, body: nil)
            guard let latest = (info["latest_version"] as? [String: Any])?["id"] as? String else {
                throw OnlineSeparationError.badResponse("找不到模型 \(model) 的最新版本")
            }
            version = latest
        }

        onProgress(0.32, "Replicate 已接收，正在排队分轨…")
        let input: [String: Any] = [
            "audio": fileURL,
            "model": "htdemucs",
            "two_stems": "vocals",
            "output_format": "mp3",
        ]
        let created = try await jsonRequest(
            url: URL(string: "https://api.replicate.com/v1/predictions")!,
            method: "POST",
            headers: headers,
            body: ["version": version, "input": input]
        )
        guard let predictionID = created["id"] as? String else {
            throw OnlineSeparationError.badResponse("Replicate 未返回任务 ID")
        }
        let output = try await pollReplicate(id: predictionID, headers: headers, onProgress: onProgress)
        let stems = extractStemURLs(from: output)
        guard stems["vocals"] != nil,
              stems["accompaniment"] != nil || stems["drums"] != nil else {
            throw OnlineSeparationError.badResponse("Replicate 输出里没有人声/伴奏轨")
        }
        return stems
    }

    private static func uploadReplicateFile(
        _ audioURL: URL,
        headers: [String: String],
        onProgress: @escaping Progress
    ) async throws -> String {
        let boundary = "coda-aistems-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"content\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType(for: audioURL))\r\n\r\n".utf8))
        body.append(try Data(contentsOf: audioURL))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: URL(string: "https://api.replicate.com/v1/files")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await uploadData(request: request, body: body) { sent, total in
            let fraction = total > 0 ? Double(sent) / Double(total) : 0
            onProgress(0.05 + 0.25 * fraction, "正在上传歌曲到 Replicate \(Int(fraction * 100))%…")
        }
        try checkHTTP(response, data: data)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urls = json["urls"] as? [String: Any],
              let get = urls["get"] as? String else {
            throw OnlineSeparationError.badResponse("Replicate 文件上传未返回地址")
        }
        return get
    }

    private static func pollReplicate(
        id: String,
        headers: [String: String],
        onProgress: @escaping Progress
    ) async throws -> Any {
        let deadline = Date().addingTimeInterval(15 * 60)
        let started = Date()
        while Date() < deadline {
            try Task.checkCancellation()
            let json = try await jsonRequest(
                url: URL(string: "https://api.replicate.com/v1/predictions/\(id)")!,
                method: "GET",
                headers: headers,
                body: nil
            )
            switch json["status"] as? String {
            case "succeeded":
                guard let output = json["output"] else {
                    throw OnlineSeparationError.badResponse("Replicate 成功但无输出")
                }
                return output
            case "failed", "canceled":
                throw OnlineSeparationError.serviceFailed((json["error"] as? String) ?? "Replicate 任务失败")
            default:
                let elapsed = Int(Date().timeIntervalSince(started))
                onProgress(0.45, "Replicate 分轨中…已等待 \(elapsed) 秒")
            }
            try await Task.sleep(nanoseconds: 3_000_000_000)
        }
        throw OnlineSeparationError.timeout
    }

    // MARK: - HuggingFace Gradio Space

    private static func huggingFace(audioURL: URL, onProgress: @escaping Progress) async throws -> [String: URL] {
        let configured = SeparationSettings.huggingFaceSpace.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = spaceBaseURL(configured) else {
            throw OnlineSeparationError.missingConfiguration("HuggingFace Space 地址无效")
        }
        var headers: [String: String] = [:]
        if let token = SeparationSettings.huggingFaceToken {
            headers["Authorization"] = "Bearer \(token)"
        }

        onProgress(0.05, "正在上传歌曲到 HuggingFace Space…")
        let uploadedPath = try await uploadGradioFile(base: base, audioURL: audioURL, headers: headers, onProgress: onProgress)
        let (apiName, parameters) = await gradioEndpoint(base: base, headers: headers)
        let fileData: [String: Any] = [
            "path": uploadedPath,
            "orig_name": audioURL.lastPathComponent,
            "meta": ["_type": "gradio.FileData"],
        ]
        let data: [Any]
        if let parameters, !parameters.isEmpty {
            data = parameters.map { parameter -> Any in
                let name = (parameter["parameter_name"] as? String ?? "").lowercased()
                if name.contains("audio") || name.contains("file") || name.contains("input") { return fileData }
                if name.contains("two_stem") || name == "stem" { return "vocals" }
                if name.contains("model") { return "htdemucs" }
                if name.contains("bitrate") { return 320 }
                if name.contains("mp3") { return true }
                if let fallback = parameter["parameter_default"] { return fallback }
                return NSNull()
            }
        } else {
            data = [fileData, "htdemucs", "vocals", true, 320]
        }

        onProgress(0.32, "HuggingFace Space 排队/分轨中（免费服务，可能较慢）…")
        let output = try await gradioCall(base: base, apiName: apiName, data: data, headers: headers, onProgress: onProgress)
        var stems = extractStemURLs(from: output, base: base)
        if stems.isEmpty {
            stems = extractGradioFiles(from: output, base: base)
        }
        guard stems["vocals"] != nil,
              stems["accompaniment"] != nil || stems["drums"] != nil else {
            throw OnlineSeparationError.badResponse("Space 输出里没有人声/伴奏轨（可在设置里更换 Space 地址）")
        }
        return stems
    }

    static func spaceBaseURL(_ configured: String) -> URL? {
        if configured.hasPrefix("http://") || configured.hasPrefix("https://") {
            return URL(string: configured.hasSuffix("/") ? String(configured.dropLast()) : configured)
        }
        let parts = configured.split(separator: "/")
        guard parts.count == 2 else { return nil }
        let host = "\(parts[0])-\(parts[1])".lowercased().replacingOccurrences(of: "_", with: "-")
        return URL(string: "https://\(host).hf.space")
    }

    private static func uploadGradioFile(
        base: URL,
        audioURL: URL,
        headers: [String: String],
        onProgress: @escaping Progress
    ) async throws -> String {
        let boundary = "coda-aistems-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"files\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType(for: audioURL))\r\n\r\n".utf8))
        body.append(try Data(contentsOf: audioURL))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: base.appendingPathComponent("gradio_api/upload"))
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await uploadData(request: request, body: body) { sent, total in
            let fraction = total > 0 ? Double(sent) / Double(total) : 0
            onProgress(0.05 + 0.25 * fraction, "正在上传歌曲到 HuggingFace \(Int(fraction * 100))%…")
        }
        try checkHTTP(response, data: data)
        guard let paths = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = paths.first else {
            throw OnlineSeparationError.badResponse("Space 上传未返回文件路径")
        }
        return first
    }

    private static func gradioEndpoint(base: URL, headers: [String: String]) async -> (apiName: String?, parameters: [[String: Any]]?) {
        var request = URLRequest(url: base.appendingPathComponent("gradio_api/info"))
        request.timeoutInterval = 30
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let named = json["named_endpoints"] as? [String: Any] else {
            return (nil, nil)
        }
        for (name, value) in named {
            guard let endpoint = value as? [String: Any],
                  let parameters = endpoint["parameters"] as? [[String: Any]] else { continue }
            let names = parameters.compactMap { $0["parameter_name"] as? String }.map { $0.lowercased() }
            if names.contains(where: { $0.contains("audio") || $0.contains("file") }) {
                return (name.hasPrefix("/") ? String(name.dropFirst()) : name, parameters)
            }
        }
        if let first = named.first, let endpoint = first.value as? [String: Any] {
            let name = first.key.hasPrefix("/") ? String(first.key.dropFirst()) : first.key
            return (name, endpoint["parameters"] as? [[String: Any]])
        }
        return (nil, nil)
    }

    private static func gradioCall(
        base: URL,
        apiName: String?,
        data: [Any],
        headers: [String: String],
        onProgress: @escaping Progress
    ) async throws -> Any {
        let deadline = Date().addingTimeInterval(15 * 60)
        let started = Date()
        if let apiName {
            let created = try await jsonRequest(
                url: base.appendingPathComponent("gradio_api/call/\(apiName)"),
                method: "POST",
                headers: headers,
                body: ["data": data]
            )
            guard let eventID = created["event_id"] as? String else {
                throw OnlineSeparationError.badResponse("Space 未返回 event_id")
            }
            var request = URLRequest(url: base.appendingPathComponent("gradio_api/call/\(apiName)/\(eventID)"))
            request.timeoutInterval = 900
            for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            try checkHTTP(response, data: Data())
            var lastData: Any?
            for try await line in bytes.lines {
                try Task.checkCancellation()
                if Date() > deadline { throw OnlineSeparationError.timeout }
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                guard let jsonData = payload.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else { continue }
                switch json["msg"] as? String {
                case "process_completed":
                    if let output = (json["output"] as? [String: Any])?["data"] { return output }
                    if let lastData { return lastData }
                case "process_generating", "progress":
                    if let output = (json["output"] as? [String: Any])?["data"] { lastData = output }
                    let elapsed = Int(Date().timeIntervalSince(started))
                    onProgress(0.45, "HuggingFace 分轨中…已等待 \(elapsed) 秒")
                case "queue_full":
                    throw OnlineSeparationError.serviceFailed("Space 队列已满，稍后再试")
                default:
                    break
                }
            }
            if let lastData { return lastData }
            throw OnlineSeparationError.badResponse("Space 未返回分轨结果")
        }

        let sessionHash = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        _ = try await jsonRequest(
            url: base.appendingPathComponent("gradio_api/queue/join"),
            method: "POST",
            headers: headers,
            body: ["data": data, "fn_index": 0, "session_hash": sessionHash]
        )
        var components = URLComponents(url: base.appendingPathComponent("gradio_api/queue/data"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "session_hash", value: sessionHash)]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 900
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        try checkHTTP(response, data: Data())
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if Date() > deadline { throw OnlineSeparationError.timeout }
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let jsonData = payload.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else { continue }
            if json["msg"] as? String == "process_completed",
               let output = (json["output"] as? [String: Any])?["data"] {
                return output
            }
            let elapsed = Int(Date().timeIntervalSince(started))
            onProgress(0.45, "HuggingFace 分轨中…已等待 \(elapsed) 秒")
        }
        throw OnlineSeparationError.badResponse("Space 未返回分轨结果")
    }

    private static func extractGradioFiles(from output: Any, base: URL) -> [String: URL] {
        var stems: [String: URL] = [:]
        func visit(_ value: Any) {
            if let dict = value as? [String: Any] {
                let name = ((dict["orig_name"] as? String) ?? (dict["path"] as? String) ?? "").lowercased()
                var fileURL: URL?
                if let urlString = dict["url"] as? String {
                    fileURL = URL(string: urlString)
                } else if let path = dict["path"] as? String {
                    fileURL = base.appendingPathComponent("gradio_api/file=\(path)")
                }
                if let fileURL, let key = stemKey(forName: name) {
                    stems[key] = fileURL
                }
                for nested in dict.values { visit(nested) }
            } else if let array = value as? [Any] {
                for nested in array { visit(nested) }
            }
        }
        visit(output)
        return stems
    }

    // MARK: - Custom API

    private static func custom(audioURL: URL, onProgress: @escaping Progress) async throws -> [String: URL] {
        let configured = SeparationSettings.customAPIURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let endpoint = URL(string: configured),
              endpoint.scheme == "https" || endpoint.scheme == "http" else {
            throw OnlineSeparationError.missingConfiguration("未填自定义 API 地址")
        }
        var headers: [String: String] = [:]
        if let key = SeparationSettings.customAPIKey {
            headers["Authorization"] = "Bearer \(key)"
        }

        onProgress(0.05, "正在上传歌曲到自定义 API…")
        let boundary = "coda-aistems-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"model\"\r\n\r\n".utf8))
        body.append(Data("\(SeparationSettings.customModel)\r\n".utf8))
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType(for: audioURL))\r\n\r\n".utf8))
        body.append(try Data(contentsOf: audioURL))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await uploadData(request: request, body: body) { sent, total in
            let fraction = total > 0 ? Double(sent) / Double(total) : 0
            onProgress(0.05 + 0.25 * fraction, "正在上传歌曲到自定义 API \(Int(fraction * 100))%…")
        }
        try checkHTTP(response, data: data)
        guard var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OnlineSeparationError.badResponse("自定义 API 响应不是 JSON")
        }

        if extractStemURLs(from: json).isEmpty,
           let statusString = (json["status_url"] as? String) ?? (json["statusUrl"] as? String),
           let statusURL = URL(string: statusString, relativeTo: endpoint)?.absoluteURL {
            onProgress(0.35, "自定义 API 分轨中…")
            let deadline = Date().addingTimeInterval(15 * 60)
            let started = Date()
            while Date() < deadline {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 3_000_000_000)
                json = try await jsonRequest(url: statusURL, method: "GET", headers: headers, body: nil)
                let status = (json["status"] as? String)?.lowercased()
                if status == "succeeded" || status == "success" || status == "completed" { break }
                if status == "failed" || status == "error" {
                    throw OnlineSeparationError.serviceFailed((json["error"] as? String) ?? "自定义 API 任务失败")
                }
                let elapsed = Int(Date().timeIntervalSince(started))
                onProgress(0.45, "自定义 API 分轨中…已等待 \(elapsed) 秒")
            }
            if Date() >= deadline { throw OnlineSeparationError.timeout }
        }
        let stems = extractStemURLs(from: json, base: endpoint)
        guard stems["vocals"] != nil,
              stems["accompaniment"] != nil || stems["drums"] != nil else {
            throw OnlineSeparationError.badResponse("自定义 API 响应里缺少 vocals_url / accompaniment_url")
        }
        return stems
    }

    // MARK: - Stem extraction / storage

    private static func stemKey(forName name: String) -> String? {
        let lower = name.lowercased()
        if lower.contains("no_vocals") || lower.contains("no-vocals")
            || lower.contains("accompaniment") || lower.contains("instrumental")
            || lower.contains("karaoke") {
            return "accompaniment"
        }
        if lower.contains("vocal") { return "vocals" }
        if lower.contains("drum") { return "drums" }
        if lower.contains("bass") { return "bass" }
        if lower.contains("other") { return "other" }
        return nil
    }

    static func extractStemURLs(from output: Any, base: URL? = nil) -> [String: URL] {
        var stems: [String: URL] = [:]
        func resolve(_ string: String) -> URL? {
            if let url = URL(string: string), url.scheme != nil { return url }
            if let base { return URL(string: string, relativeTo: base)?.absoluteURL }
            return nil
        }
        func visit(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let name = dict["name"] as? String,
                   let key = stemKey(forName: name),
                   let string = (dict["audio"] as? String) ?? (dict["url"] as? String),
                   let url = resolve(string) {
                    stems[key] = url
                }
                for (field, nested) in dict {
                    if let key = stemKey(forName: field),
                       let string = nested as? String,
                       let url = resolve(string) {
                        stems[key] = url
                    } else {
                        visit(nested)
                    }
                }
            } else if let array = value as? [Any] {
                for nested in array { visit(nested) }
            }
        }
        visit(output)
        return stems
    }

    private static func storeStems(
        _ stemURLs: [String: URL],
        trackKey: String,
        cacheRoot: URL,
        method: SeparationMethod,
        onProgress: @escaping Progress
    ) async throws -> (result: SeparatedStemsResult, directory: URL) {
        let safe = trackKey.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        let directory = cacheRoot.appendingPathComponent(safe.isEmpty ? "track" : safe, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        onProgress(0.82, "正在下载分轨结果…")
        var fileNames: [String: String] = [:]
        for (key, url) in stemURLs {
            try Task.checkCancellation()
            let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension.lowercased()
            let fileName = "\(key).\(ext)"
            let destination = directory.appendingPathComponent(fileName)
            let (tempURL, response) = try await URLSession.shared.download(from: url)
            try checkHTTP(response, data: Data())
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: tempURL, to: destination)
            fileNames[key] = fileName
        }
        guard let vocalsName = fileNames["vocals"] else {
            throw OnlineSeparationError.badResponse("缺少人声轨")
        }
        if fileNames["accompaniment"] == nil {
            let parts = ["drums", "bass", "other"].compactMap { fileNames[$0] }
                .map { directory.appendingPathComponent($0) }
            guard !parts.isEmpty else {
                throw OnlineSeparationError.badResponse("缺少伴奏轨")
            }
            try mixAudioFiles(parts, to: directory.appendingPathComponent("accompaniment.m4a"))
            fileNames["accompaniment"] = "accompaniment.m4a"
        }
        let vocalsURL = directory.appendingPathComponent(vocalsName)
        let duration: TimeInterval = {
            guard let file = try? AVAudioFile(forReading: vocalsURL),
                  file.processingFormat.sampleRate > 0 else { return 0 }
            return Double(file.length) / file.processingFormat.sampleRate
        }()
        let result = SeparatedStemsResult(
            trackKey: trackKey,
            modelID: "online-\(method.rawValue)",
            createdAt: Date(),
            sampleRate: 44_100,
            duration: duration,
            vocalsFileName: vocalsName,
            accompanimentFileName: fileNames["accompaniment"]!,
            drumsFileName: fileNames["drums"],
            bassFileName: fileNames["bass"],
            otherFileName: fileNames["other"]
        )
        let manifest = try JSONEncoder().encode(result)
        try manifest.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
        onProgress(1.0, "在线分轨完成")
        return (result, directory)
    }

    private static func mixAudioFiles(_ urls: [URL], to destination: URL) throws {
        var left: [Float] = []
        var right: [Float] = []
        for url in urls {
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
                throw OnlineSeparationError.badResponse("伴奏轨解码失败")
            }
            try file.read(into: buffer)
            guard let channels = buffer.floatChannelData else { continue }
            let count = Int(buffer.frameLength)
            if left.count < count {
                left += [Float](repeating: 0, count: count - left.count)
                right += [Float](repeating: 0, count: count - right.count)
            }
            for i in 0..<count {
                left[i] += channels[0][i]
                right[i] += format.channelCount > 1 ? channels[1][i] : channels[0][i]
            }
        }
        for i in left.indices {
            left[i] = max(-0.99, min(0.99, left[i]))
            right[i] = max(-0.99, min(0.99, right[i]))
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        guard let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 2, interleaved: false) else {
            throw OnlineSeparationError.badResponse("伴奏合成失败")
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ]
        let outFile = try AVAudioFile(forWriting: destination, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let chunk = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(chunk)) else {
            throw OnlineSeparationError.badResponse("伴奏合成失败")
        }
        var offset = 0
        while offset < left.count {
            let count = min(chunk, left.count - offset)
            buffer.frameLength = AVAudioFrameCount(count)
            if let channels = buffer.floatChannelData {
                left.withUnsafeBufferPointer { channels[0].update(from: $0.baseAddress! + offset, count: count) }
                right.withUnsafeBufferPointer { channels[1].update(from: $0.baseAddress! + offset, count: count) }
            }
            try outFile.write(from: buffer)
            offset += count
        }
    }

    // MARK: - HTTP helpers

    private static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp3": return "audio/mpeg"
        case "m4a", "mp4": return "audio/mp4"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "ogg", "opus": return "audio/ogg"
        default: return "application/octet-stream"
        }
    }

    private static func checkHTTP(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw OnlineSeparationError.http(http.statusCode, detail)
        }
    }

    private static func jsonRequest(
        url: URL,
        method: String,
        headers: [String: String],
        body: [String: Any]?
    ) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        try checkHTTP(response, data: data)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OnlineSeparationError.badResponse("响应不是 JSON 对象")
        }
        return json
    }

    private static func uploadData(
        request: URLRequest,
        body: Data,
        onSent: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> (Data, URLResponse) {
        let delegate = UploadProgressDelegate(onSent: onSent)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await session.upload(for: request, from: body)
        } onCancel: {
            session.invalidateAndCancel()
        }
    }
}

private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onSent: @Sendable (Int64, Int64) -> Void

    init(onSent: @escaping @Sendable (Int64, Int64) -> Void) {
        self.onSent = onSent
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        onSent(totalBytesSent, totalBytesExpectedToSend)
    }
}
