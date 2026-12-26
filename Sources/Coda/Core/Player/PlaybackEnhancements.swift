import Foundation

/// These preferences are local to each device. No existing quality or account
/// key changes on upgrade. The two network tiers remain separate even when
/// only one is in use.
enum PlaybackEnhancements {
    static let quickQuality = "settings.quickPlaybackQuality"
    static let sizeLabels = "settings.playbackQualitySizes"
    static let automaticQueries = "settings.queryCustomSourcesOnOpen"
    static let networkQuality = "settings.splitPlaybackQuality"
    static let liveClock = "settings.liveNowPlayingClock"
    static let recovery = "settings.repeatedBufferRecovery"
    static let threshold = "settings.repeatedBufferThreshold"
    static let strategy = "settings.repeatedBufferStrategy"
    static let customFallbackOfficial = "settings.customFallbackOfficial"
    static let downloadLyrics = "settings.downloadLyricsWithSong"

    static func allowsCustomFallbackOfficial(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: customFallbackOfficial) as? Bool ?? true
    }

    static func downloadsLyricsWithSong(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: downloadLyrics)
    }

    static func usesLiveClock(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: liveClock) as? Bool ?? true
    }

    static func splitsNetworks(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: networkQuality) as? Bool ?? true
    }

    static func recoveryPolicy(_ defaults: UserDefaults = .standard) -> RebufferPolicy? {
        guard defaults.bool(forKey: recovery) else { return nil }
        return RebufferPolicy(threshold: defaults.object(forKey: threshold) as? Int ?? 3,
                              strategy: defaults.string(forKey: strategy).flatMap(RebufferPolicy.Strategy.init(rawValue:)) ?? .otherSource)
    }
}

struct RebufferPolicy: Equatable {
    enum Strategy: String {
        case otherSource, lowerTier
    }

    let threshold: Int
    let strategy: Strategy

    init(threshold: Int, strategy: Strategy) {
        self.threshold = min(5, max(2, threshold))
        self.strategy = strategy
    }

    /// A candidate already returned by an enabled source, never an invented
    /// tier. The requested level and the effective level can differ.
    struct Candidate: Equatable {
        let choice: PlaybackSourceChoice
        let quality: AudioQuality
        let sameSource: Bool

        func permitted(upTo ceiling: AudioQuality?) -> Bool {
            let requested: AudioQuality
            switch choice {
            case .platform(_, let tier), .official(let tier): requested = tier
            case .custom(let pin): requested = CustomSourcePin.quality(token: pin.token)
            case .cached, .downloaded: return false
            }
            guard let ceiling else { return true }
            return !AudioQualityOption.isBelow(ceiling, requested) && !AudioQualityOption.isBelow(ceiling, quality)
        }
    }

    /// Keep the best eligible tier in each group. On metered networks the
    /// selected cellular tier caps the amount of data a repair can request.
    func select(from candidates: [Candidate], current: AudioQuality?, ceiling: AudioQuality?) -> Candidate? {
        var alternative: Candidate?
        var downgrade: Candidate?
        for entry in candidates {
            let rank = DownloadSourceSearch.rank(entry.quality)
            guard entry.permitted(upTo: ceiling) else { continue }
            if entry.sameSource {
                guard let current, AudioQualityOption.isBelow(entry.quality, current) else { continue }
                if downgrade.map({ rank > DownloadSourceSearch.rank($0.quality) }) ?? true { downgrade = entry }
            } else if alternative.map({ rank > DownloadSourceSearch.rank($0.quality) }) ?? true {
                alternative = entry
            }
        }
        return strategy == .otherSource ? (alternative ?? downgrade) : (downgrade ?? alternative)
    }

    static func candidates(from options: [AudioQualityOption], source: AudioSourceID?,
                           currentSource: AudioSourceID?) -> [Candidate] {
        options.compactMap { option in
            guard option.isPlayable else { return nil }
            let choice: PlaybackSourceChoice = source.map { .platform($0, option.quality) } ?? .official(option.quality)
            return Candidate(choice: choice, quality: option.effectiveQuality, sameSource: currentSource == source)
        }
    }
}

/// Event-driven, no timer. A continuous wait only counts once. The 90-second
/// watchdog still handles a single hung request independently.
struct RebufferHistory {
    static func permitsMedia(url: URL?, downloaded: Bool, cached: Bool, trial: Bool,
                             cloud: Bool, connected: Bool) -> Bool {
        guard let scheme = url?.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return connected && !downloaded && !cached && !trial && !cloud
    }

