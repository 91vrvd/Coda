import Foundation

/// Why a track cannot play, in words the listener can act on.
struct PlaybackFailure: Equatable, Sendable {
    /// The track's own platform, named in front of its answer.
    var platform: String?
    /// What the track's own platform answered.
    var official: String?
    /// Why nothing was asked, or what happened when no source answered.
    var reason: String?
    var sources: [AudioSourceResolver.Failure] = []

    /// The song and each thing that was tried, one per line.
    func message(for track: Track) -> String {
        ([String(localized: "《\(track.name)》无法播放")] + lines).joined(separator: "\n")
    }

    var lines: [String] {
        var lines: [String] = []
        if let official { lines.append(platform.map { Self.line($0, official) } ?? official) }
        if let reason { lines.append(reason) }
        if let custom = sources.first(where: { $0.source.isImported }) {
            lines.append(Self.line(custom.source.displayName, custom.reason))
        }
        // Platforms that failed the same way share a line.
        var grouped: [(reason: String, names: [String])] = []
        for failure in sources where !failure.source.isImported {
            if let index = grouped.firstIndex(where: { $0.reason == failure.reason }) {
                grouped[index].names.append(failure.source.displayName)
            } else {
                grouped.append((failure.reason, [failure.source.displayName]))
            }
        }
        lines += grouped.map { Self.line($0.names.joined(separator: "、"), $0.reason) }
        return lines
    }

    private static func line(_ name: String, _ reason: String) -> String {
        // Platform errors often open with the platform's own name.
        reason.hasPrefix(name) ? reason : "\(name)：\(reason)"
    }

    static func describe(_ error: Error) -> String {
        let error = ConnectivityFailure.unwrapped(error)
        if error is CancellationError { return String(localized: "请求被取消") }
        let value = error as NSError
        guard value.domain == NSURLErrorDomain else { return error.localizedDescription }
        switch value.code {
        case NSURLErrorTimedOut: return String(localized: "连接超时")
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
            return String(localized: "没有网络连接")
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return String(localized: "找不到服务器（域名解析失败）")
        case NSURLErrorCannotConnectToHost: return String(localized: "无法连接服务器")
        case NSURLErrorNetworkConnectionLost: return String(localized: "网络连接中断")
        case NSURLErrorCancelled: return String(localized: "请求被取消")
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid:
            return String(localized: "服务器证书无效")
        case NSURLErrorBadServerResponse: return String(localized: "服务器响应异常")
        default: return value.localizedDescription
        }
    }
}

/// NetEase answers a refused song with a code and the song's fee type.
enum NeteaseRefusal {
    static func describe(code: Int?, fee: Int) -> String {
        switch fee {
        case 1: return String(localized: "VIP 专属，当前账号没有播放权限")
        case 4: return String(localized: "付费专辑，需要购买")
        default: break
        }
        switch code {
        case 404, -110, -105: return String(localized: "无版权或已下架")
        case 301: return String(localized: "需要登录")
        case let code? where code != 200: return String(localized: "播放请求被拒绝（\(code)）")
        default: return String(localized: "没有返回播放地址")
        }
    }
}

/// The one way every platform's track turns into something playable, on both
/// iOS and macOS. `PlaybackSourceMode` decides who is asked: the enabled
/// platforms, the track's own among them (official), the enabled custom
/// sources (third-party), or all of them in one race (automatic), each asked
/// for the expected tier. The platform's preview comes last. Every source
/// that fails leaves a reason.
@MainActor
enum PlaybackSourceResolver {
    struct Official {
        var data: SongURLData?
        var error: Error?

        var isConnectivityFailure: Bool { error.map(ConnectivityFailure.matches) ?? false }
    }

    struct Resolution {
        var url: URL?
        /// The platform's answer, when its stream is the one to play.
        var data: SongURLData?
        var external: ResolvedAudioSource?
        var attemptedSources: Set<AudioSourceID> = []
        var failure: PlaybackFailure
        /// The platform's answer, when it was asked: callers that resolve
        /// again reuse it instead of asking twice.
        var official: Official?

        var isTrial: Bool { external == nil && data?.freeTrialInfo != nil }
    }

    /// The failure shown when no source gave an address.
    static let noSourceFailure = PlaybackFailure(reason: String(localized: "没有可用的音源"))

