import Foundation

// MARK: - Lanes & Listening Modes (ported from mytv-android/myMusic AggregateFeedMixer)

/// One recommendation lane: a specific listening mode on a specific platform.
/// Mixing, weights, and error tracking all key off `(provider, modeID)`.
struct AggregateRoamingLane: Hashable, Codable, Sendable, Identifiable {
    let provider: MusicProvider
    let modeID: String

    /// Separated by NUL (`\u{0000}`), which never appears in provider raw values or mode IDs
    /// and never collides with legacy provider-only weight keys.
    var key: String { Self.laneKey(provider: provider.rawValue, modeID: modeID) }
    var id: String { key }

    nonisolated static func laneKey(provider: String, modeID: String) -> String {
        "\(provider)\u{0000}\(modeID)"
    }
}

/// A selectable personalized channel inside a platform's Aggregate Roaming directory.
struct AggregateListeningMode: Identifiable, Hashable, Sendable {
    let id: String
    let provider: MusicProvider
    let name: String
    let subtitle: String
    let group: String
    let qishuiScene: QishuiListeningScene?

    init(
        id: String,
        provider: MusicProvider,
        name: String,
        subtitle: String = "",
        group: String = "个性推荐",
        qishuiScene: QishuiListeningScene? = nil
    ) {
        self.id = id
        self.provider = provider
        self.name = name
        self.subtitle = subtitle
        self.group = group
        self.qishuiScene = qishuiScene
    }

    var lane: AggregateRoamingLane { AggregateRoamingLane(provider: provider, modeID: id) }
}

/// Frequency tier (1–3) matching myMusic's `普通 / 较多 / 更多`.
enum AggregateLaneWeight: Int, CaseIterable, Identifiable, Sendable {
    case normal = 1
    case more = 2
    case most = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .normal: return "普通"
        case .more: return "较多"
        case .most: return "更多"
        }
    }

    nonisolated static func clamped(_ raw: Int) -> Int {
        min(max(raw, 1), 3)
    }
}

// MARK: - Conservative Same-Recording Matcher (ported from myMusic TrackNormalizer + TrackMatcher)

/// Normalizes track titles, version tags, and artist sets so cross-platform roaming
/// collapses genuine duplicate recordings while preserving Live / Acoustic / Remix / DJ variants.
enum AggregateTrackMatcher {
    struct NormalizedRecording: Sendable {
        let titleKey: String
        let artists: Set<String>
        let durationSeconds: TimeInterval
        let variantTags: Set<String>
    }

    private static let variantKeywords: [(token: String, tag: String)] = [
        ("live", "live"),
        ("现场", "live"),
        ("演唱会", "live"),
        ("acoustic", "acoustic"),
        ("unplugged", "acoustic"),
        ("木吉他", "acoustic"),
        ("remix", "remix"),
        ("dj", "dj"),
        ("电音", "dj"),
        ("instrumental", "inst"),
        ("伴奏", "inst"),
        ("纯音乐", "inst"),
        ("karaoke", "inst"),
        ("demo", "demo"),
        ("sped up", "spedup"),
        ("slowed", "slowed"),
    ]

    nonisolated static func normalize(_ track: Track) -> NormalizedRecording? {
        let rawName = track.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawName.isEmpty else { return nil }

        let lower = rawName.lowercased()
        var variants = Set<String>()
        for (token, tag) in variantKeywords where lower.contains(token) {
            variants.insert(tag)
        }

        // Strip trailing bracketed / parenthetical metadata to build the core title key.
        let stripped = stripBracketedMetadata(lower)
        let titleKey = compactAlphanumeric(stripped.isEmpty ? lower : stripped)
        guard !titleKey.isEmpty else { return nil }

        let artists = normalizedArtistSet(from: track)
        return NormalizedRecording(
            titleKey: titleKey,
            artists: artists,
            durationSeconds: max(0, track.duration),
            variantTags: variants
        )
    }

    nonisolated static func normalizedArtistSet(from track: Track) -> Set<String> {
        var names: [String] = track.artists.map(\.name)
        if names.isEmpty && !track.artistNames.isEmpty {
            names = [track.artistNames]
        }
        return normalizedArtistTokens(from: names)
    }

