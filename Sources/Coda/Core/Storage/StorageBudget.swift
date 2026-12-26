import Foundation

/// Order is significant. The last five rows can contribute to pressure but
/// never receive an eviction callback, even if a future UI selects them all.
enum StorageBudgetCategory: String, CaseIterable, Codable, Sendable {
    case temporary, networkCache, diagnostics, library, imageCache, musicCache
    case downloads, offlineIndex, account, application, other

    var canEvict: Bool {
        switch self {
        case .temporary, .networkCache, .diagnostics, .library, .imageCache, .musicCache: true
        case .downloads, .offlineIndex, .account, .application, .other: false
        }
    }

    func bytes(in snapshot: StorageUsageSnapshot) -> Int64 {
        switch self {
        case .temporary: snapshot.appData[.temporary] ?? 0
        case .networkCache: snapshot.appData[.networkCache] ?? 0
        case .diagnostics: snapshot.appData[.diagnostics] ?? 0
        case .library: snapshot.appData[.library] ?? 0
        case .imageCache: snapshot[.imageCache]
        case .musicCache: snapshot[.musicCache]
        case .downloads: snapshot[.downloads]
        case .offlineIndex: snapshot.appData[.offlineIndex] ?? 0
        case .account: snapshot.appData[.account] ?? 0
        case .application: snapshot.appData[.application] ?? 0
        case .other:
            // Analysis data and models are never automatically purged.
            [.other, .analysis, .models].reduce(Int64(0)) { $0 + (snapshot.appData[$1] ?? 0) }
        }
    }
}

struct StorageBudget: Codable, Equatable, Sendable {
    static let preferencesKey = "settings.storageBudget.v1"
    static let allowedMB = 500...100_000
    var enabled = false
    var automatic = false
    var limitMB = 5_000
    var included = Set(StorageBudgetCategory.allCases.filter(\.canEvict))

    // Keep the existing audio-cache preferences independent. A missing, corrupt
    // or newer settings record must never turn on automatic deletion.
    static func load(from defaults: UserDefaults) -> Self {
        decode(defaults.data(forKey: preferencesKey))
    }

    static func decode(_ data: Data?) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data),
              allowedMB.contains(value.limitMB) else { return Self() }
        return value
    }

    var limitBytes: Int64 { Int64(limitMB) * 1_000_000 }
    var canClean: Bool {
        enabled && automatic && Self.allowedMB.contains(limitMB) && included.contains(where: \.canEvict)
    }

    func counted(in snapshot: StorageUsageSnapshot) -> Int64 {
        included.reduce(0) { $0 + $1.bytes(in: snapshot) }
    }

    /// Each selected, disposable group gets at most one chance per pass.
    /// Re-measure after any changes, including URLCache whose disk reclamation
    /// can be asynchronous. An incomplete measurement is never authority to delete.
    @MainActor
    func enforce(
        snapshot: StorageUsageSnapshot,
        trim: (StorageBudgetCategory, Int64) async -> Bool,
        measure: () async -> StorageUsageSnapshot?
    ) async -> StorageUsageSnapshot? {
        guard canClean else { return snapshot }
        var current = snapshot
        for category in StorageBudgetCategory.allCases where category.canEvict && included.contains(category) {
            guard !Task.isCancelled, !current.partial, current.unavailableCategories.isEmpty else { return nil }
            let excess = counted(in: current) - limitBytes
            guard excess > 0 else { break }
            guard category.bytes(in: current) > 0 else { continue }
            if await trim(category, excess) {
                guard !Task.isCancelled, let fresh = await measure(), !fresh.partial,
                      fresh.unavailableCategories.isEmpty else { return nil }
                current = fresh
            }
        }
        return current
    }
}
