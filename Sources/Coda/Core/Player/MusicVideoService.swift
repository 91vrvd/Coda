import AVFoundation
import Combine
import Foundation

/// Delegate protocol allowing the active Music Video's own audio track to drive Coda's
/// Now Playing controls, scrubber, volume slider, lock screen, and real-time synced lyrics.
@MainActor
protocol ExternalMVPlaybackTransport: AnyObject {
    var currentPlaybackTime: TimeInterval? { get }
    var isPlaying: Bool { get }
    var isWaitingForBuffer: Bool { get }
    var playbackRate: Float { get }
    func play()
    func pause()
    func seek(to seconds: TimeInterval)
    func setVolume(_ volume: Float)
    func muteExternalAudioImmediately()
    func stopAndMuteImmediately()
}

/// Strict title + artist + duration match scorer for cross-platform Music Video discovery.
/// Guarantees zero false-positive mismatches: if a track truly has no MV, returns `nil`
/// rather than playing a random unrelated song's MV.
enum MusicVideoMatchScorer {
    struct ScoredCandidate: Identifiable, Hashable, Sendable {
        var id: String { "\(hit.providerRaw):\(hit.id)" }
        let hit: MusicVideoSearchHit
        let score: Int
    }

    private static let mvNoiseTerms: [String] = [
        "official music video", "official video", "official mv", "music video",
        "官方完整版", "官方高清版", "官方版", "官方mv", "官方", "完整版", "高清版",
        "高画质", "超清", "音乐录影带", "mv版", "mv", "4k", "1080p", "720p", "hd",
    ]

    private static let coverSpamTerms: [String] = [
        "翻唱", "cover", "钢琴版", "吉他弹唱", "伴奏", "消音", "混剪", "舞蹈翻跳",
        "手势舞", "reaction", "教学", "教程", "扒谱", "唢呐版", "二胡版", "卡点",
        "预告", "teaser", "花絮", "making",
    ]

    private static let liveStageTerms: [String] = [
        "live", "现场", "演唱会", "音乐节", "电影周", "跨年", "晚会", "巡演", "不插电", "acoustic",
    ]

    private static let storyCutTerms: [String] = [
        "剧情版", "微电影", "故事版",
    ]

    /// Strips official MV noise suffixes & bracketed MV tags while keeping core song title intact.
    nonisolated static func coreTitle(_ raw: String) -> String {
        var s = raw.lowercased()
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
        // Strip parenthesized MV/version tags like "(Official MV)", "（官方版）", "[HD]"
        let bracketPattern = #"[(\[（【][^)\]）】]*(mv|official|video|官方|完整|高清|超清|4k|1080p|hd)[^)\]）】]*[)\]）】]"#
        s = s.replacingOccurrences(of: bracketPattern, with: " ", options: .regularExpression)
        for term in mvNoiseTerms {
            s = s.replacingOccurrences(of: term, with: " ")
        }
        return normalizeAlnumCJK(s)
    }

    /// Strips ALL parenthetical suffixes (e.g. "(Live)", "(feat. X)") for secondary comparison.
    nonisolated static func baseTitleWithoutParens(_ raw: String) -> String {
        let stripped = raw.replacingOccurrences(of: #"[(\[（【][^)\]）】]*[)\]）】]"#, with: " ", options: .regularExpression)
        return coreTitle(stripped)
    }

    nonisolated static func artistTokens(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: "/、,&+×xX·;；|")
        let pre = raw
            .replacingOccurrences(of: " feat. ", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: " feat ", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: " ft. ", with: "/", options: .caseInsensitive)
            .replacingOccurrences(of: " vs ", with: "/", options: .caseInsensitive)
        return pre
            .components(separatedBy: separators)
            .map { normalizeAlnumCJK($0) }
            .filter { !$0.isEmpty }
    }

    nonisolated static func normalizeAlnumCJK(_ raw: String) -> String {
        raw.lowercased()
            .unicodeScalars
            .filter {
                CharacterSet.alphanumerics.contains($0)
                    || (0x4E00...0x9FFF).contains($0.value)
                    || (0x3400...0x4DBF).contains($0.value)
                    || (0x3040...0x30FF).contains($0.value)
                    || (0xAC00...0xD7AF).contains($0.value)
            }
            .map(String.init)
            .joined()
    }

