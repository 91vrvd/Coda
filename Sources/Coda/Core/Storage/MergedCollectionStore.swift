import Combine
import Foundation

/// Sorting order for tracks inside the unified cross-platform playlist.
enum MergedCollectionSortMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case interleaved
    case platformOrder
    case trackTitle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .interleaved: return "各平台穿插混排"
        case .platformOrder: return "按平台顺序排列"
        case .trackTitle: return "按歌名排序"
        }
    }

    var subtitle: String {
        switch self {
        case .interleaved: return "按平台轮流穿插，避免单一平台扎堆"
        case .platformOrder: return "依照你在账号管理中的平台优先级顺序排列"
        case .trackTitle: return "全部歌曲统一按歌名字母/拼音顺序排列"
        }
    }
}

/// Reference to one source playlist from any signed-in music platform.
struct MergedPlaylistRef: Codable, Hashable, Identifiable, Sendable {
    let provider: MusicProvider
    let playlistID: Int
    var name: String
    var coverURL: String?
    var trackCount: Int
    var isLikedPlaylist: Bool

    var id: String { "\(provider.rawValue):\(playlistID)" }

    init(
        provider: MusicProvider,
        playlistID: Int,
        name: String,
        coverURL: String? = nil,
        trackCount: Int = 0,
        isLikedPlaylist: Bool = false
    ) {
        self.provider = provider
        self.playlistID = playlistID
        self.name = name
        self.coverURL = coverURL
        self.trackCount = trackCount
        self.isLikedPlaylist = isLikedPlaylist
    }

    private enum CodingKeys: String, CodingKey {
        case provider, playlistID, name, coverURL, trackCount, isLikedPlaylist
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = (try? c.decode(MusicProvider.self, forKey: .provider)) ?? .netease
        playlistID = (try? c.decode(Int.self, forKey: .playlistID)) ?? 0
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        coverURL = try? c.decode(String.self, forKey: .coverURL)
        trackCount = (try? c.decode(Int.self, forKey: .trackCount)) ?? 0
        isLikedPlaylist = (try? c.decode(Bool.self, forKey: .isLikedPlaylist)) ?? false
    }
}

/// Persisted user selection describing which playlists merge into the unified collection.
/// By default (`excludedLikedKeys` empty & `includedExtraPlaylists` empty) with
/// `mergedCollectionIncludeAllLiked == true`, every signed-in platform's Liked Songs list
/// is merged automatically and follows future account/like updates.
struct MergedCollectionSelection: Codable, Equatable, Sendable {
    /// Liked-playlist keys (`"provider:playlistID"`) explicitly excluded by the user.
    var excludedLikedKeys: Set<String>
    /// Additional playlists explicitly included by the user across any platform.
    var includedExtraPlaylists: [MergedPlaylistRef]

    init(excludedLikedKeys: Set<String> = [], includedExtraPlaylists: [MergedPlaylistRef] = []) {
        self.excludedLikedKeys = excludedLikedKeys
        self.includedExtraPlaylists = includedExtraPlaylists
    }

    private enum CodingKeys: String, CodingKey {
        case excludedLikedKeys, includedExtraPlaylists
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        excludedLikedKeys = (try? c.decodeIfPresent(Set<String>.self, forKey: .excludedLikedKeys)) ?? []
        includedExtraPlaylists = (try? c.decodeIfPresent([MergedPlaylistRef].self, forKey: .includedExtraPlaylists)) ?? []
    }
}

/// One playlist's resolved tracks for pure merging/dedup/sorting.
struct MergedPlaylistTrackBucket {
    let ref: MergedPlaylistRef
    let tracks: [Track]
}

/// Single unified playlist that merges Liked Songs (by default) plus any user-selected
/// playlists across all signed-in music platforms, with automatic sync-following and
/// credential-free local caching.
@MainActor
final class MergedCollectionStore: ObservableObject {
    static let shared = MergedCollectionStore()

    @Published private(set) var selection: MergedCollectionSelection = .init()
    @Published private(set) var activeSources: [MergedPlaylistRef] = []
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastError: String?

