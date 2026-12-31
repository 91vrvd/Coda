import Combine
import Foundation

/// Legacy single-mode enum kept for backward compatibility with older tests & saved preferences.
enum PlatformRoamingMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "auto"
    case personalFM = "personalFM"
    case daily = "daily"
    case discovery = "discovery"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "智能漫游（推荐）"
        case .personalFM: return "私人 FM / 漫游电台"
        case .daily: return "每日推荐池"
        case .discovery: return "猜你喜欢 / 热门精选"
        }
    }

    var shortTitle: String {
        switch self {
        case .auto: return "智能"
        case .personalFM: return "私人FM"
        case .daily: return "日推"
        case .discovery: return "猜你喜欢"
        }
    }
}

/// Cross-Platform Aggregate Roaming Radio ("聚合漫游 2.0"):
/// - Inspired by `mytv-android/myMusic` (`AggregateFeedMixer`):
///   1. Multi-lane selection per signed-in platform (e.g. NetEase Heartbeat + Personal FM + Daily + Similar;
///      Qishui Personalized Preferences + Dynamic Scenes with real `played_media` taste history;
///      QQ Personal FM + Daily + Recommended + Similar; etc.).
///   2. Per-lane frequency weights (`1 = 普通`, `2 = 较多`, `3 = 更多`) with weighted round-robin interleaving.
///   3. Conservative `sameRecording` cross-platform deduplication preserving Live / Acoustic / Remix variants.
///   4. Cross-platform `UserTasteProfile` built from Liked Songs + ListeningLog completions + early skips +
///      novelty cooldown + dislikes, softly re-ranking each lane without destroying server personalization.
///   5. Concurrent per-lane streaming fetch with independent 12s timeout (first ready lane starts immediately!),
///      non-disruptive live tail replacement on mid-session config edits or 「换一批」, and automatic endless extension.
@MainActor
final class AggregateRoamingService: ObservableObject {
    static let shared = AggregateRoamingService()

    private static let laneTimeoutNanoseconds: UInt64 = 12_000_000_000
    private static let autoExtendRemainingThreshold = 4
    private static let weightEditDebounceNanoseconds: UInt64 = 450_000_000

    @Published private(set) var isLoading = false
    @Published private(set) var isAppending = false
    @Published private(set) var isActiveSession = false
    @Published private(set) var lastError: String?
    @Published private(set) var laneErrors: [String: String] = [:]
    @Published private(set) var activeProviders: [MusicProvider] = []
    @Published private(set) var totalTracksQueued = 0
    @Published private(set) var directory: [MusicProvider: [AggregateListeningMode]] = [:]
    @Published private(set) var isLoadingDirectory = false
    @Published private(set) var favoriteArtistCount = 0

    /// Active roaming session bookkeeping (mirrors myMusic `AggregateActiveFeed`).
    private var sessionID: UUID?
    private var sessionTrackIDs: Set<Int> = []
    private var playedTrackIDs: Set<Int> = []
    private var sessionKnownTracks: [Track] = []
    private var qishuiFeedStates: [String: QishuiFeedState] = [:]
    private var recentQishuiPlayed: [QishuiPlayedMedia] = []
    private var dislikedTrackIDs: Set<Int> = []
    private var dislikedArtists: Set<String> = []
    private var lastAutoExtendTrackID: Int?
    private var activeTask: Task<Void, Never>?
    private var weightDebounceTask: Task<Void, Never>?
    private var qishuiScenesLoadedForUserID: String?

    private init() {
        recentQishuiPlayed = QishuiPlayedMediaStore.shared.recent(limit: 25)
        rebuildDirectorySync()
    }

    // MARK: - Backward-Compatible Helper

    nonisolated static func interleaveAndDeduplicate(
        buckets: [[Track]],
        excludingIDs: Set<Int> = [],
        excludingSignatures: Set<String> = [],
        limit: Int = 60
    ) -> [Track] {
        let interleaved = AggregateFeedMixer.interleave(
            batches: buckets,
            known: [],
            excludingIDs: excludingIDs,
            weights: [],
            limit: limit * 2
        )
        guard !excludingSignatures.isEmpty else { return Array(interleaved.prefix(limit)) }
        var seen = excludingSignatures
        var out: [Track] = []
        for track in interleaved {
            let sig = normalizedSignature(for: track)
            if seen.insert(sig).inserted {
                out.append(track)
                if out.count >= limit { break }
            }
        }
        return out
    }

    nonisolated static func normalizedSignature(for track: Track) -> String {
        let name = track.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist = track.artistNames.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(name)|\(artist)"
    }

    // MARK: - Directory & Multi-Lane Selection

    /// Pure, side-effect-free directory snapshot safe to read from SwiftUI view bodies.
    private func buildDirectorySnapshot() -> [MusicProvider: [AggregateListeningMode]] {
        let providers = orderedAvailableProviders
        var next: [MusicProvider: [AggregateListeningMode]] = [:]
        for provider in providers {
            next[provider] = buildModes(for: provider, qishuiScenes: cachedQishuiScenes())
        }
        return next
    }

    /// Synchronous baseline directory (including cached Qishui scenes), always ready without waiting on network.
    func rebuildDirectorySync() {
        let next = buildDirectorySnapshot()
        if directory != next {
            directory = next
        }
    }

    /// Refreshes dynamic listening modes (such as Qishui scene music channels) asynchronously.
    func refreshDirectoryIfNeeded(force: Bool = false) async {
        rebuildDirectorySync()
        let providers = orderedAvailableProviders
        guard providers.contains(.qishui) else { return }
        let userID = AggregateMode.shared.userID(of: .qishui) ?? "guest"
        guard force || qishuiScenesLoadedForUserID != userID else { return }
        guard let qishuiFeed = MusicProvider.qishui.platform as? any PlatformQishuiFeed else { return }

        isLoadingDirectory = true
        defer { isLoadingDirectory = false }

        if let scenes = try? await MusicProviderContext.scope(.qishui, {
            try await qishuiFeed.listeningScenes()
        }), !scenes.isEmpty {
            qishuiScenesLoadedForUserID = userID
            QishuiSceneCache.save(scenes, userID: userID)
            var updated = directory
            updated[.qishui] = buildModes(for: .qishui, qishuiScenes: scenes)
            directory = updated
        }
    }

    private func cachedQishuiScenes() -> [QishuiListeningScene] {
        let userID = AggregateMode.shared.userID(of: .qishui) ?? "guest"
        return QishuiSceneCache.load(userID: userID)
    }

