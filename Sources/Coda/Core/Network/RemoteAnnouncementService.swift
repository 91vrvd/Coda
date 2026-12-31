import Combine
import Foundation
import SwiftUI

/// Individual action button rendered inside a remote announcement sheet.
/// Supports unlimited buttons (e.g. Follow GitHub, Download/Install, Submit Issue, Sponsor, Docs).
struct RemoteAnnouncementAction: Codable, Equatable, Identifiable, Sendable {
    var title: String
    var url: String
    /// Optional SF Symbol name (e.g. "arrow.up.right.circle.fill", "arrow.down.circle.fill", "heart.fill").
    var icon: String?
    /// Visual emphasis: "primary" (accent solid), "secondary" (accent tinted), or "subtle" (neutral bordered).
    var style: String?
    /// Whether tapping this button closes the announcement sheet (defaults to true; set false to let
    /// users tap multiple buttons in a single notice, e.g. Follow GitHub + Install).
    var dismissOnTap: Bool?

    var id: String { "\(title)|\(url)|\(style ?? "")" }

    var resolvedURL: URL? {
        RemoteAnnouncement.safeActionURL(url)
    }

    var effectiveDismissOnTap: Bool { dismissOnTap ?? true }
}

/// Remote developer announcement payload hosted as a lightweight static JSON file
/// (default: `https://raw.githubusercontent.com/91vrvd/Coda/main/announcement.json`
/// with jsDelivr CDN mirror fallback for Mainland China reachability).
///
/// To broadcast a holiday greeting, install prompt, follow reminder, or important notice:
/// edit `announcement.json` in `91vrvd/Coda` (`"enabled": true`, unique `"id"`).
/// Set `"enabled": false` (or leave empty) to stay completely silent.
struct RemoteAnnouncement: Codable, Equatable, Identifiable, Sendable {
    struct ResolvedAction: Equatable, Identifiable, Sendable {
        enum Emphasis: String, Equatable, Sendable {
            case primary
            case secondary
            case subtle
        }
        let id: String
        let title: String
        let url: URL
        let icon: String
        let emphasis: Emphasis
        let dismissOnTap: Bool
    }

    let id: String
    let enabled: Bool
    let title: String
    let message: String
    var badge: String?
    var ctaTitle: String?
    var ctaURL: String?
    var secondaryCTATitle: String?
    var secondaryCTAURL: String?
    /// Flexible multi-button list (supports 1..N action buttons). When non-empty, supersedes legacy
    /// `ctaTitle`/`secondaryCTATitle` on v1.3.0+ clients while older clients still read legacy fields.
    var actions: [RemoteAnnouncementAction]?
    /// Optional custom text for the bottom dismiss button (default: "我知道了").
    var dismissTitle: String?
    var imageURL: String?
    var minVersion: String?
    var maxVersion: String?
    var expiresAt: String?
    var showOnce: Bool?

    var effectiveShowOnce: Bool { showOnce ?? true }

    var effectiveDismissTitle: String {
        let trimmed = dismissTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        return id == "preview-sample" ? "关闭预览" : "我知道了"
    }

    var resolvedCTAURL: URL? {
        Self.safeActionURL(ctaURL)
    }

    var resolvedSecondaryCTAURL: URL? {
        Self.safeActionURL(secondaryCTAURL)
    }

    var resolvedImageURL: URL? {
        Self.safeHTTPURL(imageURL)
    }

    /// Unified ordered list of valid action buttons for rendering (prefers `actions` when present;
    /// falls back cleanly to legacy `ctaTitle`/`ctaURL` + `secondaryCTATitle`/`secondaryCTAURL`).
    var resolvedActions: [ResolvedAction] {
        if let rawActions = actions {
            let valid = rawActions.enumerated().compactMap { idx, item -> ResolvedAction? in
                guard let url = item.resolvedURL else { return nil }
                let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = trimmedTitle.isEmpty ? "前往查看" : trimmedTitle
                let trimmedIcon = item.icon?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let emphasis: ResolvedAction.Emphasis = {
                    switch item.style?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                    case "primary": return .primary
                    case "secondary": return .secondary
                    case "subtle": return .subtle
                    default: return idx == 0 ? .primary : (idx == 1 ? .secondary : .subtle)
                    }
                }()
                let fallbackIcon: String = {
                    switch emphasis {
                    case .primary: return "arrow.up.right.circle.fill"
                    case .secondary: return "sparkles"
                    case .subtle: return "safari"
                    }
                }()
                return ResolvedAction(
                    id: "\(idx):\(item.id)",
                    title: title,
                    url: url,
                    icon: trimmedIcon.isEmpty ? fallbackIcon : trimmedIcon,
                    emphasis: emphasis,
                    dismissOnTap: item.effectiveDismissOnTap
                )
            }
            if !valid.isEmpty {
                return valid
            }
        }

