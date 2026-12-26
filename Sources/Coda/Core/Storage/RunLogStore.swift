import Darwin
import Foundation
#if os(iOS)
import UIKit
#endif

/// Snapshot of current device performance, thermal state, memory footprint, and active
/// power-consuming features for user troubleshooting and optimization feedback.
struct DeviceDiagnosticsSnapshot: Equatable {
    let capturedAt: Date
    let appVersion: String
    let osDescription: String
    let memoryFootprintMB: Double
    let thermalStateLabel: String
    let systemLowPowerMode: Bool
    let appLowPowerMode: Bool
    let bluetoothActive: Bool
    let audioOutputName: String
    let activePowerConsumers: [String]
    let enabledCustomSourcesCount: Int
    let logCount: Int
    let warningOrErrorCount: Int
}

/// Lightweight, privacy-safe in-memory ring-buffer runtime diagnostic log & performance reporter.
/// Never stores cookies, tokens, passwords, or private account credentials.
@MainActor
final class RunLogStore: ObservableObject {
    static let shared = RunLogStore()

    enum Category: String, CaseIterable, Identifiable, Codable, Sendable {
        case playback = "播放"
        case source = "音源"
        case bluetooth = "蓝牙车机"
        case lyrics = "歌词"
        case recognition = "识曲"
        case performance = "性能"
        case system = "系统"

        var id: String { rawValue }
    }

    enum Level: String, CaseIterable, Identifiable, Codable, Sendable {
        case info = "INFO"
        case warning = "WARN"
        case error = "ERR"

        var id: String { rawValue }
    }

    struct Entry: Identifiable, Equatable, Codable, Sendable {
        let id: UUID
        let timestamp: Date
        let category: Category
        let level: Level
        let message: String
    }