    /// Once every platform has answered and the best falls short of the
    /// expected tier, how long the custom sources still have to beat it,
    /// rather than the rest of the race's window.
    static let catchUp: TimeInterval = 2.5
    /// Generous catch-up & window when the listener wants lossless / Hi-Res / Master
    /// and prefers highest quality over fast low-bitrate official streams (#29).
    static let highQualityCatchUp: TimeInterval = 6.5
    static let highQualityWindow: TimeInterval = 9.0

    nonisolated static func effectiveRaceTimings(
        goal: QualityRace.Goal,
        preferHighestQuality: Bool,
        hasCustomSources: Bool
    ) -> (window: TimeInterval, catchUp: TimeInterval) {
        let wantsLosslessOrAbove = DownloadSourceSearch.rank(goal.wanted) >= DownloadSourceSearch.rank(.lossless)
        if preferHighestQuality && hasCustomSources && wantsLosslessOrAbove && !goal.spatial {
            return (window: highQualityWindow, catchUp: highQualityCatchUp)
        }
        return (window: goal.spatial ? QualityRace.spatialWindow : QualityRace.window, catchUp: catchUp)
    }

    /// Asks the track's own platform.
    static func official(_ track: Track) async -> Official {
        let settings = SettingsManager.shared
        let preferSpatial = settings.preferSpatialAudio
        let quality = settings.preferredPlaybackQuality
        let alwaysHighest = settings.alwaysHighestAudioQuality
        let trackID = track.id
        do {
            // Query the spatial mix and the expected tier concurrently so songs
            // without spatial audio don't pay two sequential network round-trips.
            if preferSpatial, quality != .sky {
                async let spatialTask = try? MusicLibrary.preferredSongURL(
                    id: trackID, quality: .sky, alwaysHighest: false)
                async let preferredTask = MusicLibrary.preferredSongURL(
                    id: trackID, quality: quality, alwaysHighest: alwaysHighest)
                if let spatial = await spatialTask,
                   spatial.resolvedAudioQuality == .sky, spatial.freeTrialInfo == nil, spatial.url?.isEmpty == false {
                    return Official(data: spatial)
                }
                return Official(data: try await preferredTask)
            }
            return Official(data: try await MusicLibrary.preferredSongURL(
                id: trackID, quality: quality, alwaysHighest: alwaysHighest))
        } catch {
            return Official(error: error)
        }
    }