        var legacy: [ResolvedAction] = []
        if let url = resolvedCTAURL {
            let t = ctaTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            legacy.append(ResolvedAction(
                id: "legacy-primary",
                title: (t?.isEmpty == false ? t! : "前往查看"),
                url: url,
                icon: "arrow.up.right.circle.fill",
                emphasis: .primary,
                dismissOnTap: true
            ))
        }
        if let url = resolvedSecondaryCTAURL {
            let t = secondaryCTATitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            legacy.append(ResolvedAction(
                id: "legacy-secondary",
                title: (t?.isEmpty == false ? t! : "提交反馈"),
                url: url,
                icon: "bubble.left.and.text.bubble.right",
                emphasis: .secondary,
                dismissOnTap: true
            ))
        }
        return legacy
    }

    static func safeActionURL(_ raw: String?) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["https", "http", "altstore", "sidestore", "coda"].contains(scheme) else { return nil }
        return url
    }

    private static func safeHTTPURL(_ raw: String?) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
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
        // Automatically suppress stale release announcements whose badge/title announces
        // an older version than the installed build (e.g. v1.7.3 notice on v1.7.4).
        if (announcement.maxVersion?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
           let announcedVer = extractReleaseAnnouncementVersion(badge: announcement.badge, title: trimmedTitle),
           compareVersions(currentVersion, announcedVer) > 0 {
            return false
        }
        return true
    }

    static func extractReleaseAnnouncementVersion(badge: String?, title: String) -> String? {
        let b = badge?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let combined = "\(b) \(title)"
        guard combined.contains("新版本") || combined.contains("发布") || combined.lowercased().contains("release") else {
            return nil
        }
        let pattern = #"[vV]?(\d+\.\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        for source in [b, title] where !source.isEmpty {
            let range = NSRange(source.startIndex..., in: source)
            if let match = regex.firstMatch(in: source, range: range),
               let vRange = Range(match.range(at: 1), in: source) {
                return String(source[vRange])
            }
        }
        return nil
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
    private var autoCheckTask: Task<Void, Never>?

    func cancelAutoCheck() {
        autoCheckTask?.cancel()
        autoCheckTask = nil
    }

    func checkOnLaunchIfNeeded() {
        guard SettingsManager.shared.remoteAnnouncementsEnabled else { return }
        guard !hasCheckedThisLaunch else { return }
        hasCheckedThisLaunch = true

        if let last = UserDefaults.standard.object(forKey: Keys.lastCheckDate) as? Date,
           Date().timeIntervalSince(last) < Self.minimumCheckInterval {
            return
        }

        autoCheckTask?.cancel()
        autoCheckTask = Task {
            // Defer slightly past initial UI render so cold start is never delayed.
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled, SettingsManager.shared.remoteAnnouncementsEnabled else { return }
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
            message: "感谢使用 Coda 增强版，祝你听歌愉快！今后只需修改仓库中的 announcement.json，即可随时向所有用户推送多按钮通知（如关注 GitHub、下载安装、提交反馈或打赏支持）。",
            badge: "公告预览",
            ctaTitle: "关注 91vrvd 主页",
            ctaURL: "https://github.com/91vrvd",
            actions: [
                RemoteAnnouncementAction(title: "关注我的 GitHub 主页", url: "https://github.com/91vrvd", icon: "person.crop.circle.badge.plus", style: "primary", dismissOnTap: false),
                RemoteAnnouncementAction(title: "前往下载 / 安装新版", url: "https://github.com/91vrvd/Coda/releases", icon: "arrow.down.circle.fill", style: "secondary", dismissOnTap: false),
                RemoteAnnouncementAction(title: "提交问题与功能建议", url: "https://github.com/91vrvd/Coda/issues", icon: "bubble.left.and.text.bubble.right", style: "subtle", dismissOnTap: true),
                RemoteAnnouncementAction(title: "爱发电赞助支持", url: "https://ifdian.net/a/91vrvd", icon: "heart.fill", style: "subtle", dismissOnTap: true),
            ],
            dismissTitle: "关闭预览",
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
        if !interactive && !SettingsManager.shared.remoteAnnouncementsEnabled { return }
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
