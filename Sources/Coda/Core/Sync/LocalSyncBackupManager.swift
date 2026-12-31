import Foundation
import SwiftUI

extension Notification.Name {
    static let codaDidRestoreLocalBackup = Notification.Name("coda.didRestoreLocalBackup")
}

// MARK: - Portable Local Backup Schema

enum BackupDefaultValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case strings([String])
    case dataBase64(String)

    static func from(_ raw: Any) -> Self? {
        if let v = raw as? Bool {
            // In Foundation, NSNumber can bridge Bool/Int/Double; check CFBoolean type first.
            return .bool(v)
        }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            let objCType = String(cString: number.objCType)
            if objCType == "d" || objCType == "f" {
                return number.doubleValue.isFinite ? .double(number.doubleValue) : nil
            }
            return .int(number.intValue)
        }
        if let s = raw as? String { return .string(s) }
        if let arr = raw as? [String] { return .strings(arr) }
        if let data = raw as? Data { return .dataBase64(data.base64EncodedString()) }
        return nil
    }

    func apply(forKey key: String, to defaults: UserDefaults) {
        switch self {
        case .bool(let v): defaults.set(v, forKey: key)
        case .int(let v): defaults.set(v, forKey: key)
        case .double(let v): defaults.set(v, forKey: key)
        case .string(let v): defaults.set(v, forKey: key)
        case .strings(let v): defaults.set(v, forKey: key)
        case .dataBase64(let b64):
            if let data = Data(base64Encoded: b64) { defaults.set(data, forKey: key) }
        }
    }
}

struct LocalBackupPluginPackage: Codable, Sendable {
    let id: String
    let syncedPlugin: SyncedPlugin
    let files: [String: Data]?
}

struct LocalSyncBackupArchive: Codable, Sendable {
    var schemaVersion: Int = 1
    var exportedAt: Date
    var appVersion: String
    var deviceName: String
    var accounts: [SyncedAccount]
    var userDefaults: [String: BackupDefaultValue]
    var customBackgroundImageBase64: String?
    var pluginIndexes: [String]
    var pluginPackages: [LocalBackupPluginPackage]
    var pluginDataFiles: [String: Data]
    var supportFiles: [String: Data]
}

struct LocalBackupSummary: Equatable, Sendable {
    let accounts: Int
    let settingsCount: Int
    let dataFiles: Int
    let plugins: Int
    let hasWallpaper: Bool
    let sourceDescription: String

    var conciseMessage: String {
        var parts: [String] = []
        if accounts > 0 { parts.append("\(accounts) 个账号") }
        if settingsCount > 0 { parts.append("\(settingsCount) 项设置") }
        if dataFiles > 0 { parts.append("\(dataFiles) 份数据") }
        if plugins > 0 { parts.append("\(plugins) 个插件") }
        if hasWallpaper { parts.append("自定义壁纸") }
        if parts.isEmpty { return "已完成操作（未发现可恢复数据）" }
        return parts.joined(separator: "、")
    }
}

enum LocalSyncBackupError: LocalizedError {
    case noBackupFound
    case invalidArchive
    case fileTooLarge

    var errorDescription: String? {
        switch self {
        case .noBackupFound:
            return "所选文件夹中未找到 Coda 备份文件（coda-backup.json / .codabackup / 旧版 Devices 同步目录）。"
        case .invalidArchive:
            return "备份文件格式无效或已损坏。"
        case .fileTooLarge:
            return "备份文件超过大小限制（100 MB）。"
        }
    }
}

// MARK: - Local Sync Backup Manager (Zero-Spin Direct Local Export / Import)

@MainActor
final class LocalSyncBackupManager: ObservableObject {
    static let shared = LocalSyncBackupManager()

    static let folderName = "Coda本地备份"
    static let backupFileName = "coda-backup.json"
    static let fileExtension = "codabackup"

