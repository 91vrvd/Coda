import Combine
import Foundation

// MARK: - Local Multi-Signal Roaming Feedback State (Zero AI Tokens)

/// Persisted lightweight behavioral feedback for Music Roaming (`roaming-feedback.json`).
/// Tracks skips, completions, and a rolling recency window so roaming adapts immediately
/// to listener taste without calling any AI/LLM endpoint.
struct RoamingFeedbackState: Codable, Equatable, Sendable {
    var skipCountsByTrackID: [Int: Int] = [:]
    var skipCountsByArtist: [String: Int] = [:]
    var completedCountsByArtist: [String: Int] = [:]
    var recentPlayedTrackIDs: [Int] = []
    var recentTitleKeys: [String] = []
    var updatedAt: Date = .distantPast

    nonisolated static let maxRecentWindow = 60

    mutating func recordTransition(
        track: Track,
        listenedSeconds: TimeInterval,
        duration: TimeInterval,
        userSkipped: Bool,
        now: Date = Date()
    ) {
        updatedAt = now
        let effectiveDuration = duration > 0 ? duration : max(0, track.duration)
        let artists = AggregateTrackMatcher.normalizedArtistSet(from: track)

        // Update rolling recency window to prevent short-term repeats.
        recentPlayedTrackIDs.removeAll { $0 == track.id }
        recentPlayedTrackIDs.insert(track.id, at: 0)
        if recentPlayedTrackIDs.count > Self.maxRecentWindow {
            recentPlayedTrackIDs.removeLast(recentPlayedTrackIDs.count - Self.maxRecentWindow)
        }
        if let norm = AggregateTrackMatcher.normalize(track) {
            recentTitleKeys.removeAll { $0 == norm.titleKey }
            recentTitleKeys.insert(norm.titleKey, at: 0)
            if recentTitleKeys.count > Self.maxRecentWindow {
                recentTitleKeys.removeLast(recentTitleKeys.count - Self.maxRecentWindow)
            }
        }

        // Skip penalty when user skips early.
        let isEarlySkip = userSkipped && (
            (effectiveDuration >= 45 && listenedSeconds < 20)
            || listenedSeconds < 12
        )
        if isEarlySkip {
            skipCountsByTrackID[track.id] = min(6, (skipCountsByTrackID[track.id] ?? 0) + 1)
            for token in artists {
                skipCountsByArtist[token] = min(8, (skipCountsByArtist[token] ?? 0) + 1)
            }
            return
        }

        // Positive affinity on deep / completed listening.
        let ratio = effectiveDuration > 10 ? (listenedSeconds / effectiveDuration) : 0
        if ratio >= 0.65 || listenedSeconds >= 90 {
            for token in artists {
                completedCountsByArtist[token] = min(20, (completedCountsByArtist[token] ?? 0) + 1)
            }
            // Forgive one old skip count if the user actually listened through this track.
            if let old = skipCountsByTrackID[track.id], old > 0 {
                skipCountsByTrackID[track.id] = old - 1
            }
        }
    }