    @Published private(set) var entries: [Entry] = []
    private let maxEntries = 400

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private static let exportFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    private static let fileStampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f
    }()

    private init() {
        log(category: .system, level: .info, message: "Coda 运行日志与性能诊断已就绪")
        #if os(iOS)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                let mb = Self.currentMemoryFootprintMB()
                self?.log(
                    category: .performance,
                    level: .warning,
                    message: String(format: "收到系统内存警告（当前占用 %.1f MB），已释放相似音乐缓存", mb)
                )
                SimilarSongsService.shared.clearCache()
            }
        }
        #endif
    }

    func log(category: Category, level: Level = .info, message: String) {
        guard HostFeature.diagnostics.enabled() else { return }
        let safe = Self.redactSensitive(message)
        let entry = Entry(id: UUID(), timestamp: Date(), category: category, level: level, message: safe)
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }

    func formattedText(category: Category? = nil) -> String {
        let filtered = category == nil ? entries : entries.filter { $0.category == category }
        return filtered.reversed().map { entry in
            "[\(Self.exportFormatter.string(from: entry.timestamp))] [\(entry.level.rawValue)] [\(entry.category.rawValue)] \(entry.message)"
        }.joined(separator: "\n")
    }

    /// Captures live, sanitized performance and battery metrics for the current process.
    func captureDiagnosticsSnapshot() -> DeviceDiagnosticsSnapshot {
        let settings = SettingsManager.shared
        let studio = AudioStudioManager.shared
        let bluetooth = BluetoothAudioMonitor.shared
        let info = Bundle.main.infoDictionary
        let shortVer = info?["CFBundleShortVersionString"] as? String ?? "0.1.6"
        let buildVer = info?["CFBundleVersion"] as? String ?? "18"
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let lowPower = settings.lowPowerMode

        var activeConsumers: [String] = []
        if !lowPower {
            activeConsumers.append("Metal动态流体封面背景")
            if settings.verbatimLyrics {
                activeConsumers.append("逐字歌词60fps渲染与行模糊")
            }
            if settings.enableAudioCache && !ProcessInfo.processInfo.isLowPowerModeEnabled {
                activeConsumers.append("后台队列预下载缓存")
            }
            if studio.isAnyEffectOrTuningActive {
                activeConsumers.append("实时音效/调音DSP管线")
            }
            #if os(iOS)
            if settings.keepNowPlayingAwake || settings.drivingModeKeepAwake {
                activeConsumers.append("播放页/车载屏幕常亮")
            }
            #endif
            if settings.playbackSourceMode == .auto {
                activeConsumers.append("切歌自动优选高音质音源")
            }
            #if os(macOS)
            if settings.automixEnabled {
                activeConsumers.append("AutoMix混音分析")
            }
            #endif
        }

        let customCount = CustomSourceStore.shared.sources.filter(\.isEnabled).count
        let warnOrErr = entries.filter { $0.level != .info }.count

        return DeviceDiagnosticsSnapshot(
            capturedAt: Date(),
            appVersion: "\(shortVer) (\(buildVer))",
            osDescription: osVer,
            memoryFootprintMB: Self.currentMemoryFootprintMB(),
            thermalStateLabel: Self.thermalStateDescription(ProcessInfo.processInfo.thermalState),
            systemLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            appLowPowerMode: lowPower,
            bluetoothActive: bluetooth.isRouteBluetoothOrCar,
            audioOutputName: bluetooth.outputDeviceName,
            activePowerConsumers: activeConsumers,
            enabledCustomSourcesCount: customCount,
            logCount: entries.count,
            warningOrErrorCount: warnOrErr
        )
    }

    /// Generates a structured, privacy-safe plain-text diagnostic report suitable for sharing
    /// to diagnose battery drain, heat, stutter, Bluetooth, or playback source issues.
    func buildDiagnosticReport(category: Category? = nil) -> String {
        let snap = captureDiagnosticsSnapshot()
        let statsSummary: String = {
            let entries = CustomSourceStats.shared.entries
            if entries.isEmpty { return "暂无自定义音源统计记录" }
            let enabledMap = Dictionary(uniqueKeysWithValues: CustomSourceStore.shared.sources.map { ($0.id, $0.name) })
            return entries
                .map { sourceID, entry -> (id: String, ok: Int, miss: Int) in
                    let ok = entry.platforms.values.reduce(0) { $0 + $1.ok }
                    let miss = entry.platforms.values.reduce(0) { $0 + $1.miss }
                    return (sourceID, ok, miss)
                }
                .sorted { $0.ok > $1.ok }
                .prefix(10)
                .map { item in
                    let name = enabledMap[item.id] ?? item.id
                    return "  - \(name): 成功 \(item.ok) / 失败 \(item.miss)"
                }
                .joined(separator: "\n")
        }()

        let consumersText = snap.activePowerConsumers.isEmpty
            ? "无（轻量省电模式已生效，所有高耗电模块已关闭）"
            : snap.activePowerConsumers.joined(separator: "、")

        var lines: [String] = [
            "========== Coda 运行与性能诊断报告 ==========",
            "生成时间: \(Self.exportFormatter.string(from: snap.capturedAt))",
            "应用版本: Coda \(snap.appVersion)",
            "系统环境: \(snap.osDescription)",
            String(format: "当前内存占用: %.1f MB", snap.memoryFootprintMB),
            "设备发热状态: \(snap.thermalStateLabel)",
            "系统低电量模式: \(snap.systemLowPowerMode ? "已开启" : "未开启")",
            "应用轻量省电模式: \(snap.appLowPowerMode ? "已开启" : "未开启")",
            "音频输出路由: \(snap.bluetoothActive ? "蓝牙/车机" : "常规") (\(snap.audioOutputName))",
            "已启用自定义音源: \(snap.enabledCustomSourcesCount) 个",
            "当前活跃高耗电模块: \(consumersText)",
            "日志统计: 共 \(snap.logCount) 条（警告/错误 \(snap.warningOrErrorCount) 条）",
            "",
            "--- 自定义音源运行表现 ---",
            statsSummary,
            "",
            "--- 运行日志明细（已自动脱敏）---"
        ]
        let logBody = formattedText(category: category)
        lines.append(logBody.isEmpty ? "（当前筛选条件下暂无日志）" : logBody)
        lines.append("==========================================")
        return Self.redactSensitive(lines.joined(separator: "\n"))
    }

    /// Writes the diagnostic report to a temporary `.txt` file for safe sharing/export.
    func exportReportTempFile(category: Category? = nil) -> URL? {
        let text = buildDiagnosticReport(category: category)
        let filename = "Coda-诊断报告-\(Self.fileStampFormatter.string(from: Date())).txt"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func shortTime(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    /// Reads the process physical memory footprint (`phys_footprint`) in MB via Mach `task_vm_info`.
    nonisolated static func currentMemoryFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr: kern_return_t = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }

    nonisolated static func thermalStateDescription(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "正常"
        case .fair: return "轻度温热"
        case .serious: return "明显发热（建议开启轻量省电模式）"
        case .critical: return "严重过热（强烈建议开启轻量省电模式）"
        @unknown default: return "未知"
        }
    }

    /// Strips accidental query tokens, cookies, or local home paths from diagnostic text.
    nonisolated static func redactSensitive(_ text: String) -> String {
        let patterns = [
            #"(MUSIC_U|cookie|token|key|sig|sign|vkey|auth)=[^&\s;]+"#,
            #"/Users/[^/\s]+"#
        ]
        var output = text
        for (idx, pattern) in patterns.enumerated() {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(output.startIndex..<output.endIndex, in: output)
                let template = idx == 0 ? "$1=<redacted>" : "/Users/<redacted>"
                output = regex.stringByReplacingMatches(in: output, options: [], range: range, withTemplate: template)
            }
        }
        return output
    }
}