    private static let excludedDefaultPrefixes = [
        "NS", "Apple", "WebKit", "AK", "PK", "CA", "com.apple.",
        "METAL", "Metal", "OS_", "CF", "UI", "AX", "IN", "CK", "MP", "AV",
        "SK", "SU", "SPU", "GEO", "RCT", "Core", "Context", "Preferred",
        "Should", "Multiple", "Adding", "Emoji", "Language", "Locale",
    ]
    private static let excludedDefaultKeys: Set<String> = [
        "sync.bookmark",
        "sync.enabled",
        "sync.iCloudIdentity",
        "sync.lastSynced",
        "plugins.startingPlugin",
        "settings.lastPromptedCrashFingerprint",
        "settings.lastCrashPromptDate",
    ]
    private static let excludedSupportComponents: Set<String> = [
        "AudioCache", "ImageCache", "Downloads", "MotionCoverCache",
        "RunLogs", "Plugins", "PluginData", "PluginStaging", "Caches",
        "pending-crash-report.txt", "custom-background.jpg",
    ]
    private static let maxSupportFileBytes = 5 * 1024 * 1024
    private static let maxWallpaperBytes = 15 * 1024 * 1024
    private static let maxArchiveBytes = 100 * 1024 * 1024

    @Published private(set) var isBusy = false
    @Published private(set) var lastStatusMessage: String?
    @Published private(set) var lastExportedAt: Date?

    private init() {}

    // MARK: - Pure Filtering Helpers (Unit-Testable)

    nonisolated static func shouldExportDefaultKey(_ key: String) -> Bool {
        if excludedDefaultKeys.contains(key) { return false }
        for prefix in excludedDefaultPrefixes where key.hasPrefix(prefix) {
            return false
        }
        return !key.isEmpty
    }

    nonisolated static func exportableDefaults(from defaults: UserDefaults = .standard) -> [String: BackupDefaultValue] {
        var out: [String: BackupDefaultValue] = [:]
        // Use persistentDomain when available (avoids volatile/global Apple defaults noise).
        let dict: [String: Any]
        if let bundleID = Bundle.main.bundleIdentifier,
           let domain = defaults.persistentDomain(forName: bundleID) {
            dict = domain
        } else {
            dict = defaults.dictionaryRepresentation()
        }
        for (key, raw) in dict where shouldExportDefaultKey(key) {
            if let wrapped = BackupDefaultValue.from(raw) {
                out[key] = wrapped
            }
        }
        return out
    }