    private var cachedBucketsByKey: [String: [Track]] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var debouncedSyncTask: Task<Void, Never>?
    private var activeSyncTask: Task<Void, Never>?
    private var syncGeneration = 0
    private var lastCompletedSyncUptime: TimeInterval = 0
    private var lastSyncedSourceSignature = ""
    private static let persistenceQueue = DispatchQueue(label: "wow.caicai.coda.merged-collection.io", qos: .utility)

    private static let maxTracksPerPlaylist = 2_000
    private static let autoSyncCooldownSeconds: TimeInterval = 90
    private var debouncedRebuildTask: Task<Void, Never>?
    private var rebuildGeneration = 0

    private struct CachedMergedArchive: Codable {
        let savedAt: Date
        let sources: [MergedPlaylistRef]
        let bucketsByKey: [String: [Track]]

        init(savedAt: Date, sources: [MergedPlaylistRef], bucketsByKey: [String: [Track]]) {
            self.savedAt = savedAt
            self.sources = sources
            self.bucketsByKey = bucketsByKey
        }

        private enum CodingKeys: String, CodingKey {
            case savedAt, sources, bucketsByKey
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            savedAt = (try? c.decodeIfPresent(Date.self, forKey: .savedAt)) ?? Date()
            sources = (try? c.decodeIfPresent([MergedPlaylistRef].self, forKey: .sources)) ?? []
            bucketsByKey = (try? c.decodeIfPresent([String: [Track]].self, forKey: .bucketsByKey)) ?? [:]
        }
    }

    private struct FetchedPlaylistBucket {
        let ref: MergedPlaylistRef
        let tracks: [Track]?
        let error: String?
    }

    private init() {
        loadSelectionFromDisk()
        loadCacheFromDisk()
        rebuildMergedTracksFromCache()
        observeSyncSignals()
    }

    // MARK: - Derived Properties

    var sortMode: MergedCollectionSortMode {
        MergedCollectionSortMode(rawValue: SettingsManager.shared.mergedCollectionSortModeRaw) ?? .interleaved
    }

    /// Count of distinct contributing platforms currently in `activeSources` (or `tracks`).
    var contributingProviders: [MusicProvider] {
        let ordered = AggregateMode.shared.order
        let activeSet = Set(activeSources.map(\.provider)).union(tracks.map(\.provider))
        return ordered.filter(activeSet.contains)
    }

    /// Per-platform track counts inside the currently merged list.
    var providerTrackCounts: [MusicProvider: Int] {
        var counts: [MusicProvider: Int] = [:]
        for track in tracks {
            counts[track.provider, default: 0] += 1
        }
        return counts
    }

    /// Up to 4 representative cover URLs across contributing platforms for a 2×2 cover collage.
    var collageCoverURLs: [String] {
        var result: [String] = []
        var seen = Set<String>()
        // Prioritize one artwork from each distinct platform first.
        for provider in contributingProviders {
            if let cover = tracks.first(where: { $0.provider == provider && !($0.album.picUrl ?? "").isEmpty })?.album.picUrl,
               seen.insert(cover).inserted {
                result.append(cover)
            } else if let cover = activeSources.first(where: { $0.provider == provider && !($0.coverURL ?? "").isEmpty })?.coverURL,
                      seen.insert(cover).inserted {
                result.append(cover)
            }
            if result.count >= 4 { return result }
        }
        // Fill remaining slots from top tracks or source playlist covers.
        for track in tracks {
            if let cover = track.album.picUrl, !cover.isEmpty, seen.insert(cover).inserted {
                result.append(cover)
                if result.count >= 4 { return result }
            }
        }
        for source in activeSources {
            if let cover = source.coverURL, !cover.isEmpty, seen.insert(cover).inserted {
                result.append(cover)
                if result.count >= 4 { return result }
            }
        }
        return result
    }

