// Adapted from WXRIW/Lyricify-Lyrics-Helper (Apache-2.0).
// Swift port of LRCLIB provider and QRC/KRC format helpers; see ThirdPartyNotices.
import Foundation
import zlib

struct LyricsSource: RawRepresentable, Hashable, Codable, Identifiable, Sendable {
    let rawValue: String

    init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue == MusicProvider.qq.rawValue ? "qqMusic" : rawValue
    }

    private init(known rawValue: String) {
        self.rawValue = rawValue
    }

    init(provider: MusicProvider) {
        self.rawValue = provider == .qq ? "qqMusic" : provider.rawValue
    }

    static let automatic = Self(known: "automatic")
    static let amll = Self(known: "amll")
    static let netease = Self(provider: .netease)
    static let qqMusic = Self(provider: .qq)
    static let kugou = Self(provider: .kugou)
    static let qishui = Self(provider: .qishui)
    static let bodian = Self(provider: .bodian)
    static let lrclib = Self(known: "lrclib")

    /// Tie-breaking priority and default provider list when running without installed plugins (e.g. unit tests).
    static let providers: [Self] = [.amll, .netease, .qqMusic, .kugou, .qishui, .bodian, .lrclib]

    var id: String { rawValue }

    /// The music platform plugin behind this source, or `nil` for built-in modes / public databases.
    var provider: MusicProvider? {
        switch rawValue {
        case "automatic", "amll", "lrclib": return nil
        case "qqMusic": return .qq
        default: return MusicProvider(rawValue: rawValue)
        }
    }

    var title: String {
        switch rawValue {
        case "automatic": return "自动优选"
        case "amll": return "AMLL TTML"
        case "lrclib": return "LRCLIB"
        default: return provider?.name ?? rawValue
        }
    }

    /// Built-in public databases plus every active plugin (`enabled` or `matchOnly`) that provides `lyrics@1`.
    @MainActor
    static var activeProviders: [Self] {
        var seen = Set<Self>([.amll, .lrclib])
        var list: [Self] = [.amll]
        for provider in PluginManager.shared.lyricProviders {
            let source = Self(provider: provider)
            if seen.insert(source).inserted { list.append(source) }
        }
        list.append(.lrclib)
        return list
    }

    /// Active providers ordered by user preference, excluding sources turned off
    /// for automatic selection when custom lyrics order is enabled.
    @MainActor
    static var autoProviders: [Self] {
        let settings = SettingsManager.shared
        guard settings.customLyricsSourceOrderEnabled else { return activeProviders }
        return settings.resolvedLyricsSources(active: activeProviders)
            .filter { settings.isLyricsSourceEnabled($0) }
    }

    /// Menu items for the lyrics source picker: automatic, active providers, and any extra source currently selected.
    @MainActor
    static func menuSources(including extra: [Self] = []) -> [Self] {
        let settings = SettingsManager.shared
        let ordered = settings.customLyricsSourceOrderEnabled
            ? settings.resolvedLyricsSources(active: activeProviders)
            : activeProviders
        var list = [.automatic] + ordered
        for source in extra where source != .automatic && !list.contains(source) {
            list.append(source)
        }
        return list
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let value = Self(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid lyrics source \(raw)"))
        }
        self = value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    static func saved(for trackID: Int, defaults: UserDefaults = .standard) -> Self {
        let sources = defaults.dictionary(forKey: "lyrics.trackSources") as? [String: String] ?? [:]
        return sources[String(trackID)].flatMap(Self.init(rawValue:)) ?? .automatic
    }

    func save(for trackID: Int, defaults: UserDefaults = .standard) {
        var sources = defaults.dictionary(forKey: "lyrics.trackSources") as? [String: String] ?? [:]
        sources[String(trackID)] = self == .automatic ? nil : rawValue
        defaults.set(sources, forKey: "lyrics.trackSources")
    }
}

