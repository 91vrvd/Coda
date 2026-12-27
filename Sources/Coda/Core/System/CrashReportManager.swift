import CryptoKit
import Darwin
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Pending Crash Record

struct PendingCrashReport: Identifiable, Equatable, Sendable {
    let id: String
    let fingerprint: String
    let timestamp: String
    let kind: String
    let detail: String
    let appVersion: String
    let gitCommit: String
    let osVersion: String
    let deviceSummary: String
}

// MARK: - Crash Report Manager (Async-Signal-Safe Capture + Anti-Spam Prompt)

@MainActor
public final class CrashReportManager: ObservableObject {
    public static let shared = CrashReportManager()

    private enum Keys {
        static let promptDisabled = "settings.crashPromptDisabled"
        static let lastPromptedFingerprint = "settings.lastPromptedCrashFingerprint"
        static let lastPromptedDate = "settings.lastCrashPromptDate"
    }

    static let defaultRepository = "91vrvd/Coda"
    private static let duplicateCooldownSeconds: TimeInterval = 24 * 60 * 60

    @Published var pendingReport: PendingCrashReport?
    @Published var promptDisabled: Bool {
        didSet {
            UserDefaults.standard.set(promptDisabled, forKey: Keys.promptDisabled)
        }
    }

    private var installed = false

