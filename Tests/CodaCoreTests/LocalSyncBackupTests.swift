import Foundation
import Testing
@testable import CodaCore

@Suite("Local Sync backup export/import & legacy rescue")
struct LocalSyncBackupTests {
    @Test func defaultKeyFilterExcludesSystemAndNonPortableKeys() {
        #expect(LocalSyncBackupManager.shouldExportDefaultKey("settings.wifiQuality"))
        #expect(LocalSyncBackupManager.shouldExportDefaultKey("settings.customBackground.opacity"))
        #expect(!LocalSyncBackupManager.shouldExportDefaultKey("NSWindow Frame Main"))
        #expect(!LocalSyncBackupManager.shouldExportDefaultKey("AppleLanguages"))
        #expect(!LocalSyncBackupManager.shouldExportDefaultKey("sync.bookmark"))
        #expect(!LocalSyncBackupManager.shouldExportDefaultKey("sync.enabled"))
        #expect(!LocalSyncBackupManager.shouldExportDefaultKey("plugins.startingPlugin"))
    }

    @Test func backupDefaultValuePreservesExactTypes() throws {
        let suite = "coda.test.backup.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        BackupDefaultValue.bool(true).apply(forKey: "k.bool", to: defaults)
        BackupDefaultValue.int(42).apply(forKey: "k.int", to: defaults)
        BackupDefaultValue.double(0.75).apply(forKey: "k.double", to: defaults)
        BackupDefaultValue.string("hello").apply(forKey: "k.string", to: defaults)
        BackupDefaultValue.strings(["a", "b"]).apply(forKey: "k.strings", to: defaults)
        let rawData = Data([0x01, 0x02, 0x03])
        BackupDefaultValue.dataBase64(rawData.base64EncodedString()).apply(forKey: "k.data", to: defaults)

        #expect(defaults.bool(forKey: "k.bool") == true)
        #expect(defaults.integer(forKey: "k.int") == 42)
        #expect(abs(defaults.double(forKey: "k.double") - 0.75) < 0.001)
        #expect(defaults.string(forKey: "k.string") == "hello")
        #expect(defaults.stringArray(forKey: "k.strings") == ["a", "b"])
        #expect(defaults.data(forKey: "k.data") == rawData)
    }

    @Test func archiveEncodeDecodeRoundTripPreservesAccountsAndSettings() throws {
        let acc = SyncedAccount(
            provider: .netease,
            userID: "123456",
            nickname: "测试用户",
            avatarURL: "https://example.com/a.jpg",
            credentials: ["MUSIC_U": "token_xyz"]
        )
        let archive = LocalSyncBackupArchive(
            schemaVersion: 1,
            exportedAt: Date(timeIntervalSince1970: 1_766_800_000),
            appVersion: "1.6.0",
            deviceName: "TestMac",
            accounts: [acc],
            userDefaults: ["settings.enhancedFeaturesEnabled": .bool(true), "settings.volume": .double(0.8)],
            customBackgroundImageBase64: Data("fakejpg".utf8).base64EncodedString(),
            pluginIndexes: ["https://example.com/index.json"],
            pluginPackages: [],
            pluginDataFiles: ["netease/storage.json": Data("{}".utf8)],
            supportFiles: ["local-playlists.json": Data("[]".utf8)]
        )
        let data = try LocalSyncBackupManager.encodeArchive(archive)
        let decoded = try LocalSyncBackupManager.decodeArchive(data)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.accounts.count == 1)
        #expect(decoded.accounts[0].userID == "123456")
        #expect(decoded.accounts[0].credentials["MUSIC_U"] == "token_xyz")
        #expect(decoded.userDefaults["settings.enhancedFeaturesEnabled"] == .bool(true))
        #expect(decoded.customBackgroundImageBase64 != nil)
        #expect(decoded.pluginIndexes == ["https://example.com/index.json"])
        #expect(decoded.supportFiles["local-playlists.json"] == Data("[]".utf8))
    }

    @Test func findBackupFileAndLegacyDevicesRescueWork() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("coda-legacy-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let devID = UUID()
        let devDir = tmp.appendingPathComponent("CodaSync/Devices/\(devID.uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: devDir, withIntermediateDirectories: true)

        let acc = SyncedAccount(
            provider: .netease,
            userID: "778899",
            nickname: "旧容器账号",
            avatarURL: nil,
            credentials: ["MUSIC_U": "legacy_cookie", "userId": "778899"]
        )
        let rev = SyncRevision(counter: 1, deviceID: devID)
        var map = SyncedCollection<SyncedAccount>()
        map.entries[acc.id] = SyncedEntry(value: acc, revision: rev)
        let rec = SyncRecord(revision: rev, deviceName: "OldiPhone", updatedAt: Date(timeIntervalSince1970: 1_766_800_000), payload: map)
        try JSONEncoder().encode(rec).write(to: devDir.appendingPathComponent("accounts.json"))

        let rescued = LocalSyncBackupManager.loadLegacySyncFolder(at: tmp)
        #expect(rescued != nil)
        #expect(rescued?.accounts.count == 1)
        #expect(rescued?.accounts[0].userID == "778899")
        #expect(rescued?.accounts[0].credentials["MUSIC_U"] == "legacy_cookie")

        // Verify findBackupFile prefers Coda本地备份/coda-backup.json
        let sub = tmp.appendingPathComponent(LocalSyncBackupManager.folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let jsonFile = sub.appendingPathComponent(LocalSyncBackupManager.backupFileName)
        try Data("{}".utf8).write(to: jsonFile)
        #expect(LocalSyncBackupManager.findBackupFile(in: tmp)?.path == jsonFile.path)
    }
}