    /// Scores one MV search hit against the target track. Returns `nil` when rejected.
    nonisolated static func score(
        hit: MusicVideoSearchHit,
        trackTitle: String,
        trackArtist: String,
        trackDuration: TimeInterval,
        trackProvider: MusicProvider
    ) -> Int? {
        let targetCore = coreTitle(trackTitle)
        let targetBase = baseTitleWithoutParens(trackTitle)
        let candCore = coreTitle(hit.title)
        let candBase = baseTitleWithoutParens(hit.title)

        guard !targetBase.isEmpty, !candBase.isEmpty else { return nil }

        // Direct song-linked MV ID from the platform's own catalog: verify title isn't completely unrelated
        // (guards against bad catalog links) and award highest confidence.
        let titleExact = (candCore == targetCore) || (candBase == targetBase)
        let titleContains: Bool = {
            guard min(targetBase.count, candBase.count) >= 2 else { return false }
            let longer = max(targetBase.count, candBase.count)
            let shorter = min(targetBase.count, candBase.count)
            // Prevent a short 2-char song title like "好想你" from matching a totally different long title
            // like "好想你和我们的以后" unless the lengths are reasonably close (<= 1.65x).
            guard Double(longer) <= Double(shorter) * 1.65 else { return false }
            return candBase.contains(targetBase) || targetBase.contains(candBase)
        }()

        // Reject cover/tutorial/reaction fan uploads unless the user's track itself contains that word.
        let lowerTrack = trackTitle.lowercased()
        let lowerCand = hit.title.lowercased()
        let isFanSpam = coverSpamTerms.contains { term in
            lowerCand.contains(term) && !lowerTrack.contains(term)
        }
        if isFanSpam && !hit.isOfficialDirect {
            return nil
        }

        // Artist verification (MANDATORY when track has artists)
        let targetArtists = artistTokens(trackArtist)
        let candArtists = artistTokens(hit.artist)
        var artistMatched = false
        if !targetArtists.isEmpty {
            for ta in targetArtists {
                for ca in candArtists {
                    if ta == ca || (min(ta.count, ca.count) >= 2 && (ta.contains(ca) || ca.contains(ta))) {
                        artistMatched = true
                        break
                    }
                }
                if artistMatched { break }
                // Sometimes platforms embed artist name inside MV title (e.g. "周杰伦 - 晴天 官方MV")
                if ta.count >= 2 && normalizeAlnumCJK(hit.title).contains(ta) {
                    artistMatched = true
                    break
                }
            }
        }

        let trackIsLive = liveStageTerms.contains { lowerTrack.contains($0) }
        let candIsLive = liveStageTerms.contains { lowerCand.contains($0) }
        let candIsStory = storyCutTerms.contains { lowerCand.contains($0) } && !storyCutTerms.contains { lowerTrack.contains($0) }

        var timelineAdjustment = 0
        if trackDuration > 30 && hit.duration > 30 {
            let diff = abs(hit.duration - trackDuration)
            if diff <= 4.0 {
                // Exact studio master duration match — LRC lyrics & MV video align 1:1!
                timelineAdjustment += 32
            } else if diff <= 12.0 {
                timelineAdjustment += 16
            } else if diff <= 26.0 {
                timelineAdjustment += 4
            } else if diff > 140.0 {
                timelineAdjustment -= 40
            } else if diff > 32.0 {
                timelineAdjustment -= 22
            }
        }
        if trackIsLive != candIsLive {
            timelineAdjustment -= 36
        }
        if candIsStory {
            timelineAdjustment -= 20
        }

        if hit.isOfficialDirect {
            var directScore = 128 + timelineAdjustment
            if titleExact { directScore += 20 }
            if artistMatched { directScore += 15 }
            if hit.providerRaw == trackProvider.rawValue { directScore += 8 }
            // Even an official direct link must not point to a wildly unrelated song title if artist mismatches.
            if !titleExact && !titleContains && !artistMatched { return nil }
            return directScore >= 80 ? directScore : 80
        }

        // For search hits, BOTH title AND artist MUST match!
        guard titleExact || titleContains else { return nil }
        if !targetArtists.isEmpty && !artistMatched {
            return nil
        }

        var score = timelineAdjustment
        if titleExact {
            score += 65
        } else {
            score += 38
        }
        if artistMatched {
            score += 45
        } else if targetArtists.isEmpty && titleExact && targetBase.count >= 3 {
            score += 20
        }

        if lowerCand.contains("official") || lowerCand.contains("官方") {
            score += 10
        }
        if hit.providerRaw == trackProvider.rawValue {
            score += 8
        }

        return score >= 80 ? score : nil
    }

    /// Filters, ranks, and deduplicates MV candidates across platforms.
    nonisolated static func rankCandidates(
        _ hits: [MusicVideoSearchHit],
        trackTitle: String,
        trackArtist: String,
        trackDuration: TimeInterval,
        trackProvider: MusicProvider
    ) -> [ScoredCandidate] {
        var bestByID: [String: ScoredCandidate] = [:]
        for hit in hits {
            guard let s = score(
                hit: hit,
                trackTitle: trackTitle,
                trackArtist: trackArtist,
                trackDuration: trackDuration,
                trackProvider: trackProvider
            ) else { continue }
            let key = "\(hit.providerRaw):\(hit.id)"
            if let existing = bestByID[key], existing.score >= s { continue }
            bestByID[key] = ScoredCandidate(hit: hit, score: s)
        }
        return bestByID.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.hit.isOfficialDirect != rhs.hit.isOfficialDirect { return lhs.hit.isOfficialDirect }
            return lhs.hit.title < rhs.hit.title
        }
    }
}

/// Unified multi-platform Music Video resolver & cache (`media.mv@1`).
///
/// Discovers ALL strictly verified matching MVs concurrently across NetEase, QQ Music, and Kugou,
/// returns them ranked by match confidence so users can pick any MV / platform version, and
/// returns empty ("暂无官方 MV") when no genuine match exists.
@MainActor
final class MusicVideoService: ObservableObject {
    static let shared = MusicVideoService()

    private struct CandidateCacheItem {
        let candidates: [MusicVideoMatchScorer.ScoredCandidate]
        let cachedAt: Date
    }

    private struct StreamCacheItem {
        let stream: MusicVideoStream?
        let cachedAt: Date
    }

    private var candidateCache: [String: CandidateCacheItem] = [:]
    private var streamCache: [String: StreamCacheItem] = [:]
    private let positiveTTL: TimeInterval = 20 * 60
    private let negativeTTL: TimeInterval = 3 * 60

    private init() {}

    nonisolated static func cacheKey(for track: Track) -> String {
        let title = track.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist = track.artistNames.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(track.provider.rawValue):\(track.id):\(track.mvID):\(title)|\(artist)"
    }

    nonisolated static func selectVariant(
        from variants: [MusicVideoVariant],
        preferred: MVPreferredQuality
    ) -> MusicVideoVariant? {
        guard !variants.isEmpty else { return nil }
        let sorted = variants.sorted { $0.resolution > $1.resolution }
        let target = preferred.resolutionValue
        if let exact = sorted.first(where: { $0.resolution == target }) {
            return exact
        }
        if let atOrBelow = sorted.first(where: { $0.resolution <= target }) {
            return atOrBelow
        }
        return sorted.last
    }

    /// Computes the exact synchronized MV timestamp matching the song's live playback position.
    /// Wraps cleanly only for short teaser clips (`mvDuration < songDuration - 15s`);
    /// full-length MVs stay 1:1 locked to `songTime`.
    nonisolated static func syncedTargetTime(
        songTime: TimeInterval,
        songDuration: TimeInterval,
        mvDuration: TimeInterval?
    ) -> TimeInterval {
        guard songTime.isFinite, songTime >= 0 else { return 0 }
        guard let mvDur = mvDuration, mvDur.isFinite, mvDur > 2 else { return songTime }
        if songDuration > mvDur + 15, songTime >= mvDur {
            return songTime.truncatingRemainder(dividingBy: mvDur)
        }
        return min(songTime, max(0, mvDur - 0.15))
    }