    /// - Parameter official: the platform's answer when the caller already has
    ///   it; pass a failed one to go straight to the other sources.
    ///
    /// Official mode asks every enabled platform at once, the track's own
    /// among them; automatic mode adds the custom sources to the same race;
    /// third-party mode asks only the custom sources. The first answer
    /// serving the expected tier plays (`QualityRace`).
    static func resolve(_ track: Track, official known: Official? = nil,
                        excluding excluded: Set<AudioSourceID> = [],
                        purpose: AudioSourceResolver.Purpose = .playback) async -> Resolution {
        let goal = QualityRace.Goal.current
        let wanted = goal.wanted
        let mode = SettingsManager.shared.playbackSourceMode
        // Honor a remembered manual high-quality source choice for this track in `.auto` mode (#29).
        if mode == .auto, known == nil, excluded.isEmpty,
           SettingsManager.shared.preferHighestQualityOverSpeed,
           let saved = TrackSourcePreferenceStore.shared.preference(for: track) {
            if let remembered = await resolveRememberedPreference(saved, for: track, wanted: wanted) {
                PlaybackDiagnostics.note("resolve hit remembered preference for \(track.id)")
                return remembered
            }
        }
        let start = Date()
        PlaybackDiagnostics.note("resolve start \(PlaybackDiagnostics.name(track)) mode=\(mode.rawValue) wanted=\(wanted.rawValue)"
            + "\(goal.strict ? " strict" : "")\(goal.spatial ? " spatial" : "") "
            + "excluded=\(excluded.map(\.rawValue).sorted()) known=\(known.map { $0.error == nil ? "ok" : "failed" } ?? "none") "
            + "purpose=\(purpose == .playback ? "playback" : "prefetch")")
        var resolution: Resolution
        switch mode {
        case .custom:
            // An encrypted file arrives decrypted (`AudioSourceResolver`).
            resolution = await resolveCustom(track, excluding: excluded, wanted: wanted)
        case .official:
            resolution = await resolveRace(track, official: known, excluding: excluded.union([.custom]),
                                           purpose: purpose, goal: goal)
        case .auto:
            resolution = await resolveRace(track, official: known, excluding: excluded, purpose: purpose, goal: goal)
        }
        // A platform's own encrypted file (e.g. QQ Music's mflac, Qishui's
        // encrypted MP4, Bodian's mflac): QMC and fast-start Qishui streams
        // decrypt on the fly; non-fast-start Qishui falls back to a local copy.
        var nextExcluded = excluded
        var officialFailed: Official? = known
        if resolution.external == nil, let officialURL = resolution.url, ContentDecryption.isEncrypted(officialURL) {
            do {
                resolution.url = try await ContentDecryption.prepareForPlayback(officialURL)
            } catch {
                let reason = PlaybackFailure.describe(error)
                PlaybackDiagnostics.note("  official decrypt failed: \(reason)")
                resolution.failure.official = reason
                resolution.url = nil
                resolution.data = nil
                officialFailed = Official(error: error)
                if !Task.isCancelled, mode != .custom {
                    if let ownID = AudioSourceID(platform: track.provider) { nextExcluded.insert(ownID) }
                    let retry = await resolveRace(track, official: officialFailed,
                                                  excluding: mode == .official ? nextExcluded.union([.custom]) : nextExcluded,
                                                  purpose: purpose, goal: goal)
                    resolution.failure.sources += retry.failure.sources
                    resolution.attemptedSources.formUnion(retry.attemptedSources)
                    resolution.external = retry.external
                    resolution.url = retry.url
                    resolution.data = retry.data
                }
            }
        }
        // An external source's encrypted file plays from a decrypted copy; one
        // that cannot be decrypted is set aside and remaining sources are tried instead.
        if let external = resolution.external, ContentDecryption.isEncrypted(external.url) {
            do {
                let playable = try await external.playable()
                resolution.external = playable
                resolution.url = playable.url
            } catch {
                let reason = PlaybackFailure.describe(error)
                PlaybackDiagnostics.note("  decrypt failed: \(reason)")
                if let pin = external.pin {
                    await CustomSourceResults.shared.markUnplayable(AudioSourceQuery(track: track), pin)
                }
                resolution.failure.sources.append(.init(source: external.id, reason: reason))
                resolution.external = nil
                resolution.url = nil
                resolution.data = nil
                if !Task.isCancelled {
                    if external.id == .custom {
                        let retry = await AudioSourceResolver.resolve(track, quality: wanted, excluding: nextExcluded)
                        resolution.failure.sources += retry.failures
                        resolution.attemptedSources.formUnion(retry.attemptedSources)
                        if let source = retry.source {
                            resolution.external = source
                            resolution.url = source.url
                        }
                    }
                    if resolution.url == nil, mode != .custom {
                        nextExcluded.insert(external.id)
                        let retry = await resolveRace(track, official: officialFailed,
                                                      excluding: mode == .official ? nextExcluded.union([.custom]) : nextExcluded,
                                                      purpose: purpose, goal: goal)
                        resolution.failure.sources += retry.failure.sources
                        resolution.attemptedSources.formUnion(retry.attemptedSources)
                        if let fallbackExternal = retry.external {
                            if ContentDecryption.isEncrypted(fallbackExternal.url) {
                                do {
                                    let playable = try await fallbackExternal.playable()
                                    resolution.external = playable
                                    resolution.url = playable.url
                                } catch {
                                    let fallbackReason = PlaybackFailure.describe(error)
                                    PlaybackDiagnostics.note("  fallback decrypt failed: \(fallbackReason)")
                                    if let pin = fallbackExternal.pin {
                                        await CustomSourceResults.shared.markUnplayable(AudioSourceQuery(track: track), pin)
                                    }
                                    resolution.failure.sources.append(.init(source: fallbackExternal.id, reason: fallbackReason))
                                }
                            } else {
                                resolution.external = fallbackExternal
                                resolution.url = fallbackExternal.url
                            }
                        } else if let fallbackURL = retry.url {
                            if ContentDecryption.isEncrypted(fallbackURL) {
                                if let playableURL = try? await ContentDecryption.prepareForPlayback(fallbackURL) {
                                    resolution.url = playableURL
                                    resolution.data = retry.data
                                }
                            } else {
                                resolution.url = fallbackURL
                                resolution.data = retry.data
                            }
                        }
                    }
                }
            }
        }
        let chosen: String
        if let external = resolution.external {
            chosen = "\(external.id.rawValue) \(external.quality?.rawValue ?? "?")"
                + (external.pin.map { " pin=\($0.sourceName)/\($0.platform)/\($0.token)" } ?? "")
        } else if resolution.url != nil {
            chosen = resolution.isTrial ? "official trial" : "official \(resolution.data?.level ?? "?")"
        } else {
            chosen = "none"
        }
        PlaybackDiagnostics.note("resolve end \(track.id) -> \(chosen) in \(String(format: "%.1f", Date().timeIntervalSince(start)))s "
            + "attempted=\(resolution.attemptedSources.map(\.rawValue).sorted()) failures=\(resolution.failure.lines)")
        return resolution
    }