extension LyricsSource {
    /// The toast for a failed lyrics load. A source with no lyrics for the
    /// song is only worth saying when the user picked that source; automatic
    /// loads on every track change stay quiet about it.
    func failureToast(for error: Error, userInitiated: Bool, keptLyrics: Bool) -> String? {
        if let failure = error as? AlternativeLyricsAPI.Failure {
            switch failure {
            case .noMatch:
                guard userInitiated else { return nil }
                if self == .automatic { return String(localized: "未找到这首歌的同步歌词") }
                return keptLyrics
                    ? String(localized: "\(title)没有这首歌的歌词，已保留当前歌词")
                    : String(localized: "\(title)没有这首歌的歌词，可尝试其他来源")
            case .unauthorized:
                guard userInitiated else { return nil }
                return String(localized: "\(title)登录已过期或未授权，请重新登录后重试")
            case .transientFailure, .invalidResponse:
                guard userInitiated else { return nil }
                return String(localized: "\(title)：\(failure.localizedDescription)")
            }
        }
        guard userInitiated else { return nil }
        return String(localized: "\(title)：\(error.localizedDescription)")
    }
}

enum AlternativeLyricsAPI {
    enum Failure: LocalizedError, Equatable {
        case noMatch
        case invalidResponse
        case transientFailure
        case unauthorized

        var errorDescription: String? {
            switch self {
            case .noMatch: return "此来源没有找到匹配的同步歌词，请尝试其他来源。"
            case .invalidResponse: return "歌词来源暂时不可用，请稍后重试或切换来源。"
            case .transientFailure: return "歌词请求超时或网络异常，请稍后重试。"
            case .unauthorized: return "当前歌词来源登录已过期或未授权，请重新登录后重试。"
            }
        }
    }

    static func classifyProviderError(_ error: Error) -> Failure {
        if let failure = error as? Failure {
            return failure
        }
        if let pluginError = error as? PluginError {
            switch pluginError.code {
            case "auth-required":
                return .unauthorized
            case "not-found":
                return .noMatch
            default:
                return .transientFailure
            }
        }
        if case MusicProviderError.unsupported = error {
            return .transientFailure
        }
        return .transientFailure
    }

    /// Reports whether a provider has lyrics for the track once its search
    /// settles. Errors and timeouts are not reported: they say nothing about
    /// the song.
    typealias SourceCheck = @Sendable (LyricsSource, Bool) async -> Void

    static func resolve(track: Track, source: LyricsSource,
                        onUpdate: (@Sendable (LyricsSelection) async -> Void)? = nil,
                        onChecked: SourceCheck? = nil) async throws -> LyricsSelection {
        try Task.checkCancellation()
        if source == .automatic {
            if let cached = await LyricsSelectionCache.shared.value(for: track) {
                for (checked, hasLyrics) in cached.checks { await onChecked?(checked, hasLyrics) }
                return cached.selection
            }
            let (autoProviders, honorCustomOrder) = await MainActor.run {
                (LyricsSource.autoProviders, SettingsManager.shared.customLyricsSourceOrderEnabled)
            }
            let checks = LyricsSourceChecks()
            let selection = try await automatic(track: track, providers: autoProviders,
                                                honorPreferredOrder: honorCustomOrder,
                                                onUpdate: onUpdate, onChecked: { checked, hasLyrics in
                await checks.record(checked, hasLyrics)
                await onChecked?(checked, hasLyrics)
            }) { source in
                try await candidates(track: track, source: source)
            }
            try Task.checkCancellation()
            await LyricsSelectionCache.shared.store(selection, checks: await checks.values, for: track)
            return selection
        }
        let results: [LyricsCandidate]
        do {
            results = try await candidates(track: track, source: source)
        } catch Failure.noMatch {
            try Task.checkCancellation()
            await onChecked?(source, false)
            throw Failure.noMatch
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            throw classifyProviderError(error)
        }
        try Task.checkCancellation()
        let selection = LyricsMatching.best(results, for: track)
        await onChecked?(source, selection != nil)
        guard let selection else { throw Failure.noMatch }
        return selection
    }

