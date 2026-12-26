import Combine
import Foundation
import os

struct SearchHistoryEntry: Codable, Identifiable, Equatable, Sendable {
    let query: String
    var timestamp: Date

    var id: String { query.lowercased() }
}

/// Persistent, deduplicated, recency-ordered search history shared by all
/// search entry points on macOS, iPadOS, and iOS, with optional multi-device sync.
@MainActor
final class SearchHistoryStore: ObservableObject {
    static let shared = SearchHistoryStore()
    static let maxEntries = 30

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "search-history")

    @Published private(set) var entries: [SearchHistoryEntry] = []

    /// Fires when local edits happen so `SettingsManager.syncPreferenceChanges` can publish.
    let didChangeLocally = PassthroughSubject<Void, Never>()

    private let fileURL: URL
    private let defaults: UserDefaults

    var queries: [String] { entries.map(\.query) }

    init(fileURL: URL = CodaPaths.applicationSupport.appendingPathComponent("search-history.json"),
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.fileURL = fileURL
        load()
    }

    func record(_ rawQuery: String) {
        guard HostFeature.searchHistory.enabled(in: defaults) else { return }
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else { return }
        let normalized = trimmed.lowercased()
        entries.removeAll { $0.query.lowercased() == normalized }
        entries.insert(SearchHistoryEntry(query: trimmed, timestamp: Date()), at: 0)
        if entries.count > Self.maxEntries {
            entries = Array(entries.prefix(Self.maxEntries))
        }
        save()
        didChangeLocally.send()
    }

    func remove(_ query: String) {
        let normalized = query.lowercased()
        let before = entries.count
        entries.removeAll { $0.query.lowercased() == normalized }
        guard entries.count != before else { return }
        save()
        didChangeLocally.send()
    }

    func clearAll() {
        guard !entries.isEmpty else { return }
        entries = []
        save()
        didChangeLocally.send()
    }

    func applySyncedQueries(_ synced: [String]) {
        guard HostFeature.searchHistory.enabled(in: defaults) else { return }
        var seen = Set<String>()
        var next: [SearchHistoryEntry] = []
        let baseTime = Date()
        for (idx, raw) in synced.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 120 else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            next.append(SearchHistoryEntry(query: trimmed, timestamp: baseTime.addingTimeInterval(TimeInterval(-idx))))
            if next.count >= Self.maxEntries { break }
        }
        guard next.map(\.query) != entries.map(\.query) else { return }
        entries = next
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode([SearchHistoryEntry].self, from: data) else { return }
        entries = saved.sorted { $0.timestamp > $1.timestamp }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(entries)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Self.log.error("Failed to persist search history: \(error.localizedDescription, privacy: .public)")
        }
    }
}