    nonisolated static func normalizedArtistTokens(from rawNames: [String]) -> Set<String> {
        var result = Set<String>()
        let separators = CharacterSet(charactersIn: "/、,&，;+×")
        for raw in rawNames {
            let cleaned = raw
                .replacingOccurrences(of: "feat.", with: "/", options: .caseInsensitive)
                .replacingOccurrences(of: "ft.", with: "/", options: .caseInsensitive)
                .replacingOccurrences(of: "featuring", with: "/", options: .caseInsensitive)
            for piece in cleaned.components(separatedBy: separators) {
                let token = compactAlphanumeric(piece.lowercased())
                if !token.isEmpty {
                    result.insert(token)
                }
            }
        }
        return result
    }

    /// Conservatively returns `true` only when title, full artist set, version variants,
    /// and (when both positive) duration within 5 seconds all confirm the same studio recording.
    nonisolated static func sameRecording(_ lhs: NormalizedRecording, _ rhs: NormalizedRecording) -> Bool {
        guard lhs.titleKey == rhs.titleKey else { return false }
        guard lhs.variantTags == rhs.variantTags else { return false }
        guard !lhs.artists.isEmpty, lhs.artists == rhs.artists else { return false }
        // Only check duration strictly when both tracks report a reliable duration (> 0).
        // If either track lacks duration metadata, rely on exact title + full artist + variant match.
        if lhs.durationSeconds > 0 && rhs.durationSeconds > 0 {
            return abs(lhs.durationSeconds - rhs.durationSeconds) <= 5.0
        }
        return true
    }

    nonisolated static func sameRecording(_ a: Track, _ b: Track) -> Bool {
        if a.id == b.id && a.provider == b.provider { return true }
        guard let na = normalize(a), let nb = normalize(b) else { return false }
        return sameRecording(na, nb)
    }