    private func buildModes(
        for provider: MusicProvider,
        qishuiScenes: [QishuiListeningScene]
    ) -> [AggregateListeningMode] {
        var modes: [AggregateListeningMode] = []
        switch provider {
        case .netease:
            if provider.supports(.intelligenceList) {
                modes.append(AggregateListeningMode(
                    id: "heartbeat",
                    provider: provider,
                    name: "心动模式",
                    subtitle: "基于你红心歌单精准延伸同口味曲目",
                    group: "个性推荐"
                ))
            }
            if provider.supports(.personalFM) {
                modes.append(AggregateListeningMode(
                    id: "fm:default",
                    provider: provider,
                    name: "私人漫游",
                    subtitle: "网易云个性化私人 FM 推荐流",
                    group: "个性推荐"
                ))
            }
            if provider.supports(.dailySongs) {
                modes.append(AggregateListeningMode(
                    id: "daily",
                    provider: provider,
                    name: "每日推荐",
                    subtitle: "根据近期听歌记录生成的今日专属推荐",
                    group: "个性推荐"
                ))
            }
            if provider.supports(.personalizedSuggestions) {
                modes.append(AggregateListeningMode(
                    id: "similar",
                    provider: provider,
                    name: "相似口味拓展",
                    subtitle: "从你的红心与完播常听歌曲向外精准发散",
                    group: "口味拓展"
                ))
            }

        case .qishui:
            for pref in QishuiListeningScene.preferences {
                let subtitle: String
                switch pref.mode {
                case "familiar": subtitle = "偏向你常听与收藏过的熟悉风格（回传真实播放记录）"
                case "fresh": subtitle = "基于你的听歌偏好挖掘全新宝藏曲目"
                default: subtitle = "实时回传最近播放记录，按你的真实口味推歌"
                }
                modes.append(AggregateListeningMode(
                    id: "qishui:\(pref.mode)",
                    provider: provider,
                    name: pref.title,
                    subtitle: subtitle,
                    group: "个性推荐",
                    qishuiScene: pref
                ))
            }
            var seenSceneIDs = Set<String>()
            for scene in qishuiScenes where scene.sceneID != nil {
                let key = "qishui:scene:\(scene.sceneID!)"
                guard seenSceneIDs.insert(key).inserted else { continue }
                modes.append(AggregateListeningMode(
                    id: key,
                    provider: provider,
                    name: scene.title,
                    subtitle: "汽水场景音乐频道",
                    group: "场景音乐",
                    qishuiScene: scene
                ))
            }

        default:
            if provider.supports(.personalFM) {
                modes.append(AggregateListeningMode(
                    id: "fm:default",
                    provider: provider,
                    name: provider == .qq ? "随心听 / 个性电台" : "私人 FM",
                    subtitle: "平台个性化电台推荐流",
                    group: "个性推荐"
                ))
            }
            if provider.supports(.dailySongs) {
                modes.append(AggregateListeningMode(
                    id: "daily",
                    provider: provider,
                    name: "每日推荐",
                    subtitle: "按账号听歌偏好生成的每日推荐",
                    group: "个性推荐"
                ))
            }
            modes.append(AggregateListeningMode(
                id: "recommended",
                provider: provider,
                name: "猜你喜欢",
                subtitle: "融合首页个性化推荐曲目",
                group: "个性推荐"
            ))
            if provider.supports(.personalizedSuggestions) {
                modes.append(AggregateListeningMode(
                    id: "similar",
                    provider: provider,
                    name: "相似口味拓展",
                    subtitle: "基于常听与红心种子曲目发散相似好歌",
                    group: "口味拓展"
                ))
            }
        }
        return modes
    }

    var orderedAvailableProviders: [MusicProvider] {
        let available = AggregateMode.shared.browsingProviders
        let availableSet = Set(available)
        var ordered = AggregateFeedMixer.preferredProviderOrder.filter(availableSet.contains)
        for p in available where !ordered.contains(p) { ordered.append(p) }
        return ordered
    }

    /// Effective multi-lane selection map (`provider.rawValue -> [modeID]`), migrating legacy settings if needed.
    /// Pure read: never mutates `@Published var directory` during SwiftUI view evaluation.
    var effectiveSelection: [String: [String]] {
        let resolvedDirectory = directory.isEmpty ? buildDirectorySnapshot() : directory
        let settings = SettingsManager.shared
        let stored = settings.aggregateRoamingSelections
        if !stored.isEmpty {
            return AggregateFeedMixer.cleanSelection(stored, providerOrder: orderedAvailableProviders)
        }
        if !settings.aggregateRoamingProviders.isEmpty || !settings.aggregateRoamingModes.isEmpty {
            let providers = settings.aggregateRoamingProviders.isEmpty
                ? orderedAvailableProviders.map(\.rawValue)
                : settings.aggregateRoamingProviders
            return AggregateFeedMixer.fromLegacySingleModes(
                providers: providers,
                legacyModes: settings.aggregateRoamingModes,
                directory: resolvedDirectory
            )
        }
        return AggregateFeedMixer.defaultSelection(directory: resolvedDirectory)
    }

    var activeLanes: [AggregateRoamingLane] {
        let resolvedDirectory = directory.isEmpty ? buildDirectorySnapshot() : directory
        return AggregateFeedMixer.lanes(
            selection: effectiveSelection,
            directory: resolvedDirectory,
            providerOrder: orderedAvailableProviders
        )
    }

    var effectiveWeights: [String: Int] {
        AggregateFeedMixer.cleanWeights(SettingsManager.shared.aggregateRoamingWeights, lanes: activeLanes)
    }

    var selectedProviders: [MusicProvider] {
        let sel = effectiveSelection
        return orderedAvailableProviders.filter { !(sel[$0.rawValue]?.isEmpty ?? true) }
    }

    var failedPlatformErrors: [String: String] {
        AggregateFeedMixer.failedSourceErrors(selection: effectiveSelection, laneErrors: laneErrors)
    }

    func selectedModeIDs(for provider: MusicProvider) -> [String] {
        effectiveSelection[provider.rawValue] ?? []
    }

    func isLaneSelected(provider: MusicProvider, modeID: String) -> Bool {
        selectedModeIDs(for: provider).contains(modeID)
    }

    func weight(for lane: AggregateRoamingLane) -> Int {
        AggregateLaneWeight.clamped(effectiveWeights[lane.key] ?? 1)
    }

    func toggleLane(provider: MusicProvider, modeID: String) {
        var next = effectiveSelection
        var current = next[provider.rawValue] ?? []
        if let idx = current.firstIndex(of: modeID) {
            current.remove(at: idx)
        } else {
            current.append(modeID)
        }
        if current.isEmpty {
            next.removeValue(forKey: provider.rawValue)
        } else {
            next[provider.rawValue] = current
        }
        commitSelection(next)
    }

