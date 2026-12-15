import Foundation

struct AccompanimentCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let track: Track
    let provider: MusicProvider
    let matchScore: Int // 0...100
    let matchReason: String

    var confidenceBadge: String {
        if matchScore >= 80 { return "高匹配" }
        if matchScore >= 60 { return "较匹配" }
        return "参考匹配"
    }
}

/// Searches existing official music platforms for genuine instrumental /
/// accompaniment ("伴奏") versions matching the current track.
/// Works immediately with zero AI model downloads.
enum OnlineAccompanimentService {
    private static let instrumentalKeywords = [
        "伴奏", "纯伴奏", "消音", "ktv", "instrumental", "off vocal",
        "off-vocal", "karaoke", "minus one", "inst.", "(inst)", "（inst）", "原版伴奏"
    ]

    static func searchAccompaniments(for track: Track) async -> [AccompanimentCandidate] {
        let baseTitle = cleanTitle(track.name)
        let primaryArtist = track.artists.first?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let queries = uniqueQueries([
            primaryArtist.isEmpty ? "\(baseTitle) 伴奏" : "\(baseTitle) \(primaryArtist) 伴奏",
            "\(baseTitle) 伴奏",
            primaryArtist.isEmpty ? "\(baseTitle) Instrumental" : "\(baseTitle) \(primaryArtist) Instrumental",
        ])

        var found: [AccompanimentCandidate] = []
        var seenIDs = Set<String>()
        let currentProvider = MusicProviderContext.shared.current

        for query in queries {
            if Task.isCancelled { break }
            do {
                let result = try await MusicLibrary.search(query, type: .songs, limit: 15, offset: 0)
                for song in result.songs ?? [] {
                    guard song.id != track.id else { continue }
                    let dedupKey = "\(currentProvider.rawValue):\(song.id)"
                    guard seenIDs.insert(dedupKey).inserted else { continue }
                    if let candidate = score(candidate: song, against: track, provider: currentProvider) {
                        found.append(candidate)
                    }
                }
            } catch {
                continue
            }
            if found.filter({ $0.matchScore >= 80 }).count >= 3 { break }
        }

        return found
            .sorted { ($0.matchScore, -abs($0.track.duration - track.duration)) > ($1.matchScore, -abs($1.track.duration - track.duration)) }
            .prefix(8)
            .map { $0 }
    }

    /// Searches the current platform first, then supplements with the other built-in platforms
    /// (网易云 / QQ / 酷狗 / 汽水) so almost every song finds a genuine, downloadable pure accompaniment.
    static func searchAccompanimentsAllPlatforms(for track: Track) async -> [AccompanimentCandidate] {
        var found = await searchAccompaniments(for: track)
        var seen = Set(found.map(\.id))
        if found.filter({ $0.matchScore >= 75 }).count >= 3 {
            return found
        }
        let baseTitle = cleanTitle(track.name)
        let primaryArtist = track.artists.first?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = primaryArtist.isEmpty ? "\(baseTitle) 伴奏" : "\(baseTitle) \(primaryArtist) 伴奏"
        let hits = await SongRecognitionService.searchAllFourPlatforms(query: query, fallbackTitle: "\(baseTitle) 伴奏", limitPerProvider: 6)
        for hit in hits where hit.track.id != track.id {
            let dedupKey = "\(hit.provider.rawValue):\(hit.track.id)"
            guard seen.insert(dedupKey).inserted else { continue }
            if let cand = score(candidate: hit.track, against: track, provider: hit.provider) {
                found.append(cand)
            }
        }
        return found
            .sorted { ($0.matchScore, -abs($0.track.duration - track.duration)) > ($1.matchScore, -abs($1.track.duration - track.duration)) }
            .prefix(12)
            .map { $0 }
    }

    static func isExplicitInstrumental(_ song: Track) -> Bool {
        let combined = [song.name, song.album.name, song.alias.joined(separator: " ")]
            .joined(separator: " ")
            .lowercased()
        return instrumentalKeywords.contains { combined.contains($0) }
    }

    static func score(candidate: Track, against original: Track, provider: MusicProvider) -> AccompanimentCandidate? {
        guard isExplicitInstrumental(candidate) else { return nil }

        let origTitle = cleanTitle(original.name).lowercased()
        let candTitle = cleanTitle(candidate.name).lowercased()
        guard !origTitle.isEmpty, !candTitle.isEmpty else { return nil }

        var pts = 0
        var reasons: [String] = []

        if candTitle == origTitle {
            pts += 50
            reasons.append("歌名完全一致")
        } else if candTitle.contains(origTitle) || origTitle.contains(candTitle) {
            pts += 36
            reasons.append("歌名匹配")
        } else {
            return nil
        }

        let origArtists = Set(original.artists.map { $0.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        let candArtists = Set(candidate.artists.map { $0.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        if !origArtists.isEmpty {
            let overlaps = origArtists.contains { oa in candArtists.contains { $0.contains(oa) || oa.contains($0) } }
            if overlaps {
                pts += 28
                reasons.append("歌手一致")
            } else {
                // Accompaniment albums sometimes list a karaoke producer as artist, so keep lower score.
                pts += 5
            }
        }

        if original.duration > 10 && candidate.duration > 10 {
            let diff = abs(original.duration - candidate.duration)
            if diff <= 5 {
                pts += 22
                reasons.append("时长吻合")
            } else if diff <= 15 {
                pts += 14
            } else if diff > 35 {
                pts -= 20
            }
        }

        guard pts >= 40 else { return nil }
        return AccompanimentCandidate(
            id: "\(provider.rawValue):\(candidate.id)",
            track: candidate,
            provider: provider,
            matchScore: min(100, pts),
            matchReason: reasons.isEmpty ? "伴奏标签匹配" : reasons.joined(separator: " · ")
        )
    }

    static func cleanTitle(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"\s*[\(（\[【][^\)）\]】]*(伴奏|纯伴奏|吉他伴奏|钢琴伴奏|原版伴奏|消音|ktv|instrumental|off\s*vocal|karaoke|inst\.?|live|remix|ver\.?)[^\)）\]】]*[\)）\]】]"#,
            #"\s*[-—–·]\s*(伴奏|纯伴奏|吉他伴奏|钢琴伴奏|原版伴奏|消音|instrumental|off\s*vocal|karaoke).*$"#,
            #"\s+(伴奏|纯伴奏|吉他伴奏|钢琴伴奏|原版伴奏|消音|instrumental|off\s*vocal|karaoke)$"#
        ]
        for pattern in patterns {
            text = text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Builds a vocal-title lookup `Track` from an accompaniment track (e.g. "理想三旬 (吉他伴奏)")
    /// so lyrics resolvers can fetch the original song's word-by-word timed lyrics even when the
    /// instrumental upload itself has no lyrics attached.
    static func vocalLyricsLookupTrack(for instrumentalTrack: Track) -> Track? {
        guard isExplicitInstrumental(instrumentalTrack) else { return nil }
        let cleaned = cleanTitle(instrumentalTrack.name)
        guard !cleaned.isEmpty, cleaned != instrumentalTrack.name else { return nil }
        let payload: [String: Any] = [
            "id": 0,
            "name": cleaned,
            "ar": [],
            "al": ["id": 0, "name": ""],
            "dt": instrumentalTrack.durationMS
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let decoded = try? JSONDecoder().decode(Track.self, from: data) else {
            return nil
        }
        return decoded
    }

    private static func uniqueQueries(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert($0.lowercased()).inserted }
    }
}
