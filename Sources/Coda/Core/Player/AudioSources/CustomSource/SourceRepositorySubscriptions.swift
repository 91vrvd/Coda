import CryptoKit
import Foundation
import JavaScriptCore
import Security

/// Minimal Keychain wrapper storing the user's optional GitHub Personal Access Token
/// strictly in system Keychain (never written to UserDefaults, logs, or sync snapshots).
enum GitHubTokenKeychain {
    private static let service = "wow.caicai.coda.github-token"
    private static let account = "pat"

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            return nil
        }
        return token
    }

    static func save(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clear()
            return
        }
        let data = Data(trimmed.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updated == errSecItemNotFound {
            var item = query
            for (k, v) in attributes { item[k] = v }
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

final class CustomSourceRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = CustomSourceRedirectGuard()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        if let url = request.url, Self.isAllowedHTTPSHost(url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }

    private static func isAllowedHTTPSHost(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let blocked = ["localhost", "127.0.0.1", "0.0.0.0", "::1"]
        if blocked.contains(host) || host.hasSuffix(".local") || host.hasPrefix("192.168.") || host.hasPrefix("10.") {
            return false
        }
        return true
    }
}

/// A public GitHub repository subscription for custom LX source scripts. Preferences are local to this app.
@MainActor
final class SourceRepositorySubscriptions: ObservableObject {
    struct Repository: Codable, Identifiable {
        let id: String
        var enabled = true
        var lastSuccess: Date?
        var lastAttempt: Date?
        var message: String?
        var accepted: [String: String] = [:]
    }

    enum AutoUpdateInterval: Int, CaseIterable, Identifiable, Codable {
        case every6Hours = 6
        case every12Hours = 12
        case daily = 24
        case every3Days = 72

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .every6Hours: return "每 6 小时"
            case .every12Hours: return "每 12 小时"
            case .daily: return "每天一次"
            case .every3Days: return "每 3 天"
            }
        }

        var seconds: TimeInterval { TimeInterval(rawValue) * 3600 }
    }

    struct Entry: Decodable {
        let path: String
        let type: String
        let sha: String
        let size: Int?
    }

    private struct Tree: Decodable {
        let tree: [Entry]
        let truncated: Bool
    }

    private struct GitBlobResponse: Decodable {
        let content: String
        let encoding: String
    }

    private struct JSDelivrTree: Decodable {
        struct FileItem: Decodable {
            let name: String
            let hash: String
            let size: Int?
        }
        let files: [FileItem]
    }

    private enum FetchFailure: LocalizedError {
        case rateLimited(statusCode: Int, resetHeader: String?, hasToken: Bool)

        var errorDescription: String? {
            switch self {
            case .rateLimited(let code, let reset, let hasToken):
                return SourceRepositorySubscriptions.rateLimitMessage(statusCode: code, resetHeader: reset, hasToken: hasToken)
            }
        }
    }

    static let shared = SourceRepositorySubscriptions()
    private let defaults: UserDefaults
    private let key = "studio.githubSourceSubscriptions.v1"
    private let autoUpdateEnabledKey = "studio.githubSourceAutoUpdateEnabled.v1"
    private let autoUpdateIntervalKey = "studio.githubSourceAutoUpdateIntervalHours.v1"

    @Published private(set) var hasGitHubToken: Bool = false

    @Published private(set) var repositories: [Repository] {
        didSet {
            if let data = try? JSONEncoder().encode(repositories) { defaults.set(data, forKey: key) }
        }
    }
    /// Default OFF (manual-only updates): when OFF, the app never auto-checks every 12h in background;
    /// updates run only when the user taps「立即更新音源」. Turn ON for scheduled automatic checks.
    @Published var autoUpdateEnabled: Bool {
        didSet { defaults.set(autoUpdateEnabled, forKey: autoUpdateEnabledKey) }
    }
    @Published var autoUpdateInterval: AutoUpdateInterval {
        didSet { defaults.set(autoUpdateInterval.rawValue, forKey: autoUpdateIntervalKey) }
    }
    @Published private(set) var refreshing = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([Repository].self, from: data) {
            repositories = saved
        } else { repositories = [Repository(id: "pdone/lx-music-source")] }
        autoUpdateEnabled = defaults.object(forKey: autoUpdateEnabledKey) as? Bool ?? false
        let storedHours = defaults.integer(forKey: autoUpdateIntervalKey)
        autoUpdateInterval = AutoUpdateInterval(rawValue: storedHours) ?? .daily
        hasGitHubToken = GitHubTokenKeychain.load() != nil
    }

    func saveGitHubToken(_ token: String) {
        GitHubTokenKeychain.save(token)
        hasGitHubToken = GitHubTokenKeychain.load() != nil
    }

    func clearGitHubToken() {
        GitHubTokenKeychain.clear()
        hasGitHubToken = false
    }

    nonisolated static func rateLimitMessage(statusCode: Int, resetHeader: String?, hasToken: Bool) -> String {
        var resetNote = ""
        if let raw = resetHeader?.trimmingCharacters(in: .whitespacesAndNewlines),
           let epoch = TimeInterval(raw), epoch > 0 {
            let resetDate = Date(timeIntervalSince1970: epoch)
            let minutes = max(1, Int(ceil(resetDate.timeIntervalSinceNow / 60)))
            resetNote = "（约 \(minutes) 分钟后恢复）"
        }
        if hasToken {
            return "GitHub API 限流（HTTP \(statusCode)）\(resetNote)，请检查令牌权限或稍后重试"
        }
        return "GitHub 匿名请求已达每小时上限（HTTP \(statusCode)）\(resetNote)，可在下方配置 GitHub Token 提升至 5000 次/时"
    }

    nonisolated static func gitHubAPIHeaders(token: String?) -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": "Coda-Music/1.5.0",
            "Cache-Control": "no-cache",
            "Accept": "application/vnd.github+json",
        ]
        if let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            headers["Authorization"] = "Bearer \(token)"
        }
        return headers
    }

    nonisolated static func jsDelivrFlatTreeURLs(repo id: String) -> [(branch: String, url: URL)] {
        ["main", "master", "HEAD"].compactMap { branch in
            URL(string: "https://data.jsdelivr.com/v1/packages/gh/\(id)@\(branch)?structure=flat").map { (branch, $0) }
        }
    }

    nonisolated static func jsDelivrFileURL(repo id: String, branch: String, path: String) -> URL? {
        let cleanPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: "https://cdn.jsdelivr.net/gh/\(id)@\(branch)/")?.appendingPathComponent(cleanPath)
    }

    static func repositoryID(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: trimmed), url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "github.com", url.user == nil, url.password == nil, url.port == nil else { return nil }
        var parts = url.path.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[1].hasSuffix(".git") { parts[1].removeLast(4) }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && allowed.isSuperset(of: CharacterSet(charactersIn: $0)) }) else { return nil }
        return parts.joined(separator: "/").lowercased()
    }

    func add(_ input: String) throws {
        guard let id = Self.repositoryID(input) else { throw failure("请输入完整的 GitHub 仓库链接") }
        guard !repositories.contains(where: { $0.id == id }) else { throw failure("已订阅这个仓库") }
        repositories.append(Repository(id: id))
    }

    func setEnabled(_ id: String, _ enabled: Bool) {
        guard let index = repositories.firstIndex(where: { $0.id == id }) else { return }
        repositories[index].enabled = enabled
        if enabled { repositories[index].lastAttempt = nil; repositories[index].lastSuccess = nil }
    }

    func remove(_ id: String) { repositories.removeAll { $0.id == id } }

    static func scripts(in tree: [Entry]) -> [Entry] {
        let ignored = Set(["archive", "archives", "tests", "test", "node_modules"])
        let candidates = tree.filter { entry in
            let parts = entry.path.lowercased().split(separator: "/").map(String.init)
            return entry.type == "blob" && entry.path.lowercased().hasSuffix(".js") &&
                !parts.contains(where: { $0.hasPrefix(".") || ignored.contains($0) }) &&
                (entry.size ?? 0) > 0 && (entry.size ?? 0) <= CustomSourceStore.maximumScriptSize
        }
        let folders = Dictionary(grouping: candidates) { ($0.path as NSString).deletingLastPathComponent }
        return folders.values.flatMap { files -> [Entry] in
            if let latest = files.first(where: { ($0.path as NSString).lastPathComponent.lowercased() == "latest.js" }) { return [latest] }
            return files
        }.sorted { $0.path < $1.path }
    }

    static func blobID(_ data: Data) -> String {
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(data.count)\0".utf8))
        hash.update(data: data)
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 45
        return URLSession(configuration: config, delegate: CustomSourceRedirectGuard.shared, delegateQueue: nil)
    }()

    private func failure(_ message: String) -> NSError {
        NSError(domain: "SourceRepository", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func fetch(_ url: URL, isGitHubAPI: Bool = false) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        let token = isGitHubAPI ? GitHubTokenKeychain.load() : nil
        if isGitHubAPI {
            for (header, value) in Self.gitHubAPIHeaders(token: token) {
                request.setValue(value, forHTTPHeaderField: header)
            }
        } else {
            request.setValue("Coda-Music/1.5.0", forHTTPHeaderField: "User-Agent")
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if isGitHubAPI && (http.statusCode == 403 || http.statusCode == 429) {
            let reset = http.value(forHTTPHeaderField: "X-RateLimit-Reset")
            throw FetchFailure.rateLimited(statusCode: http.statusCode, resetHeader: reset, hasToken: token != nil)
        }
        guard http.statusCode == 200 else { throw CustomSourceStore.ImportError.download(http.statusCode) }
        return data
    }

    private func fetchRealTimeBlob(repo id: String, file: Entry, rawURL: URL) async throws -> Data {
        if let rawData = try? await fetch(rawURL, isGitHubAPI: false),
           rawData.count == file.size,
           Self.blobID(rawData) == file.sha {
            return rawData
        }
        if let cdnURL = Self.jsDelivrFileURL(repo: id, branch: "HEAD", path: file.path),
           let cdnData = try? await fetch(cdnURL, isGitHubAPI: false),
           cdnData.count == file.size,
           Self.blobID(cdnData) == file.sha {
            return cdnData
        }
        guard let blobAPI = URL(string: "https://api.github.com/repos/\(id)/git/blobs/\(file.sha)") else {
            throw failure("文件地址无效")
        }
        let payload = try await fetch(blobAPI, isGitHubAPI: true)
        let decoded = try JSONDecoder().decode(GitBlobResponse.self, from: payload)
        guard decoded.encoding.lowercased() == "base64",
              let data = Data(base64Encoded: decoded.content, options: [.ignoreUnknownCharacters]),
              data.count == file.size,
              Self.blobID(data) == file.sha else {
            throw failure("文件校验不一致，请稍后重试")
        }
        return data
    }

    func refresh(force: Bool = false) async {
        if !force {
            guard autoUpdateEnabled, !SettingsManager.shared.lowPowerMode else { return }
        }
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let intervalSeconds = autoUpdateInterval.seconds
        for repo in repositories where repo.enabled {
            if Task.isCancelled { return }
            if !force {
                if let date = repo.lastSuccess, Date().timeIntervalSince(date) < intervalSeconds { continue }
                if let date = repo.lastAttempt, Date().timeIntervalSince(date) < 900 { continue }
            }
            guard let start = enabledIndex(repo.id) else { continue }
            repositories[start].lastAttempt = Date()
            do {
                try await sync(repo.id)
            } catch {
                guard !Task.isCancelled, let i = enabledIndex(repo.id) else { continue }
                repositories[i].message = error.localizedDescription
            }
        }
    }

    private func enabledIndex(_ id: String) -> Int? {
        repositories.firstIndex { $0.id == id && $0.enabled }
    }

    private func sync(_ id: String) async throws {
        let api = URL(string: "https://api.github.com/repos/\(id)/git/trees/HEAD?recursive=1")!
        let tree: Tree
        do {
            tree = try JSONDecoder().decode(Tree.self, from: await fetch(api, isGitHubAPI: true))
        } catch {
            // Automatic jsDelivr CDN fallback whenever GitHub API hits 403/429 rate-limit or network block (#32).
            if let fallbackSuccess = try? await syncViaJSDelivr(id), fallbackSuccess {
                return
            }
            throw error
        }
        guard !tree.truncated else { throw failure("仓库目录过大，GitHub 返回了不完整的文件列表") }
        let files = Self.scripts(in: tree.tree)
        guard !files.isEmpty else { throw failure("仓库中未找到音源脚本") }
        var changed = 0
        var errors = 0
        var lastError = ""
        let store = CustomSourceStore.shared
        for file in files {
            try Task.checkCancellation()
            guard let i = enabledIndex(id) else { return }
            if repositories[i].accepted[file.path] == file.sha { continue }
            if let current = store.repositorySource(repo: id, path: file.path),
               Self.blobID(Data(current.script.utf8)) == file.sha {
                repositories[i].accepted[file.path] = file.sha
                continue
            }
            let url = URL(string: "https://raw.githubusercontent.com/\(id)/HEAD/")!.appendingPathComponent(file.path)
            do {
                let data = try await fetchRealTimeBlob(repo: id, file: file, rawURL: url)
                try Task.checkCancellation()
                guard let index = enabledIndex(id) else { return }
                if let script = String(data: data, encoding: .utf8),
                   CustomSourceStore.header(of: script)["name"] != nil, script.contains("lx") {
                    let context = JSGlobalContextCreate(nil)
                    defer { JSGlobalContextRelease(context) }
                    let code = JSStringCreateWithUTF8CString(script)
                    defer { JSStringRelease(code) }
                    guard JSCheckScriptSyntax(context, code, nil, 1, nil) else { throw failure("脚本语法无效") }
                    if try store.applyRepositoryScript(script, repo: id, path: file.path, url: url) { changed += 1 }
                }
                repositories[index].accepted[file.path] = file.sha
            } catch {
                try Task.checkCancellation()
                errors += 1
                lastError = error.localizedDescription
            }
        }
        guard let i = enabledIndex(id) else { return }
        if errors == 0 {
            repositories[i].lastSuccess = Date()
            repositories[i].message = changed == 0 ? "已是最新" : "已实时更新 \(changed) 项"
            RunLogStore.shared.log(category: .source, level: .info, message: "GitHub 音源订阅 \(id)：\(repositories[i].message ?? "已同步")")
        } else {
            throw failure("已更新 \(changed) 项，\(errors) 项失败：\(lastError)")
        }
    }

    /// Fallback sync via jsDelivr flat-tree + CDN so users never get blocked by anonymous GitHub API 403 rate limits.
    private func syncViaJSDelivr(_ id: String) async throws -> Bool {
        var resolvedBranch: String?
        var entries: [Entry] = []
        for candidate in Self.jsDelivrFlatTreeURLs(repo: id) {
            try Task.checkCancellation()
            guard let data = try? await fetch(candidate.url, isGitHubAPI: false),
                  let decoded = try? JSONDecoder().decode(JSDelivrTree.self, from: data),
                  !decoded.files.isEmpty else {
                continue
            }
            resolvedBranch = candidate.branch
            entries = decoded.files.map { file in
                let path = file.name.hasPrefix("/") ? String(file.name.dropFirst()) : file.name
                return Entry(path: path, type: "blob", sha: "jsdelivr:\(file.hash)", size: file.size)
            }
            break
        }
        guard let branch = resolvedBranch else { return false }
        let files = Self.scripts(in: entries)
        guard !files.isEmpty else { return false }

        var changed = 0
        var errors = 0
        var lastError = ""
        let store = CustomSourceStore.shared
        for file in files {
            try Task.checkCancellation()
            guard let i = enabledIndex(id) else { return true }
            if repositories[i].accepted[file.path] == file.sha { continue }
            guard let cdnURL = Self.jsDelivrFileURL(repo: id, branch: branch, path: file.path) else { continue }
            let rawURL = URL(string: "https://raw.githubusercontent.com/\(id)/\(branch)/")?.appendingPathComponent(file.path)
            do {
                let data: Data
                if let cdnData = try? await fetch(cdnURL, isGitHubAPI: false) {
                    data = cdnData
                } else if let rawURL {
                    data = try await fetch(rawURL, isGitHubAPI: false)
                } else {
                    throw failure("镜像拉取失败")
                }
                try Task.checkCancellation()
                guard let index = enabledIndex(id) else { return true }
                if let script = String(data: data, encoding: .utf8),
                   CustomSourceStore.header(of: script)["name"] != nil, script.contains("lx") {
                    let context = JSGlobalContextCreate(nil)
                    defer { JSGlobalContextRelease(context) }
                    let code = JSStringCreateWithUTF8CString(script)
                    defer { JSStringRelease(code) }
                    guard JSCheckScriptSyntax(context, code, nil, 1, nil) else { throw failure("脚本语法无效") }
                    if try store.applyRepositoryScript(script, repo: id, path: file.path, url: rawURL ?? cdnURL) {
                        changed += 1
                    }
                }
                repositories[index].accepted[file.path] = file.sha
            } catch {
                try Task.checkCancellation()
                errors += 1
                lastError = error.localizedDescription
            }
        }
        guard let i = enabledIndex(id) else { return true }
        if errors == 0 {
            repositories[i].lastSuccess = Date()
            repositories[i].message = changed == 0 ? "已是最新（CDN 镜像）" : "已通过 CDN 更新 \(changed) 项"
            RunLogStore.shared.log(category: .source, level: .info, message: "GitHub 音源订阅 \(id)（jsDelivr 兜底）：\(repositories[i].message ?? "已同步")")
            return true
        }
        throw failure("CDN 镜像已更新 \(changed) 项，\(errors) 项失败：\(lastError)")
    }
}