    /// Trims dictionaries to bounded size so disk state stays tiny.
    mutating func compact() {
        if skipCountsByTrackID.count > 400 {
            let kept = skipCountsByTrackID.sorted { $0.value > $1.value }.prefix(300)
            skipCountsByTrackID = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        if skipCountsByArtist.count > 250 {
            let kept = skipCountsByArtist.sorted { $0.value > $1.value }.prefix(180)
            skipCountsByArtist = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        if completedCountsByArtist.count > 250 {
            let kept = completedCountsByArtist.sorted { $0.value > $1.value }.prefix(180)
            completedCountsByArtist = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
    }
}

// MARK: - Pure Local Multi-Signal Roaming Recommender

/// Deterministic, offline-capable recommendation ranker combining:
/// 1. Seed similarity (artist overlap, album, language/script heuristic, duration proximity, style keywords)
/// 2. User taste profile (liked songs, listening log completions, artist affinity)
/// 3. Cross-playlist discovery bonus (encourages surfacing gems from other playlists)
/// 4. Behavioral penalties (early skips, repeated skips, short-term repeat cooldown)
/// 5. Anti-clumping spread so the same artist never dominates back-to-back slots.
enum MusicRoamingRecommender {
    struct Candidate: Sendable {
        let track: Track
        let originPlaylistID: String
        let isFavorite: Bool

        init(track: Track, originPlaylistID: String = "library", isFavorite: Bool = false) {
            self.track = track
            self.originPlaylistID = originPlaylistID
            self.isFavorite = isFavorite
        }
    }

    private enum ScriptFamily: Equatable {
        case cjk
        case japanese
        case korean
        case latin
        case other
    }

    private static let styleKeywords: [String] = [
        "live", "现场", "演唱会", "acoustic", "unplugged", "木吉他",
        "remix", "dj", "电音", "edm", "lo-fi", "lofi", "jazz", "爵士",
        "rock", "摇滚", "folk", "民谣", "ost", "原声", "电影", "纯音乐",
        "instrumental", "piano", "钢琴", "r&b", "rap", "hip-hop", "说唱",
        "ballad", "抒情", "indie", "独立", "city pop", "electronic", "电子"
    ]

    nonisolated static func buildQueue(
        seed: Track?,
        currentPlaylistID: String?,
        candidates: [Candidate],
        taste: UserTasteProfile,
        feedback: RoamingFeedbackState,
        excludingIDs: Set<Int> = [],
        limit: Int = 24,
        jitterSeed: UInt64 = 0
    ) -> [Track] {
        guard limit > 0, !candidates.isEmpty else { return [] }

        let seedNorm = seed.flatMap(AggregateTrackMatcher.normalize)
        let seedArtists = seed.map(AggregateTrackMatcher.normalizedArtistSet) ?? []
        let seedAlbumKey = seed.map { normalizedKey($0.album.name) } ?? ""
        let seedScript = seed.map { detectScript($0.name) }
        let seedDuration = seed?.duration ?? 0
        let seedStyles = seed.map(extractStyleTags) ?? []

        let recentIDSet = Set(feedback.recentPlayedTrackIDs).union(taste.recentlyPlayedTrackIDs)
        let recentTitleSet = Set(feedback.recentTitleKeys).union(taste.recentlyPlayedTitleKeys)
        let blocked = taste.blockedTrackIDs

        // Deduplicate candidates by ID and title-bucketed sameRecording while caching normalized metadata once.
        struct PreparedCandidate {
            let candidate: Candidate
            let norm: AggregateTrackMatcher.NormalizedRecording?
            let artists: Set<String>
        }
        var deduped: [PreparedCandidate] = []
        var seenIDs = excludingIDs
        var seenBuckets: [String: [AggregateTrackMatcher.NormalizedRecording]] = [:]
        if let seedNorm { seenBuckets[seedNorm.titleKey, default: []].append(seedNorm) }

        for candidate in candidates {
            let track = candidate.track
            if track.id == seed?.id { continue }
            if blocked.contains(track.id) { continue }
            if !seenIDs.insert(track.id).inserted { continue }
            let norm = AggregateTrackMatcher.normalize(track)
            if let norm {
                let bucket = seenBuckets[norm.titleKey] ?? []
                if bucket.contains(where: { AggregateTrackMatcher.sameRecording($0, norm) }) {
                    continue
                }
                seenBuckets[norm.titleKey, default: []].append(norm)
            }
            let artists = norm?.artists ?? AggregateTrackMatcher.normalizedArtistSet(from: track)
            deduped.append(PreparedCandidate(candidate: candidate, norm: norm, artists: artists))
        }

        guard !deduped.isEmpty else { return [] }

        let scored: [(track: Track, score: Double)] = deduped.map { prepared in
            let candidate = prepared.candidate
            let track = candidate.track
            var score = 0.0
            let artists = prepared.artists
            let norm = prepared.norm

            // 1. Seed similarity
            if let seed {
                if !seedArtists.isEmpty && !artists.isDisjoint(with: seedArtists) {
                    score += 4.5
                }
                if !seedAlbumKey.isEmpty, normalizedKey(track.album.name) == seedAlbumKey {
                    score += 2.0
                }
                if let seedScript, detectScript(track.name) == seedScript {
                    score += 1.2
                }
                if seedDuration > 0 && track.duration > 0 {
                    let delta = abs(seedDuration - track.duration)
                    if delta <= 45 {
                        score += 0.8
                    } else if delta <= 90 {
                        score += 0.35
                    }
                }
                if !seedStyles.isEmpty {
                    let candidateStyles = extractStyleTags(track)
                    let overlap = seedStyles.intersection(candidateStyles).count
                    if overlap > 0 {
                        score += min(3.0, Double(overlap) * 1.5)
                    }
                }
                // Avoid returning an identical normalized recording as the seed.
                if let seedNorm, let norm, AggregateTrackMatcher.sameRecording(seedNorm, norm) {
                    score -= 100.0
                }
                _ = seed
            }

            // 2. User taste profile + local completions
            if !artists.isEmpty {
                let affinities = artists.compactMap { taste.artistAffinity[$0] }
                if !affinities.isEmpty {
                    let best = affinities.max() ?? 0
                    let avg = affinities.reduce(0, +) / Double(affinities.count)
                    score += best * 0.45 + avg * 0.25
                }
                let completedBoost = artists.reduce(0) { $0 + (feedback.completedCountsByArtist[$1] ?? 0) }
                if completedBoost > 0 {
                    score += min(3.0, Double(completedBoost) * 0.45)
                }
            }
            if candidate.isFavorite || taste.likedTrackIDs.contains(track.id) {
                score += 1.8
            }

            // 3. Cross-playlist discovery bonus
            if let currentPlaylistID, !currentPlaylistID.isEmpty,
               candidate.originPlaylistID != currentPlaylistID {
                score += 1.6
            }

            // 4. Skip & short-term repeat penalties
            if let trackSkips = feedback.skipCountsByTrackID[track.id], trackSkips > 0 {
                score -= Double(trackSkips) * 4.5
            }
            if !artists.isEmpty {
                let artistSkips = artists.reduce(0) { $0 + (feedback.skipCountsByArtist[$1] ?? 0) }
                if artistSkips > 0 {
                    score -= min(6.0, Double(artistSkips) * 1.2)
                }
            }
            if recentIDSet.contains(track.id) {
                score -= 7.0
            } else if let norm, recentTitleSet.contains(norm.titleKey) {
                score -= 5.0
            }

            // 5. Light deterministic exploration jitter so consecutive refills stay fresh.
            if jitterSeed != 0 {
                score += deterministicJitter(trackID: track.id, seed: jitterSeed) * 1.15
            }

            return (track, score)
        }

        let sorted = scored
            .sorted { lhs, rhs in
                if abs(lhs.score - rhs.score) > 0.0001 { return lhs.score > rhs.score }
                return lhs.track.id < rhs.track.id
            }
            .map(\.track)

        let spread = UserTasteProfile.spreadConsecutiveArtists(sorted, limit: limit)
        return spread
    }

    private nonisolated static func normalizedKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private nonisolated static func detectScript(_ title: String) -> ScriptFamily {
        var hasKana = false
        var hasHangul = false
        var hasHan = false
        var hasLatin = false
        for scalar in title.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) { hasKana = true }
            else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) { hasHangul = true }
            else if (0x4E00...0x9FFF).contains(v) { hasHan = true }
            else if (0x0041...0x007A).contains(v) { hasLatin = true }
        }
        if hasKana { return .japanese }
        if hasHangul { return .korean }
        if hasHan { return .cjk }
        if hasLatin { return .latin }
        return .other
    }