    /// Short live summary text shown on Settings rows & Library cards.
    var summaryLine: String {
        let providerCount = max(contributingProviders.count, Set(effectiveSelectedSources().map(\.provider)).count)
        let sourceCount = max(activeSources.count, effectiveSelectedSources().count)
        if tracks.isEmpty {
            if isSyncing { return "正在同步全平台收藏…" }
            if sourceCount > 0 { return "已关联 \(providerCount) 个平台 · \(sourceCount) 张歌单" }
            return "登录多平台后自动融合收藏"
        }
        return "\(providerCount) 个平台 · \(sourceCount) 张歌单 · \(tracks.count) 首"
    }

    // MARK: - Discovery & Selection

    /// Identifies the primary "Liked Songs" playlist ID for a platform.
    nonisolated static func likedPlaylistID(
        for provider: MusicProvider,
        playlists: [PlaylistSummary],
        baseProvider: MusicProvider,
        baseLikedID: Int?,
        likedSongsAlwaysAvailable: Bool
    ) -> Int? {
        if provider == baseProvider {
            if let baseLikedID { return baseLikedID }
            if let flagged = playlists.first(where: \.isLikedSongsList)?.id { return flagged }
            return likedSongsAlwaysAvailable ? playlists.first?.id : nil
        }
        if let flagged = playlists.first(where: \.isLikedSongsList)?.id { return flagged }
        return likedSongsAlwaysAvailable ? playlists.first?.id : nil
    }

    /// All currently signed-in platforms and their playlists, ready for the Settings/Picker UI.
    func availablePlaylistsByProvider() -> [(provider: MusicProvider, playlists: [MergedPlaylistRef])] {
        let mode = AggregateMode.shared
        let account = AccountStore.shared
        var groups: [(MusicProvider, [MergedPlaylistRef])] = []
        for provider in mode.providers {
            let rawLists = mode.playlists(of: provider)
            let likedID = Self.likedPlaylistID(
                for: provider,
                playlists: rawLists,
                baseProvider: account.provider,
                baseLikedID: account.likedSongsPlaylist?.id,
                likedSongsAlwaysAvailable: provider.descriptor.likedSongsAlwaysAvailable
            )
            let refs = rawLists.map { pl in
                MergedPlaylistRef(
                    provider: provider,
                    playlistID: pl.id,
                    name: pl.name,
                    coverURL: pl.coverURL,
                    trackCount: pl.trackCount,
                    isLikedPlaylist: pl.isLikedSongsList || pl.id == likedID
                )
            }
            if !refs.isEmpty {
                groups.append((provider, refs))
            }
        }
        return groups
    }

    /// Evaluates whether a given playlist ref is currently included in the unified collection.
    func isSelected(_ ref: MergedPlaylistRef) -> Bool {
        Self.isPlaylistSelected(
            ref,
            selection: selection,
            includeAllLiked: SettingsManager.shared.mergedCollectionIncludeAllLiked
        )
    }

    nonisolated static func isPlaylistSelected(
        _ ref: MergedPlaylistRef,
        selection: MergedCollectionSelection,
        includeAllLiked: Bool
    ) -> Bool {
        if ref.isLikedPlaylist && includeAllLiked {
            return !selection.excludedLikedKeys.contains(ref.id)
        }
        return selection.includedExtraPlaylists.contains { $0.id == ref.id }
    }

    /// Computes the ordered list of playlists currently feeding the unified collection.
    func effectiveSelectedSources() -> [MergedPlaylistRef] {
        let includeAllLiked = SettingsManager.shared.mergedCollectionIncludeAllLiked
        let discovered = availablePlaylistsByProvider()
        var result: [MergedPlaylistRef] = []
        var seen = Set<String>()

        for (_, refs) in discovered {
            for ref in refs where Self.isPlaylistSelected(ref, selection: selection, includeAllLiked: includeAllLiked) {
                if seen.insert(ref.id).inserted {
                    result.append(ref)
                }
            }
        }

        // Keep any user-picked playlist whose provider is signed in even if its playlist list hasn't
        // finished hydrating yet on cold launch.
        let activeProviders = Set(AggregateMode.shared.providers)
        for extra in selection.includedExtraPlaylists where activeProviders.contains(extra.provider) {
            if seen.insert(extra.id).inserted {
                result.append(extra)
            }
        }
        return result
    }