    func disableProvider(_ provider: MusicProvider) {
        var next = effectiveSelection
        next.removeValue(forKey: provider.rawValue)
        commitSelection(next)
    }

    func setWeight(_ weight: Int, for lane: AggregateRoamingLane) {
        let clamped = AggregateLaneWeight.clamped(weight)
        var map = effectiveWeights
        guard map[lane.key] != clamped else { return }
        map[lane.key] = clamped
        SettingsManager.shared.aggregateRoamingWeights = map

        guard isActiveSession else { return }
        weightDebounceTask?.cancel()
        weightDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.weightEditDebounceNanoseconds)
            guard !Task.isCancelled, let self, self.isActiveSession else { return }
            await self.refreshTail(in: PlayerService.shared, silent: false)
        }
    }

    private func commitSelection(_ selection: [String: [String]]) {
        weightDebounceTask?.cancel()
        let cleaned = AggregateFeedMixer.cleanSelection(selection, providerOrder: orderedAvailableProviders)
        let lanes = AggregateFeedMixer.lanes(selection: cleaned, directory: directory, providerOrder: orderedAvailableProviders)
        let cleanedWeights = AggregateFeedMixer.cleanWeights(SettingsManager.shared.aggregateRoamingWeights, lanes: lanes)
        SettingsManager.shared.aggregateRoamingSelections = cleaned
        SettingsManager.shared.aggregateRoamingWeights = cleanedWeights
        laneErrors = [:]
        lastError = nil

        if cleaned.isEmpty {
            stopSession(keepQueue: true)
            return
        }
        if isActiveSession {
            Task { await refreshTail(in: PlayerService.shared, silent: false) }
        }
    }

    // Legacy single-mode convenience bridges (kept for Settings compatibility)
    func isProviderSelected(_ provider: MusicProvider) -> Bool {
        !selectedModeIDs(for: provider).isEmpty
    }

    func setProvider(_ provider: MusicProvider, selected: Bool) {
        if !selected {
            disableProvider(provider)
        } else if selectedModeIDs(for: provider).isEmpty {
            if directory.isEmpty { rebuildDirectorySync() }
            if let def = AggregateFeedMixer.defaultSelection(directory: [provider: directory[provider] ?? []])[provider.rawValue] {
                var next = effectiveSelection
                next[provider.rawValue] = def
                commitSelection(next)
            }
        }
    }

    func roamingMode(for provider: MusicProvider) -> PlatformRoamingMode {
        let raw = SettingsManager.shared.aggregateRoamingModes[provider.rawValue]
        return raw.flatMap(PlatformRoamingMode.init(rawValue:)) ?? .auto
    }

    func setRoamingMode(_ mode: PlatformRoamingMode, for provider: MusicProvider) {
        var map = SettingsManager.shared.aggregateRoamingModes
        map[provider.rawValue] = mode.rawValue
        SettingsManager.shared.aggregateRoamingModes = map
        let migrated = AggregateFeedMixer.fromLegacySingleModes(
            providers: [provider.rawValue],
            legacyModes: [provider.rawValue: mode.rawValue],
            directory: directory
        )
        if let lanes = migrated[provider.rawValue] {
            var next = effectiveSelection
            next[provider.rawValue] = lanes
            commitSelection(next)
        }
    }

    /// Rich human-readable summary of active platforms, modes & weights (inspired by myMusic `AggregateListenCard`).
    var activeSourcesSummary: String {
        let lanes = activeLanes
        if lanes.isEmpty {
            return orderedAvailableProviders.isEmpty ? "请先登录任意音乐平台" : "未启用推荐来源，点击右侧配置"
        }
        let weights = effectiveWeights
        let grouped = Dictionary(grouping: lanes, by: \.provider)
        return orderedAvailableProviders.compactMap { provider -> String? in
            guard let group = grouped[provider], !group.isEmpty else { return nil }
            let modes = directory[provider] ?? []
            let firstName = modes.first(where: { $0.id == group[0].modeID })?.name ?? group[0].modeID
            let extraCount = group.count > 1 ? " +\(group.count - 1)" : ""
            let w = AggregateLaneWeight.clamped(weights[group[0].key] ?? 1)
            let weightSuffix = (group.count == 1 && w > 1) ? "（\(AggregateLaneWeight(rawValue: w)?.label ?? "")）" : ""
            return "\(provider.shortName) · \(firstName)\(extraCount)\(weightSuffix)"
        }.joined(separator: " / ")
    }

    // MARK: - Playback Lifecycle & Streaming Startup

    func isActuallyPlayingRoamingQueue(in player: PlayerService) -> Bool {
        guard isActiveSession, let current = player.currentTrack else { return false }
        if sessionTrackIDs.contains(current.id) { return true }
        return player.queue.contains { sessionTrackIDs.contains($0.id) }
    }

    /// Starts a fresh Cross-Platform Aggregate Roaming session.
    /// Fetches all enabled lanes concurrently; when `keepCurrentTrack == true` and a song is
    /// already playing, replaces only the upcoming queue so playback never interrupts.
    func startRoaming(in player: PlayerService? = nil, keepCurrentTrack: Bool = false) async {
        let player = player ?? PlayerService.shared
        guard !isLoading else { return }
        await refreshDirectoryIfNeeded(force: false)

        let lanes = activeLanes
        guard !lanes.isEmpty else {
            lastError = orderedAvailableProviders.isEmpty
                ? "请先登录至少一个音乐平台后再开启聚合漫游"
                : "请先在配置中启用至少一个推荐来源"
            ToastCenter.shared.show(lastError!)
            return
        }

        activeTask?.cancel()
        weightDebounceTask?.cancel()
        isLoading = true
        isAppending = false
        lastError = nil
        laneErrors = [:]

        let taste = await buildCurrentTasteProfile()
        let weights = effectiveWeights
        let newSessionID = UUID()
        sessionID = newSessionID
        sessionTrackIDs = []
        playedTrackIDs = []
        sessionKnownTracks = []
        lastAutoExtendTrackID = nil
        qishuiFeedStates = [:]

        let keepingCurrent = keepCurrentTrack ? player.currentTrack : nil
        if let keepingCurrent {
            playedTrackIDs.insert(keepingCurrent.id)
        }

        let tasteBoost = SettingsManager.shared.aggregateRoamingTasteBoostEnabled
        let results = await fetchLanesConcurrently(
            lanes: lanes,
            taste: taste,
            tasteBoost: tasteBoost,
            excludingTracks: keepingCurrent.map { [$0] } ?? [],
            earlyStart: { [weak self] firstBatch in
                guard let self, self.sessionID == newSessionID, !firstBatch.isEmpty else { return }
                let seedTracks = Array(firstBatch.prefix(6))
                self.sessionTrackIDs.formUnion(seedTracks.map(\.id))
                self.sessionKnownTracks.append(contentsOf: seedTracks)
                self.activeProviders = Array(Set(lanes.map(\.provider)))
                self.totalTracksQueued = seedTracks.count
                self.isActiveSession = true
                if let current = keepingCurrent ?? (keepCurrentTrack ? player.currentTrack : nil) {
                    player.replaceUpcomingQueueForRoaming(keeping: current, upcoming: seedTracks)
                } else {
                    player.play(
                        tracks: seedTracks,
                        source: .daily,
                        context: .fm,
                        isRecommendation: true,
                        keepsRoamingSession: true
                    )
                }
                player.markAggregateRoamingSessionActive()
            }
        )

        defer { isLoading = false }
        guard sessionID == newSessionID else { return }

        var errors: [String: String] = [:]
        var orderedBatches: [[Track]] = []
        for lane in lanes {
            if let r = results[lane.key] {
                if let err = r.error, !err.isEmpty { errors[lane.key] = err }
                orderedBatches.append(r.tracks)
            } else {
                orderedBatches.append([])
            }
        }
        laneErrors = errors

        let weightList = AggregateFeedMixer.weightList(lanes: lanes, weights: weights)

        if !isActiveSession {
            // Early-start did not fire (all fast lanes empty or failed).
            let merged = AggregateFeedMixer.interleave(
                batches: orderedBatches,
                known: [],
                excludingIDs: taste.blockedTrackIDs,
                weights: weightList,
                limit: 60
            )
            guard !merged.isEmpty else {
                lastError = "暂时没有拉取到个性漫游曲目，请检查账号登录或重试"
                ToastCenter.shared.show("暂时没有获取到聚合漫游歌曲，请稍后重试")
                sessionID = nil
                return
            }
            sessionTrackIDs = Set(merged.map(\.id))
            sessionKnownTracks = merged
            activeProviders = Array(Set(lanes.map(\.provider)))
            totalTracksQueued = merged.count
            isActiveSession = true
            if let current = keepingCurrent ?? (keepCurrentTrack ? player.currentTrack : nil) {
                player.replaceUpcomingQueueForRoaming(keeping: current, upcoming: merged)
            } else {
                player.play(tracks: merged, source: .daily, context: .fm, isRecommendation: true, keepsRoamingSession: true)
            }
            player.markAggregateRoamingSessionActive()
        } else {
            // Merge all remaining tracks from every lane into the tail after the currently playing song.
            let currentID = player.currentTrack?.id
            if let currentID { playedTrackIDs.insert(currentID) }
            let removals = AggregateFeedMixer.tailRemovalIndices(
                queue: player.queue,
                currentIndex: player.currentIndex,
                replace: true,
                shuffled: player.shuffleEnabled,
                playedTrackIDs: playedTrackIDs,
                sessionTrackIDs: sessionTrackIDs
            )
            let removeIDs = Set(removals.map { player.queue[$0].id })
            let keptQueue = player.queue.enumerated().filter { !removals.contains($0.offset) }.map(\.element)
            let fresh = AggregateFeedMixer.interleave(
                batches: orderedBatches,
                known: keptQueue,
                excludingIDs: taste.blockedTrackIDs.union(Set(keptQueue.map(\.id))),
                weights: weightList,
                limit: 60
            )
            if !fresh.isEmpty {
                sessionTrackIDs.subtract(removeIDs)
                sessionTrackIDs.formUnion(fresh.map(\.id))
                sessionKnownTracks = keptQueue + fresh
                player.applyAggregateRoamingTail(removingIDs: removeIDs, appending: fresh)
                totalTracksQueued = sessionTrackIDs.count
            }
        }

        let summary = activeSourcesSummary
        let tasteHint = tasteBoost && taste.favoriteArtistCount > 0 ? " · 已融合 \(taste.favoriteArtistCount) 位偏好歌手口味" : ""
        ToastCenter.shared.show("已开启精准聚合漫游（\(totalTracksQueued) 首\(tasteHint)）")
        RunLog.info(.playback, "启动精准聚合漫游：\(summary)，载入 \(totalTracksQueued) 首，口味歌手 \(taste.favoriteArtistCount) 位")
    }

    /// Replaces only unplayed future roaming tracks with a fresh personalized batch (「换一批」 or live config edit).
    /// NEVER interrupts the currently playing song or manually queued tracks.
    func refreshTail(in player: PlayerService? = nil, silent: Bool = false) async {
        let player = player ?? PlayerService.shared
        guard isActiveSession, let activeSessionID = sessionID else {
            await startRoaming(in: player)
            return
        }
        guard !isLoading, !isAppending else { return }
        let lanes = activeLanes
        guard !lanes.isEmpty else { return }

        isAppending = true
        defer { isAppending = false }

        let taste = await buildCurrentTasteProfile()
        let tasteBoost = SettingsManager.shared.aggregateRoamingTasteBoostEnabled
        let weights = effectiveWeights

        let results = await fetchLanesConcurrently(
            lanes: lanes,
            taste: taste,
            tasteBoost: tasteBoost,
            excludingTracks: sessionKnownTracks,
            earlyStart: nil
        )
        guard sessionID == activeSessionID, isActiveSession else { return }

        var errors: [String: String] = [:]
        var orderedBatches: [[Track]] = []
        for lane in lanes {
            if let r = results[lane.key] {
                if let err = r.error, !err.isEmpty { errors[lane.key] = err }
                orderedBatches.append(r.tracks)
            } else {
                orderedBatches.append([])
            }
        }
        laneErrors = errors

        if let currentID = player.currentTrack?.id { playedTrackIDs.insert(currentID) }
        let removals = AggregateFeedMixer.tailRemovalIndices(
            queue: player.queue,
            currentIndex: player.currentIndex,
            replace: true,
            shuffled: player.shuffleEnabled,
            playedTrackIDs: playedTrackIDs,
            sessionTrackIDs: sessionTrackIDs
        )
        let removeIDs = Set(removals.map { player.queue[$0].id })
        let keptTracks = player.queue.enumerated().filter { !removals.contains($0.offset) }.map(\.element)
        let fresh = AggregateFeedMixer.interleave(
            batches: orderedBatches,
            known: keptTracks + sessionKnownTracks.suffix(40),
            excludingIDs: taste.blockedTrackIDs.union(Set(keptTracks.map(\.id))).union(playedTrackIDs),
            weights: AggregateFeedMixer.weightList(lanes: lanes, weights: weights),
            limit: 50
        )

        guard !fresh.isEmpty else {
            if !silent { ToastCenter.shared.show("新来源暂未返回更多新歌，保留当前队列") }
            return
        }

        sessionTrackIDs.subtract(removeIDs)
        sessionTrackIDs.formUnion(fresh.map(\.id))
        sessionKnownTracks.append(contentsOf: fresh)
        if sessionKnownTracks.count > 240 {
            sessionKnownTracks.removeFirst(sessionKnownTracks.count - 240)
        }
        activeProviders = Array(Set(lanes.map(\.provider)))
        player.applyAggregateRoamingTail(removingIDs: removeIDs, appending: fresh)
        totalTracksQueued = sessionTrackIDs.count
        if !silent {
            ToastCenter.shared.show("已更新后续 \(fresh.count) 首精准漫游推荐")
        }
    }

    /// Appends another batch of deduplicated personalized roaming tracks to the queue tail.
    func appendMore(to player: PlayerService? = nil, silent: Bool = false) async {
        let player = player ?? PlayerService.shared
        guard !isLoading, !isAppending else { return }
        let lanes = activeLanes
        guard !lanes.isEmpty else { return }

        isAppending = true
        defer { isAppending = false }

        let taste = await buildCurrentTasteProfile()
        let tasteBoost = SettingsManager.shared.aggregateRoamingTasteBoostEnabled
        let weights = effectiveWeights
        let activeSessionID = sessionID

        let results = await fetchLanesConcurrently(
            lanes: lanes,
            taste: taste,
            tasteBoost: tasteBoost,
            excludingTracks: player.queue + sessionKnownTracks,
            earlyStart: nil
        )
        guard sessionID == activeSessionID else { return }

        var errors: [String: String] = [:]
        var orderedBatches: [[Track]] = []
        for lane in lanes {
            if let r = results[lane.key] {
                if let err = r.error, !err.isEmpty { errors[lane.key] = err }
                orderedBatches.append(r.tracks)
            } else {
                orderedBatches.append([])
            }
        }
        laneErrors = errors

        let existingIDs = Set(player.queue.map(\.id)).union(playedTrackIDs).union(taste.blockedTrackIDs)
        let fresh = AggregateFeedMixer.interleave(
            batches: orderedBatches,
            known: player.queue + sessionKnownTracks.suffix(60),
            excludingIDs: existingIDs,
            weights: AggregateFeedMixer.weightList(lanes: lanes, weights: weights),
            limit: 40
        )

        guard !fresh.isEmpty else {
            if !silent { ToastCenter.shared.show("已加载全部可用漫游曲目") }
            return
        }

        sessionTrackIDs.formUnion(fresh.map(\.id))
        sessionKnownTracks.append(contentsOf: fresh)
        if sessionKnownTracks.count > 240 {
            sessionKnownTracks.removeFirst(sessionKnownTracks.count - 240)
        }
        player.applyAggregateRoamingTail(removingIDs: [], appending: fresh)
        totalTracksQueued = sessionTrackIDs.count
        if !silent {
            ToastCenter.shared.show("已为聚合漫游续播 \(fresh.count) 首新歌")
        }
    }

    func stopSession(keepQueue: Bool = true) {
        activeTask?.cancel()
        weightDebounceTask?.cancel()
        sessionID = nil
        isActiveSession = false
        isLoading = false
        isAppending = false
        if !keepQueue {
            sessionTrackIDs = []
            playedTrackIDs = []
            sessionKnownTracks = []
        }
    }

    // MARK: - Runtime Feedback & Automatic Endless Extension

    /// Called by `PlayerService` whenever a track finishes or is skipped.
    /// Captures real `QishuiPlayedMedia` durations and triggers automatic endless queue extension.
    func recordTrackTransition(
        finishedTrack: Track?,
        listenedSeconds: TimeInterval,
        userSkipped: Bool,
        in player: PlayerService
    ) {
        if let finishedTrack {
            // Always capture & persist real Qishui playback duration so Qishui's `played_media` taste vector stays warm.
            if let media = QishuiPlayedMedia(track: finishedTrack, position: listenedSeconds) {
                recentQishuiPlayed.removeAll { $0.id == media.id }
                recentQishuiPlayed.insert(media, at: 0)
                if recentQishuiPlayed.count > 25 { recentQishuiPlayed.removeLast() }
                QishuiPlayedMediaStore.shared.record(media)
            }
            if sessionTrackIDs.contains(finishedTrack.id) {
                playedTrackIDs.insert(finishedTrack.id)
                let dur = finishedTrack.duration
                if userSkipped && dur >= 45 && listenedSeconds < 12 {
                    // Quick skip in roaming penalizes the song from reappearing in this session.
                    dislikedTrackIDs.insert(finishedTrack.id)
                }
            }
        }

        guard isActiveSession else { return }

        // If user switched to a completely unrelated playlist/album outside our roaming session, stand down cleanly.
        if let current = player.currentTrack,
           !sessionTrackIDs.contains(current.id),
           player.queue.allSatisfy({ !sessionTrackIDs.contains($0.id) }) {
            stopSession(keepQueue: true)
            return
        }

        if let current = player.currentTrack, sessionTrackIDs.contains(current.id) {
            playedTrackIDs.insert(current.id)
        }

        // Auto-extend seamlessly when <= 4 tracks remain in the active roaming queue.
        let remaining = max(0, player.queue.count - 1 - player.currentIndex)
        guard remaining <= Self.autoExtendRemainingThreshold,
              !isLoading, !isAppending,
              let currentID = player.currentTrack?.id,
              lastAutoExtendTrackID != currentID else { return }
        lastAutoExtendTrackID = currentID
        Task { @MainActor [weak self] in
            await self?.appendMore(to: player, silent: true)
        }
    }

    /// Marks a song as disliked during roaming: reports back to origin platform (when supported)
    /// and down-ranks that track & artist locally for subsequent batches.
    func dislikeTrack(_ track: Track) {
        dislikedTrackIDs.insert(track.id)
        for token in AggregateTrackMatcher.normalizedArtistSet(from: track) {
            dislikedArtists.insert(token)
        }
        if track.provider.supports(.fmFeedback) {
            Task {
                await MusicProviderContext.scope(track.provider) {
                    try? await MusicLibrary.fmTrash(id: track.id)
                }
            }
        }
    }

    // MARK: - Cross-Platform Taste Profile Construction

    private func buildCurrentTasteProfile() async -> UserTasteProfile {
        await LocalPlaybackHistory.shared.load()
        await ListeningLog.shared.load()

        // 1. Cross-platform Liked Songs from MergedCollectionStore, Qishui archive & AccountStore.
        var likedTracks: [Track] = MergedCollectionStore.shared.tracks
        if likedTracks.isEmpty {
            likedTracks = LocalPlaybackHistory.shared.tracks.filter { AggregateMode.shared.isLiked($0.id) }
        }
        if let qishuiLiked = ListeningHistoryImporter.shared.archives.first(where: { $0.id == "qishui" })?.topSongs.map(\.track),
           !qishuiLiked.isEmpty {
            let existingIDs = Set(likedTracks.map(\.id))
            likedTracks.append(contentsOf: qishuiLiked.filter { !existingIDs.contains($0.id) })
        }

        // 2. Real ListeningLog events (local + imported platform recent plays) + imported Top 100 archives.
        let logTracks = ListeningLog.shared.tracks
        var samples: [UserTasteProfile.ListeningSample] = ListeningLog.shared.events.suffix(600).compactMap { event in
            guard let track = logTracks[event.trackID] else { return nil }
            return UserTasteProfile.ListeningSample(
                track: track,
                listenedSeconds: event.seconds,
                duration: event.duration,
                playedAt: event.startedAt
            )
        }
        samples.append(contentsOf: ListeningHistoryImporter.shared.tasteBoostSamples())

        // Always merge persistent `QishuiPlayedMediaStore` entries so Qishui taste stays fresh across launches.
        let persistedQishui = QishuiPlayedMediaStore.shared.recent(limit: 25)
        for media in persistedQishui {
            if !recentQishuiPlayed.contains(where: { $0.id == media.id }) {
                recentQishuiPlayed.append(media)
            }
        }
        if recentQishuiPlayed.count > 25 {
            recentQishuiPlayed = Array(recentQishuiPlayed.prefix(25))
        }
        // Also seed from recent ListeningLog entries if still empty!
        if recentQishuiPlayed.isEmpty {
            for sample in samples.reversed() where sample.track.provider == .qishui {
                if let media = QishuiPlayedMedia(track: sample.track, position: sample.listenedSeconds) {
                    if !recentQishuiPlayed.contains(where: { $0.id == media.id }) {
                        recentQishuiPlayed.append(media)
                        QishuiPlayedMediaStore.shared.record(media)
                    }
                    if recentQishuiPlayed.count >= 20 { break }
                }
            }
        }

        let recentTracks = LocalPlaybackHistory.shared.tracks
        let profile = UserTasteProfile.build(
            likedTracks: likedTracks,
            listeningSamples: samples,
            recentTracks: recentTracks,
            dislikedTrackIDs: dislikedTrackIDs,
            dislikedArtists: dislikedArtists
        )
        favoriteArtistCount = profile.favoriteArtistCount
        return profile
    }

    // MARK: - Concurrent Per-Lane Fetching with 12s Independent Timeout

    private struct LaneFetchResult: Sendable {
        let lane: AggregateRoamingLane
        let tracks: [Track]
        let error: String?
    }

    private func fetchLanesConcurrently(
        lanes: [AggregateRoamingLane],
        taste: UserTasteProfile,
        tasteBoost: Bool,
        excludingTracks: [Track],
        earlyStart: (@MainActor ([Track]) -> Void)?
    ) async -> [String: LaneFetchResult] {
        var results: [String: LaneFetchResult] = [:]
        var didEarlyStart = false

        await withTaskGroup(of: LaneFetchResult.self) { group in
            for lane in lanes {
                group.addTask { [weak self] in
                    guard let self else {
                        return LaneFetchResult(lane: lane, tracks: [], error: nil)
                    }
                    return await self.fetchSingleLaneWithTimeout(
                        lane: lane,
                        taste: taste,
                        tasteBoost: tasteBoost,
                        excludingTracks: excludingTracks
                    )
                }
            }

            for await result in group {
                results[result.lane.key] = result
                if !didEarlyStart, let earlyStart, !result.tracks.isEmpty {
                    didEarlyStart = true
                    earlyStart(result.tracks)
                }
            }
        }
        return results
    }

    private func fetchSingleLaneWithTimeout(
        lane: AggregateRoamingLane,
        taste: UserTasteProfile,
        tasteBoost: Bool,
        excludingTracks: [Track]
    ) async -> LaneFetchResult {
        enum RaceOutcome: Sendable {
            case fetched([Track], String?)
            case timedOut
        }

        let outcome: RaceOutcome = await withTaskGroup(of: RaceOutcome.self) { group in
            group.addTask { @MainActor in
                do {
                    let raw = try await self.fetchLaneTracks(lane: lane, taste: taste, excludingTracks: excludingTracks)
                    let ranked = taste.rankLaneBatch(raw, tasteBoostEnabled: tasteBoost)
                    if ranked.isEmpty {
                        return .fetched([], "暂时没有推荐歌曲")
                    }
                    return .fetched(ranked, nil)
                } catch is CancellationError {
                    return .fetched([], nil)
                } catch {
                    return .fetched([], error.localizedDescription)
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: Self.laneTimeoutNanoseconds)
                return .timedOut
            }
            let first = await group.next() ?? .timedOut
            group.cancelAll()
            return first
        }

        switch outcome {
        case .fetched(let tracks, let err):
            return LaneFetchResult(lane: lane, tracks: tracks, error: err)
        case .timedOut:
            return LaneFetchResult(lane: lane, tracks: [], error: "请求超时")
        }
    }

    // MARK: - Resilient Lane Fallback Helper (Unit-Testable)

    enum Fallback {
        /// Runs each candidate recommendation step in order, ignoring individual
        /// failures or empty results, and returns the first non-empty batch.
        @MainActor
        static func firstNonEmpty(_ steps: [@MainActor () async -> [Track]]) async -> [Track] {
            for step in steps {
                if Task.isCancelled { return [] }
                let tracks = await step()
                if !tracks.isEmpty { return tracks }
            }
            return []
        }
    }

    private func fetchLaneTracks(
        lane: AggregateRoamingLane,
        taste: UserTasteProfile,
        excludingTracks: [Track]
    ) async throws -> [Track] {
        let provider = lane.provider
        let modeID = lane.modeID
        let home = AggregateHomeModel.shared.home(of: provider)

        // 1. Qishui personalized feed carrying real `played_media` playback durations!
        if provider == .qishui, modeID.hasPrefix("qishui:") {
            guard let qishuiFeed = MusicProvider.qishui.platform as? any PlatformQishuiFeed else {
                throw MusicProviderError.unsupported
            }
            let modeEntry = directory[.qishui]?.first(where: { $0.id == modeID })
            let scene: QishuiListeningScene
            if let explicit = modeEntry?.qishuiScene {
                scene = explicit
            } else {
                let rawMode = String(modeID.dropFirst("qishui:".count))
                scene = QishuiListeningScene.preferences.first(where: { $0.mode == rawMode })
                    ?? .defaultRecommendation
            }
            let existingState = qishuiFeedStates[modeID]
                ?? QishuiFeedState(kind: .scene(scene), startedAt: Int64(Date().timeIntervalSince1970))
            let excludedIDs = Set(excludingTracks.compactMap { track -> String? in
                guard let song = track.platformSong, song.source == .qishui else { return nil }
                return song.qishui?.trackID ?? song.platformHandle
            })
            let page = try await MusicProviderContext.scope(.qishui) {
                try await qishuiFeed.continueQishuiFeed(
                    existingState,
                    excluding: excludedIDs,
                    played: recentQishuiPlayed
                )
            }
            qishuiFeedStates[modeID] = page.state
            return try PlatformCatalogStore.shared.tracks(page.songs)
        }

        // Shared resilient candidate loaders (each isolates its own error so a
        // flaky QQ / Kugou endpoint never zeroes out the entire roaming lane).
        let fetchRecommended: @MainActor () async -> [Track] = {
            guard provider.supports(.recommendedSongs) else { return [] }
            return (try? await MusicProviderContext.scope(provider) {
                try await MusicLibrary.capability((any PlatformRecommendedSongs).self).recommendedSongs()
            }) ?? []
        }

        let fetchPersonalFM: @MainActor () async -> [Track] = {
            guard provider.supports(.personalFM) else { return [] }
            return (try? await MusicProviderContext.scope(provider) {
                try await MusicLibrary.capability((any PlatformPersonalFM).self).personalFM()
            }) ?? []
        }

        let fetchDaily: @MainActor () async -> [Track] = {
            guard provider.supports(.dailySongs) else { return [] }
            if let home, !home.daily.isEmpty { return home.daily }
            return (try? await MusicProviderContext.scope(provider) {
                try await MusicLibrary.dailyRecommendSongs()
            }) ?? []
        }

        let fetchSimilar: @MainActor () async -> [Track] = { [weak self] in
            guard let self, provider.supports(.personalizedSuggestions) else { return [] }
            let seeds = self.pickMultipleSeedSongIDs(for: provider, taste: taste, limit: 3)
            var gathered: [Track] = []
            for seedID in seeds {
                if let batch = try? await MusicProviderContext.scope(provider, {
                    try await MusicLibrary.similarSongs(id: seedID, limit: 15)
                }), !batch.isEmpty {
                    gathered.append(contentsOf: batch)
                }
            }
            return gathered
        }

        let fetchHomeSongs: @MainActor () async -> [Track] = {
            var collected: [Track] = []
            if let home {
                for slot in home.songSlots {
                    if case .songs(let tracks) = home.discovery.contents[slot] {
                        collected.append(contentsOf: tracks.prefix(20))
                    }
                }
            }
            if collected.isEmpty,
               let feed = try? await MusicProviderContext.scope(provider, {
                   try await MusicLibrary.homeDiscovery(refresh: false)
               }) {
                for (_, value) in feed {
                    if case .songs(let tracks) = value {
                        collected.append(contentsOf: tracks.prefix(20))
                    }
                }
            }
            return collected
        }

        let fetchHomePlaylistTracks: @MainActor () async -> [Track] = {
            var playlists: [PlaylistSummary] = []
            if let home {
                for (_, value) in home.discovery.contents {
                    if case .playlists(let list) = value { playlists.append(contentsOf: list) }
                }
            }
            if playlists.isEmpty,
               let feed = try? await MusicProviderContext.scope(provider, {
                   try await MusicLibrary.homeDiscovery(refresh: false)
               }) {
                for (_, value) in feed {
                    if case .playlists(let list) = value { playlists.append(contentsOf: list) }
                }
            }
            var gathered: [Track] = []
            for playlist in playlists.shuffled().prefix(2) {
                if let detail = try? await MusicProviderContext.scope(provider, {
                    try await MusicLibrary.playlistDetail(id: playlist.id)
                }), !detail.playlist.tracks.isEmpty {
                    gathered.append(contentsOf: detail.playlist.tracks.shuffled().prefix(20))
                }
            }
            return gathered
        }

        let fetchLikedShuffle: @MainActor () async -> [Track] = {
            guard let liked = AggregateMode.shared.likedPlaylist(of: provider) else { return [] }
            guard let detail = try? await MusicProviderContext.scope(provider, {
                try await MusicLibrary.playlistDetail(id: liked.id)
            }) else { return [] }
            return Array(detail.playlist.tracks.shuffled().prefix(25))
        }

        // 2. NetEase Heartbeat mode (`intelligenceList`) seeded from real Liked Songs.
        if modeID == "heartbeat", provider.supports(.intelligenceList) {
            let likedPlaylists = AggregateMode.shared.playlists(of: provider)
            let likedPlaylistID = likedPlaylists.first(where: \.isLikedSongsList)?.id
                ?? (provider == AccountStore.shared.provider ? AccountStore.shared.likedSongsPlaylist?.id : nil)
            let likedIDs = AggregateMode.shared.likedIDs(of: provider)
            let fetchHeartbeat: @MainActor () async -> [Track] = { [weak self] in
                guard let self, let playlistID = likedPlaylistID,
                      let seedID = self.pickSeedSongID(for: provider, likedIDs: likedIDs, taste: taste) else {
                    return []
                }
                return (try? await MusicProviderContext.scope(provider) {
                    try await MusicLibrary.intelligenceList(songID: seedID, playlistID: playlistID)
                }) ?? []
            }
            return await Fallback.firstNonEmpty([
                fetchHeartbeat, fetchPersonalFM, fetchDaily, fetchRecommended,
                fetchHomeSongs, fetchHomePlaylistTracks, fetchLikedShuffle
            ])
        }

        switch modeID {
        case "similar":
            return await Fallback.firstNonEmpty([
                fetchSimilar, fetchPersonalFM, fetchRecommended, fetchDaily,
                fetchHomeSongs, fetchHomePlaylistTracks, fetchLikedShuffle
            ])
        case "fm:default":
            return await Fallback.firstNonEmpty([
                fetchPersonalFM, fetchRecommended, fetchDaily,
                fetchHomeSongs, fetchHomePlaylistTracks, fetchSimilar, fetchLikedShuffle
            ])
        case "daily":
            return await Fallback.firstNonEmpty([
                fetchDaily, fetchPersonalFM, fetchRecommended,
                fetchHomeSongs, fetchHomePlaylistTracks, fetchSimilar, fetchLikedShuffle
            ])
        default: // "recommended" (including QQ 猜你喜欢) and any other channel
            return await Fallback.firstNonEmpty([
                fetchRecommended, fetchPersonalFM, fetchDaily,
                fetchHomeSongs, fetchHomePlaylistTracks, fetchSimilar, fetchLikedShuffle
            ])
        }
    }

    /// Fetches personal recommendations strictly within a SINGLE music platform (e.g. NetEase
    /// Personal FM/Daily, Kugou Daily/Recommended, QQ Personal FM/Daily, Qishui Personalized Feed)
    /// without mixing in tracks from any other provider.
    func fetchSinglePlatformPersonalRoaming(
        provider: MusicProvider,
        seedTrack: Track?,
        excludingIDs: Set<Int>,
        limit: Int = 20
    ) async -> (tracks: [Track], label: String) {
        var collected: [Track] = []
        var seen = excludingIDs
        var sourceLabel = "私人推荐"

        func appendUnique(_ incoming: [Track]) {
            for track in incoming {
                guard track.provider == provider else { continue }
                if seen.insert(track.id).inserted {
                    collected.append(track)
                    if collected.count >= limit { break }
                }
            }
        }

        if provider == .qishui,
           let qishuiFeed = MusicProvider.qishui.platform as? any PlatformQishuiFeed {
            let stateKey = "single:qishui"
            let existingState = qishuiFeedStates[stateKey]
                ?? QishuiFeedState(kind: .scene(.defaultRecommendation), startedAt: Int64(Date().timeIntervalSince1970))
            if let page = try? await MusicProviderContext.scope(.qishui, {
                try await qishuiFeed.continueQishuiFeed(
                    existingState,
                    excluding: [],
                    played: recentQishuiPlayed
                )
            }), let tracks = try? PlatformCatalogStore.shared.tracks(page.songs) {
                qishuiFeedStates[stateKey] = page.state
                appendUnique(tracks)
                sourceLabel = "汽水私人推荐"
            }
            return (Array(collected.prefix(limit)), sourceLabel)
        }

        // 1. Personal FM (preferred endless personal radio for NetEase / QQ / Kugou / etc.)
        if provider.supports(.personalFM) {
            for _ in 0..<2 {
                if collected.count >= limit { break }
                if let batch = try? await MusicProviderContext.scope(provider, {
                    try await MusicLibrary.capability((any PlatformPersonalFM).self).personalFM()
                }), !batch.isEmpty {
                    appendUnique(batch)
                    sourceLabel = "私人 FM"
                } else {
                    break
                }
            }
        }

        // 2. Daily personalized songs
        if collected.count < limit, provider.supports(.dailySongs) {
            if let daily = try? await MusicProviderContext.scope(provider, {
                try await MusicLibrary.dailyRecommendSongs()
            }), !daily.isEmpty {
                let before = collected.count
                appendUnique(daily)
                if before == 0 && !collected.isEmpty { sourceLabel = "每日私人推荐" }
            }
        }

        // 3. Recommended songs
        if collected.count < limit, provider.supports(.recommendedSongs) {
            if let rec = try? await MusicProviderContext.scope(provider, {
                try await MusicLibrary.capability((any PlatformRecommendedSongs).self).recommendedSongs()
            }), !rec.isEmpty {
                let before = collected.count
                appendUnique(rec)
                if before == 0 && !collected.isEmpty { sourceLabel = "个性推荐" }
            }
        }

        // 4. Similar songs seeded by the current track on the same platform
        if collected.count < limit,
           provider.supports(.personalizedSuggestions),
           let seedTrack, seedTrack.provider == provider, seedTrack.id > 0 {
            if let sim = try? await MusicProviderContext.scope(provider, {
                try await MusicLibrary.similarSongs(id: seedTrack.id, limit: 15)
            }), !sim.isEmpty {
                let before = collected.count
                appendUnique(sim)
                if before == 0 && !collected.isEmpty { sourceLabel = "相似推荐" }
            }
        }

        return (Array(collected.prefix(limit)), sourceLabel)
    }

    private func pickSeedSongID(for provider: MusicProvider, likedIDs: Set<Int>, taste: UserTasteProfile) -> Int? {
        // Prefer a liked song the user hasn't heard in the last 4 hours for fresher Heartbeat seeds.
        let freshLiked = likedIDs.filter { !taste.recentlyPlayedTrackIDs.contains($0) && !taste.blockedTrackIDs.contains($0) }
        if let pick = freshLiked.randomElement() { return pick }
        // Also draw from imported platform Top 100 favorites on this provider!
        let importedTop = ListeningHistoryImporter.shared.allTopSongs
            .map(\.track)
            .filter { $0.provider == provider && !taste.blockedTrackIDs.contains($0.id) }
        if let pick = importedTop.prefix(30).randomElement()?.id { return pick }
        return likedIDs.randomElement()
    }

    private func pickMultipleSeedSongIDs(for provider: MusicProvider, taste: UserTasteProfile, limit: Int) -> [Int] {
        var candidates: [Int] = []
        var seen = Set<Int>()

        // 1. Imported platform Top 100 all-time favorites on this provider (highest historical taste signal!).
        let importedTopOnProvider = ListeningHistoryImporter.shared.allTopSongs
            .map(\.track)
            .filter { $0.provider == provider && !taste.blockedTrackIDs.contains($0.id) }
        for track in importedTopOnProvider.prefix(10) where seen.insert(track.id).inserted {
            candidates.append(track.id)
        }

        // 2. High-completion tracks from ListeningLog (local + imported recent plays) on this provider.
        let logTracks = ListeningLog.shared.tracks
        let completedOnProvider = ListeningLog.shared.events.reversed()
            .filter { $0.countsAsPlay }
            .compactMap { logTracks[$0.trackID] }
            .filter { $0.provider == provider && !taste.blockedTrackIDs.contains($0.id) }
        for track in completedOnProvider.prefix(12) where seen.insert(track.id).inserted {
            candidates.append(track.id)
        }

        // Add liked IDs from this provider.
        let liked = AggregateMode.shared.likedIDs(of: provider)
            .filter { !taste.blockedTrackIDs.contains($0) }
        for id in Array(liked).shuffled().prefix(8) where seen.insert(id).inserted {
            candidates.append(id)
        }

        // Fall back to recent playback history on this provider.
        for track in LocalPlaybackHistory.shared.tracks where track.provider == provider {
            if seen.insert(track.id).inserted {
                candidates.append(track.id)
            }
            if candidates.count >= limit * 3 { break }
        }

        return Array(candidates.shuffled().prefix(limit))
    }
}