    private nonisolated static func stripBracketedMetadata(_ text: String) -> String {
        var out = ""
        var depth = 0
        for ch in text {
            if ch == "(" || ch == "（" || ch == "[" || ch == "【" {
                depth += 1
                continue
            }
            if ch == ")" || ch == "）" || ch == "]" || ch == "】" {
                depth = max(0, depth - 1)
                continue
            }
            if depth == 0 { out.append(ch) }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func compactAlphanumeric(_ text: String) -> String {
        var out = String()
        out.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF) {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

// MARK: - Cross-Platform User Taste Profile

/// Lightweight, privacy-local cross-platform taste vector built from the user's real
/// Liked Songs, Listening Log completions, early skips, dislikes, and recency cooldown.
struct UserTasteProfile: Sendable {
    /// Positive or negative affinity score keyed by normalized artist token.
    let artistAffinity: [String: Double]
    /// Track IDs the user has explicitly liked across any platform.
    let likedTrackIDs: Set<Int>
    /// Normalized `(titleKey|artists)` keys recently played (novelty cooldown so roaming stays fresh).
    let recentlyPlayedTrackIDs: Set<Int>
    let recentlyPlayedTitleKeys: Set<String>
    /// Track IDs the user explicitly disliked (`fmTrash`) or skipped repeatedly in roaming.
    let blockedTrackIDs: Set<Int>
    /// Count of distinct positive-affinity artists captured in this profile (shown in UI badge).
    let favoriteArtistCount: Int

    nonisolated static let empty = UserTasteProfile(
        artistAffinity: [:],
        likedTrackIDs: [],
        recentlyPlayedTrackIDs: [],
        recentlyPlayedTitleKeys: [],
        blockedTrackIDs: [],
        favoriteArtistCount: 0
    )

    struct ListeningSample: Sendable {
        let track: Track
        let listenedSeconds: TimeInterval
        let duration: TimeInterval
        let playedAt: Date
    }

    /// Pure deterministic builder (unit-tested).
    nonisolated static func build(
        likedTracks: [Track],
        listeningSamples: [ListeningSample],
        recentTracks: [Track],
        dislikedTrackIDs: Set<Int> = [],
        dislikedArtists: Set<String> = [],
        now: Date = Date(),
        recentCooldownSeconds: TimeInterval = 4 * 3600
    ) -> UserTasteProfile {
        var artistScores: [String: Double] = [:]
        var likedIDs = Set<Int>()

        // 1. Liked tracks across all platforms give strong positive artist affinity (capped per artist).
        var likedCountPerArtist: [String: Int] = [:]
        for track in likedTracks {
            likedIDs.insert(track.id)
            for token in AggregateTrackMatcher.normalizedArtistSet(from: track) {
                let c = (likedCountPerArtist[token] ?? 0) + 1
                likedCountPerArtist[token] = c
                if c <= 6 {
                    artistScores[token, default: 0] += (c == 1 ? 2.4 : 1.0)
                }
            }
        }

        // 2. Listening history completion vs early-skip signals + recency decay.
        var recentIDs = Set<Int>()
        var recentTitles = Set<String>()
        for sample in listeningSamples {
            let age = max(0, now.timeIntervalSince(sample.playedAt))
            if age <= recentCooldownSeconds {
                recentIDs.insert(sample.track.id)
                if let norm = AggregateTrackMatcher.normalize(sample.track) {
                    recentTitles.insert(norm.titleKey)
                }
            }
            let recencyWeight = age <= 7 * 86400 ? 1.0 : (age <= 30 * 86400 ? 0.65 : 0.35)
            let effectiveDuration = sample.duration > 0 ? sample.duration : sample.track.duration
            let ratio = effectiveDuration > 10 ? (sample.listenedSeconds / effectiveDuration) : (sample.listenedSeconds >= 30 ? 0.8 : 0.3)
            let delta: Double
            if ratio >= 0.65 || sample.listenedSeconds >= 90 {
                delta = 2.6 * recencyWeight
            } else if sample.listenedSeconds >= 30 {
                delta = 1.1 * recencyWeight
            } else if effectiveDuration >= 45 && sample.listenedSeconds < 18 {
                // Early skip signals disinterest.
                delta = -1.8 * recencyWeight
            } else {
                delta = 0
            }
            if delta != 0 {
                for token in AggregateTrackMatcher.normalizedArtistSet(from: sample.track) {
                    artistScores[token, default: 0] += delta
                }
            }
        }

        // 3. Recent local playback list enforces novelty cooldown on the latest ~40 songs.
        for track in recentTracks.prefix(40) {
            recentIDs.insert(track.id)
            if let norm = AggregateTrackMatcher.normalize(track) {
                recentTitles.insert(norm.titleKey)
            }
        }

        // 4. Explicit dislikes penalize artist heavily.
        for token in dislikedArtists {
            artistScores[token, default: 0] -= 5.0
        }

        // Clamp artist affinity to prevent a single artist from overwhelming discovery.
        for (k, v) in artistScores {
            artistScores[k] = min(max(v, -8.0), 12.0)
        }

        let positiveArtists = artistScores.values.filter { $0 >= 1.5 }.count
        return UserTasteProfile(
            artistAffinity: artistScores,
            likedTrackIDs: likedIDs,
            recentlyPlayedTrackIDs: recentIDs,
            recentlyPlayedTitleKeys: recentTitles,
            blockedTrackIDs: dislikedTrackIDs,
            favoriteArtistCount: positiveArtists
        )
    }

    /// Computes personalized relevance score for a candidate track.
    /// Higher = better fit for the user's real taste while staying fresh.
    nonisolated func score(for track: Track, serverRankIndex: Int, totalCount: Int) -> Double {
        if blockedTrackIDs.contains(track.id) { return -100.0 }

        // Preserve platform server-side personalization rank as a meaningful baseline (0...3.0).
        let rankFraction = totalCount > 1 ? 1.0 - (Double(serverRankIndex) / Double(totalCount - 1)) : 1.0
        var total = rankFraction * 3.0

        // Artist affinity (average of matched artists + best match bonus).
        let tokens = AggregateTrackMatcher.normalizedArtistSet(from: track)
        if !tokens.isEmpty {
            let scores = tokens.compactMap { artistAffinity[$0] }
            if !scores.isEmpty {
                let best = scores.max() ?? 0
                let avg = scores.reduce(0, +) / Double(scores.count)
                total += best * 0.45 + avg * 0.25
            }
        }

        // Familiar liked gem bonus (light nudge; cooled down if played recently).
        if likedTrackIDs.contains(track.id) {
            total += 1.4
        }

        // Novelty cooldown: push songs heard in the last few hours far back so roaming feels fresh.
        if recentlyPlayedTrackIDs.contains(track.id) {
            total -= 6.5
        } else if let norm = AggregateTrackMatcher.normalize(track),
                  recentlyPlayedTitleKeys.contains(norm.titleKey) {
            total -= 4.5
        }

        return total
    }

    /// Softly re-ranks a single lane's batch using real taste affinity + server order,
    /// filtering out explicitly blocked tracks and preventing back-to-back artist clumping.
    nonisolated func rankLaneBatch(_ tracks: [Track], tasteBoostEnabled: Bool = true) -> [Track] {
        let filtered = tracks.filter { !blockedTrackIDs.contains($0.id) }
        guard tasteBoostEnabled, !filtered.isEmpty, favoriteArtistCount > 0 || !recentlyPlayedTrackIDs.isEmpty else {
            return filtered
        }
        let scored: [(track: Track, score: Double, index: Int)] = filtered.enumerated().map { idx, track in
            (track, score(for: track, serverRankIndex: idx, totalCount: filtered.count), idx)
        }
        let sorted = scored.sorted { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.001 { return lhs.score > rhs.score }
            return lhs.index < rhs.index
        }.map(\.track)

        return Self.spreadConsecutiveArtists(sorted)
    }

    /// Prevents the same primary artist from appearing twice in a row when alternatives exist.
    /// Precomputes each track's artist key once and picks from per-artist FIFO queues so
    /// single-artist libraries stay near-linear and honor an optional prefix `limit`.
    nonisolated static func spreadConsecutiveArtists(_ tracks: [Track], limit: Int? = nil) -> [Track] {
        let targetCount = max(0, min(tracks.count, limit ?? tracks.count))
        guard targetCount > 0 else { return [] }
        guard tracks.count > 2 else { return Array(tracks.prefix(targetCount)) }

        var buckets: [String: [Int]] = [:]
        var bucketHead: [String: Int] = [:]
        var bucketOrder: [String] = []
        buckets.reserveCapacity(min(tracks.count, 64))

        for (index, track) in tracks.enumerated() {
            let key = primaryArtistKey(track)
            if buckets[key] == nil {
                bucketOrder.append(key)
                bucketHead[key] = 0
                buckets[key] = [index]
            } else {
                buckets[key]!.append(index)
            }
        }

        // Fast path: if only one artist exists, just return the prefix in original rank order.
        if bucketOrder.count == 1 {
            return Array(tracks.prefix(targetCount))
        }

        // Maintain active artist keys ordered by their current head track's original rank.
        var active = bucketOrder.sorted { (buckets[$0]![0]) < (buckets[$1]![0]) }
        var result: [Track] = []
        result.reserveCapacity(targetCount)
        var lastArtistKey = ""

        while result.count < targetCount && !active.isEmpty {
            let pickPos: Int
            if !lastArtistKey.isEmpty, active.count > 1, active[0] == lastArtistKey {
                pickPos = 1
            } else {
                pickPos = 0
            }
            let key = active.remove(at: pickPos)
            let head = bucketHead[key] ?? 0
            let list = buckets[key]!
            let trackIndex = list[head]
            result.append(tracks[trackIndex])
            lastArtistKey = key

            let nextHead = head + 1
            if nextHead < list.count {
                bucketHead[key] = nextHead
                let nextRank = list[nextHead]
                // Binary search insertion to keep `active` sorted by next head rank.
                var lo = 0
                var hi = active.count
                while lo < hi {
                    let mid = (lo + hi) / 2
                    let midKey = active[mid]
                    let midRank = buckets[midKey]![bucketHead[midKey]!]
                    if midRank < nextRank {
                        lo = mid + 1
                    } else {
                        hi = mid
                    }
                }
                active.insert(key, at: lo)
            }
        }
        return result
    }

    private nonisolated static func primaryArtistKey(_ track: Track) -> String {
        AggregateTrackMatcher.normalizedArtistSet(from: track).sorted().first ?? ""
    }
}

// MARK: - AggregateFeedMixer (1:1 myMusic Weighted Multi-Lane Mixer)

enum AggregateFeedMixer {
    /// Fixed default platform interleaving order; weights change quota per round, not platform order.
    nonisolated static let preferredProviderOrder: [MusicProvider] = {
        let extras = ["kuwo", "spotify", "youtube", "youtube_music", "apple_music"].compactMap { MusicProvider(rawValue: $0) }
        return [.netease, .qishui, .qq, .kugou, .bodian] + extras
    }()

    /// Weighted round-robin interleaving across lane batches, preserving each lane's order
    /// and conservatively deduplicating identical cross-platform recordings.
    /// Skipped duplicates do NOT consume a lane's round quota.
    nonisolated static func interleave(
        batches: [[Track]],
        known: [Track] = [],
        excludingIDs: Set<Int> = [],
        weights: [Int] = [],
        limit: Int = 80
    ) -> [Track] {
        guard !batches.isEmpty, limit > 0 else { return [] }
        var accepted: [Track] = []
        accepted.reserveCapacity(min(limit, batches.reduce(0) { $0 + $1.count }))

        var seenIDs = excludingIDs
        var recordingsByTitle: [String: [AggregateTrackMatcher.NormalizedRecording]] = [:]

        func remember(_ track: Track) {
            seenIDs.insert(track.id)
            if let norm = AggregateTrackMatcher.normalize(track) {
                recordingsByTitle[norm.titleKey, default: []].append(norm)
            }
        }
        for track in known { remember(track) }

        var cursors = Array(repeating: 0, count: batches.count)
        var progressed = true

        while progressed && accepted.count < limit {
            progressed = false
            for index in batches.indices {
                var taken = 0
                let quota = AggregateLaneWeight.clamped(index < weights.count ? weights[index] : 1)
                while taken < quota && accepted.count < limit {
                    guard cursors[index] < batches[index].count else { break }
                    let candidate = batches[index][cursors[index]]
                    cursors[index] += 1

                    guard !seenIDs.contains(candidate.id) else { continue }
                    if let norm = AggregateTrackMatcher.normalize(candidate),
                       let existing = recordingsByTitle[norm.titleKey],
                       existing.contains(where: { AggregateTrackMatcher.sameRecording($0, norm) }) {
                        continue
                    }

                    accepted.append(candidate)
                    remember(candidate)
                    taken += 1
                    progressed = true
                }
            }
        }
        return accepted
    }

    /// Default taste-focused multi-platform selection when the user has not customized lanes yet.
    nonisolated static func defaultSelection(
        directory: [MusicProvider: [AggregateListeningMode]]
    ) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for provider in preferredProviderOrder {
            guard let modes = directory[provider], !modes.isEmpty else { continue }
            switch provider {
            case .netease:
                var picked: [String] = []
                if modes.contains(where: { $0.id == "heartbeat" }) { picked.append("heartbeat") }
                if modes.contains(where: { $0.id == "fm:default" }) { picked.append("fm:default") }
                if picked.isEmpty, let first = modes.first { picked.append(first.id) }
                result[provider.rawValue] = picked
            case .qishui:
                if let def = modes.first(where: { $0.id == "qishui:default" }) ?? modes.first {
                    result[provider.rawValue] = [def.id]
                }
            case .qq:
                var picked: [String] = []
                if modes.contains(where: { $0.id == "fm:default" }) { picked.append("fm:default") }
                else if modes.contains(where: { $0.id == "daily" }) { picked.append("daily") }
                else if let first = modes.first { picked.append(first.id) }
                result[provider.rawValue] = picked
            default:
                if let first = modes.first {
                    result[provider.rawValue] = [first.id]
                }
            }
        }
        return result
    }

    /// Sanitizes selections in stable provider order, removing blank/duplicate mode IDs.
    nonisolated static func cleanSelection(
        _ selection: [String: [String]],
        providerOrder: [MusicProvider] = preferredProviderOrder
    ) -> [String: [String]] {
        var cleaned: [String: [String]] = [:]
        for provider in providerOrder {
            guard let raw = selection[provider.rawValue] else { continue }
            var seen = Set<String>()
            let distinct = raw
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
            if !distinct.isEmpty {
                cleaned[provider.rawValue] = distinct
            }
        }
        return cleaned
    }

    /// Migrates legacy single-mode-per-platform settings (`auto`/`personalFM`/`daily`/`discovery`)
    /// into the new multi-lane selection dictionary.
    nonisolated static func fromLegacySingleModes(
        providers: [String],
        legacyModes: [String: String],
        directory: [MusicProvider: [AggregateListeningMode]]
    ) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for rawProvider in providers {
            guard let provider = MusicProvider(rawValue: rawProvider),
                  let available = directory[provider], !available.isEmpty else { continue }
            let legacy = legacyModes[rawProvider] ?? "auto"
            let mapped: [String]
            switch legacy {
            case "personalFM":
                if provider == .qishui {
                    mapped = ["qishui:default"]
                } else if available.contains(where: { $0.id == "fm:default" }) {
                    mapped = ["fm:default"]
                } else {
                    mapped = [available[0].id]
                }
            case "daily":
                if available.contains(where: { $0.id == "daily" }) {
                    mapped = ["daily"]
                } else {
                    mapped = [available[0].id]
                }
            case "discovery":
                if provider == .qishui, available.contains(where: { $0.id == "qishui:fresh" }) {
                    mapped = ["qishui:fresh"]
                } else if available.contains(where: { $0.id == "similar" }) {
                    mapped = ["similar"]
                } else if available.contains(where: { $0.id == "recommended" }) {
                    mapped = ["recommended"]
                } else {
                    mapped = [available[0].id]
                }
            default:
                // "auto" maps cleanly to the platform's default personalized taste lanes.
                if let defaults = defaultSelection(directory: [provider: available])[rawProvider] {
                    mapped = defaults
                } else {
                    mapped = [available[0].id]
                }
            }
            let validSet = Set(available.map(\.id))
            let valid = mapped.filter(validSet.contains)
            result[rawProvider] = valid.isEmpty ? [available[0].id] : valid
        }
        return cleanSelection(result)
    }

    /// Expands a selection map into ordered lanes following `providerOrder` and each provider's `directory` order.
    nonisolated static func lanes(
        selection: [String: [String]],
        directory: [MusicProvider: [AggregateListeningMode]] = [:],
        providerOrder: [MusicProvider] = preferredProviderOrder
    ) -> [AggregateRoamingLane] {
        let cleaned = cleanSelection(selection, providerOrder: providerOrder)
        var result: [AggregateRoamingLane] = []
        for provider in providerOrder {
            guard let selectedIDs = cleaned[provider.rawValue] else { continue }
            let selectedSet = Set(selectedIDs)
            let dirOrder = (directory[provider] ?? []).map(\.id)
            var emitted = Set<String>()
            for id in dirOrder where selectedSet.contains(id) {
                if emitted.insert(id).inserted {
                    result.append(AggregateRoamingLane(provider: provider, modeID: id))
                }
            }
            for id in selectedIDs where !emitted.contains(id) {
                result.append(AggregateRoamingLane(provider: provider, modeID: id))
            }
        }
        return result
    }

    /// Keeps weights strictly for active lanes, clamped to `1...3`.
    /// Supports falling back to legacy provider-level keys while preferring lane-specific keys.
    nonisolated static func cleanWeights(
        _ weights: [String: Int],
        lanes: [AggregateRoamingLane]
    ) -> [String: Int] {
        var result: [String: Int] = [:]
        for lane in lanes {
            let value = weights[lane.key] ?? weights[lane.provider.rawValue] ?? 1
            result[lane.key] = AggregateLaneWeight.clamped(value)
        }
        return result
    }

    nonisolated static func weightList(
        lanes: [AggregateRoamingLane],
        weights: [String: Int]
    ) -> [Int] {
        lanes.map { AggregateLaneWeight.clamped(weights[$0.key] ?? 1) }
    }

    /// Returns indices of unplayed future tracks belonging to the current roaming session
    /// so live lane/weight updates or "换一批" NEVER interrupt the current song, played history,
    /// manually queued tracks, or shuffled queues.
    nonisolated static func tailRemovalIndices(
        queue: [Track],
        currentIndex: Int,
        replace: Bool,
        shuffled: Bool,
        playedTrackIDs: Set<Int>,
        sessionTrackIDs: Set<Int>
    ) -> [Int] {
        guard replace, !shuffled, queue.indices.contains(currentIndex) else { return [] }
        let start = currentIndex + 1
        guard start < queue.count else { return [] }
        return (start..<queue.count).filter { idx in
            let id = queue[idx].id
            return sessionTrackIDs.contains(id) && !playedTrackIDs.contains(id)
        }
    }

    /// Only elevates a platform into the top-level error block when EVERY selected lane on that platform failed.
    nonisolated static func failedSourceErrors(
        selection: [String: [String]],
        laneErrors: [String: String]
    ) -> [String: String] {
        var failed: [String: String] = [:]
        for (providerRaw, modes) in cleanSelection(selection) {
            let anySucceeded = modes.contains { modeID in
                let key = AggregateRoamingLane.laneKey(provider: providerRaw, modeID: modeID)
                return laneErrors[key]?.isEmpty ?? true
            }
            guard !anySucceeded, let firstMode = modes.first else { continue }
            let firstKey = AggregateRoamingLane.laneKey(provider: providerRaw, modeID: firstMode)
            if let message = laneErrors[firstKey], !message.isEmpty {
                failed[providerRaw] = message
            }
        }
        return failed
    }
}