    /// Checks or unchecks a playlist across any platform and immediately persists + re-syncs.
    func togglePlaylist(_ ref: MergedPlaylistRef) {
        var next = selection
        let includeAllLiked = SettingsManager.shared.mergedCollectionIncludeAllLiked
        if ref.isLikedPlaylist && includeAllLiked {
            if next.excludedLikedKeys.contains(ref.id) {
                next.excludedLikedKeys.remove(ref.id)
            } else {
                next.excludedLikedKeys.insert(ref.id)
            }
        } else {
            if let idx = next.includedExtraPlaylists.firstIndex(where: { $0.id == ref.id }) {
                next.includedExtraPlaylists.remove(at: idx)
            } else {
                next.includedExtraPlaylists.append(ref)
            }
        }
        selection = next
        saveSelectionToDisk()
        rebuildMergedTracksFromCache()
        scheduleAutoSync(force: true, delayNanoseconds: 350_000_000)
    }

    /// Resets selection to the clean default: automatically merge every signed-in platform's Liked Songs.
    func resetToDefaultLikedOnly() {
        selection = MergedCollectionSelection()
        saveSelectionToDisk()
        SettingsManager.shared.mergedCollectionIncludeAllLiked = true
        rebuildMergedTracksFromCache()
        scheduleAutoSync(force: true, delayNanoseconds: 250_000_000)
    }

    // MARK: - Real-Time Sync-Follow

    /// Called when the user likes or unlikes a track so the unified collection reflects
    /// the change immediately without waiting for the background network sync.
    func notifyTrackLikeMutation(track: Track?, trackID: Int, provider: MusicProvider, liked: Bool) {
        guard SettingsManager.shared.mergedCollectionEnabled else { return }
        let sources = effectiveSelectedSources()
        guard let likedSource = sources.first(where: { $0.provider == provider && $0.isLikedPlaylist }) else { return }

        var bucket = cachedBucketsByKey[likedSource.id] ?? []
        if liked {
            if let track {
                bucket.removeAll { $0.id == track.id && $0.provider == track.provider }
                bucket.insert(track, at: 0)
                cachedBucketsByKey[likedSource.id] = bucket
                rebuildMergedTracksFromCache()
                saveCacheToDisk()
            }
        } else {
            let before = bucket.count
            bucket.removeAll { $0.id == trackID }
            if bucket.count != before {
                cachedBucketsByKey[likedSource.id] = bucket
                rebuildMergedTracksFromCache()
                saveCacheToDisk()
            }
        }
        scheduleAutoSync(force: true, delayNanoseconds: 1_800_000_000)
    }

    private func observeSyncSignals() {
        let account = AccountStore.shared
        let aggregate = AggregateMode.shared
        let settings = SettingsManager.shared

        account.$libraryRevision
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleAutoSync(force: false, delayNanoseconds: 800_000_000)
            }
            .store(in: &cancellables)

        account.$userPlaylists
            .dropFirst()
            .sink { [weak self] _ in
                guard let self else { return }
                self.scheduleRebuildFromCache()
                self.scheduleAutoSync(force: false, delayNanoseconds: 1_500_000_000)
            }
            .store(in: &cancellables)

        aggregate.$libraries
            .dropFirst()
            .sink { [weak self] _ in
                guard let self else { return }
                self.scheduleRebuildFromCache()
                self.scheduleAutoSync(force: false, delayNanoseconds: 1_500_000_000)
            }
            .store(in: &cancellables)

        aggregate.$disabledProviders
            .dropFirst()
            .sink { [weak self] _ in
                guard let self else { return }
                self.scheduleRebuildFromCache()
                self.scheduleAutoSync(force: true, delayNanoseconds: 800_000_000)
            }
            .store(in: &cancellables)