    /// Only the custom sources by default; if none match and user allows
    /// fallback (Issue #37), falls back to the track's own platform so
    /// Bilibili / YouTube / self-hosted songs remain playable.
    private static func resolveCustom(_ track: Track, excluding excluded: Set<AudioSourceID>,
                                      wanted: AudioQuality) async -> Resolution {
        var failure = PlaybackFailure()
        if await CustomAudioSource().isAvailable() {
            let replacement = await AudioSourceResolver.resolve(track, quality: wanted, excluding: excluded)
            failure.sources = replacement.failures
            if let source = replacement.source {
                return Resolution(url: source.url, external: source,
                                  attemptedSources: replacement.attemptedSources, failure: failure)
            }
        } else {
            failure.sources = [.init(source: .custom, reason: CustomSourceDownload.Failure.noSource.localizedDescription)]
        }

        if PlaybackEnhancements.allowsCustomFallbackOfficial() {
            let ownAnswer = await Self.official(track)
            if let ownURL = ownAnswer.data?.url.flatMap({ track.playbackURL($0) }),
               ownAnswer.data?.freeTrialInfo == nil {
                PlaybackDiagnostics.note("  custom miss -> fell back to official \(track.provider.rawValue)")
                return Resolution(url: ownURL, data: ownAnswer.data,
                                  attemptedSources: [], failure: failure, official: ownAnswer)
            }
        }
        return Resolution(failure: failure)
    }

    private enum Candidate: @unchecked Sendable {
        case official(Official)
        case other(AudioSourceID, AudioSourceStream)

        /// An encrypted file plays only once it is downloaded whole. The
        /// custom sources' own race has already waited for a quick one.
        var isSlow: Bool {
            switch self {
            case .official(let value):
                return value.data?.url.flatMap(URL.init(string:)).map(ContentDecryption.requiresWholeFileDecryption) ?? false
            case .other(let id, let stream):
                return id != .custom && ContentDecryption.requiresWholeFileDecryption(stream.url)
            }
        }
    }