    private static var reportFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Coda", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("pending-crash-report.txt")
    }

    private init() {
        self.promptDisabled = UserDefaults.standard.bool(forKey: Keys.promptDisabled)
    }

    // MARK: - Install handlers

    public func install() {
        guard !installed else { return }
        installed = true

        // Pre-compute C path once so POSIX signal handler performs zero allocations.
        let pathString = Self.reportFileURL.path
        codaCrashFilePathBuffer = strdup(pathString)

        if codaCrashBacktraceBuffer == nil {
            let cap = Int(codaCrashMaxBacktraceFrames)
            codaCrashBacktraceBuffer = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: cap)
            codaCrashBacktraceBuffer?.initialize(repeating: nil, count: cap)
        }

        let info = Bundle.main.infoDictionary
        let ver = (info?["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedVer = (ver?.isEmpty == false) ? ver! : "unknown"
        let commit = (info?["CodaGitCommit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCommit = (commit?.isEmpty == false) ? commit! : "unknown"
        let header = "version=\(resolvedVer)\ncommit=\(resolvedCommit)\n"
        codaCrashHeaderBuffer = strdup(header)

        NSSetUncaughtExceptionHandler { exception in
            let symbols = exception.callStackSymbols.prefix(24).joined(separator: "\n")
            let text = """
            kind=NSException
            name=\(exception.name.rawValue)
            reason=\(exception.reason ?? "unknown")
            time=\(ISO8601DateFormatter().string(from: Date()))
            ---
            \(symbols)
            """
            CrashReportManager.writeExceptionReport(text)
        }

        let fatalSignals: [Int32] = [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE]
        for sig in fatalSignals {
            signal(sig, codaPOSIXSignalHandler)
        }

        checkForPendingCrash()
    }

    private nonisolated static func writeExceptionReport(_ text: String) {
        let header = codaCrashHeaderBuffer.map { String(cString: $0) } ?? ""
        let payload = header + text
        guard let ptr = codaCrashFilePathBuffer else { return }
        let path = String(cString: ptr)
        try? payload.write(toFile: path, atomically: true, encoding: .utf8)
    }

    // MARK: - Detection & Anti-Spam

    nonisolated static func shouldAutoPrompt(
        fingerprint: String,
        promptDisabled: Bool,
        lastFingerprint: String?,
        lastPromptDate: Date?,
        now: Date = Date()
    ) -> Bool {
        if promptDisabled { return false }
        if let lastFingerprint, lastFingerprint == fingerprint,
           let lastPromptDate, now.timeIntervalSince(lastPromptDate) < duplicateCooldownSeconds {
            return false
        }
        return true
    }

    nonisolated static func makeFingerprint(kind: String, detail: String) -> String {
        let firstMeaningfulLine = detail
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? detail
        let seed = "\(kind)|\(firstMeaningfulLine)"
        let digest = SHA256.hash(data: Data(seed.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    func checkForPendingCrash() {
        let url = Self.reportFileURL
        guard let raw = try? String(contentsOf: url, encoding: .utf8),
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        // Immediately delete the raw file so a crash can never loop-prompt on every launch.
        try? FileManager.default.removeItem(at: url)

        let info = Bundle.main.infoDictionary
        let currentVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.5.1"
        let rawCommit = (info?["CodaGitCommit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentCommit = (rawCommit?.isEmpty == false) ? rawCommit! : "unknown"
        let kind = Self.parseField("kind", from: raw) ?? "Crash"
        let parsedVersion = Self.parseField("version", from: raw) ?? currentVersion
        let parsedCommit = Self.parseField("commit", from: raw) ?? currentCommit
        let timeStr = Self.parseField("time", from: raw) ?? ISO8601DateFormatter().string(from: Date())
        let detail = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let fingerprint = Self.makeFingerprint(kind: kind, detail: detail)

        let defaults = UserDefaults.standard
        let lastFP = defaults.string(forKey: Keys.lastPromptedFingerprint)
        let lastDate = defaults.object(forKey: Keys.lastPromptedDate) as? Date
        guard Self.shouldAutoPrompt(
            fingerprint: fingerprint,
            promptDisabled: promptDisabled,
            lastFingerprint: lastFP,
            lastPromptDate: lastDate
        ) else {
            return
        }

        let report = PendingCrashReport(
            id: UUID().uuidString,
            fingerprint: fingerprint,
            timestamp: timeStr,
            kind: kind,
            detail: detail,
            appVersion: parsedVersion,
            gitCommit: parsedCommit,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            deviceSummary: Self.deviceSummary()
        )
        defaults.set(fingerprint, forKey: Keys.lastPromptedFingerprint)
        defaults.set(Date(), forKey: Keys.lastPromptedDate)
        pendingReport = report
    }

    func dismissPendingReport(disableFuturePrompts: Bool = false) {
        if disableFuturePrompts {
            promptDisabled = true
        }
        pendingReport = nil
    }

    // MARK: - GitHub Issue URL Builder

    nonisolated static func repositorySlug() -> String {
        let fromPlist = Bundle.main.infoDictionary?["CodaReleaseRepository"] as? String
        if let slug = fromPlist?.trimmingCharacters(in: .whitespacesAndNewlines),
           !slug.isEmpty,
           slug.lowercased() != "wow-caicai/coda" {
            return slug
        }
        return defaultRepository
    }

    nonisolated static func formattedReportText(for report: PendingCrashReport) -> String {
        """
        ## Crash Summary
        - Version: `\(report.appVersion)` (`\(report.gitCommit)`)
        - Kind: `\(report.kind)` (`\(report.fingerprint)`)
        - OS: \(report.osVersion)
        - Device: \(report.deviceSummary)
        - Time: \(report.timestamp)

        ## Stack Trace / Raw Log
        ```text
        \(report.detail)
        ```
        """
    }

    nonisolated static func buildGitHubIssueURL(
        report: PendingCrashReport,
        repository: String = defaultRepository,
        maxBodyChars: Int = 2800
    ) -> URL? {
        let cleanRepo = repository.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !cleanRepo.isEmpty else { return nil }
        let title = "[Crash] \(report.kind) v\(report.appVersion) (\(report.gitCommit)) [\(report.fingerprint)]"
        var body = formattedReportText(for: report)
        if body.count > maxBodyChars {
            let cut = body.index(body.startIndex, offsetBy: maxBodyChars)
            body = String(body[..<cut]) + "\n...\n```\n（完整日志已复制到剪贴板，可直接粘贴补充）"
        }
        var components = URLComponents(string: "https://github.com/\(cleanRepo)/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "body", value: body),
            URLQueryItem(name: "labels", value: "bug,crash"),
        ]
        return components?.url
    }

    func copyReportToClipboard(_ report: PendingCrashReport) {
        let full = Self.formattedReportText(for: report)
        #if os(iOS)
        UIPasteboard.general.string = full
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(full, forType: .string)
        #endif
    }

    func openGitHubIssue(for report: PendingCrashReport) {
        copyReportToClipboard(report)
        guard let url = Self.buildGitHubIssueURL(report: report, repository: Self.repositorySlug()) else {
            return
        }
        #if os(iOS)
        UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.open(url)
        #endif
        dismissPendingReport()
        ToastCenter.shared.show("已复制完整日志并打开 GitHub 提交页")
    }

    private nonisolated static func parseField(_ key: String, from raw: String) -> String? {
        let prefix = "\(key)="
        for line in raw.split(separator: "\n") {
            let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix(prefix) {
                let value = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    private static func deviceSummary() -> String {
        #if os(iOS)
        return "\(UIDevice.current.model) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        #else
        return "Mac · \(ProcessInfo.processInfo.operatingSystemVersionString)"
        #endif
    }
}

// MARK: - Async-Signal-Safe C Callback

private let codaCrashMaxBacktraceFrames: Int32 = 64
private nonisolated(unsafe) var codaCrashFilePathBuffer: UnsafeMutablePointer<CChar>?
private nonisolated(unsafe) var codaCrashHeaderBuffer: UnsafeMutablePointer<CChar>?
private nonisolated(unsafe) var codaCrashBacktraceBuffer: UnsafeMutablePointer<UnsafeMutableRawPointer?>?

private func codaPOSIXSignalHandler(_ sig: Int32) {
    if let pathPtr = codaCrashFilePathBuffer {
        let fd = open(pathPtr, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if fd >= 0 {
            if let header = codaCrashHeaderBuffer {
                _ = write(fd, header, strlen(header))
            }
            let prefix = "kind=Signal\nsignal="
            _ = write(fd, prefix, strlen(prefix))
            let sigText: String = switch sig {
            case SIGABRT: "SIGABRT\n"
            case SIGSEGV: "SIGSEGV\n"
            case SIGBUS: "SIGBUS\n"
            case SIGILL: "SIGILL\n"
            case SIGTRAP: "SIGTRAP\n"
            case SIGFPE: "SIGFPE\n"
            default: "UNKNOWN\n"
            }
            sigText.withCString { ptr in
                _ = write(fd, ptr, strlen(ptr))
            }
            let sep = "---\n"
            _ = write(fd, sep, strlen(sep))
            if let frames = codaCrashBacktraceBuffer {
                let count = backtrace(frames, codaCrashMaxBacktraceFrames)
                if count > 0 {
                    backtrace_symbols_fd(frames, count, fd)
                }
            }
            close(fd)
        }
    }
    signal(sig, SIG_DFL)
    raise(sig)
}

// MARK: - Root Alert Modifier

struct CrashReportPromptModifier: ViewModifier {
    @ObservedObject private var manager = CrashReportManager.shared
    @State private var readyToShow = false

    func body(content: Content) -> some View {
        content
            .task {
                // Delay slightly past initial launch animations so the alert feels calm & intentional.
                try? await Task.sleep(for: .milliseconds(1200))
                readyToShow = true
            }
            .alert(
                "检测到上次意外闪退",
                isPresented: Binding(
                    get: { readyToShow && manager.pendingReport != nil },
                    set: { if !$0 { manager.dismissPendingReport() } }
                ),
                presenting: manager.pendingReport
            ) { report in
                Button("一键上报到 GitHub") {
                    manager.openGitHubIssue(for: report)
                }
                Button("仅复制日志") {
                    manager.copyReportToClipboard(report)
                    manager.dismissPendingReport()
                    ToastCenter.shared.show("已复制闪退日志")
                }
                Button("忽略", role: .cancel) {
                    manager.dismissPendingReport()
                }
                Button("以后不再提示", role: .destructive) {
                    manager.dismissPendingReport(disableFuturePrompts: true)
                }
            } message: { report in
                Text("版本 \(report.appVersion)（\(report.gitCommit)）上次退出时发生 \(report.kind)。点击上报会自动复制完整日志并打开 GitHub 提交页；相同闪退 24 小时内只提示一次。")
            }
    }
}