    nonisolated static func encodeArchive(_ archive: LocalSyncBackupArchive) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(archive)
    }

    nonisolated static func decodeArchive(_ data: Data) throws -> LocalSyncBackupArchive {
        guard data.count <= maxArchiveBytes else { throw LocalSyncBackupError.fileTooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(LocalSyncBackupArchive.self, from: data)
        } catch {
            throw LocalSyncBackupError.invalidArchive
        }
    }

    // MARK: - Build Archive from Live App State

    func buildCurrentArchive(defaults: UserDefaults = .standard) -> LocalSyncBackupArchive {
        let accounts = Array(MusicAccountManager.shared.syncedAccounts.values)
            .sorted { $0.id < $1.id }
        let exportedDefaults = Self.exportableDefaults(from: defaults)

        let bgData = try? Data(contentsOf: CustomBackgroundStore.imageFileURL)
        let bgBase64: String? = (bgData != nil && bgData!.count <= Self.maxWallpaperBytes)
            ? bgData!.base64EncodedString() : nil

        let pluginMgr = PluginManager.shared
        let pluginIndexes = pluginMgr.indexes.map(\.url)
        var pluginPackages: [LocalBackupPluginPackage] = []
        for (id, synced) in pluginMgr.syncedPlugins {
            guard synced.package != nil, let digest = synced.package?.digest else { continue }
            let files = try? pluginMgr.packageFiles(of: id, digest: digest)
            pluginPackages.append(LocalBackupPluginPackage(id: id, syncedPlugin: synced, files: files))
        }

        let pluginDataFiles = Self.collectFiles(
            under: PluginDirectories.data,
            skippingTopLevel: [],
            maxFileBytes: Self.maxSupportFileBytes
        )
        let supportRoot = CodaDirectories.applicationSupport("Coda")
        let supportFiles = Self.collectFiles(
            under: supportRoot,
            skippingTopLevel: Self.excludedSupportComponents,
            maxFileBytes: Self.maxSupportFileBytes
        )

        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.6.0"
        #if os(iOS)
        let devName = "iPhone/iPad"
        #else
        let devName = Host.current().localizedName ?? "Mac"
        #endif

        return LocalSyncBackupArchive(
            schemaVersion: 1,
            exportedAt: Date(),
            appVersion: ver,
            deviceName: devName,
            accounts: accounts,
            userDefaults: exportedDefaults,
            customBackgroundImageBase64: bgBase64,
            pluginIndexes: pluginIndexes,
            pluginPackages: pluginPackages,
            pluginDataFiles: pluginDataFiles,
            supportFiles: supportFiles
        )
    }

    // MARK: - Export

    func exportToTempFile() throws -> (url: URL, summary: LocalBackupSummary) {
        isBusy = true
        defer { isBusy = false }
        let archive = buildCurrentArchive()
        let data = try Self.encodeArchive(archive)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "Coda-LocalBackup-\(formatter.string(from: Date())).\(Self.fileExtension)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        let summary = LocalBackupSummary(
            accounts: archive.accounts.count,
            settingsCount: archive.userDefaults.count,
            dataFiles: archive.supportFiles.count + archive.pluginDataFiles.count,
            plugins: archive.pluginPackages.count,
            hasWallpaper: archive.customBackgroundImageBase64 != nil,
            sourceDescription: filename
        )
        lastExportedAt = Date()
        lastStatusMessage = "已导出：\(summary.conciseMessage)"
        return (url, summary)
    }

    func exportToFolder(_ folderURL: URL) throws -> LocalBackupSummary {
        isBusy = true
        defer { isBusy = false }
        let scoped = folderURL.startAccessingSecurityScopedResource()
        defer { if scoped { folderURL.stopAccessingSecurityScopedResource() } }

        let archive = buildCurrentArchive()
        let data = try Self.encodeArchive(archive)
        let targetDir = folderURL.lastPathComponent == Self.folderName
            ? folderURL
            : folderURL.appendingPathComponent(Self.folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let fileURL = targetDir.appendingPathComponent(Self.backupFileName)
        try data.write(to: fileURL, options: .atomic)

        let summary = LocalBackupSummary(
            accounts: archive.accounts.count,
            settingsCount: archive.userDefaults.count,
            dataFiles: archive.supportFiles.count + archive.pluginDataFiles.count,
            plugins: archive.pluginPackages.count,
            hasWallpaper: archive.customBackgroundImageBase64 != nil,
            sourceDescription: targetDir.lastPathComponent
        )
        lastExportedAt = Date()
        lastStatusMessage = "已导出到「\(targetDir.lastPathComponent)」：\(summary.conciseMessage)"
        return summary
    }

    // MARK: - Import (Single File, Backup Folder, or Legacy CodaSync/Devices Folder)

    func importFromURL(_ url: URL) async throws -> LocalBackupSummary {
        isBusy = true
        defer { isBusy = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw LocalSyncBackupError.noBackupFound
        }

        if isDir.boolValue {
            if let file = Self.findBackupFile(in: url) {
                let data = try Data(contentsOf: file)
                let archive = try Self.decodeArchive(data)
                let summary = await applyArchive(archive, sourceDescription: file.lastPathComponent)
                lastStatusMessage = "已从「\(file.lastPathComponent)」导入：\(summary.conciseMessage)"
                return summary
            }
            if let legacy = Self.loadLegacySyncFolder(at: url) {
                let summary = await applyArchive(legacy, sourceDescription: url.lastPathComponent)
                lastStatusMessage = "已从旧同步目录导入：\(summary.conciseMessage)"
                return summary
            }
            throw LocalSyncBackupError.noBackupFound
        } else {
            let data = try Data(contentsOf: url)
            let archive = try Self.decodeArchive(data)
            let summary = await applyArchive(archive, sourceDescription: url.lastPathComponent)
            lastStatusMessage = "已导入：\(summary.conciseMessage)"
            return summary
        }
    }

    func applyArchive(
        _ archive: LocalSyncBackupArchive,
        defaults: UserDefaults = .standard,
        sourceDescription: String = "本地备份"
    ) async -> LocalBackupSummary {
        // 1. Restore UserDefaults (skip non-portable keys for safety).
        var restoredSettings = 0
        for (key, value) in archive.userDefaults where Self.shouldExportDefaultKey(key) {
            value.apply(forKey: key, to: defaults)
            restoredSettings += 1
        }
        defaults.synchronize()

        // 2. Restore support files & plugin data files.
        let supportRoot = CodaDirectories.applicationSupport("Coda")
        let supportCount = Self.writeFiles(archive.supportFiles, under: supportRoot)
        let pluginDataCount = Self.writeFiles(archive.pluginDataFiles, under: PluginDirectories.data)

        // 3. Reload live managers & wallpaper.
        let bgData = archive.customBackgroundImageBase64.flatMap { Data(base64Encoded: $0) }
        SettingsManager.shared.reloadFromDefaults(defaults)
        CustomBackgroundStore.shared.reloadFromDisk(restoredImageData: bgData)
        AudioStudioManager.shared.reloadFromDisk()
        SocialFollowStore.shared.reloadFromDisk()

        // 4. Restore plugin indexes & packages (best-effort so accounts/settings never fail).
        var restoredPlugins = 0
        let pluginMgr = PluginManager.shared
        for urlStr in archive.pluginIndexes {
            _ = try? await pluginMgr.applySynced(SyncedPlugin.indexID(urlStr), SyncedPlugin(index: urlStr)) { _ in [:] }
        }
        for pkg in archive.pluginPackages {
            guard let files = pkg.files, !files.isEmpty else { continue }
            let outcome = try? await pluginMgr.applySynced(pkg.id, pkg.syncedPlugin) { _ in files }
            if outcome == .applied { restoredPlugins += 1 }
        }

        // 5. Restore accounts & live sessions directly (no re-login needed!).
        let restoredAccounts = (try? MusicAccountManager.shared.importBackupAccounts(archive.accounts)) ?? 0

        #if os(iOS)
        WidgetSyncBridge.shared.reloadNow()
        #endif
        NotificationCenter.default.post(name: .codaDidRestoreLocalBackup, object: nil)

        return LocalBackupSummary(
            accounts: restoredAccounts,
            settingsCount: restoredSettings,
            dataFiles: supportCount + pluginDataCount,
            plugins: restoredPlugins,
            hasWallpaper: bgData != nil,
            sourceDescription: sourceDescription
        )
    }

    // MARK: - Legacy Sync Folder Rescue & File Helpers

    nonisolated static func findBackupFile(in folder: URL) -> URL? {
        let fm = FileManager.default
        let candidates = [
            folder.appendingPathComponent(backupFileName),
            folder.appendingPathComponent(folderName).appendingPathComponent(backupFileName),
        ]
        for url in candidates where fm.fileExists(atPath: url.path) {
            return url
        }
        let entries = (try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return entries
            .filter { $0.pathExtension.lowercased() == fileExtension }
            .sorted {
                let d0 = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let d1 = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return d0 > d1
            }
            .first
    }

    nonisolated static func loadLegacySyncFolder(at folder: URL) -> LocalSyncBackupArchive? {
        let fm = FileManager.default
        let roots = [
            folder,
            folder.appendingPathComponent(CodaIdentity.syncDirectoryName, isDirectory: true),
            folder.appendingPathComponent("CodaSync", isDirectory: true),
        ]
        var accountsByID: [String: SyncedAccount] = [:]
        var prefFields: [String: PreferenceEdit] = [:]
        let decoder = JSONDecoder()

        for root in roots {
            let devicesDir = root.appendingPathComponent("Devices", isDirectory: true)
            guard let devices = try? fm.contentsOfDirectory(at: devicesDir, includingPropertiesForKeys: nil),
                  !devices.isEmpty else { continue }
            for dev in devices where UUID(uuidString: dev.lastPathComponent) != nil {
                let accURL = dev.appendingPathComponent("accounts.json")
                if let data = try? Data(contentsOf: accURL),
                   let record = try? decoder.decode(SyncRecord<SyncedCollection<SyncedAccount>>.self, from: data),
                   let map = record.payload {
                    for (_, entry) in map.entries {
                        if let acc = entry.value,
                           !acc.userID.isEmpty, acc.userID != "0", !acc.credentials.isEmpty {
                            accountsByID[acc.id] = acc
                        }
                    }
                }
                let prefURL = dev.appendingPathComponent("preferences.json")
                if let data = try? Data(contentsOf: prefURL),
                   let record = try? decoder.decode(SyncRecord<SyncedPreferences>.self, from: data),
                   let prefs = record.payload {
                    for (k, edit) in prefs.fields {
                        if let existing = prefFields[k] {
                            if existing.revision < edit.revision { prefFields[k] = edit }
                        } else {
                            prefFields[k] = edit
                        }
                    }
                }
            }
        }

        guard !accountsByID.isEmpty || !prefFields.isEmpty else { return nil }
        var convertedDefaults: [String: BackupDefaultValue] = [:]
        for (k, edit) in prefFields {
            switch edit.value {
            case .boolean(let v): convertedDefaults[k] = .bool(v)
            case .number(let v): convertedDefaults[k] = .double(v)
            case .string(let v): convertedDefaults[k] = .string(v)
            case .strings(let v): convertedDefaults[k] = .strings(v)
            }
        }

        return LocalSyncBackupArchive(
            schemaVersion: 1,
            exportedAt: Date(),
            appVersion: "legacy-sync",
            deviceName: "旧版同步目录",
            accounts: Array(accountsByID.values).sorted { $0.id < $1.id },
            userDefaults: convertedDefaults,
            customBackgroundImageBase64: nil,
            pluginIndexes: [],
            pluginPackages: [],
            pluginDataFiles: [:],
            supportFiles: [:]
        )
    }

    private nonisolated static func collectFiles(
        under root: URL,
        skippingTopLevel: Set<String>,
        maxFileBytes: Int
    ) -> [String: Data] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [:] }
        var out: [String: Data] = [:]
        let basePath = root.resolvingSymlinksInPath().path
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [:] }

        for case let fileURL as URL in enumerator {
            let resolved = fileURL.resolvingSymlinksInPath().path
            guard resolved.hasPrefix(basePath + "/") else { continue }
            let relative = String(resolved.dropFirst(basePath.count + 1))
            let top = relative.split(separator: "/").first.map(String.init) ?? relative
            if skippingTopLevel.contains(top) {
                enumerator.skipDescendants()
                continue
            }
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize, size > 0, size <= maxFileBytes else {
                continue
            }
            if let data = try? Data(contentsOf: fileURL) {
                out[relative] = data
            }
        }
        return out
    }

    private nonisolated static func writeFiles(_ files: [String: Data], under root: URL) -> Int {
        let fm = FileManager.default
        var written = 0
        for (relative, data) in files {
            // Prevent path traversal.
            guard !relative.isEmpty,
                  !relative.hasPrefix("/"),
                  !relative.split(separator: "/").contains("..") else { continue }
            let dest = root.appendingPathComponent(relative)
            do {
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: dest, options: .atomic)
                written += 1
            } catch {
                continue
            }
        }
        return written
    }
}