        aggregate.$order
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.rebuildMergedTracksFromCache()
                }
            }
            .store(in: &cancellables)

        settings.$mergedCollectionEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                // Defer past `@Published` `willSet` so downstream readers see `didSet` state.
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if enabled {
                        self.scheduleAutoSync(force: true, delayNanoseconds: 300_000_000)
                    } else {
                        self.debouncedSyncTask?.cancel()
                        self.activeSyncTask?.cancel()
                        self.isSyncing = false
                    }
                }
            }
            .store(in: &cancellables)

        settings.$mergedCollectionIncludeAllLiked
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.rebuildMergedTracksFromCache()
                    self.scheduleAutoSync(force: true, delayNanoseconds: 350_000_000)
                }
            }
            .store(in: &cancellables)

        settings.$mergedCollectionDedupSameSong
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.rebuildMergedTracksFromCache()
                }
            }
            .store(in: &cancellables)

        settings.$mergedCollectionSortModeRaw
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.rebuildMergedTracksFromCache()
                }
            }
            .store(in: &cancellables)
    }

    func scheduleAutoSync(force: Bool = false, delayNanoseconds: UInt64 = 700_000_000) {
        guard SettingsManager.shared.mergedCollectionEnabled else { return }
        debouncedSyncTask?.cancel()
        debouncedSyncTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            await self.syncNow(force: force)
        }
    }

    /// Synchronizes all currently selected playlists across all signed-in platforms.
    func syncNow(force: Bool = true) async {
        guard SettingsManager.shared.mergedCollectionEnabled else { return }
        let sources = effectiveSelectedSources()
        let signature = sources.map { "\($0.id):\($0.trackCount)" }.joined(separator: "|")

        if sources.isEmpty {
            activeSources = []
            tracks = []
            lastError = nil
            return
        }

        let uptime = ProcessInfo.processInfo.systemUptime
        if !force,
           !tracks.isEmpty,
           signature == lastSyncedSourceSignature,
           uptime - lastCompletedSyncUptime < Self.autoSyncCooldownSeconds {
            rebuildMergedTracksFromCache()
            return
        }

        activeSyncTask?.cancel()
        syncGeneration &+= 1
        let generation = syncGeneration

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSyncing = true
            self.lastError = nil
            defer {
                if self.syncGeneration == generation {
                    self.isSyncing = false
                }
            }

            let fetched = await Self.fetchAllPlaylists(sources)
            guard !Task.isCancelled, self.syncGeneration == generation else { return }

            var failures: [String] = []
            var succeededAny = false
            for item in fetched {
                if let list = item.tracks {
                    self.cachedBucketsByKey[item.ref.id] = list
                    list.forEach { PlatformCatalogStore.shared.restore($0) }
                    succeededAny = true
                } else if let error = item.error {
                    failures.append("\(item.ref.provider.name)「\(item.ref.name)」：\(error)")
                }
            }

            self.activeSources = sources
            self.rebuildMergedTracksFromCache()
            if succeededAny {
                self.lastSyncedAt = Date()
                self.lastCompletedSyncUptime = ProcessInfo.processInfo.systemUptime
                self.lastSyncedSourceSignature = signature
                self.saveCacheToDisk()
            }
            self.lastError = failures.isEmpty ? nil : failures.first
            RunLog.info(.library, "全平台收藏歌单已同步：\(sources.count) 张歌单 → \(self.tracks.count) 首歌曲"
                + (failures.isEmpty ? "" : "（部分失败：\(failures.count)）"))
        }
        activeSyncTask = task
        await task.value
    }

    private static func fetchAllPlaylists(_ sources: [MergedPlaylistRef]) async -> [FetchedPlaylistBucket] {
        var byKey: [String: FetchedPlaylistBucket] = [:]
        await withTaskGroup(of: FetchedPlaylistBucket.self) { group in
            for ref in sources {
                group.addTask { @MainActor in
                    do {
                        let list = try await Self.fetchTracks(for: ref)
                        return FetchedPlaylistBucket(ref: ref, tracks: list, error: nil)
                    } catch is CancellationError {
                        return FetchedPlaylistBucket(ref: ref, tracks: nil, error: nil)
                    } catch {
                        return FetchedPlaylistBucket(ref: ref, tracks: nil, error: error.localizedDescription)
                    }
                }
            }
            for await bucket in group {
                byKey[bucket.ref.id] = bucket
            }
        }
        return sources.compactMap { byKey[$0.id] }
    }

    private static func fetchTracks(for ref: MergedPlaylistRef) async throws -> [Track] {
        try await MusicProviderContext.scope(ref.provider) {
            if ref.provider != AccountStore.shared.provider {
                await ref.provider.platform.prepareSession()
            }
            let page = try await MusicLibrary.playlistDetail(id: ref.playlistID)
            var tracks = page.playlist.tracks
            // NetEase `/v6/playlist/detail` returns the initial page + complete `trackIds`.
            if page.playlist.qishuiFeed == nil, page.playlist.trackIds.count > tracks.count {
                let loadedIDs = Set(tracks.map(\.id))
                let remaining = page.playlist.trackIds
                    .map(\.id)
                    .filter { !loadedIDs.contains($0) }
                    .prefix(max(0, maxTracksPerPlaylist - tracks.count))
                let remainingList = Array(remaining)
                for chunkStart in stride(from: 0, to: remainingList.count, by: 500) {
                    try Task.checkCancellation()
                    let chunk = Array(remainingList[chunkStart..<min(chunkStart + 500, remainingList.count)])
                    guard let more = try? await MusicLibrary.songDetails(ids: chunk) else { break }
                    tracks.append(contentsOf: more.songs)
                }
                if tracks.count > 1 {
                    let known = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                    let ordered = page.playlist.trackIds.prefix(maxTracksPerPlaylist).compactMap { known[$0.id] }
                    if !ordered.isEmpty {
                        tracks = ordered
                    }
                }
            }
            if tracks.count > maxTracksPerPlaylist {
                tracks = Array(tracks.prefix(maxTracksPerPlaylist))
            }
            return tracks
        }
    }

    // MARK: - Pure Merging, Deduplication & Ordering

    private func scheduleRebuildFromCache(delayNanoseconds: UInt64 = 300_000_000) {
        debouncedRebuildTask?.cancel()
        debouncedRebuildTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            self.rebuildMergedTracksFromCache()
        }
    }

    private func rebuildMergedTracksFromCache() {
        let sources = effectiveSelectedSources()
        let effective = sources.isEmpty ? activeSources : sources
        if !sources.isEmpty {
            activeSources = sources
        }
        let buckets = effective.compactMap { ref -> MergedPlaylistTrackBucket? in
            guard let list = cachedBucketsByKey[ref.id], !list.isEmpty else { return nil }
            return MergedPlaylistTrackBucket(ref: ref, tracks: list)
        }
        let dedupSameSong = SettingsManager.shared.mergedCollectionDedupSameSong
        let currentSortMode = sortMode
        rebuildGeneration &+= 1
        let generation = rebuildGeneration
        Task.detached(priority: .userInitiated) { [weak self] in
            let merged = Self.mergeTracks(
                buckets: buckets,
                dedupSameSong: dedupSameSong,
                sortMode: currentSortMode
            )
            await MainActor.run { [weak self] in
                guard let self, self.rebuildGeneration == generation else { return }
                let catalog = PlatformCatalogStore.shared
                let initialLimit = min(200, merged.count)
                for index in 0..<initialLimit {
                    let track = merged[index]
                    if catalog.catalog.songs[track.id] == nil {
                        catalog.restore(track)
                    }
                }
                self.tracks = merged
                if initialLimit < merged.count {
                    Task { @MainActor [weak self] in
                        var offset = initialLimit
                        while offset < merged.count {
                            await Task.yield()
                            guard let self, self.rebuildGeneration == generation else { return }
                            let end = min(offset + 200, merged.count)
                            for index in offset..<end {
                                let track = merged[index]
                                if catalog.catalog.songs[track.id] == nil {
                                    catalog.restore(track)
                                }
                            }
                            offset = end
                        }
                    }
                }
            }
        }
    }

    /// Pure deterministic merge of multi-platform playlist buckets.
    nonisolated static func mergeTracks(
        buckets: [MergedPlaylistTrackBucket],
        dedupSameSong: Bool,
        sortMode: MergedCollectionSortMode
    ) -> [Track] {
        guard !buckets.isEmpty else { return [] }

        var combined: [Track] = []
        switch sortMode {
        case .interleaved:
            let maxCount = buckets.map { $0.tracks.count }.max() ?? 0
            combined.reserveCapacity(buckets.reduce(0) { $0 + $1.tracks.count })
            for index in 0..<maxCount {
                for bucket in buckets where index < bucket.tracks.count {
                    combined.append(bucket.tracks[index])
                }
            }
        case .platformOrder, .trackTitle:
            combined.reserveCapacity(buckets.reduce(0) { $0 + $1.tracks.count })
            for bucket in buckets {
                combined.append(contentsOf: bucket.tracks)
            }
        }

        // Always deduplicate exact (provider, trackID), and optionally cross-platform same song.
        var seenIDs = Set<String>()
        var seenSignatures = Set<String>()
        var unique: [Track] = []
        unique.reserveCapacity(combined.count)

        for track in combined {
            let exactKey = "\(track.provider.rawValue):\(track.id)"
            guard seenIDs.insert(exactKey).inserted else { continue }
            if dedupSameSong {
                let sig = normalizedSongSignature(name: track.name, artist: track.artists.first?.name ?? track.artistNames)
                if !sig.isEmpty, !seenSignatures.insert(sig).inserted {
                    continue
                }
            }
            unique.append(track)
        }

        if sortMode == .trackTitle {
            unique = PlaylistTrackSort.songName.sorted(unique)
        }
        return unique
    }

    nonisolated static func normalizedSongSignature(name: String, artist: String) -> String {
        let cleanName = normalizeToken(name)
        let cleanArtist = normalizeToken(artist)
        guard !cleanName.isEmpty else { return "" }
        return "\(cleanName)::\(cleanArtist)"
    }

    private nonisolated static func normalizeToken(_ text: String) -> String {
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        let stripped = folded.unicodeScalars.filter { scalar in
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return false }
            if CharacterSet.punctuationCharacters.contains(scalar) {
                // Keep parentheses so "(Live)" / "(Remix)" / "(伴奏)" stay distinct from studio originals.
                return scalar == "(" || scalar == ")"
            }
            return true
        }
        return String(String.UnicodeScalarView(stripped))
    }

    // MARK: - Credential-Free Local Persistence

    private static var storageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Coda/MergedCollection", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var selectionURL: URL { storageDirectory.appendingPathComponent("selection.json") }
    private static var cacheURL: URL { storageDirectory.appendingPathComponent("merged-cache.json") }

    private func loadSelectionFromDisk() {
        guard let data = try? Data(contentsOf: Self.selectionURL),
              let decoded = try? JSONDecoder().decode(MergedCollectionSelection.self, from: data) else { return }
        selection = decoded
    }

    private func saveSelectionToDisk() {
        guard let data = try? JSONEncoder().encode(selection) else { return }
        try? data.write(to: Self.selectionURL, options: .atomic)
    }

    private func loadCacheFromDisk() {
        let cacheURL = Self.cacheURL
        let gen = syncGeneration
        Self.persistenceQueue.async { [weak self] in
            guard let data = try? Data(contentsOf: cacheURL),
                  let archive = try? JSONDecoder().decode(CachedMergedArchive.self, from: data) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.syncGeneration == gen, self.cachedBucketsByKey.isEmpty else { return }
                self.lastSyncedAt = archive.savedAt
                self.activeSources = archive.sources
                self.cachedBucketsByKey = archive.bucketsByKey
                self.rebuildMergedTracksFromCache()
            }
        }
    }

    private func saveCacheToDisk() {
        // Keep only buckets belonging to active sources so removed playlists don't bloat disk.
        let allowed = Set(activeSources.map(\.id))
        let trimmedBuckets = cachedBucketsByKey.filter { allowed.contains($0.key) }
        let archive = CachedMergedArchive(savedAt: lastSyncedAt ?? Date(), sources: activeSources, bucketsByKey: trimmedBuckets)
        let targetURL = Self.cacheURL
        Self.persistenceQueue.async {
            guard let data = try? JSONEncoder().encode(archive) else { return }
            try? data.write(to: targetURL, options: .atomic)
        }
    }
}
