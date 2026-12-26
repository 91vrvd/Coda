import Foundation
import Testing
@testable import CodaCore

@Suite("Storage budget safety")
struct StorageBudgetTests {
    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }

    @Test func absentMalformedOrOutOfRangePreferencesCannotEnableEviction() throws {
        #expect(!StorageBudget.decode(nil).enabled)
        #expect(!StorageBudget.decode(Data("not-json".utf8)).canClean)
        var policy = StorageBudget(enabled: true, automatic: true, limitMB: 0)
        #expect(!StorageBudget.decode(try JSONEncoder().encode(policy)).canClean)
        policy.limitMB = 500
        policy.included = []
        #expect(StorageBudget.decode(try JSONEncoder().encode(policy)) == policy)
        #expect(!policy.canClean)
        policy.included = [.downloads, .offlineIndex, .application, .account, .other]
        #expect(!policy.canClean)
        policy.included.insert(.musicCache)
        #expect(policy.canClean)
        policy.enabled = false
        #expect(!policy.canClean)
    }

    @Test func allElevenRowsCountEveryByteExactlyOnce() {
        var usage = StorageUsageSnapshot()
        usage.bytes = [.downloads: 9, .musicCache: 10, .imageCache: 11, .appData: 100]
        usage.appData = Dictionary(uniqueKeysWithValues: AppDataKind.allCases.map { ($0, Int64(10)) })
        let all = StorageBudget(included: Set(StorageBudgetCategory.allCases))
        #expect(all.included.count == 11)
        #expect(all.counted(in: usage) == usage.appBytes)
        #expect(StorageBudget().counted(in: usage) == 61)
    }

    @Test @MainActor func noProgressStopsAfterOneSafeOrderedPass() async {
        let policy = StorageBudget(enabled: true, automatic: true, limitMB: 500,
                                   included: Set(StorageBudgetCategory.allCases))
        var usage = StorageUsageSnapshot()
        usage.bytes = [.downloads: 600_000_000, .musicCache: 10, .imageCache: 11, .appData: 100]
        usage.appData = Dictionary(uniqueKeysWithValues: AppDataKind.allCases.map { ($0, Int64(10)) })
        var calls: [StorageBudgetCategory] = []
        _ = await policy.enforce(snapshot: usage, trim: { category, amount in
            calls.append(category)
            #expect(amount == 100_000_121)
            return false
        }, measure: { Issue.record("No mutation needs no rescan"); return nil })
        #expect(calls == [.temporary, .networkCache, .diagnostics, .library, .imageCache, .musicCache])
    }

    @Test @MainActor func respectsDeselectionExactBoundaryAndIncompleteMeasurements() async {
        var policy = StorageBudget(enabled: true, automatic: true, limitMB: 500)
        policy.included = [.downloads, .library, .musicCache]
        var usage = StorageUsageSnapshot()
        usage.bytes = [.downloads: 490_000_000, .musicCache: 10_000_000, .imageCache: 200_000_000]
        usage.appData = [.library: 100_000_000]
        var calls: [StorageBudgetCategory] = []
        let result = await policy.enforce(snapshot: usage, trim: { category, excess in
            #expect(excess == 100_000_000)
            calls.append(category)
            return true
        }, measure: { usage.appData[.library] = 0; return usage })
        #expect(calls == [.library])
        #expect(result.map { policy.counted(in: $0) } == policy.limitBytes)
        usage.partial = true
        usage.bytes[.musicCache] = 300_000_000
        let partial = await policy.enforce(snapshot: usage, trim: { _, _ in
            Issue.record("Never delete on a partial scan"); return false
        }, measure: { nil })
        #expect(partial == nil)
    }

    @Test func filesRequirePinnedParentsSingleLinksAgeAndUnchangedIdentity() throws {
        let base = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let fm = FileManager.default
        let folder = base.appendingPathComponent("images")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        let download = base.appendingPathComponent("keep.mp3")
        let bytes = Data(repeating: 3, count: 32_768)
        try bytes.write(to: download)
        try fm.createSymbolicLink(at: folder.appendingPathComponent("redirect"), withDestinationURL: download)
        try fm.linkItem(at: download, to: folder.appendingPathComponent("hard-link"))
        let alias = base.appendingPathComponent("alias")
        try fm.createSymbolicLink(at: alias, withDestinationURL: folder)
        #expect(StorageBudgetDirectory(alias) == nil)
        let root = try #require(StorageBudgetDirectory(folder))
        #expect(root.entry("../keep.mp3") == nil)
        #expect(root.entry("redirect") == nil)
        #expect(root.entry("hard-link") == nil)
        let cache = folder.appendingPathComponent("cache")
        try bytes.write(to: cache)
        let old = try #require(root.entry("cache"))
        try bytes.write(to: cache, options: .atomic)
        #expect(!root.remove(old))
        #expect(root.trim(bytes: 1, before: Date().addingTimeInterval(-600)) { _ in true }.isEmpty)
        let cleared = root.trim(bytes: 1, before: Date().addingTimeInterval(600)) { _ in true }
        #expect(cleared.map(\.name) == ["cache"])
        #expect(try Data(contentsOf: download) == bytes)
    }

    @Test func audioKeepsPlayingPrefetchedAndWritingTracksAndEvictsOnlyOneQuality() async throws {
        let base = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let cache = AudioCache(cacheDirectory: base)
        let payload = Data(repeating: 0x11, count: 32_768)
        func write(_ id: Int, _ quality: String) async throws -> UUID {
            let write = try await cache.beginWrite(trackID: id, requestedQuality: quality, servedQuality: quality,
                                                   source: .netease, fileExtension: "mp3", maximumSizeMB: 100)
            try payload.write(to: write.partialFileURL)
            let result = try await cache.commitAndRetain(write, byteCount: Int64(payload.count), contentType: "audio/mpeg")
            guard case .retained(_, let lease) = result else { throw OfflineAudioError.unavailable }
            return lease
        }
        let playing = try await write(1, "exhigh")
        for (id, quality) in [(2, "exhigh"), (3, "exhigh"), (4, "exhigh"), (4, "lossless")] {
            let lease = try await write(id, quality)
            try await cache.release(lease)
        }
        let active = try await cache.beginWrite(trackID: 3, requestedQuality: "lossless", servedQuality: "lossless",
                                                source: .netease, fileExtension: "flac", maximumSizeMB: 100)
        #expect(try await cache.cachedEntries(for: 4).count == 2)
        #expect(!(await cache.trimForBudget(bytes: 1, sparing: [2])))
        let pastWindow = Date().addingTimeInterval(3_600)
        #expect(await cache.trimForBudget(bytes: 1, sparing: [2], now: pastWindow))
        #expect(try await cache.cachedEntries(for: 4).count == 1)
        #expect(try await cache.cachedTrackIDs() == [1, 2, 3, 4])
        #expect(await cache.trimForBudget(bytes: 1_000_000, sparing: [2], now: pastWindow))
        #expect(try await cache.cachedTrackIDs() == [1, 2, 3])
        #expect(FileManager.default.fileExists(atPath: active.partialFileURL.path))
        #expect(!(await cache.trimForBudget(bytes: 1_000_000, sparing: [2], now: pastWindow)))
        try await cache.release(playing)
        try await cache.discard(active)
    }

    @Test func releasingSupersededCopyCannotDeleteItsReplacement() async throws {
        let base = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let cache = AudioCache(cacheDirectory: base)
        var held: [UUID] = []
        for byte: UInt8 in [1, 2] {
            let write = try await cache.beginWrite(trackID: 7, requestedQuality: "exhigh", servedQuality: "exhigh",
                                                   source: .netease, fileExtension: "mp3", maximumSizeMB: 100)
            try Data(repeating: byte, count: 8192).write(to: write.partialFileURL)
            let result = try await cache.commitAndRetain(write, byteCount: 8192, contentType: "audio/mpeg")
            guard case .retained(_, let lease) = result else { throw OfflineAudioError.unavailable }
            held.append(lease)
        }
        for lease in held { try await cache.release(lease) }
        let latest = try #require(try await cache.cachedEntries(for: 7).first)
        #expect(try Data(contentsOf: latest.fileURL).first == 2)
        #expect(try await cache.cachedTrackIDs() == [7])
        try await cache.enforce(maximumSizeMB: 0)
        #expect(try await cache.cachedTrackIDs().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasSuffix(".json") }.isEmpty)
    }
}