    private nonisolated static func extractStyleTags(_ track: Track) -> Set<String> {
        let haystack = "\(track.name) \(track.album.name)".lowercased()
        var tags = Set<String>()
        for kw in styleKeywords where haystack.contains(kw) {
            tags.insert(kw)
        }
        return tags
    }

    private nonisolated static func deterministicJitter(trackID: Int, seed: UInt64) -> Double {
        var x = UInt64(bitPattern: Int64(trackID)) ^ seed
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        x = x ^ (x >> 31)
        return Double(x & 0xFFFF) / Double(0xFFFF)
    }
}

// MARK: - Runtime Coordinator

@MainActor
final class MusicRoamingEngine: ObservableObject {
    static let shared = MusicRoamingEngine()

    private static let replenishThreshold = 4
    private static let fileURL = CodaPaths.applicationSupport.appendingPathComponent("roaming-feedback.json")

    enum RoamingScope: Equatable, Sendable {
        case singlePlatform(MusicProvider)
        case crossPlatformAggregate
    }

    @Published private(set) var feedback: RoamingFeedbackState
    @Published private(set) var isReplenishing = false
    @Published private(set) var lastEnrichSourceLabel: String = ""
    @Published private(set) var activeRoamingScope: RoamingScope?

    /// Determines whether activating Music Roaming should play the current platform's personal
    /// radio/recommendations OR cross-platform aggregate roaming (for the merged favorites playlist).
    nonisolated static func resolveRoamingScope(
        activePlaylist: ActivePlaylistDescriptor?,
        currentTrack: Track?,
        queue: [Track],
        fallbackProvider: MusicProvider
    ) -> RoamingScope {
        if activePlaylist?.id == ActivePlaylistDescriptor.mergedFavoritesID {
            return .crossPlatformAggregate
        }
        if activePlaylist?.kind == .favorites {
            let distinctProviders = Set(queue.prefix(30).map(\.provider))
            if distinctProviders.count >= 2 {
                return .crossPlatformAggregate
            }
        }
        if let track = currentTrack, track.id > 0 {
            return .singlePlatform(track.provider)
        }
        if let raw = activePlaylist?.providerRaw, let provider = MusicProvider(rawValue: raw) {
            return .singlePlatform(provider)
        }
        return .singlePlatform(fallbackProvider)
    }