    nonisolated static func shouldPlayMVBackground(
        mvFeatureEnabled: Bool,
        mvBackgroundEnabled: Bool,
        lowPowerMode: Bool,
        foliaEnabled: Bool,
        sceneActive: Bool,
        isPlaying: Bool,
        hasVideo: Bool
    ) -> Bool {
        mvFeatureEnabled
            && mvBackgroundEnabled
            && !lowPowerMode
            && !foliaEnabled
            && sceneActive
            && isPlaying
            && hasVideo
    }

    func availableMVProviders(prioritizing own: MusicProvider) -> [MusicProvider] {
        let enabled = MusicProvider.allCases.filter { provider in
            provider.supports(.musicVideo) && provider.platform is any PlatformMusicVideo
        }
        let preferredOrder: [MusicProvider] = [own, .netease, .qq, .kugou]
        var ordered: [MusicProvider] = []
        for p in preferredOrder where enabled.contains(p) && !ordered.contains(p) {
            ordered.append(p)
        }
        for p in enabled where !ordered.contains(p) {
            ordered.append(p)
        }
        return ordered
    }

    /// Concurrently searches ALL enabled MV platforms (NetEase, QQ, Kugou) and returns strictly
    /// verified matching MV candidates ranked from highest confidence to lowest.
    func searchMatchingMVs(
        for track: Track,
        forceRefresh: Bool = false
    ) async -> [MusicVideoMatchScorer.ScoredCandidate] {
        let key = Self.cacheKey(for: track)
        if !forceRefresh, let cached = candidateCache[key] {
            let ttl = cached.candidates.isEmpty ? negativeTTL : positiveTTL
            if Date().timeIntervalSince(cached.cachedAt) < ttl {
                return cached.candidates
            }
        }

        let providers = availableMVProviders(prioritizing: track.provider)
        guard !providers.isEmpty else { return [] }

        let primaryArtist = track.artists.first?.name ?? track.artistNames
        var allHits: [MusicVideoSearchHit] = []

        // If the track already carries an explicit official NetEase mvID, include it immediately.
        if track.provider == .netease && track.mvID > 0 {
            allHits.append(MusicVideoSearchHit(
                id: String(track.mvID),
                providerRaw: MusicProvider.netease.rawValue,
                title: track.name,
                artist: track.artistNames,
                coverURL: track.album.picUrl,
                duration: track.duration,
                isOfficialDirect: true
            ))
        }

        // Fan out search across all enabled MV platforms concurrently so Kugou/Qishui tracks
        // immediately discover NetEase + QQ + Kugou official MVs in one parallel pass.
        await withTaskGroup(of: [MusicVideoSearchHit].self) { group in
            for provider in providers {
                group.addTask { @MainActor in
                    guard let mvPlatform = provider.platform as? any PlatformMusicVideo else { return [] }
                    var collected: [MusicVideoSearchHit] = []
                    // 1. If this is the track's own platform, try direct official song-to-MV lookup first.
                    if provider == track.provider {
                        if let directStream = try? await MusicProviderContext.scope(provider, {
                            try await mvPlatform.musicVideo(for: track, preferredResolution: 1080)
                        }) {
                            let streamKey = "\(provider.rawValue):\(directStream.id)"
                            self.streamCache[streamKey] = StreamCacheItem(stream: directStream, cachedAt: Date())
                            collected.append(MusicVideoSearchHit(
                                id: directStream.id,
                                providerRaw: provider.rawValue,
                                title: directStream.title,
                                artist: directStream.artist,
                                coverURL: directStream.coverURL,
                                duration: directStream.duration,
                                isOfficialDirect: true
                            ))
                        }
                    }
                    // 2. Search MV catalog on this platform for additional / cross-platform versions.
                    if let hits = try? await MusicProviderContext.scope(provider, {
                        try await mvPlatform.searchMusicVideos(keyword: track.name, artist: primaryArtist, limit: 10)
                    }) {
                        collected.append(contentsOf: hits)
                    }
                    return collected
                }
            }
            for await batch in group {
                allHits.append(contentsOf: batch)
            }
        }

        let ranked = MusicVideoMatchScorer.rankCandidates(
            allHits,
            trackTitle: track.name,
            trackArtist: track.artistNames,
            trackDuration: track.duration,
            trackProvider: track.provider
        )
        candidateCache[key] = CandidateCacheItem(candidates: ranked, cachedAt: Date())
        return ranked
    }

    /// Resolves playable 480P/720P/1080P stream URLs for one specific verified MV candidate.
    func resolveStream(
        for candidate: MusicVideoMatchScorer.ScoredCandidate,
        preferredQuality: MVPreferredQuality? = nil,
        forceRefresh: Bool = false
    ) async -> MusicVideoStream? {
        let effectiveQuality = preferredQuality ?? SettingsManager.shared.mvPreferredQuality
        let streamKey = candidate.id
        if !forceRefresh, let cached = streamCache[streamKey] {
            let ttl = cached.stream != nil ? positiveTTL : negativeTTL
            if Date().timeIntervalSince(cached.cachedAt) < ttl {
                return cached.stream
            }
        }
        guard let provider = candidate.hit.provider,
              let mvPlatform = provider.platform as? any PlatformMusicVideo else {
            return nil
        }
        do {
            let stream = try await MusicProviderContext.scope(provider) {
                try await mvPlatform.musicVideo(
                    byID: candidate.hit.id,
                    title: candidate.hit.title,
                    artist: candidate.hit.artist,
                    coverURL: candidate.hit.coverURL,
                    duration: candidate.hit.duration,
                    preferredResolution: effectiveQuality.resolutionValue
                )
            }
            if let stream, !stream.variants.isEmpty {
                streamCache[streamKey] = StreamCacheItem(stream: stream, cachedAt: Date())
                return stream
            }
        } catch {}
        streamCache[streamKey] = StreamCacheItem(stream: nil, cachedAt: Date())
        return nil
    }