    /// Every enabled platform (the track's own among them, and Qishui) and,
    /// unless excluded, the custom sources in one race, all started at once,
    /// each asked for the expected tier: the first answer serving it plays;
    /// failing that, the best answer once all have answered or the race's
    /// deadline has passed. The custom sources share the race's deadline so
    /// their best arrives before it ends; once every platform has answered
    /// short of the tier, the rest have `catchUp` seconds to beat them. The
    /// platform's preview plays only when nothing has a full stream.
    ///
    /// The track's own platform is asked only while it is enabled, unless the
    /// caller already has its answer (`known`).
    private static func resolveRace(_ track: Track, official known: Official?, excluding excluded: Set<AudioSourceID>,
                                    purpose: AudioSourceResolver.Purpose, goal: QualityRace.Goal) async -> Resolution {
        let wanted = goal.wanted
        let query = AudioSourceQuery(track: track)
        let box = TrackBox(track)
        let others = await AudioSourceResolver.platformCandidates(query, excluding: excluded, purpose: purpose)
        let enabled = await AudioSourceResolver.enabledPlatforms()
        let asksOwn = known != nil || (AudioSourceID(platform: track.provider).map(excluded.contains) != true
            && enabled.contains(track.provider))
        // Optional fast-path: try the track's own platform first when user enabled "优先原平台音源".
        var preAnswered = known
        if SettingsManager.shared.preferOriginPlatformSource, asksOwn {
            let ownAnswer: Official
            if let existing = preAnswered { ownAnswer = existing } else { ownAnswer = await Self.official(track) }
            preAnswered = ownAnswer
            let ownURL = ownAnswer.data?.url.flatMap { track.playbackURL($0) }
            if let ownURL, ownAnswer.data?.freeTrialInfo == nil {
                let served = (ownAnswer.data?.resolvedAudioQuality?.rawValue ?? ownAnswer.data?.level)
                    .flatMap(AudioQuality.init(rawValue:))
                if goal.meetsTier(served) {
                    PlaybackDiagnostics.note("  preferOrigin hit \(track.provider.rawValue) \(served?.rawValue ?? "?")")
                    return Resolution(url: ownURL, data: ownAnswer.data, attemptedSources: [],
                                      failure: PlaybackFailure(platform: platformName(track), official: nil),
                                      official: ownAnswer)
                }
            }
        }
        let resolvedPreAnswered = preAnswered
        let officialEntries: [@Sendable () async -> QualityRace.Answer<Candidate>] = asksOwn ? [{
            let official: Official
            if let resolvedPreAnswered { official = resolvedPreAnswered } else { official = await Self.official(box.track) }
            return await MainActor.run {
                let url = official.data?.url.flatMap { box.track.playbackURL($0) }
                guard url != nil, official.data?.freeTrialInfo == nil else {
                    return .failed(reason(official, url: url, track: box.track) ?? "", .official(official))
                }
                let data = official.data
                let served = (data?.resolvedAudioQuality?.rawValue ?? data?.level).flatMap(AudioQuality.init(rawValue:))
                return .found(.official(official), served)
            }
        }] : []
        let otherEntries: [@Sendable () async -> QualityRace.Answer<Candidate>] = others.map { source in
            {
                switch await AudioSourceResolver.attempt(source, query: query, quality: wanted,
                                                         timeout: AudioSourceResolver.timeout(for: source.id)) {
                case .found(let stream): return .found(.other(source.id, stream), stream.quality)
                case .failed(let reason): return .failed(reason, nil)
                }
            }
        }
        let custom = CustomAudioSource()
        let usesCustom = excluded.contains(.custom) ? false : await custom.isAvailable()
        let allowOfficialFallback = PlaybackEnhancements.allowsCustomFallbackOfficial()
        let restrictToCustomOnly = usesCustom && !allowOfficialFallback && !SettingsManager.shared.preferOriginPlatformSource
        let activeOfficialEntries = restrictToCustomOnly ? [] : officialEntries
        let activeOtherEntries = restrictToCustomOnly ? [] : otherEntries
        let activeAsksOwn = restrictToCustomOnly ? false : asksOwn
        let activeOthers = restrictToCustomOnly ? [] : others
        let timings = Self.effectiveRaceTimings(
            goal: goal,
            preferHighestQuality: SettingsManager.shared.preferHighestQualityOverSpeed,
            hasCustomSources: usesCustom
        )
        let deadline = QualityRace.Deadline(after: timings.window)
        // The custom sources race their scripts and platforms a tier at a
        // time (`CustomAudioSource`) and answer as one entry here.
        let customEntries: [@Sendable () async -> QualityRace.Answer<Candidate>] = usesCustom ? [{
            do {
                let stream = try await AudioSourceResolver.withTimeout(AudioSourceResolver.importedTimeout) {
                    try await custom.resolve(query, goal: goal, store: .shared, within: deadline)
                }
                guard let stream else { return .failed(AudioSourceMiss.noMatch.localizedDescription, nil) }
                return .found(.other(.custom, stream), stream.quality)
            } catch {
                return .failed(PlaybackFailure.describe(error), nil)
            }
        }] : []
        let platformCount = activeOfficialEntries.count + activeOthers.count
        guard platformCount + customEntries.count > 0 else {
            return Resolution(failure: noSourceFailure)
        }
        let raceStart = Date()
        struct RaceSlot {
            let id: AudioSourceID?
            let isOfficial: Bool
            let rank: Int
            let originalIndex: Int
            let entry: @Sendable () async -> QualityRace.Answer<Candidate>
        }
        let customOrderEnabled = SettingsManager.shared.customAudioSourceOrderEnabled
        let customOrder = customOrderEnabled ? SettingsManager.shared.audioSourceOrder : []
        let enabledCustomIDs = customOrderEnabled ? CustomSourceStore.shared.enabledSources.map(\.id) : []
        let customGroupRank: Int = {
            guard customOrderEnabled, !customOrder.isEmpty else { return Int.max }
            return enabledCustomIDs
                .map { AudioSourcePreferenceKey.rank(for: AudioSourcePreferenceKey.custom($0), order: customOrder) }
                .min() ?? Int.max
        }()
        var slots: [RaceSlot] = []
        if activeAsksOwn, let officialEntry = activeOfficialEntries.first {
            let rank = customOrderEnabled && !customOrder.isEmpty
                ? AudioSourcePreferenceKey.rank(for: AudioSourcePreferenceKey.platform(track.provider), order: customOrder)
                : 0
            slots.append(RaceSlot(id: nil, isOfficial: true, rank: rank, originalIndex: slots.count, entry: officialEntry))
        }
        for (source, entry) in zip(activeOthers, activeOtherEntries) {
            let rank: Int
            if customOrderEnabled, !customOrder.isEmpty, let platform = source.id.platform {
                rank = AudioSourcePreferenceKey.rank(for: AudioSourcePreferenceKey.platform(platform), order: customOrder)
            } else {
                rank = slots.count
            }
            slots.append(RaceSlot(id: source.id, isOfficial: false, rank: rank, originalIndex: slots.count, entry: entry))
        }
        if usesCustom, let customEntry = customEntries.first {
            slots.append(RaceSlot(id: .custom, isOfficial: false, rank: customGroupRank, originalIndex: slots.count, entry: customEntry))
        }
        if customOrderEnabled && !customOrder.isEmpty {
            slots.sort { lhs, rhs in
                if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
                return lhs.originalIndex < rhs.originalIndex
            }
        }
        let ids: [AudioSourceID?] = slots.map(\.id)
        let names = ids.map { $0?.rawValue ?? "official" }
        let entries = slots.map(\.entry)
        let officialIndex = slots.firstIndex(where: \.isOfficial)
        let timed: [@Sendable () async -> QualityRace.Answer<Candidate>] = zip(names, entries).map { name, entry in
            {
                let answer = await entry()
                let elapsed = String(format: "%.1f", Date().timeIntervalSince(raceStart))
                switch answer {
                case .found(_, let quality): PlaybackDiagnostics.note("  \(name) found \(quality?.rawValue ?? "?") at \(elapsed)s")
                case .failed(let reason, _): PlaybackDiagnostics.note("  \(name) failed at \(elapsed)s: \(reason)")
                }
                return answer
            }
        }
        let (winner, answers) = await QualityRace.run(
            timed,
            goal: goal,
            deadline: deadline,
            initial: customOrderEnabled ? 1 : .max,
            hedge: customOrderEnabled ? 1.2 : nil,
            catchUp: (!customOrderEnabled && platformCount > 0) ? (platformCount, timings.catchUp) : nil,
            isSlow: { $0.isSlow }
        )
        PlaybackDiagnostics.note("  race winner=\(winner.map { names[$0] } ?? "none") unanswered=\(answers.indices.filter { answers[$0] == nil }.map { names[$0] })")

        // The race may end before the platform answers; then it was not asked.
        var answered = known
        if let officialIndex {
            if case .found(.official(let value), _)? = answers[officialIndex] { answered = value }
            if case .failed(_, .official(let value)?)? = answers[officialIndex] { answered = value }
        }
        let official = answered ?? Official()
        let url = official.data?.url.flatMap { track.playbackURL($0) }
        var failure = PlaybackFailure(platform: platformName(track),
                                      official: answered.flatMap { reason($0, url: url, track: track) })
        // Only sources that failed, and the one that plays, count as tried: a
        // source that answered but lost the race is still there if the
        // winner's stream will not play.
        var attempted = Set<AudioSourceID>()
        for (index, id) in ids.enumerated() {
            guard let id, case .failed(let reason, _)? = answers[index] else { continue }
            attempted.insert(id)
            failure.sources.append(.init(source: id, reason: reason))
        }
        switch winner.flatMap({ answers[$0] }) {
        case .found(.official, _)?:
            return Resolution(url: url, data: official.data, attemptedSources: attempted, failure: failure, official: answered)
        case .found(.other(let id, let stream), _)?:
            attempted.insert(id)
            return Resolution(url: stream.url, external: ResolvedAudioSource(id: id, stream: stream),
                              attemptedSources: attempted, failure: failure, official: answered)
        default:
            break
        }
        // None has a full stream: the platform's preview, if it gave one.
        return Resolution(url: url, data: url == nil ? nil : official.data,
                          attemptedSources: attempted, failure: failure, official: answered)
    }

