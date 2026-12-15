import CryptoKit
import Foundation
import JavaScriptCore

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

    static let shared = SourceRepositorySubscriptions()
    private let defaults: UserDefaults
    private let key = "studio.githubSourceSubscriptions.v1"
    private let autoUpdateEnabledKey = "studio.githubSourceAutoUpdateEnabled.v1"
    private let autoUpdateIntervalKey = "studio.githubSourceAutoUpdateIntervalHours.v1"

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
        } else { repositories = [] }
        autoUpdateEnabled = defaults.object(forKey: autoUpdateEnabledKey) as? Bool ?? false
        let storedHours = defaults.integer(forKey: autoUpdateIntervalKey)
        autoUpdateInterval = AutoUpdateInterval(rawValue: storedHours) ?? .daily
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
        request.setValue("Coda-Music/0.1.7", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if isGitHubAPI {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200 else { throw CustomSourceStore.ImportError.download(http.statusCode) }
        return data
    }

    private func fetchRealTimeBlob(repo id: String, file: Entry, rawURL: URL) async throws -> Data {
        if let rawData = try? await fetch(rawURL, isGitHubAPI: false),
           rawData.count == file.size,
           Self.blobID(rawData) == file.sha {
            return rawData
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
        let tree = try JSONDecoder().decode(Tree.self, from: await fetch(api, isGitHubAPI: true))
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
}