    private var saveTask: Task<Void, Never>?
    private var onlineEnrichTask: Task<Void, Never>?
    private var roamingGeneration: UInt64 = 0
    private var lastOnlineAttemptAt: Date = .distantPast

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode(RoamingFeedbackState.self, from: data) {
            self.feedback = decoded
        } else {
            self.feedback = RoamingFeedbackState()
        }
    }

    // MARK: - Candidate Aggregation (Zero AI Tokens, Offline-First)

    func collectLibraryCandidates(currentQueue: [Track] = []) async -> [MusicRoamingRecommender.Candidate] {
        var result: [MusicRoamingRecommender.Candidate] = []
        let likedIDs = AccountStore.shared.likedTrackIDs

        // 1. Merged cross-platform favorite tracks
        for track in MergedCollectionStore.shared.tracks {
            result.append(.init(track: track, originPlaylistID: "favorites", isFavorite: true))
        }

        // 2. Local playlists
        for playlist in LocalPlaylistStore.shared.playlists {
            let originID = "local:\(playlist.id.uuidString)"
            for track in playlist.tracks {
                result.append(.init(track: track, originPlaylistID: originID, isFavorite: likedIDs.contains(track.id)))
            }
        }

        // 3. Cached cloud playlists snapshots (fast disk read, zero network)
        if let scope = AccountStore.shared.offlineScope {
            for summary in AccountStore.shared.userPlaylists.prefix(12) {
                if let snap = await PlaylistSnapshotStore.shared.load(id: summary.id, scope: scope) {
                    let originID = "playlist:\(summary.id)"
                    let isFavList = AccountStore.shared.likedSongsPlaylist?.id == summary.id
                    for track in snap.detail.tracks {
                        result.append(.init(
                            track: track,
                            originPlaylistID: originID,
                            isFavorite: isFavList || likedIDs.contains(track.id)
                        ))
                    }
                }
            }
        }

        // 4. Local audio library files
        for track in LocalAudioLibraryStore.shared.tracks {
            result.append(.init(track: track, originPlaylistID: "local-files", isFavorite: likedIDs.contains(track.id)))
        }

        // 5. Local playback history
        for track in LocalPlaybackHistory.shared.tracks {
            result.append(.init(track: track, originPlaylistID: "history", isFavorite: likedIDs.contains(track.id)))
        }

        // 6. Listening log known tracks
        for track in ListeningLog.shared.tracks.values {
            result.append(.init(track: track, originPlaylistID: "listening-log", isFavorite: likedIDs.contains(track.id)))
        }

        // 7. Current queue fallback so even a fresh session can roam intelligently
        for track in currentQueue {
            result.append(.init(track: track, originPlaylistID: "current-queue", isFavorite: likedIDs.contains(track.id)))
        }

        return result
    }

    /// Builds a deduplicated array of all library tracks for `.libraryShuffle`.
    func collectAllUniqueLibraryTracks(including currentQueue: [Track] = []) async -> [Track] {
        let candidates = await collectLibraryCandidates(currentQueue: currentQueue)
        var seen = Set<Int>()
        var out: [Track] = []
        for candidate in candidates {
            if seen.insert(candidate.track.id).inserted {
                out.append(candidate.track)
            }
        }
        return out
    }

    // MARK: - Roaming Activation & Endless Replenish

    /// Activates platform-aware Music Roaming:
    /// - From 「全平台收藏歌单」 -> Cross-platform Aggregate Roaming (`AggregateRoamingService`).
    /// - From a single platform (e.g. NetEase / Kugou / QQ / Qishui) -> THAT platform's own personal
    ///   radio / daily / recommended songs strictly without mixing other platforms.
    func activateSeamlessRoaming(
        in player: PlayerService,
        originPlaylist: ActivePlaylistDescriptor? = nil,
        interruptCurrent: Bool
    ) {
        onlineEnrichTask?.cancel()
        roamingGeneration &+= 1
        let gen = roamingGeneration
        let seed = player.currentTrack
        let queueSnapshot = player.queue
        let feedbackSnapshot = feedback
        let sourcePlaylist = originPlaylist ?? player.activePlaylist
        let scope = Self.resolveRoamingScope(
            activePlaylist: sourcePlaylist,
            currentTrack: seed,
            queue: queueSnapshot,
            fallbackProvider: MusicProviderContext.shared.current
        )
        activeRoamingScope = scope

        switch scope {
        case .crossPlatformAggregate:
            player.updateActivePlaylistForRoaming(ActivePlaylistDescriptor(
                id: "builtin:roaming:aggregate",
                kind: .roaming,
                title: "跨平台聚合漫游"
            ))
            lastEnrichSourceLabel = "跨平台聚合漫游"
            Task { @MainActor in
                let keepCurrent = !interruptCurrent && player.currentTrack != nil
                await AggregateRoamingService.shared.startRoaming(in: player, keepCurrentTrack: keepCurrent)
                guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
                // Offline fallback: local multi-signal mix across all cached libraries.
                if !AggregateRoamingService.shared.isActiveSession {
                    await self.activateLocalFallback(
                        in: player,
                        gen: gen,
                        seed: seed,
                        queueSnapshot: queueSnapshot,
                        feedbackSnapshot: feedbackSnapshot,
                        restrictToProvider: nil,
                        interruptCurrent: interruptCurrent
                    )
                }
            }

        case .singlePlatform(let provider):
            AggregateRoamingService.shared.stopSession(keepQueue: true)
            player.updateActivePlaylistForRoaming(ActivePlaylistDescriptor(
                id: "builtin:roaming:\(provider.rawValue)",
                kind: .roaming,
                title: "\(provider.name) · 私人漫游",
                providerRaw: provider.rawValue
            ))
            Task { @MainActor in
                let excluded: Set<Int> = seed.map { [$0.id] } ?? []
                let remote = await AggregateRoamingService.shared.fetchSinglePlatformPersonalRoaming(
                    provider: provider,
                    seedTrack: seed,
                    excludingIDs: excluded,
                    limit: 20
                )
                guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
                if !remote.tracks.isEmpty {
                    if let current = player.currentTrack, !interruptCurrent {
                        player.replaceUpcomingQueueForRoaming(keeping: current, upcoming: remote.tracks)
                    } else {
                        player.startRoamingQueue(remote.tracks)
                    }
                    self.lastEnrichSourceLabel = "\(provider.name) · \(remote.label)"
                    ToastCenter.shared.show("已切到 \(provider.name) · \(remote.label)")
                } else {
                    await AggregateRoamingService.shared.startRoaming(in: player, keepCurrentTrack: !interruptCurrent)
                    guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
                    if !AggregateRoamingService.shared.isActiveSession {
                        await self.activateLocalFallback(
                            in: player,
                            gen: gen,
                            seed: seed,
                            queueSnapshot: queueSnapshot,
                            feedbackSnapshot: feedbackSnapshot,
                            restrictToProvider: provider,
                            interruptCurrent: interruptCurrent
                        )
                    } else {
                        self.lastEnrichSourceLabel = "跨平台聚合漫游"
                    }
                }
            }
        }
    }

    private func activateLocalFallback(
        in player: PlayerService,
        gen: UInt64,
        seed: Track?,
        queueSnapshot: [Track],
        feedbackSnapshot: RoamingFeedbackState,
        restrictToProvider: MusicProvider?,
        interruptCurrent: Bool
    ) async {
        var candidates = await collectLibraryCandidates(currentQueue: queueSnapshot)
        let libraryCandidates = candidates.filter { $0.originPlaylistID != "current-queue" }
        if !libraryCandidates.isEmpty {
            let queueIDsToAvoid = Set(queueSnapshot.map(\.id)).subtracting(seed.map { [$0.id] } ?? [])
            let withoutCurrentQueue = libraryCandidates.filter { !queueIDsToAvoid.contains($0.track.id) }
            candidates = withoutCurrentQueue.isEmpty ? libraryCandidates : withoutCurrentQueue
        }
        if let restrictToProvider {
            let scoped = candidates.filter { $0.track.provider == restrictToProvider }
            if !scoped.isEmpty { candidates = scoped }
        }
        guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
        let taste = buildTasteProfile(from: candidates)
        let jitter = UInt64(Date().timeIntervalSince1970 * 1000)
        let excluded: Set<Int> = seed.map { [$0.id] } ?? []
        let localRecs = await Task.detached(priority: .userInitiated) {
            MusicRoamingRecommender.buildQueue(
                seed: seed,
                currentPlaylistID: nil,
                candidates: candidates,
                taste: taste,
                feedback: feedbackSnapshot,
                excludingIDs: excluded,
                limit: 20,
                jitterSeed: jitter
            )
        }.value
        guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
        guard !localRecs.isEmpty else { return }
        if let current = player.currentTrack, !interruptCurrent {
            player.replaceUpcomingQueueForRoaming(keeping: current, upcoming: localRecs)
        } else {
            player.startRoamingQueue(localRecs)
        }
        if let restrictToProvider {
            lastEnrichSourceLabel = "\(restrictToProvider.name) · 本地推荐兜底"
        } else {
            lastEnrichSourceLabel = "本地多信号推荐"
        }
    }

    func replenishIfNeeded(in player: PlayerService) {
        guard player.playbackMode == .roaming, !isReplenishing else { return }
        let remaining = max(0, player.activeQueue.count - max(0, player.currentIndex) - 1) + player.playNextList.count
        guard remaining <= Self.replenishThreshold else { return }

        let scope = activeRoamingScope ?? Self.resolveRoamingScope(
            activePlaylist: player.activePlaylist,
            currentTrack: player.currentTrack,
            queue: player.queue,
            fallbackProvider: MusicProviderContext.shared.current
        )
        if case .crossPlatformAggregate = scope, AggregateRoamingService.shared.isActiveSession {
            // AggregateRoamingService auto-extends cross-platform sessions itself.
            return
        }

        isReplenishing = true
        let gen = roamingGeneration
        let seed = player.currentTrack
        let queueSnapshot = player.queue
        let feedbackSnapshot = feedback
        let existingIDs = Set(queueSnapshot.map(\.id)).union(feedbackSnapshot.recentPlayedTrackIDs.prefix(20))

        Task { @MainActor in
            defer { self.isReplenishing = false }
            if case .singlePlatform(let provider) = scope {
                let remote = await AggregateRoamingService.shared.fetchSinglePlatformPersonalRoaming(
                    provider: provider,
                    seedTrack: seed,
                    excludingIDs: existingIDs,
                    limit: 16
                )
                guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
                if !remote.tracks.isEmpty {
                    player.appendRoamingTracks(remote.tracks)
                    self.lastEnrichSourceLabel = "\(provider.name) · \(remote.label)"
                    return
                }
            }
            var candidates = await collectLibraryCandidates(currentQueue: queueSnapshot)
            if case .singlePlatform(let provider) = scope {
                let scoped = candidates.filter { $0.track.provider == provider }
                if !scoped.isEmpty { candidates = scoped }
            }
            guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
            let taste = buildTasteProfile(from: candidates)
            let jitter = UInt64(Date().timeIntervalSince1970 * 1000)
            let fallbackExcluded: Set<Int> = seed.map { [$0.id] } ?? []
            let fresh = await Task.detached(priority: .utility) {
                var batch = MusicRoamingRecommender.buildQueue(
                    seed: seed,
                    currentPlaylistID: nil,
                    candidates: candidates,
                    taste: taste,
                    feedback: feedbackSnapshot,
                    excludingIDs: existingIDs,
                    limit: 16,
                    jitterSeed: jitter
                )
                if batch.isEmpty {
                    batch = MusicRoamingRecommender.buildQueue(
                        seed: seed,
                        currentPlaylistID: nil,
                        candidates: candidates,
                        taste: taste,
                        feedback: feedbackSnapshot,
                        excludingIDs: fallbackExcluded,
                        limit: 16,
                        jitterSeed: jitter &+ 7919
                    )
                }
                return batch
            }.value
            guard self.roamingGeneration == gen, player.playbackMode == .roaming else { return }
            if !fresh.isEmpty {
                player.appendRoamingTracks(fresh)
                lastEnrichSourceLabel = "本地多信号续播"
            }
        }
    }

    private func scheduleOnlineEnrichment(seed: Track?, in player: PlayerService) {
        // Rate-limit external similar-track lookups to keep API usage tiny.
        guard Date().timeIntervalSince(lastOnlineAttemptAt) >= 25 else { return }
        guard let seed, seed.id != 0 else { return }
        guard DownloadManager.shared.network.connected else { return }

        lastOnlineAttemptAt = Date()
        onlineEnrichTask?.cancel()
        onlineEnrichTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await SimilarSongsService.shared.fetchSimilarSongs(for: seed, forceRefresh: false)
                guard !Task.isCancelled, player.playbackMode == .roaming else { return }
                let existing = player.queue
                let existingIDs = Set(existing.map(\.id))
                let deduped = AggregateFeedMixer.interleave(
                    batches: [result.tracks],
                    known: existing,
                    excludingIDs: existingIDs.union(Set(self.feedback.recentPlayedTrackIDs.prefix(15))),
                    weights: [1],
                    limit: 12
                )
                if !deduped.isEmpty {
                    player.appendRoamingTracks(deduped)
                    self.lastEnrichSourceLabel = result.sourceLabel
                    RunLog.info(.playback, "音乐漫游在线相似续播 +\(deduped.count) 首（\(result.sourceLabel)）")
                }
            } catch {
                // Local roaming queue is already active; stay quiet on network failures.
            }
        }
    }

    func recordTransition(finishedTrack: Track?, listenedSeconds: TimeInterval, userSkipped: Bool) {
        guard let finishedTrack else { return }
        feedback.recordTransition(
            track: finishedTrack,
            listenedSeconds: listenedSeconds,
            duration: finishedTrack.duration,
            userSkipped: userSkipped
        )
        feedback.compact()
        scheduleSave()
    }

    private func buildTasteProfile(from candidates: [MusicRoamingRecommender.Candidate]) -> UserTasteProfile {
        let likedTracks = candidates.filter(\.isFavorite).map(\.track)
        let log = ListeningLog.shared
        let samples: [UserTasteProfile.ListeningSample] = log.events.suffix(200).compactMap { event in
            guard let track = log.tracks[event.trackID] else { return nil }
            return UserTasteProfile.ListeningSample(
                track: track,
                listenedSeconds: event.seconds,
                duration: event.duration,
                playedAt: event.startedAt
            )
        }
        return UserTasteProfile.build(
            likedTracks: likedTracks,
            listeningSamples: samples,
            recentTracks: LocalPlaybackHistory.shared.tracks
        )
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = feedback
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            do {
                try FileManager.default.createDirectory(
                    at: Self.fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: Self.fileURL, options: .atomic)
            } catch {
                // Best-effort persistence for roaming hints.
            }
        }
    }
}