    private var playingSince: TimeInterval?
    private var ignoreUntil: TimeInterval = 0
    private var events: [TimeInterval] = []
    private var recoveries = 0

    mutating func interrupt(at now: TimeInterval) {
        playingSince = nil
        events.removeAll()
        ignoreUntil = now + 2.5
    }

    enum Event { case playing, loading, inactive }

    mutating func observe(_ event: Event, at now: TimeInterval, policy: RebufferPolicy?) -> Bool {
        guard let policy, now.isFinite else {
            self = Self()
            return false
        }
        switch event {
        case .inactive:
            interrupt(at: now)
        case .playing:
            if playingSince == nil { playingSince = now }
        case .loading:
            guard let started = playingSince else { return false }
            playingSince = nil
            guard now >= ignoreUntil, now >= started, recoveries < 2 else { return false }
            if now - started >= 15 { events.removeAll() }
            events.removeAll { now - $0 > 30 }
            events.append(now)
            guard events.count >= policy.threshold else { return false }
            recoveries += 1
            interrupt(at: now)
            return true
        }
        return false
    }
}

/// A snapshot for metadata updates. A seek backwards is intentional and must
/// not be clamped to the previous notification's timestamp.
struct NowPlayingClockSnapshot: Equatable {
    let elapsed: TimeInterval
    let rate: Double

    init(elapsed: TimeInterval, rate: Double, duration: TimeInterval?) {
        let position = elapsed.isFinite ? max(0, elapsed) : 0
        self.elapsed = duration.map { $0.isFinite && $0 > 0 ? min(position, $0) : position } ?? position
        self.rate = rate.isFinite ? max(0, rate) : 0
    }
}

/// Only use tiers reported by enabled platforms or results already obtained
/// for a user-installed source. A recovery does not launch a sweep of scripts.
@MainActor
enum RebufferSources {
    static func choices(for track: Track, current: AudioSourceID?, pin: CustomSourcePin?,
                        mode: PlaybackSourceMode) async -> [RebufferPolicy.Candidate] {
        var choices: [RebufferPolicy.Candidate] = []
        if mode.usesOfficial {
            let enabled = AggregateMode.shared.browsingProviders
            let ids = enabled.filter { $0 != track.provider }.compactMap(AudioSourceID.init(platform:))
            let sources: [AudioSourceID?] = (enabled.contains(track.provider) ? [nil] : []) + ids.map(Optional.some)
            // Keep provider order as a stable tie breaker, independent of network timing.
            var answers = [[RebufferPolicy.Candidate]](repeating: [], count: sources.count)
            await withTaskGroup(of: (Int, [RebufferPolicy.Candidate]).self) { group in
                for (index, source) in sources.enumerated() {
                    group.addTask {
                        do {
                            let options: [AudioQualityOption]
                            if let source {
                                options = try await AudioSourceResolver.qualityOptions(for: track, source: source)
                            } else {
                                options = try await AudioSourceResolver.withTimeout(6) {
                                    try await MusicLibrary.songAudioQualityOptions(id: track.id)
                                }
                            }
                            return (index, RebufferPolicy.candidates(from: options, source: source, currentSource: current))
                        } catch {
                            // A refusal or timeout is not a lower tier.
                            return (index, [])
                        }
                    }
                }
                for await (index, candidates) in group { answers[index] = candidates }
            }
            choices = answers.flatMap { $0 }
        }
        if mode.usesCustom, !Task.isCancelled {
            let known = DownloadSourceSearch(track: track)
            for source in known.sources {
                for platform in source.platforms {
                    for row in platform.rows {
                        guard case .found(let result)? = row.result, row.pin != pin, !result.isEncrypted else { continue }
                        let same = row.pin.sourceID == pin?.sourceID && row.pin.platform == pin?.platform
                        choices.append(.init(choice: .custom(row.pin), quality: result.quality, sameSource: same))
                    }
                }
            }
        }
        return choices
    }

    static func allowed(_ choice: PlaybackSourceChoice, track: Track, mode: PlaybackSourceMode) -> Bool {
        switch choice {
        case .official:
            return mode.usesOfficial && AggregateMode.shared.browsingProviders.contains(track.provider)
        case .platform(let id, _):
            guard mode.usesOfficial, let provider = id.platform else { return false }
            return AggregateMode.shared.browsingProviders.contains(provider)
        case .custom(let pin):
            return mode.usesCustom && CustomSourceStore.shared.enabledSources.contains { $0.id == pin.sourceID }
        case .downloaded, .cached:
            return false
        }
    }
}
