import Foundation

/// Fetches similar / recommended songs for the currently playing track across all enabled plugins.
@MainActor
final class SimilarSongsService: ObservableObject {
    static let shared = SimilarSongsService()

    struct Result {
        let tracks: [Track]
        let sourceLabel: String
    }

    struct Session: Equatable {
        let seedTrack: Track
        let tracks: [Track]
        let sourceLabel: String
        let queriedAt: Date

        static func == (lhs: Session, rhs: Session) -> Bool {
            lhs.seedTrack.id == rhs.seedTrack.id
                && lhs.tracks.map(\.id) == rhs.tracks.map(\.id)
                && lhs.sourceLabel == rhs.sourceLabel
        }
    }

    @Published private(set) var lastSession: Session?

    private var cache: [Int: Result] = [:]

    private init() {}

    func clearCache(for trackID: Int? = nil) {
        if let trackID {
            cache.removeValue(forKey: trackID)
        } else {
            cache.removeAll()
        }
    }

    func clearLastSession() {
        lastSession = nil
    }

    func fetchSimilarSongs(for track: Track, forceRefresh: Bool = false) async throws -> Result {
        if !forceRefresh, let cached = cache[track.id] {
            if !cached.tracks.isEmpty {
                lastSession = Session(seedTrack: track, tracks: cached.tracks, sourceLabel: cached.sourceLabel, queriedAt: Date())
            }
            return cached
        }

        var collected: [Track] = []
        var label = String(localized: "相似推荐")

        // 1. Native similar songs via track's own plugin if available.
        if track.id != 0, track.provider.isAvailable {
            if let songs = try? await MusicProviderContext.scope(track.provider, {
                try await MusicLibrary.similarSongs(id: track.id, limit: 25)
            }), !songs.isEmpty {
                collected.append(contentsOf: songs)
                label = "\(track.provider.name) · 相似推荐"
            }
        }

        // 2. Cross-platform match to NetEase/QQ similar songs when needed.
        if collected.count < 6 {
            let query = track.artistNames.isEmpty ? track.name : "\(track.name) \(track.artistNames)"
            for provider in [MusicProvider.netease, .qq, .kugou] where provider.isAvailable && provider != track.provider {
                if let matches = try? await MusicProviderContext.scope(provider, {
                    try await MusicLibrary.search(query, type: .songs, limit: 3, offset: 0)
                }).songs, let seed = matches.first {
                    if let simi = try? await MusicProviderContext.scope(provider, {
                        try await MusicLibrary.similarSongs(id: seed.id, limit: 20)
                    }), !simi.isEmpty {
                        collected.append(contentsOf: simi)
                        if label == "相似推荐" {
                            label = "跨平台相似推荐（\(provider.name)）"
                        }
                        break
                    }
                }
            }
        }

        // 3. Fallback: same-artist popular tracks across enabled platforms.
        if collected.count < 6, let mainArtist = track.artists.first?.name, !mainArtist.isEmpty {
            let fallbackProvider = track.provider.isAvailable ? track.provider : (PlatformRegistry.providers.first ?? .netease)
            if fallbackProvider.isAvailable,
               let more = try? await MusicProviderContext.scope(fallbackProvider, {
                   try await MusicLibrary.search(mainArtist, type: .songs, limit: 16, offset: 0)
               }).songs, !more.isEmpty {
                collected.append(contentsOf: more)
                if label == "相似推荐" {
                    label = "同歌手精选推荐"
                }
            }
        }

        let cleaned = Self.deduplicate(collected, excluding: track)
        let result = Result(tracks: cleaned, sourceLabel: label)
        if !cleaned.isEmpty {
            cache[track.id] = result
            lastSession = Session(seedTrack: track, tracks: cleaned, sourceLabel: label, queriedAt: Date())
        }
        return result
    }

    private static func deduplicate(_ tracks: [Track], excluding seed: Track) -> [Track] {
        let seedKey = normalize(seed.name)
        var seenIDs: Set<Int> = [seed.id]
        var seenKeys: Set<String> = [seedKey]
        var output: [Track] = []
        for song in tracks {
            guard !seenIDs.contains(song.id) else { continue }
            let key = "\(normalize(song.name))|\(normalize(song.artistNames))"
            guard !seenKeys.contains(key) else { continue }
            seenIDs.insert(song.id)
            seenKeys.insert(key)
            output.append(song)
        }
        return output
    }

    private static func normalize(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