    /// Each provider runs independently with a deadline. Arrival order does not
    /// affect ranking, and a missing or broken provider cannot discard good hits.
    /// Only throws `.noMatch` when every queried provider definitively answered
    /// with no matching lyrics (zero timeouts, network failures, or auth errors).
    static func automatic(track: Track, timeout: TimeInterval = 12,
                          providers: [LyricsSource] = LyricsSource.providers,
                          honorPreferredOrder: Bool = false,
                          onUpdate: (@Sendable (LyricsSelection) async -> Void)? = nil,
                          onChecked: SourceCheck? = nil,
                          loader: @escaping @Sendable (LyricsSource) async throws -> [LyricsCandidate]) async throws -> LyricsSelection {
        guard !providers.isEmpty else { throw Failure.transientFailure }
        enum ProviderOutcome: Sendable {
            case settled([LyricsCandidate])
            case unauthorized
            case transient
        }
        struct ProviderResult: Sendable {
            let source: LyricsSource
            let outcome: ProviderOutcome
        }
        let summary = await withTaskGroup(of: ProviderResult.self) { group in
            for source in providers {
                group.addTask {
                    await withTaskGroup(of: ProviderOutcome.self) { race in
                        race.addTask {
                            do {
                                return .settled(try await loader(source))
                            } catch is CancellationError {
                                return .transient
                            } catch Failure.noMatch {
                                return .settled([])
                            } catch {
                                switch classifyProviderError(error) {
                                case .noMatch: return .settled([])
                                case .unauthorized: return .unauthorized
                                case .transientFailure, .invalidResponse: return .transient
                                }
                            }
                        }
                        race.addTask {
                            try? await Task.sleep(nanoseconds: UInt64(max(0, timeout) * 1_000_000_000))
                            return .transient
                        }
                        let first = await race.next() ?? .transient
                        race.cancelAll()
                        return ProviderResult(source: source, outcome: first)
                    }
                }
            }
            var all: [LyricsCandidate] = []
            var previousSource: LyricsSource?
            var hadTransientFailure = false
            var hadUnauthorized = false
            var settledCount = 0
            for await result in group {
                switch result.outcome {
                case .transient:
                    hadTransientFailure = true
                case .unauthorized:
                    hadUnauthorized = true
                case .settled(let candidates):
                    settledCount += 1
                    all.append(contentsOf: candidates)
                    guard !Task.isCancelled else { continue }
                    await onChecked?(result.source, LyricsMatching.best(candidates, for: track, preferredOrder: providers, honorPreferredOrder: honorPreferredOrder) != nil)
                    if let best = LyricsMatching.best(all, for: track, preferredOrder: providers, honorPreferredOrder: honorPreferredOrder), best.source != previousSource {
                        previousSource = best.source
                        await onUpdate?(best)
                    }
                }
            }
            return (all: all, hadTransientFailure: hadTransientFailure, hadUnauthorized: hadUnauthorized, settledCount: settledCount)
        }
        try Task.checkCancellation()
        if let selection = LyricsMatching.best(summary.all, for: track, preferredOrder: providers, honorPreferredOrder: honorPreferredOrder) {
            return selection
        }
        if summary.hadTransientFailure {
            throw Failure.transientFailure
        }
        if summary.hadUnauthorized {
            throw Failure.unauthorized
        }
        guard summary.settledCount > 0 else {
            throw Failure.transientFailure
        }
        throw Failure.noMatch
    }

    static func candidates(track: Track, source: LyricsSource) async throws -> [LyricsCandidate] {
        try Task.checkCancellation()
        if source == .automatic { return [] }
        if source == .amll { return try await AMLLLyricsAPI.candidates(for: track) }
        if source == .lrclib { return try await lrclib(track) }
        guard let provider = source.provider else { return [] }
        return try await pluginCandidates(track: track, provider: provider, source: source)
    }

    /// Queries an installed plugin (`enabled` or `matchOnly`) for lyrics:
    /// direct lookup by song handle when the track belongs to `provider`,
    /// otherwise cross-platform search + metadata matching + `lyrics@1.getLyrics`.
    private static func pluginCandidates(track: Track, provider: MusicProvider, source: LyricsSource) async throws -> [LyricsCandidate] {
        let capabilities = await MainActor.run {
            (
                canLyrics: PluginManager.shared.canFetchLyrics(provider: provider),
                canSearch: PluginManager.shared.canSearchSongs(provider: provider),
                ownSong: track.provider == provider ? PlatformCatalogStore.shared.song(of: track) : nil
            )
        }
        guard capabilities.canLyrics else { throw Failure.transientFailure }
        return try await pluginCandidates(
            track: track,
            provider: provider,
            source: source,
            ownSong: capabilities.ownSong,
            canSearch: capabilities.canSearch,
            search: { keyword, limit in
                try await PluginManager.shared.searchSongs(provider: provider, keyword: keyword, limit: limit)
            },
            fetchLyrics: { song in
                try await PluginManager.shared.lyrics(provider: provider, song: song)
            }
        )
    }

