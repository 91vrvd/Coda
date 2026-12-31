import Foundation

// MARK: - TTL Memory Cache

actor SocialResponseCache {
    static let shared = SocialResponseCache()

    private struct Entry {
        let expiresAt: Date
        let value: Any
    }

    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private let maxEntries = 200

    func get<T>(_ key: String, as type: T.Type = T.self) -> T? {
        guard let entry = entries[key] else { return nil }
        if entry.expiresAt <= Date() {
            entries.removeValue(forKey: key)
            order.removeAll { $0 == key }
            return nil
        }
        return entry.value as? T
    }

    func set<T>(_ key: String, value: T, ttl: TimeInterval) {
        guard ttl > 0 else { return }
        if entries[key] == nil {
            order.append(key)
        } else {
            order.removeAll { $0 == key }
            order.append(key)
        }
        entries[key] = Entry(expiresAt: Date().addingTimeInterval(ttl), value: value)
        while order.count > maxEntries, let oldest = order.first {
            order.removeFirst()
            entries.removeValue(forKey: oldest)
        }
    }

    func remove(prefix: String) {
        let keys = entries.keys.filter { $0.hasPrefix(prefix) }
        for k in keys { entries.removeValue(forKey: k) }
        order.removeAll { $0.hasPrefix(prefix) }
    }

    func clear() {
        entries.removeAll()
        order.removeAll()
    }
}

// MARK: - Per-Platform Rate Limiter

actor SocialRateLimiter {
    static let shared = SocialRateLimiter()

    private var lastRequestAt: [SocialPlatform: Date] = [:]
    private let minInterval: TimeInterval

    init(minInterval: TimeInterval = 0.12) {
        self.minInterval = minInterval
    }

    func acquire(for platform: SocialPlatform) async {
        let now = Date()
        if let last = lastRequestAt[platform] {
            let elapsed = now.timeIntervalSince(last)
            if elapsed < minInterval {
                let waitNS = UInt64((minInterval - elapsed) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: waitNS)
            }
        }
        lastRequestAt[platform] = Date()
    }
}

// MARK: - Isolated HTTP Client

final class SocialHTTPClient: Sendable {
    static let shared = SocialHTTPClient()

    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    static let androidKuGouUA = "Android15-1070-11083-46-0-DiscoveryDRMV2-wifi"

    private let session: URLSession
    private let noRedirectSession: URLSession

    init(timeout: TimeInterval = 8.0) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 2
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)

        let noRedirConfig = URLSessionConfiguration.ephemeral
        noRedirConfig.timeoutIntervalForRequest = timeout
        noRedirConfig.httpShouldSetCookies = false
        self.noRedirectSession = URLSession(configuration: noRedirConfig, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    func requestData(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        platform: SocialPlatform
    ) async throws -> (data: Data, response: HTTPURLResponse) {
        guard SocialLinkParser.isAllowedHost(url.host) else {
            throw SocialAdapterError.blockedHost(url.host ?? url.absoluteString)
        }
        await SocialRateLimiter.shared.acquire(for: platform)
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8.0)
        req.httpMethod = method
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        req.httpBody = body
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw SocialAdapterError.invalidResponse(platform, "非 HTTP 响应")
            }
            if http.statusCode == 429 {
                throw SocialAdapterError.rateLimited(platform)
            }
            return (data, http)
        } catch let error as SocialAdapterError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SocialAdapterError.network(platform, error.localizedDescription)
        }
    }

    func requestJSON(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        platform: SocialPlatform
    ) async throws -> [String: Any] {
        let (data, http) = try await requestData(url: url, method: method, headers: headers, body: body, platform: platform)
        guard (200...299).contains(http.statusCode) else {
            throw SocialAdapterError.serverError(platform, http.statusCode, nil)
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return json
        }
        // Handle single-quoted pseudo-JSON responses from KuWo search.kuwo.cn
        if let text = String(data: data, encoding: .utf8),
           text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
            let normalized = Self.normalizeSingleQuotedJSON(text)
            if let fixedData = normalized.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: fixedData) as? [String: Any] {
                return json
            }
        }
        throw SocialAdapterError.invalidResponse(platform, "JSON 解析失败")
    }

    func requestText(
        url: URL,
        headers: [String: String] = [:],
        platform: SocialPlatform
    ) async throws -> String {
        let (data, http) = try await requestData(url: url, method: "GET", headers: headers, platform: platform)
        guard (200...299).contains(http.statusCode) else {
            throw SocialAdapterError.serverError(platform, http.statusCode, nil)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func peekRedirectLocation(url: URL) async throws -> String? {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6.0)
        req.httpMethod = "GET"
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        let (_, resp) = try await noRedirectSession.data(for: req)
        if let http = resp as? HTTPURLResponse {
            return http.value(forHTTPHeaderField: "Location")
        }
        return nil
    }

    /// Converts KuWo's single-quoted JSON format safely into valid JSON.
    static func normalizeSingleQuotedJSON(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        var inSingle = false
        var inDouble = false
        var escaped = false
        for ch in text {
            if escaped {
                if inSingle && ch == "'" {
                    out.append("'")
                } else {
                    out.append("\\")
                    out.append(ch)
                }
                escaped = false
                continue
            }
            if ch == "\\" {
                escaped = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                out.append("\"")
                continue
            }
            if ch == "\"" && inSingle {
                out.append("\\\"")
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
            }
            out.append(ch)
        }
        return out
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