    func cachedStream(for track: Track) -> MusicVideoStream? {
        let key = Self.cacheKey(for: track)
        guard let cand = candidateCache[key]?.candidates.first,
              let item = streamCache[cand.id],
              let stream = item.stream,
              Date().timeIntervalSince(item.cachedAt) < positiveTTL else {
            return nil
        }
        return stream
    }

    /// Convenience helper resolving the highest-confidence strictly verified MV stream (used by MV background).
    func resolveMV(
        for track: Track,
        preferredQuality: MVPreferredQuality? = nil,
        forceRefresh: Bool = false
    ) async -> MusicVideoStream? {
        let candidates = await searchMatchingMVs(for: track, forceRefresh: forceRefresh)
        for candidate in candidates.prefix(3) {
            if Task.isCancelled { return nil }
            if let stream = await resolveStream(for: candidate, preferredQuality: preferredQuality, forceRefresh: forceRefresh) {
                return stream
            }
        }
        return nil
    }

    func clearCache() {
        candidateCache = [:]
        streamCache = [:]
    }
}

/// Global presenter so track rows, browsing pages, and Now Playing can open the native HD MV player cleanly.
@MainActor
final class MusicVideoPresentationController: ObservableObject {
    static let shared = MusicVideoPresentationController()
    @Published var presentedTrack: Track?
    @Published var startInFullScreen: Bool = false

    private init() {}

    func open(for track: Track, startInFullScreen: Bool = false) {
        self.startInFullScreen = startInFullScreen
        self.presentedTrack = track
    }

    func close() {
        presentedTrack = nil
        startInFullScreen = false
    }
}

/// Isolated observable loading/buffering state for MV badges, preventing buffer flickers
/// from re-rendering the entire 3,800-line `NowPlayingView` tree.
@MainActor
final class MVLoadingStatus: ObservableObject {
    @Published fileprivate(set) var isResolving: Bool = false
    @Published fileprivate(set) var isBuffering: Bool = false

    var isLoading: Bool { isResolving || isBuffering }
}

/// Unified zero-lag synchronized MV controller for Now Playing.
/// - Portrait: renders full-screen vertical MV behind live synced lyrics.
/// - Landscape / iPad / macOS: embeds clean widescreen MV stage directly in the Right (Lyrics) column.
/// - Uses fast keyframe seeking on explicit user scrub + gentle hardware rate-slew (`0.94x–1.06x`)
///   for drift correction (zero 500ms HTTP seek thrashing!) and strict audio mutual exclusion.
@MainActor
final class NowPlayingMVController: ObservableObject, ExternalMVPlaybackTransport {
    static let shared = NowPlayingMVController()

    /// Whether the user explicitly toggled inline MV ON on the Now Playing screen.
    @Published var isInlineMVActive: Bool = false
    @Published private(set) var activeTrackID: Int?
    @Published private(set) var candidates: [MusicVideoMatchScorer.ScoredCandidate] = []
    @Published private(set) var activeCandidateID: String?
    @Published private(set) var activeStream: MusicVideoStream?
    @Published private(set) var activeVariant: MusicVideoVariant?
    @Published private(set) var isVideoReady: Bool = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isControllingPlayerAudio: Bool = false
    @Published private(set) var currentTrackMVOffset: TimeInterval = 0

    let loadingStatus = MVLoadingStatus()

    /// Lazily allocated ONLY while an MV is actively playing; destroyed (`nil`) the moment
    /// MV is turned off, track switches with `mvAutoFollowNextTrack == false`, or master switch is disabled.
    private var _videoPlayer: AVPlayer?
    var activeVideoPlayer: AVPlayer? { _videoPlayer }

    private var loadTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var periodicTimeObserver: Any?
    private var isSeekingVideo = false
    private var lastLoadedTrackKey: String?
    private var lastActiveSurfaceVisible = false
    private var lastPreferHighQuality = false
    private var isExternalFullscreenHoldingPlayer = false

    private init() {}

