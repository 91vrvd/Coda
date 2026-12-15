import Foundation

/// Persists per-platform user playlist ordering so Sidebar and Library views
/// display playlists in the exact order the user prefers.
@MainActor
final class PlaylistOrderStore: ObservableObject {
    static let shared = PlaylistOrderStore()

    /// Keyed by `MusicProvider.rawValue` -> ordered list of playlist IDs.
    @Published private(set) var orders: [String: [Int]] = [:]

    private let defaults: UserDefaults
    private let storageKey = "library.customPlaylistOrders.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: [Int]].self, from: data) {
            self.orders = saved
        }
    }

    func ordered(_ playlists: [PlaylistSummary], for provider: MusicProvider) -> [PlaylistSummary] {
        guard let saved = orders[provider.rawValue], !saved.isEmpty else {
            return playlists
        }
        let rank = Dictionary(saved.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        return playlists.enumerated().sorted { lhs, rhs in
            let lr = rank[lhs.element.id] ?? Int.max
            let rr = rank[rhs.element.id] ?? Int.max
            if lr != rr { return lr < rr }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    func saveOrder(_ playlistIDs: [Int], for provider: MusicProvider) {
        var seen = Set<Int>()
        let deduped = playlistIDs.filter { seen.insert($0).inserted }
        orders[provider.rawValue] = deduped
        persist()
    }

    func pinToTop(_ playlistID: Int, currentIDs: [Int], for provider: MusicProvider) {
        var next = currentIDs.filter { $0 != playlistID }
        next.insert(playlistID, at: 0)
        saveOrder(next, for: provider)
    }

    func resetOrder(for provider: MusicProvider) {
        orders.removeValue(forKey: provider.rawValue)
        persist()
    }

    func hasCustomOrder(for provider: MusicProvider) -> Bool {
        guard let saved = orders[provider.rawValue] else { return false }
        return !saved.isEmpty
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(orders) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