    static func pluginCandidates(
        track: Track,
        provider: MusicProvider,
        source: LyricsSource,
        ownSong: ProviderSong?,
        canSearch: Bool,
        search: @escaping @Sendable (String, Int) async throws -> [ProviderSong],
        fetchLyrics: @escaping @Sendable (ProviderSong) async throws -> LyricResponse?
    ) async throws -> [LyricsCandidate] {
        var hadTransientError = false
        var hadUnauthorized = false
        if let ownSong {
            do {
                if let response = try await fetchLyrics(ownSong),
                   response.nolyric != true,
                   LyricsMatching.qualityScore(response, duration: track.duration, track: track) != nil {
                    return [LyricsCandidate(source: source, id: ownSong.platformHandle, title: track.name,
                                            artists: track.artists.map(\.name), album: track.album.name,
                                            duration: track.duration, response: response, matchedByID: true)]
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                switch classifyProviderError(error) {
                case .noMatch: break
                case .unauthorized: hadUnauthorized = true
                case .transientFailure, .invalidResponse: hadTransientError = true
                }
                guard canSearch else {
                    if hadUnauthorized && !hadTransientError { throw Failure.unauthorized }
                    if hadTransientError { throw Failure.transientFailure }
                    return []
                }
            }
        }

        guard canSearch else {
            if hadUnauthorized && !hadTransientError { throw Failure.unauthorized }
            if hadTransientError { throw Failure.transientFailure }
            return []
        }
        let cleaned = RecordingTitle.searchKeyword(for: track)
        let keyword = cleaned.isEmpty
            ? ([track.name] + track.artists.prefix(1).map(\.name)).joined(separator: " ")
            : cleaned
        let songs: [ProviderSong]
        do {
            songs = try await search(keyword, 15)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw classifyProviderError(error)
        }
        let matches = await rankedHits(songs, track: track) { song in
            (
                song.name,
                artistList(of: song),
                song.album.isEmpty ? nil : song.album,
                song.duration > 0 ? song.duration : nil
            )
        }
        var results: [LyricsCandidate] = []
        for song in matches.prefix(3) {
            try Task.checkCancellation()
            let response: LyricResponse?
            do {
                response = try await fetchLyrics(song)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                switch classifyProviderError(error) {
                case .noMatch: break
                case .unauthorized: hadUnauthorized = true
                case .transientFailure, .invalidResponse: hadTransientError = true
                }
                continue
            }
            guard let response,
                  response.nolyric != true,
                  let candidate = makeCandidate(
                      source: source,
                      id: song.platformHandle,
                      title: song.name,
                      artists: artistList(of: song),
                      album: song.album.isEmpty ? nil : song.album,
                      duration: song.duration > 0 ? song.duration : nil,
                      response: response,
                      track: track
                  ) else { continue }
            results.append(candidate)
        }
        if results.isEmpty {
            if hadTransientError { throw Failure.transientFailure }
            if hadUnauthorized { throw Failure.unauthorized }
        }
        return results
    }

    private static func artistList(of song: ProviderSong) -> [String] {
        let split = song.artists
            .components(separatedBy: " / ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return split.isEmpty ? [song.artists] : split
    }

    private static func request(_ base: String, query: [String: String] = [:], body: [String: Any]? = nil,
                                referer: String? = nil) async throws -> [String: Any] {
        var components = URLComponents(string: base)!
        if !query.isEmpty { components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: components.url!, timeoutInterval: 18)
        // Third-party requests never share the music account's cookies.
        request.httpShouldHandleCookies = false
        request.setValue("Coda/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        if http.statusCode == 404 { throw Failure.noMatch }
        guard (200..<300).contains(http.statusCode) else { throw Failure.invalidResponse }
        let json = try JSONSerialization.jsonObject(with: data)
        if let object = json as? [String: Any] { return object }
        if let list = json as? [[String: Any]] { return ["results": list] }
        throw Failure.invalidResponse
    }

    static func response(lrc: String, translation: String? = nil, yrc: String? = nil) throws -> LyricResponse {
        guard !LyricsParser.parseLRC(lrc).isEmpty else { throw Failure.noMatch }
        return LyricResponse(lrc: .init(lyric: lrc), tlyric: translation.map { .init(lyric: $0) },
                             romalrc: nil, yrc: yrc.map { .init(lyric: $0) }, ytlrc: nil, yromalrc: nil,
                             lyricUser: nil, transUser: nil, nolyric: nil, uncollected: nil)
    }

    /// The shared instrumental marker, for platforms that flag instrumentals
    /// outside the lyric text (Kugou's language, Qishui's vocal, LRCLIB's
    /// instrumental) or in their own wording (QQ Music).
    static func instrumentalResponse() -> LyricResponse {
        var response = LyricResponse(lrc: .init(lyric: "[00:00.00]纯音乐，请欣赏"), tlyric: nil, romalrc: nil, yrc: nil,
                                     ytlrc: nil, yromalrc: nil, lyricUser: nil, transUser: nil, nolyric: nil, uncollected: nil)
        response.pureMusic = true
        return response
    }

    /// Ranks search hits by metadata. When some hit names the song but none
    /// is accepted, the track's catalog aliases are loaded once (cached per
    /// artist) and the hits ranked again: "李闰珉" may be "Yiruma".
    static func rankedHits<Hit>(_ hits: [Hit], track: Track,
                                metadata: (Hit) -> (title: String, artists: [String], album: String?, duration: Double?)) async -> [Hit] {
        func ranked() -> [Hit] {
            // Built per pass: the second pass sees the aliases just loaded.
            let target = RecordingTarget(track: track)
            return hits.compactMap { hit -> (Hit, Double)? in
                let item = metadata(hit)
                return RecordingMatcher.score(title: item.title, artists: item.artists, album: item.album,
                                              duration: item.duration, target: target, policy: .lyrics).map { (hit, $0) }
            }.sorted { $0.1 > $1.1 }.map(\.0)
        }
        let first = ranked()
        let target = RecordingTarget(track: track)
        guard first.isEmpty, hits.contains(where: { RecordingMatcher.titleMatch(metadata($0).title, target: target) != nil }) else {
            return first
        }
        await RecordingArtistAliases.shared.load(for: track)
        return ranked()
    }

    static func matchScore(title: String, artist: String, duration: Double, track: Track) -> Double? {
        guard LyricsMatching.metadataScore(title: title, artists: [artist], album: nil, duration: duration,
                                          track: track, instrumental: false) != nil else { return nil }
        return abs(duration - track.duration)
    }

    private static func makeCandidate(source: LyricsSource, id: String, title: String, artists: [String],
                                      album: String?, duration: Double?, response: LyricResponse, track: Track,
                                      matchedByID: Bool = false) -> LyricsCandidate? {
        let candidate = LyricsCandidate(source: source, id: id, title: title, artists: artists,
                                        album: album, duration: duration, response: response, matchedByID: matchedByID)
        return LyricsMatching.score(candidate, for: track) == nil ? nil : candidate
    }

    private static func lrclib(_ track: Track) async throws -> [LyricsCandidate] {
        // Search exposes album and duration for every recording. The exact get
        // endpoint can hide a better album match behind its single result.
        let search = try await request("https://lrclib.net/api/search", query: ["track_name": track.name,
            "artist_name": track.artists.first?.name ?? track.artistNames])
        return (search["results"] as? [[String: Any]] ?? []).compactMap { item in
            let instrumental = item["instrumental"] as? Bool == true
            guard let response = instrumental ? instrumentalResponse()
                    : try? response(lrc: item["syncedLyrics"] as? String ?? "") else { return nil }
            return makeCandidate(source: .lrclib, id: String(describing: item["id"] ?? ""),
                title: item["trackName"] as? String ?? "", artists: [item["artistName"] as? String ?? ""],
                album: item["albumName"] as? String, duration: (item["duration"] as? NSNumber)?.doubleValue,
                response: response, track: track)
        }
    }

    // MARK: - Format helpers (shared with PluginModels & tests)

    static func qqLyricsResponse(_ json: [String: Any], base64Encoded: Bool,
                                 fallbackLRC: String? = nil) throws -> LyricResponse {
        guard let original = json["lyric"] as? String else { throw Failure.invalidResponse }
        func decoded(_ text: String) -> String? {
            if !base64Encoded { return decodeEntities(text) }
            // QRC remains encrypted hex even when the response says crypt=0.
            if let decoded = try? ContentDecryption.lyrics(.qrc, text) { return decoded }
            guard let data = Data(base64Encoded: text), let value = String(data: data, encoding: .utf8) else { return nil }
            return decodeEntities(value)
        }
        guard let lrc = decoded(original) else { throw Failure.invalidResponse }
        // QQ Music marks instrumentals with its own sentence, at "[00:00:00]".
        if isQQInstrumental(lrc) { return instrumentalResponse() }
        let translation = (json["trans"] as? String).flatMap(decoded).map { text in
            text.components(separatedBy: .newlines).filter { line in
                line.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines) != "//"
            }.joined(separator: "\n")
        }
        let yrc = QRCLyricNormalizer.normalize(lrc)
        if !yrc.isEmpty {
            let lines = LyricsParser.parseYRC(yrc)
            guard lines.contains(where: { $0.words?.isEmpty == false }) else { throw Failure.invalidResponse }
            let generatedLRC = lines.map { line in
                let milliseconds = Int((line.time * 1000).rounded())
                return String(format: "[%02d:%02d.%03d]%@", milliseconds / 60000,
                              milliseconds / 1000 % 60, milliseconds % 1000, line.text)
            }.joined(separator: "\n")
            return try response(lrc: fallbackLRC ?? generatedLRC, translation: translation, yrc: yrc)
        }
        return try response(lrc: lrc, translation: translation)
    }

    static func decodeEntities(_ text: String) -> String {
        var value = text
        for (entity, replacement) in [("&#39;", "'"), ("&apos;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
            value = value.replacingOccurrences(of: entity, with: replacement)
        }
        return value
    }

    static func isQQInstrumental(_ lyric: String) -> Bool {
        let lines = lyric.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return lines.count <= 10 && lines.contains { $0.contains("没有填词的纯音乐") || $0.contains("纯音乐，请欣赏") }
    }

    static func decodeKRC(_ content: String) throws -> LyricResponse {
        guard let text = try? ContentDecryption.lyrics(.krc, content) else { throw Failure.invalidResponse }
        return try parseKRC(text)
    }

    static func parseKRC(_ text: String) throws -> LyricResponse {
        let translations = krcTranslations(text)
        var lrc: [String] = [], yrc: [String] = [], translatedLRC: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{feff}", with: "")
            guard let head = line.firstMatch(of: #/^\[(\d+),(\d+)\]/#), let start = Int(head.output.1) else { continue }
            let words = line.matches(of: #/<(\d+),(\d+),\d+>(.*?)(?=<\d+,\d+,\d+>|$)/#)
            guard !words.isEmpty else { continue }
            let plain = words.map { String($0.output.3) }.joined()
            let timestamp = String(format: "[%02d:%02d.%03d]", start / 60000, start / 1000 % 60, start % 1000)
            // KRC translations align by lyric-line index, including empty or
            // “//” placeholders. Never compact them before matching timestamps.
            let lineIndex = lrc.count
            if lineIndex < translations.count,
               let translation = translations[lineIndex], !translation.isEmpty, translation != "//" {
                translatedLRC.append(timestamp + translation)
            }
            lrc.append(timestamp + plain)
            let timed = words.compactMap { word -> String? in
                guard let offset = Int(word.output.1), offset <= Int.max - start else { return nil }
                return "(\(start + offset),\(word.output.2),0)\(word.output.3)"
            }
            guard timed.count == words.count else { continue }
            yrc.append("[\(start),\(head.output.2)]\(timed.joined())")
        }
        return try response(lrc: lrc.joined(separator: "\n"),
                            translation: translatedLRC.isEmpty ? nil : translatedLRC.joined(separator: "\n"),
                            yrc: yrc.joined(separator: "\n"))
    }

    private static func krcTranslations(_ text: String) -> [String?] {
        guard let tag = text.range(of: "[language:"),
              let end = text[tag.upperBound...].firstIndex(of: "]"),
              let data = Data(base64Encoded: String(text[tag.upperBound..<end])),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              // Type 0 contains pronunciation; type 1 contains translations.
              let translation = content.first(where: { ($0["type"] as? Int) == 1 }),
              let rows = translation["lyricContent"] as? [Any] else { return [] }
        return rows.map { row in
            ((row as? [Any])?.first as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
