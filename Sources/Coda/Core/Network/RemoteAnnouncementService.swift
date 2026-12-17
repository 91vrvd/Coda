import Combine
import Foundation
import SwiftUI

/// Remote developer announcement payload hosted as a lightweight static JSON file
/// (default: `https://raw.githubusercontent.com/91vrvd/Coda/main/announcement.json`
/// with jsDelivr CDN mirror fallback for Mainland China reachability).
///
/// To broadcast a holiday greeting, tip prompt, or important notice to all users:
/// edit `announcement.json` in `91vrvd/Coda` (`"enabled": true`, unique `"id"`).
/// Set `"enabled": false` (or leave empty) to stay completely silent.
struct RemoteAnnouncement: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let enabled: Bool
    let title: String
    let message: String
    var badge: String?
    var ctaTitle: String?
    var ctaURL: String?
    var imageURL: String?
    var minVersion: String?
    var maxVersion: String?
    var expiresAt: String?
    var showOnce: Bool?

    var effectiveShowOnce: Bool { showOnce ?? true }

    var resolvedCTAURL: URL? {
        guard let raw = ctaURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return url
    }

    var resolvedImageURL: URL? {
        guard let raw = imageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return url
    }
}

/// Pure, unit-testable eligibility rules for remote developer announcements.
enum RemoteAnnouncementPolicy {
    static func shouldPresent(
        announcement: RemoteAnnouncement,
        currentVersion: String,
        dismissedIDs: Set<String>,
        now: Date = Date()
    ) -> Bool {
        let trimmedID = announcement.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = announcement.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMessage = announcement.message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard announcement.enabled,
              !trimmedID.isEmpty,
              (!trimmedTitle.isEmpty || !trimmedMessage.isEmpty) else {
            return false
        }
        if announcement.effectiveShowOnce, dismissedIDs.contains(trimmedID) {
            return false
        }
        if let expiresRaw = announcement.expiresAt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !expiresRaw.isEmpty,
           let expiresDate = parseISO8601(expiresRaw),
           now >= expiresDate {
            return false
        }
        if let minV = announcement.minVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
           !minV.isEmpty,
           compareVersions(currentVersion, minV) < 0 {
            return false
        }
        if let maxV = announcement.maxVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
           !maxV.isEmpty,
           compareVersions(currentVersion, maxV) > 0 {
            return false
        }
        return true
    }

    static func parseISO8601(_ raw: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: raw) { return d }
        let dateOnly = DateFormatter()
        dateOnly.locale = Locale(identifier: "en_US_POSIX")
        dateOnly.timeZone = TimeZone(secondsFromGMT: 0)
        dateOnly.dateFormat = "yyyy-MM-dd"
        return dateOnly.date(from: raw)
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> Int {
        func parts(_ s: String) -> [Int] {
            s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        let a = parts(lhs)
        let b = parts(rhs)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av < bv ? -1 : 1 }
        }
        return 0
    }
}

/// Fetches and presents optional developer announcements (e.g., holiday greetings or sponsor notices)
/// from GitHub static JSON with CDN fallback. Silent and zero-cost when disabled or empty.
@MainActor
final class RemoteAnnouncementService: ObservableObject {
    static let shared = RemoteAnnouncementService()

    nonisolated static let feedURLs: [URL] = [
        URL(string: "https://cdn.jsdelivr.net/gh/91vrvd/Coda@main/announcement.json")!,
        URL(string: "https://raw.githubusercontent.com/91vrvd/Coda/main/announcement.json")!,
    ]

    private enum Keys {
        static let dismissedIDs = "announcement.dismissedIDs"
        static let lastCheckDate = "announcement.lastCheckDate"
    }

    private static let minimumCheckInterval: TimeInterval = 30 * 60

    @Published var activeAnnouncement: RemoteAnnouncement?
    @Published private(set) var isChecking = false
    @Published private(set) var lastStatusNote: String?

    private var hasCheckedThisLaunch = false
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    private var dismissedIDs: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Keys.dismissedIDs) ?? [])
    }

    private func markDismissed(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var set = dismissedIDs
        set.insert(trimmed)
        UserDefaults.standard.set(Array(set), forKey: Keys.dismissedIDs)
    }

    /// Automatic, silent check run asynchronously shortly after app launch.
    func checkOnLaunchIfNeeded() {
        guard !hasCheckedThisLaunch else { return }
        hasCheckedThisLaunch = true

        if let last = UserDefaults.standard.object(forKey: Keys.lastCheckDate) as? Date,
           Date().timeIntervalSince(last) < Self.minimumCheckInterval {
            return
        }

        Task {
            // Defer slightly past initial UI render so cold start is never delayed.
            try? await Task.sleep(for: .seconds(2.2))
            await fetch(interactive: false)
        }
    }

    /// Manual check triggered by user in Settings › 关于.
    func checkManually() async {
        await fetch(interactive: true)
    }

    /// Lets the developer preview the announcement card UI locally anytime.
    func showPreviewTemplate() {
        activeAnnouncement = RemoteAnnouncement(
            id: "preview-sample",
            enabled: true,
            title: "🎄 圣诞节快乐！",
            message: "感谢使用 Coda 增强版，祝你听歌愉快！今后只需修改 GitHub 仓库根目录的 announcement.json 并把 enabled 设为 true，所有用户打开软件即可自动看到你的节日祝福、更新通知或打赏提示。",
            badge: "公告预览",
            ctaTitle: "访问 91vrvd 主页",
            ctaURL: "https://github.com/91vrvd",
            imageURL: nil,
            minVersion: nil,
            maxVersion: nil,
            expiresAt: nil,
            showOnce: false
        )
    }

    func dismissCurrent(remember: Bool = true) {
        if remember, let current = activeAnnouncement, current.id != "preview-sample" {
            markDismissed(current.id)
        }
        activeAnnouncement = nil
    }

    private func fetch(interactive: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        var decoded: RemoteAnnouncement?
        for url in Self.feedURLs {
            if let item = await fetchSingle(url: url) {
                decoded = item
                break
            }
        }
        UserDefaults.standard.set(Date(), forKey: Keys.lastCheckDate)

        guard let announcement = decoded else {
            if interactive {
                lastStatusNote = "当前暂无最新公告"
                ToastCenter.shared.show("当前暂无最新公告")
            }
            return
        }

        let version = AppAboutInfo().version
        let dismissed = interactive ? Set<String>() : dismissedIDs
        if RemoteAnnouncementPolicy.shouldPresent(
            announcement: announcement,
            currentVersion: version,
            dismissedIDs: dismissed
        ) {
            activeAnnouncement = announcement
            lastStatusNote = "已获取公告：\(announcement.title)"
        } else if interactive {
            lastStatusNote = announcement.enabled ? "当前公告已读或未面向此版本" : "当前暂无推送公告"
            ToastCenter.shared.show("当前暂无新公告")
        }
    }

    private func fetchSingle(url: URL) async -> RemoteAnnouncement? {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("Coda-Announcement/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return try? JSONDecoder().decode(RemoteAnnouncement.self, from: data)
    }
}
