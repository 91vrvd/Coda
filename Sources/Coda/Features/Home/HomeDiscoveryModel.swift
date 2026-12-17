import Foundation
import Combine

@MainActor
final class HomeDiscoveryModel: ObservableObject {
    static let shared = HomeDiscoveryModel()
    typealias Content = HomeDiscoveryContent
    typealias Slot = HomeDiscoverySlot

    @Published private(set) var contents: [Slot: Content] = [:]
    @Published private(set) var failedSlots: Set<Slot> = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadingSlots = Set(MusicProvider.allCases.flatMap(\.homeDiscoverySlots))
    private var authentication: String?
    private var request: UUID?
    private var fetchedAt: Date?
    private let fetchHome: (Bool) async throws -> [Slot: Content]
    private let fetchPlaylists: (Bool) async throws -> [PlaylistSummary]
    private let availableSlots: () -> [Slot]
    private let fetchSongs: (Int) async throws -> [Track]

    init(fetchHome: @escaping (Bool) async throws -> [Slot: Content] = { try await MusicLibrary.homeDiscovery(refresh: $0) },
         fetchPlaylists: @escaping (Bool) async throws -> [PlaylistSummary] = { loggedIn in
             async let general = MusicLibrary.personalizedPlaylists(limit: 30)
             let daily = loggedIn ? try? await MusicLibrary.recommendResource() : nil
             let common = try? await general
             guard daily != nil || common != nil else { throw URLError(.cannotLoadFromNetwork) }
             var seen = Set<Int>()
             return ((daily ?? []) + (common ?? [])).filter { seen.insert($0.id).inserted }
         },
         fetchSongs: @escaping (Int) async throws -> [Track] = { try await MusicLibrary.homeTopSongs(areaID: $0) },
         availableSlots: @escaping () -> [Slot] = { MusicProviderContext.shared.current.homeDiscoverySlots }) {
        self.fetchHome = fetchHome
        self.fetchPlaylists = fetchPlaylists
        self.fetchSongs = fetchSongs
        self.availableSlots = availableSlots
    }

    func hydrateSnapshot(playlists: [String: [PlaylistSummary]], songs: [String: [Track]]) {
        guard contents.isEmpty else { return }
        var restored: [Slot: Content] = [:]
        for (raw, items) in playlists where !items.isEmpty {
            restored[Slot(rawValue: raw)] = .playlists(items)
        }
        for (raw, items) in songs where !items.isEmpty {
            restored[Slot(rawValue: raw)] = .songs(items)
        }
        guard !restored.isEmpty else { return }
        contents = restored
        for slot in restored.keys {
            loadingSlots.remove(slot)
        }
    }

    func exportSnapshot() -> (playlists: [String: [PlaylistSummary]], songs: [String: [Track]]) {
        var playlists: [String: [PlaylistSummary]] = [:]
        var songs: [String: [Track]] = [:]
        for (slot, value) in contents {
            switch value {
            case .playlists(let items) where !items.isEmpty:
                playlists[slot.rawValue] = Array(items.prefix(24))
            case .songs(let items) where !items.isEmpty:
                songs[slot.rawValue] = Array(items.prefix(40))
            default:
                break
            }
        }
        return (playlists, songs)
    }

    func load(loggedIn: Bool, force: Bool = false, now: Date = Date()) async {
        let binding = MusicProviderContext.shared.authenticationKey
        if binding != authentication {
            authentication = binding
            contents = [:]; failedSlots = []; fetchedAt = nil; request = nil
        }
        if !force {
            guard request == nil else { return }
            if failedSlots.isEmpty, let fetchedAt, now.timeIntervalSince(fetchedAt) >= 0,
               now.timeIntervalSince(fetchedAt) < 900 { return }
        }
        let token = UUID()
        request = token
        isLoading = true
        loadingSlots = Set(availableSlots())
        failedSlots = []
        defer {
            if request == token { request = nil; isLoading = false; loadingSlots = [] }
        }
        let slots = availableSlots()
        let server = (try? await fetchHome(force)) ?? [:]
        guard !Task.isCancelled, request == token, binding == MusicProviderContext.shared.authenticationKey else { return }
        // Make server modules visible before any slower fallback completes.
        for slot in slots {
            if let fresh = server[slot] {
                contents[slot] = fresh
                loadingSlots.remove(slot)
            }
        }
        let provider = MusicProviderContext.shared.current
        struct SlotContent { let slot: Slot; let content: Content? }
        await withTaskGroup(of: SlotContent.self) { group in
            for slot in slots where server[slot] == nil {
                group.addTask {
                    let content: Content?
                    switch slot {
                    case .playlists: content = await self.fallbackPlaylists(needed: true, loggedIn: loggedIn)
                    case .trending: content = await self.fallbackSongs(needed: true)
                    case .regional: content = await self.fallbackRegional(needed: true)
                    default:
                        // A platform that lists its blocks per account left this one out: it is empty.
                        if let block = provider.homeFeedBlock(slot), block.isOptional {
                            content = block.layout == .songs ? .songs([]) : .playlists([])
                        } else {
                            content = nil
                        }
                    }
                    return SlotContent(slot: slot, content: content)
                }
            }
            var failures = Set<Slot>()
            for await item in group {
                guard !Task.isCancelled, request == token,
                      binding == MusicProviderContext.shared.authenticationKey else { continue }
                if let fresh = item.content { contents[item.slot] = fresh }
                else { failures.insert(item.slot); failedSlots.insert(item.slot) }
                loadingSlots.remove(item.slot)
            }
            guard !Task.isCancelled, request == token,
                  binding == MusicProviderContext.shared.authenticationKey else { return }
            failedSlots = failures
        }
        guard !Task.isCancelled, request == token, binding == MusicProviderContext.shared.authenticationKey else { return }
        fetchedAt = now
    }

    private func fallbackPlaylists(needed: Bool, loggedIn: Bool) async -> Content? {
        guard needed else { return nil }
        guard let playlists = try? await fetchPlaylists(loggedIn) else { return nil }
        return .playlists(playlists)
    }

    private func fallbackSongs(needed: Bool) async -> Content? {
        guard needed else { return nil }
        guard let songs = try? await fetchSongs(0) else { return nil }
        return .songs(Self.mergeSongs([songs], limit: 100))
    }

    private func fallbackRegional(needed: Bool) async -> Content? {
        guard needed else { return nil }
        let fetch = fetchSongs
        struct RegionalBatch { let index: Int; let songs: [Track]? }
        return await withTaskGroup(of: RegionalBatch.self) { group in
            for (index, area) in [7, 96, 8, 16].enumerated() {
                group.addTask { RegionalBatch(index: index, songs: try? await fetch(area)) }
            }
            var batches: [Int: [Track]] = [:]
            for await item in group { if let songs = item.songs { batches[item.index] = songs } }
            guard !batches.isEmpty else { return nil }
            return .songs(Self.mergeSongs((0..<4).compactMap { batches[$0] }, limit: 100))
        }
    }

    /// Interleave regions so a full first page represents every available region.
    static func mergeSongs(_ groups: [[Track]], limit: Int) -> [Track] {
        HomeSongSuggestionSelection.select(groups, excluding: [], limit: limit)
    }
}