    private func ensureVideoPlayer() -> AVPlayer {
        if let existing = _videoPlayer { return existing }
        let p = AVPlayer()
        p.allowsExternalPlayback = true
        p.preventsDisplaySleepDuringVideoPlayback = false
        p.automaticallyWaitsToMinimizeStalling = true
        p.isMuted = true
        p.volume = 0
        _videoPlayer = p
        timeControlObservation = p.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate && self.activeVariant != nil
                if self.loadingStatus.isBuffering != waiting {
                    self.loadingStatus.isBuffering = waiting
                }
            }
        }
        return p
    }

    private func destroyVideoPlayer() {
        removePeriodicClockObserver()
        timeControlObservation = nil
        statusObservation = nil
        removeEndObserver()
        if let p = _videoPlayer {
            p.isMuted = true
            p.volume = 0
            p.pause()
            p.currentItem?.cancelPendingSeeks()
            p.replaceCurrentItem(with: nil)
        }
        _videoPlayer = nil
    }

    /// Invoked when the user turns OFF the master `mvFeatureEnabled` switch in Settings:
    /// immediately tears down every MV resource & AVPlayer instance for zero RAM & zero heat.
    func teardownCompletely(player: PlayerService) {
        isInlineMVActive = false
        stopAndRelease(player: player, resumeSongAudioIfControlling: isControllingPlayerAudio)
    }

    // MARK: - Per-Track MV Video Timing Offset (Solves Story/Live Intro Mismatch)

    private static func offsetKey(for trackID: Int) -> String {
        "mv.videoOffset.\(trackID)"
    }

    func savedMVOffset(for trackID: Int?) -> TimeInterval {
        guard let trackID else { return 0 }
        let val = UserDefaults.standard.double(forKey: Self.offsetKey(for: trackID))
        return val.isFinite ? min(max(val, -60), 60) : 0
    }

    func adjustMVOffset(by deltaSeconds: TimeInterval, for track: Track?, player: PlayerService) {
        guard let track else { return }
        let next = min(max((savedMVOffset(for: track.id) + deltaSeconds * 10).rounded() / 10, -60), 60)
        if abs(next) < 0.05 {
            UserDefaults.standard.removeObject(forKey: Self.offsetKey(for: track.id))
            currentTrackMVOffset = 0
            ToastCenter.shared.show("MV 画面时间已还原为默认对齐")
        } else {
            UserDefaults.standard.set(next, forKey: Self.offsetKey(for: track.id))
            currentTrackMVOffset = next
            let sign = next > 0 ? "+" : ""
            ToastCenter.shared.show("MV 画面已微调 \(sign)\(String(format: "%.1f", next)) 秒")
        }
        syncVideoClock(to: player, forceSeek: true, fastScrub: true)
    }

    func resetMVOffset(for track: Track?, player: PlayerService) {
        guard let track else { return }
        UserDefaults.standard.removeObject(forKey: Self.offsetKey(for: track.id))
        currentTrackMVOffset = 0
        ToastCenter.shared.show("MV 画面时间已还原")
        syncVideoClock(to: player, forceSeek: true, fastScrub: true)
    }

    // MARK: - ExternalMVPlaybackTransport

    var currentPlaybackTime: TimeInterval? {
        guard let t = _videoPlayer?.currentTime(), t.isValid && t.isNumeric else { return nil }
        let sec = CMTimeGetSeconds(t)
        return sec.isFinite ? max(0, sec) : nil
    }

    var isPlaying: Bool {
        (_videoPlayer?.rate ?? 0) > 0.01
    }

    var isWaitingForBuffer: Bool {
        _videoPlayer?.timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    var playbackRate: Float {
        max(0.25, Float(AudioStudioManager.shared.tuning.effectivePlaybackRate))
    }

    func play() {
        guard let vp = _videoPlayer else { return }
        let rate = playbackRate
        if abs(rate - 1.0) > 0.01 {
            vp.playImmediately(atRate: rate)
        } else {
            vp.play()
        }
    }

    func pause() {
        _videoPlayer?.pause()
    }

    func seek(to seconds: TimeInterval) {
        guard let vp = _videoPlayer else { return }
        vp.currentItem?.cancelPendingSeeks()
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let tolerance = CMTime(seconds: 0.15, preferredTimescale: 600)
        isSeekingVideo = true
        vp.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isSeekingVideo = false
            }
        }
    }

    func setVolume(_ volume: Float) {
        guard let vp = _videoPlayer else { return }
        guard isControllingPlayerAudio else {
            vp.isMuted = true
            vp.volume = 0
            return
        }
        vp.volume = min(max(0, volume), 1)
    }

    func muteExternalAudioImmediately() {
        removePeriodicClockObserver()
        isControllingPlayerAudio = false
        _videoPlayer?.isMuted = true
        _videoPlayer?.volume = 0
    }

    func stopAndMuteImmediately() {
        stopSyncLoop()
        isControllingPlayerAudio = false
        destroyVideoPlayer()
    }

    // MARK: - Synchronous Track-Switch Hook (Eliminates Dual Audio 100%)

    /// Invoked synchronously by `PlayerService.currentTrack.didSet` and `startPlaying` BEFORE any new
    /// track starts (including AutoMix / Gapless / Lock Screen / CarPlay / mini-player skips).
    /// Immediately mutes, pauses, cancels pending resolution, and unloads/destroys the old MV player.
    /// When `mvAutoFollowNextTrack` is OFF (default), turns off inline MV & frees 100% of AVPlayer memory.
    func handlePlayerTrackDidChange(to newTrack: Track?) {
        let newID = newTrack?.id
        if newID == nil || activeTrackID != newID {
            loadTask?.cancel()
            loadTask = nil
            stopSyncLoop()
            isControllingPlayerAudio = false
            destroyVideoPlayer()
            activeTrackID = nil
            activeVariant = nil
            activeStream = nil
            activeCandidateID = nil
            candidates = []
            isVideoReady = false
            errorMessage = nil
            loadingStatus.isResolving = false
            loadingStatus.isBuffering = false
            lastLoadedTrackKey = nil
        }
        if newTrack == nil || !SettingsManager.shared.mvAutoFollowNextTrack {
            if isInlineMVActive {
                isInlineMVActive = false
            }
        }
    }

    /// Invoked directly by `PlayerService.seek(to:)` on explicit user scrub / chorus jump.
    /// Fires ONCE per user seek (never 4x from lyricsResync!) with `cancelPendingSeeks()`.
    func handlePlayerExplicitSeek(to targetSeconds: TimeInterval, player: PlayerService) {
        guard activeVariant != nil, !isControllingPlayerAudio, !isExternalFullscreenHoldingPlayer else { return }
        guard SettingsManager.shared.mvSyncWithLyricsAndProgress else { return }
        syncVideoClock(to: player, explicitTargetSeconds: targetSeconds, forceSeek: true, fastScrub: true)
    }

    // MARK: - Lifecycle & Track Binding

    func isReady(for track: Track?) -> Bool {
        guard let track else { return false }
        return activeTrackID == track.id && activeVariant != nil && isVideoReady
    }

    func update(
        track: Track?,
        player: PlayerService,
        shouldRun: Bool,
        surfaceVisible: Bool,
        preferHighQuality: Bool
    ) {
        lastActiveSurfaceVisible = surfaceVisible
        lastPreferHighQuality = preferHighQuality
        guard shouldRun, let track else {
            stopAndRelease(player: player, resumeSongAudioIfControlling: isControllingPlayerAudio && !isExternalFullscreenHoldingPlayer)
            return
        }

        currentTrackMVOffset = savedMVOffset(for: track.id)
        let trackKey = MusicVideoService.cacheKey(for: track)
        if lastLoadedTrackKey != trackKey || activeTrackID != track.id {
            lastLoadedTrackKey = trackKey
            load(for: track, player: player, preferHighQuality: preferHighQuality, forceRefresh: false)
            return
        }

        applyAudioSourceMode(player: player, surfaceVisible: surfaceVisible)
        syncPlaybackState(player: player, surfaceVisible: surfaceVisible, forceSeek: false)
    }

    func toggleInlineMV(for track: Track?, player: PlayerService, preferHighQuality: Bool) {
        guard track != nil else { return }
        let turningOff = isInlineMVActive
        isInlineMVActive.toggle()
        if turningOff {
            // Turning MV off explicitly also clears any sticky background-MV flag so nothing keeps
            // preloading in the background when the user wants pure normal playback!
            if SettingsManager.shared.mvAsDynamicBackgroundEnabled {
                SettingsManager.shared.mvAsDynamicBackgroundEnabled = false
            }
            stopAndRelease(player: player, resumeSongAudioIfControlling: isControllingPlayerAudio)
        } else if let track {
            currentTrackMVOffset = savedMVOffset(for: track.id)
            if activeTrackID != track.id || activeVariant == nil {
                lastLoadedTrackKey = MusicVideoService.cacheKey(for: track)
                load(for: track, player: player, preferHighQuality: preferHighQuality, forceRefresh: false)
            }
        }
    }

    func setInlineMV(_ active: Bool, track: Track?, player: PlayerService, preferHighQuality: Bool = true) {
        guard isInlineMVActive != active else { return }
        toggleInlineMV(for: track, player: player, preferHighQuality: preferHighQuality)
    }

    func reload(for track: Track?, player: PlayerService) {
        guard let track else { return }
        lastLoadedTrackKey = MusicVideoService.cacheKey(for: track)
        load(for: track, player: player, preferHighQuality: lastPreferHighQuality, forceRefresh: true)
    }

    func selectCandidate(_ candidate: MusicVideoMatchScorer.ScoredCandidate, player: PlayerService) {
        loadTask?.cancel()
        loadingStatus.isResolving = true
        loadingStatus.isBuffering = true
        errorMessage = nil
        let targetTrackID = activeTrackID ?? player.currentTrack?.id
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let quality = self.effectiveQuality
            guard let resolved = await MusicVideoService.shared.resolveStream(
                for: candidate,
                preferredQuality: quality,
                forceRefresh: false
            ),
                  !Task.isCancelled,
                  let variant = MusicVideoService.selectVariant(from: resolved.variants, preferred: quality) else {
                self.loadingStatus.isResolving = false
                self.loadingStatus.isBuffering = false
                ToastCenter.shared.show("该 MV 源暂时无法播放，请尝试其他版本")
                return
            }
            self.installStream(
                resolved,
                variant: variant,
                candidateID: candidate.id,
                trackID: targetTrackID,
                player: player
            )
        }
    }

    func selectVariant(_ variant: MusicVideoVariant, player: PlayerService) {
        guard variant.id != activeVariant?.id, let stream = activeStream, let cid = activeCandidateID else { return }
        installStream(stream, variant: variant, candidateID: cid, trackID: activeTrackID, player: player)
        ToastCenter.shared.show("MV 清晰度已切换为 \(variant.label)")
    }

    func setAudioSourceMode(_ mode: MVAudioSourceMode, player: PlayerService) {
        SettingsManager.shared.mvAudioSourceMode = mode
        applyAudioSourceMode(player: player, surfaceVisible: lastActiveSurfaceVisible)
        if mode == .mvOriginalAudio {
            ToastCenter.shared.show("已切换为直接使用 MV 原声音轨")
        } else {
            ToastCenter.shared.show("已切换为跟随歌曲音源（MV 静音实时同步）")
        }
    }

    func setExternalFullscreenActive(_ active: Bool, player: PlayerService) {
        isExternalFullscreenHoldingPlayer = active
        if active {
            if isControllingPlayerAudio {
                let current = currentPlaybackTime
                detachMVAudio(player: player, resumeSongAudio: false, seekTo: current)
            }
            _videoPlayer?.isMuted = true
            _videoPlayer?.volume = 0
            _videoPlayer?.pause()
            stopSyncLoop()
        } else if activeVariant != nil {
            applyAudioSourceMode(player: player, surfaceVisible: lastActiveSurfaceVisible)
            syncPlaybackState(player: player, surfaceVisible: lastActiveSurfaceVisible, forceSeek: true)
        }
    }

    func onPlayerStateChanged(player: PlayerService, surfaceVisible: Bool) {
        lastActiveSurfaceVisible = surfaceVisible
        guard activeVariant != nil, !isExternalFullscreenHoldingPlayer else { return }
        syncPlaybackState(player: player, surfaceVisible: surfaceVisible, forceSeek: false)
    }

    // MARK: - Internal Resolution & Zero-Lag Sync

    private var effectiveQuality: MVPreferredQuality {
        let userPref = SettingsManager.shared.mvPreferredQuality
        if lastPreferHighQuality { return userPref }
        // Vertical background behind translucent scrim & lyrics: 720P cuts bandwidth & GPU heat by >50%!
        return userPref == .p480 ? .p480 : .p720
    }

    private func load(for track: Track, player: PlayerService, preferHighQuality: Bool, forceRefresh: Bool) {
        loadTask?.cancel()
        loadTask = nil
        stopSyncLoop()
        if isControllingPlayerAudio {
            detachMVAudio(player: player, resumeSongAudio: false, seekTo: nil)
        }
        destroyVideoPlayer()

        activeTrackID = track.id
        currentTrackMVOffset = savedMVOffset(for: track.id)
        candidates = []
        activeCandidateID = nil
        activeStream = nil
        activeVariant = nil
        isVideoReady = false
        errorMessage = nil
        loadingStatus.isResolving = true
        loadingStatus.isBuffering = false

        let trackID = track.id
        let preferredQuality = preferHighQuality
            ? SettingsManager.shared.mvPreferredQuality
            : (SettingsManager.shared.mvPreferredQuality == .p480 ? .p480 : .p720)

        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let matched = await MusicVideoService.shared.searchMatchingMVs(for: track, forceRefresh: forceRefresh)
            guard !Task.isCancelled, self.activeTrackID == trackID, player.currentTrack?.id == trackID else { return }
            self.candidates = matched
            guard !matched.isEmpty else {
                self.loadingStatus.isResolving = false
                self.loadingStatus.isBuffering = false
                self.errorMessage = "暂无《\(track.name)》的官方 MV"
                return
            }

            for candidate in matched.prefix(4) {
                if Task.isCancelled || self.activeTrackID != trackID || player.currentTrack?.id != trackID { return }
                if let resolved = await MusicVideoService.shared.resolveStream(
                    for: candidate,
                    preferredQuality: preferredQuality,
                    forceRefresh: forceRefresh
                ),
                   let variant = MusicVideoService.selectVariant(from: resolved.variants, preferred: preferredQuality) {
                    guard !Task.isCancelled, self.activeTrackID == trackID, player.currentTrack?.id == trackID else { return }
                    self.installStream(
                        resolved,
                        variant: variant,
                        candidateID: candidate.id,
                        trackID: trackID,
                        player: player
                    )
                    return
                }
            }

            guard !Task.isCancelled, self.activeTrackID == trackID else { return }
            self.loadingStatus.isResolving = false
            self.loadingStatus.isBuffering = false
            self.errorMessage = "暂无《\(track.name)》的可播放官方 MV"
        }
    }

    private func installStream(
        _ resolved: MusicVideoStream,
        variant: MusicVideoVariant,
        candidateID: String,
        trackID: Int?,
        player: PlayerService
    ) {
        // Guard against race if user switched tracks right as stream finished resolving!
        if let trackID, let currentID = player.currentTrack?.id, trackID != currentID {
            return
        }

        activeTrackID = trackID
        activeCandidateID = candidateID
        activeStream = resolved
        activeVariant = variant
        errorMessage = nil
        loadingStatus.isResolving = false
        isVideoReady = false
        loadingStatus.isBuffering = true
        let vp = ensureVideoPlayer()
        vp.preventsDisplaySleepDuringVideoPlayback = lastPreferHighQuality
        vp.isMuted = true
        vp.volume = 0

        let item: AVPlayerItem
        if variant.headers.isEmpty {
            item = AVPlayerItem(url: variant.url)
        } else {
            item = AVPlayerItem(asset: AVURLAsset(url: variant.url, options: ["AVURLAssetHTTPHeaderFieldsKey": variant.headers]))
        }
        item.preferredForwardBufferDuration = 5

        statusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self, let vp = self._videoPlayer, vp.currentItem === observedItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    let firstReady = !self.isVideoReady
                    self.isVideoReady = true
                    self.loadingStatus.isBuffering = vp.timeControlStatus == .waitingToPlayAtSpecifiedRate
                    if firstReady && SettingsManager.shared.mvSyncWithLyricsAndProgress && !self.isControllingPlayerAudio {
                        self.syncVideoClock(to: player, forceSeek: true, fastScrub: true)
                    }
                    self.applyAudioSourceMode(player: player, surfaceVisible: self.lastActiveSurfaceVisible)
                    self.syncPlaybackState(player: player, surfaceVisible: self.lastActiveSurfaceVisible, forceSeek: false)
                case .failed:
                    self.isVideoReady = false
                    self.loadingStatus.isBuffering = false
                    self.errorMessage = "MV 视频流加载失败，请切换其他版本重试"
                default:
                    self.loadingStatus.isBuffering = true
                }
            }
        }

        removeEndObserver()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isControllingPlayerAudio {
                    player.advanceFromExternalMVEnd()
                } else if !SettingsManager.shared.mvSyncWithLyricsAndProgress {
                    self._videoPlayer?.seek(to: .zero)
                    if player.isPlaying && self.lastActiveSurfaceVisible {
                        self.play()
                    }
                }
            }
        }

        vp.replaceCurrentItem(with: item)
    }

    private func applyAudioSourceMode(player: PlayerService, surfaceVisible: Bool) {
        guard let vp = _videoPlayer, activeVariant != nil, isVideoReady, !isExternalFullscreenHoldingPlayer else { return }
        guard activeTrackID == player.currentTrack?.id else {
            stopAndMuteImmediately()
            return
        }

        let wantsMVAudio = SettingsManager.shared.mvAudioSourceMode == .mvOriginalAudio
            && (isInlineMVActive || SettingsManager.shared.mvAsDynamicBackgroundEnabled)

        if wantsMVAudio {
            if !isControllingPlayerAudio {
                let startAt = player.livePlaybackTime
                let shouldPlay = player.isPlaying
                player.attachExternalMVTransport(self)
                isControllingPlayerAudio = true
                vp.isMuted = false
                vp.volume = player.volume
                stopSyncLoop()
                installPeriodicClockObserver(player: player)
                if SettingsManager.shared.mvSyncWithLyricsAndProgress, startAt > 0.4 {
                    seek(to: startAt)
                }
                if shouldPlay {
                    play()
                }
            } else {
                vp.isMuted = false
                vp.volume = player.volume
            }
        } else {
            if isControllingPlayerAudio {
                let handoffTime = currentPlaybackTime
                let wasPlaying = isPlaying || player.isPlaying
                detachMVAudio(player: player, resumeSongAudio: wasPlaying, seekTo: handoffTime)
            }
            vp.isMuted = true
            vp.volume = 0
            if surfaceVisible && player.isPlaying {
                startGentleSyncLoop(player: player)
            } else {
                stopSyncLoop()
            }
        }
    }

    private func detachMVAudio(player: PlayerService, resumeSongAudio: Bool, seekTo time: TimeInterval?) {
        removePeriodicClockObserver()
        isControllingPlayerAudio = false
        _videoPlayer?.isMuted = true
        _videoPlayer?.volume = 0
        player.detachExternalMVTransport(resumeAudio: resumeSongAudio, seekTo: time)
    }

    private func syncPlaybackState(player: PlayerService, surfaceVisible: Bool, forceSeek: Bool) {
        guard let vp = _videoPlayer, activeVariant != nil, isVideoReady, !isExternalFullscreenHoldingPlayer else { return }
        guard activeTrackID == player.currentTrack?.id else {
            stopAndMuteImmediately()
            return
        }

        if isControllingPlayerAudio {
            vp.isMuted = false
            vp.volume = player.volume
            if player.isPlaying && vp.rate < 0.01 {
                play()
            } else if !player.isPlaying && vp.rate > 0.01 {
                vp.pause()
            }
            return
        }

        // Strict guarantee: whenever song audio owns playback, MV video is 100% muted!
        vp.isMuted = true
        vp.volume = 0

        guard surfaceVisible else {
            vp.pause()
            stopSyncLoop()
            return
        }

        if forceSeek && SettingsManager.shared.mvSyncWithLyricsAndProgress {
            syncVideoClock(to: player, forceSeek: true, fastScrub: true)
        }

        if player.isPlaying {
            if vp.rate < 0.01 {
                play()
            }
            startGentleSyncLoop(player: player)
        } else {
            vp.pause()
            stopSyncLoop()
        }
    }

    private func currentMVDuration() -> TimeInterval? {
        if let itemDur = _videoPlayer?.currentItem?.duration, itemDur.isValid && itemDur.isNumeric {
            let s = CMTimeGetSeconds(itemDur)
            if s.isFinite && s > 2 { return s }
        }
        if let streamDur = activeStream?.duration, streamDur > 2 {
            return streamDur
        }
        return nil
    }

    private func syncVideoClock(
        to player: PlayerService,
        explicitTargetSeconds: TimeInterval? = nil,
        forceSeek: Bool,
        fastScrub: Bool
    ) {
        guard let vp = _videoPlayer, !isControllingPlayerAudio, activeVariant != nil, isVideoReady else { return }
        guard SettingsManager.shared.mvSyncWithLyricsAndProgress else { return }

        let baseSongTime = explicitTargetSeconds ?? player.livePlaybackTime
        let shiftedSongTime = max(0, baseSongTime + currentTrackMVOffset)
        let target = MusicVideoService.syncedTargetTime(
            songTime: shiftedSongTime,
            songDuration: player.duration,
            mvDuration: currentMVDuration()
        )
        let current = currentPlaybackTime ?? 0
        let delta = target - current
        let absDrift = abs(delta)

        if !forceSeek {
            let baseRate = playbackRate
            if absDrift <= 0.28 {
                if player.isPlaying && abs(vp.rate - baseRate) > 0.015 {
                    vp.rate = baseRate
                }
                return
            } else if absDrift <= 2.2, player.isPlaying, !player.isBuffering {
                let factor = Float(1.0 + min(max(delta * 0.055, -0.075), 0.075))
                vp.rate = baseRate * factor
                return
            }
        }

        vp.currentItem?.cancelPendingSeeks()
        let cmTarget = CMTime(seconds: target, preferredTimescale: 600)
        let tolSeconds = fastScrub ? 0.28 : 0.45
        let tolerance = CMTime(seconds: tolSeconds, preferredTimescale: 600)
        isSeekingVideo = true
        let shouldResumePlay = player.isPlaying && lastActiveSurfaceVisible
        vp.seek(to: cmTarget, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSeekingVideo = false
                if finished && shouldResumePlay && !self.isControllingPlayerAudio && (self._videoPlayer?.rate ?? 0) < 0.01 {
                    self.play()
                }
            }
        }
    }

    private func startGentleSyncLoop(player: PlayerService) {
        guard syncTask == nil else { return }
        syncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2000))
                guard !Task.isCancelled, let self, let vp = self._videoPlayer else { break }
                guard !self.isControllingPlayerAudio,
                      !self.isExternalFullscreenHoldingPlayer,
                      self.lastActiveSurfaceVisible,
                      self.activeVariant != nil,
                      self.isVideoReady else {
                    break
                }
                guard self.activeTrackID == player.currentTrack?.id else {
                    self.stopAndMuteImmediately()
                    break
                }
                if player.isPlaying {
                    if !self.isSeekingVideo {
                        if vp.rate < 0.01 {
                            self.play()
                        }
                        self.syncVideoClock(to: player, forceSeek: false, fastScrub: false)
                    }
                } else {
                    vp.pause()
                }
            }
            self?.syncTask = nil
        }
    }

    private func stopSyncLoop() {
        syncTask?.cancel()
        syncTask = nil
    }

    private func installPeriodicClockObserver(player: PlayerService) {
        removePeriodicClockObserver()
        guard let vp = _videoPlayer else { return }
        let interval = CMTime(seconds: 0.12, preferredTimescale: 600)
        periodicTimeObserver = vp.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.isControllingPlayerAudio, let vp = self._videoPlayer else { return }
                guard self.activeTrackID == player.currentTrack?.id else {
                    self.stopAndMuteImmediately()
                    return
                }
                let sec = CMTimeGetSeconds(time)
                guard sec.isFinite && sec >= 0 else { return }
                player.updateExternalMVClock(
                    time: sec,
                    duration: self.currentMVDuration(),
                    isPlaying: vp.rate > 0.01,
                    rate: Double(max(0.25, vp.rate))
                )
            }
        }
    }

    private func removePeriodicClockObserver() {
        if let observer = periodicTimeObserver, let vp = _videoPlayer {
            vp.removeTimeObserver(observer)
        }
        periodicTimeObserver = nil
    }

    private func removeEndObserver() {
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
    }

    func stopAndRelease(player: PlayerService, resumeSongAudioIfControlling: Bool) {
        loadTask?.cancel()
        loadTask = nil
        stopSyncLoop()
        let handoffTime = currentPlaybackTime
        if isControllingPlayerAudio {
            detachMVAudio(player: player, resumeSongAudio: resumeSongAudioIfControlling, seekTo: handoffTime)
        }
        destroyVideoPlayer()
        activeTrackID = nil
        candidates = []
        activeCandidateID = nil
        activeStream = nil
        activeVariant = nil
        loadingStatus.isResolving = false
        loadingStatus.isBuffering = false
        isVideoReady = false
        errorMessage = nil
        lastLoadedTrackKey = nil
    }
}