    static func isRememberedPreferenceAllowed(
        _ pref: TrackSourcePreferenceStore.Preference,
        for track: Track,
        settings: SettingsManager? = nil,
        enabledCustomIDs: Set<String>? = nil
    ) -> Bool {
        let settings = settings ?? .shared
        switch pref.kind {
        case .customPin:
            guard let pin = pref.pin else { return false }
            let enabled = enabledCustomIDs ?? Set(CustomSourceStore.shared.sources.filter(\.isEnabled).map(\.id))
            return enabled.contains(pin.sourceID)
        case .platform:
            guard let sourceID = pref.platformSourceID else { return false }
            let platform = sourceID.platform ?? (sourceID != .custom ? MusicProvider(rawValue: sourceID.rawValue) : nil)
            if let platform {
                return settings.isAudioSourcePlatformEnabled(platform)
            }
            return true
        case .official:
            return settings.isAudioSourcePlatformEnabled(track.provider)
        }
    }

    private static func resolveRememberedPreference(
        _ pref: TrackSourcePreferenceStore.Preference,
        for track: Track,
        wanted: AudioQuality
    ) async -> Resolution? {
        guard isRememberedPreferenceAllowed(pref, for: track) else { return nil }
        switch pref.kind {
        case .customPin:
            guard let pin = pref.pin,
                  CustomSourceStore.shared.sources.contains(where: { $0.id == pin.sourceID && $0.isEnabled }) else {
                return nil
            }
            if let resolved = try? await AudioSourceResolver.withTimeout(6.0, {
                try await CustomAudioSource.resolve(track: track, pin: pin)
            }) {
                return Resolution(
                    url: resolved.url,
                    external: resolved,
                    attemptedSources: [.custom],
                    failure: PlaybackFailure(platform: platformName(track))
                )
            }
            return nil
        case .platform:
            guard let sourceID = pref.platformSourceID else { return nil }
            let resolution = await AudioSourceResolver.resolve(track, source: sourceID, quality: pref.quality ?? wanted)
            guard let external = resolution.source else { return nil }
            return Resolution(
                url: external.url,
                external: external,
                attemptedSources: [sourceID],
                failure: PlaybackFailure(platform: platformName(track))
            )
        case .official:
            let ownAnswer = await Self.official(track)
            if let ownURL = ownAnswer.data?.url.flatMap({ track.playbackURL($0) }),
               ownAnswer.data?.freeTrialInfo == nil {
                return Resolution(
                    url: ownURL,
                    data: ownAnswer.data,
                    attemptedSources: [],
                    failure: PlaybackFailure(platform: platformName(track)),
                    official: ownAnswer
                )
            }
            return nil
        }
    }

    private final class TrackBox: @unchecked Sendable {
        let track: Track
        init(_ track: Track) { self.track = track }
    }

    static func platformName(_ track: Track) -> String {
        (track.platformSong.flatMap { MusicProvider(rawValue: $0.source.rawValue) } ?? .netease).name
    }

    private static func reason(_ official: Official, url: URL?, track: Track) -> String? {
        if let error = official.error { return PlaybackFailure.describe(error) }
        if official.data?.freeTrialInfo != nil { return String(localized: "仅提供试听片段") }
        guard url == nil else { return nil }
        if let reason = track.playability(privilege: nil, isLoggedIn: AccountStore.shared.isLoggedIn,
                                          vipType: AccountStore.shared.vipType).reason { return reason }
        if track.platformSong == nil {
            return NeteaseRefusal.describe(code: official.data?.code, fee: official.data?.fee ?? 0)
        }
        return String(localized: "没有返回播放地址")
    }
}
