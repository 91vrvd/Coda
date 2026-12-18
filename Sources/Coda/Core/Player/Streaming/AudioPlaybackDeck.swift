// SPDX-License-Identifier: GPL-3.0-only
// Adapted from MeloX a41ea0e1 and 8dc11423 (GPL-3.0-only). See ThirdPartyNotices/MeloX.md.
@preconcurrency import AVFoundation

enum AudioPlaybackState: Equatable { case idle, loading, paused, playing }

@MainActor
final class AudioPlaybackDeck: NSObject, @preconcurrency AudioPlayerDelegate {
    var onStateChanged: (() -> Void)?
    var onSeekCompleted: (() -> Void)?
    var onEnded: (() -> Void)?
    var onFailure: ((Error) -> Void)?
    /// Fired when a single-engine queued gapless entry starts playing seamlessly.
    var onGaplessAdvanced: ((Int) -> Void)?

    private(set) var state: AudioPlaybackState = .idle
    private(set) var itemIdentifier: Int?
    private(set) var itemID: UUID?
    private(set) var error: Error?
    private(set) var channelCount: AVAudioChannelCount = 2
    private var player: AudioPlayer?
    private var loadContinuation: CheckedContinuation<Bool, Never>?
    /// The item still waiting for its first audio, while a start deadline runs.
    private var startingID: UUID?
    private var source: URL?
    private var finishedPosition: TimeInterval?
    private var currentEntryID: AudioEntryId?
    private var queuedGapless: (entryID: AudioEntryId, identifier: Int, url: URL)?
    private var initialSeek: TimeInterval?
    private var isSeeking = false
    private var seekWatchdog: Task<Void, Never>?
    private var wantsPlayback = false
    /// AutoMix beat-matching tempo multiplier (default 1.0); multiplied with `studioConfig.rate`
    /// so resume / AutoMix transitions never clobber the user's speed or varispeed tuning.
    private var deckTempoMultiplier: Float = 1.0
    private var outputVolume: Float = 1
    private var studioChain: StudioAudioChain?
    private var studioConfig: StudioRenderConfiguration = .bypass
    private var spectrumTapEnabled = true
    var httpDataSink: ((HTTPAudioDataChunk) -> Void)?
    var cachedChunkReader: ((Int64, Int) -> CachedAudioSlice?)?
    var sampleSink: ((AVAudioPCMBuffer) -> Void)?
    var hasActiveHTTPDataSink: Bool { httpDataSink != nil }
    var hasQueuedGapless: Bool { queuedGapless != nil }
    /// The three-band EQ AutoMix moves during a hand-over; flat and detached otherwise.
    private let autoMixEqualizer = AutoMixEqualizerProcessor()

    private var effectiveTimePitchRate: Float {
        min(max(studioConfig.rate * deckTempoMultiplier, 0.25), 4.0)
    }

    func applyStudioConfiguration(_ config: StudioRenderConfiguration) {
        studioConfig = config
        studioChain?.apply(config)
        syncEffectGraph()
    }

    private func syncEffectGraph() {
        guard let player else { return }
        var nodes = studioChain?.streamingNodes(for: studioConfig) ?? []
        if let eqNode = autoMixEqualizer.activeNode {
            nodes.append(eqNode)
        }
        player.applyStudioNodes(
            nodes,
            rate: effectiveTimePitchRate,
            pitch: studioConfig.pitchCents,
            varispeed: studioConfig.varispeedRate
        )
    }

    var hasCurrentItem: Bool { itemID != nil }
    var sourceURL: URL? { source }
    var isReady: Bool { state == .playing || state == .paused }
    var currentPlaybackTime: TimeInterval? {
        guard let player, !isSeeking, initialSeek == nil, loadContinuation == nil else { return nil }
        return finishedPosition ?? max(player.progress, 0)
    }
    func playbackDuration(referenceDuration: TimeInterval) -> TimeInterval? {
        Self.validatedDuration(player?.exactDuration, referenceDuration: referenceDuration)
    }

    /// Some external streams contain bogus packet/frame counts. Even a parser's
    /// "exact" duration must agree with the catalog before replacing its clock.
    /// Shorter media remains valid (for example a 30-second preview).
    static func validatedDuration(_ duration: TimeInterval?, referenceDuration: TimeInterval) -> TimeInterval? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        if referenceDuration.isFinite, referenceDuration > 0,
           duration > referenceDuration + max(30, referenceDuration * 0.2) {
            return nil
        }
        return duration
    }
    var rate: Float {
        get { state == .playing ? deckTempoMultiplier : 0 }
        set {
            if newValue == 0 { pause() }
            else {
                deckTempoMultiplier = newValue
                player?.rate = effectiveTimePitchRate
                play()
            }
        }
    }
    var volume: Float {
        get { outputVolume }
        set {
            outputVolume = newValue
            player?.volume = newValue
        }
    }

    /// - Parameter startTimeout: fails the item, as a player error would, when
    ///   no audio has started this long after loading began.
    func load(_ source: URL, identifier: Int? = nil,
              startAt: TimeInterval = 0, autoplay: Bool = false, bufferDuration: TimeInterval = 8,
              startTimeout: TimeInterval? = nil) async -> Bool {
        clear()
        let id = UUID()
        itemID = id
        if let startTimeout {
            startingID = id
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(startTimeout * 1_000_000_000))
                guard let self, self.startingID == id, self.itemID == id else { return }
                self.failStart(URLError(.timedOut), stopsPlayer: true)
            }
        }
        itemIdentifier = identifier
        self.source = source
        wantsPlayback = autoplay
        // Starting from 0 does not need an initial seek; forcing seek(to: 0)
        // tears down the freshly opened AudioFileStream and triggers a second
        // HTTP GET from byte 0 right after the first audio arrives.
        initialSeek = startAt > 0 ? startAt : nil
        isSeeking = startAt > 0
        transition(to: .loading)
        let format = await AudioPlaybackFormat.load(from: source)
        // The start deadline may have passed while the format was read.
        guard itemID == id, error == nil, !Task.isCancelled else { return false }
        let chain = StudioAudioChain(includeOutputLimiter: true)
        chain.apply(studioConfig)
        studioChain = chain
        autoMixEqualizer.resetGains()
        let initialNodes = chain.streamingNodes(for: studioConfig)
        let player = AudioPlayer(
            configuration: AudioPlayerConfiguration(
                bufferSizeInSeconds: max(bufferDuration, 8),
                secondsRequiredToStartPlaying: 0.3, gracePeriodAfterSeekInSeconds: 0.1),
            outputFormat: format, httpDataSink: httpDataSink,
            cachedChunkReader: cachedChunkReader,
            initialNodes: initialNodes)
        self.player = player
        channelCount = format?.channelCount ?? 2
        player.volume = outputVolume
        player.setRenderGain(0, rampDuration: 0)
        player.delegate = self
        player.applyStudioNodes(
            initialNodes,
            rate: effectiveTimePitchRate,
            pitch: studioConfig.pitchCents,
            varispeed: studioConfig.varispeedRate
        )
        if spectrumTapEnabled, let sampleSink {
            player.frameFiltering.add(entry: "coda.spectrum") { buffer, _ in sampleSink(buffer) }
        }
        if startAt > 0 {
            startSeekWatchdog(for: player)
        }
        return await withCheckedContinuation { continuation in
            loadContinuation = continuation
            player.play(url: source)
        }
    }

    func play() {
        wantsPlayback = true
        #if os(iOS)
        zzTrace("deck.play playerState=\(String(describing: player?.state)) progress=\(String(describing: player?.progress))")
        #endif
        if player?.state == .stopped { seek(to: 0) }
        player?.resume()
        // resume() can fail while the system audio session is unavailable.
        // Only report playing once the underlying player accepted the resume.
        if isReady, let player, player.state != .paused { transition(to: .playing) }
    }

    /// Resumes without the restart `play()` gives a finished item.
    func resumeInPlace() {
        wantsPlayback = true
        player?.resume()
        if isReady, let player, player.state != .paused { transition(to: .playing) }
    }

    func play(atRate rate: Float) { self.rate = rate }

    /// Sample-accurate render-level fade-out (click-free compared to stepped mixer volume).
    func fadeOut(duration: TimeInterval) {
        player?.setRenderGain(0, rampDuration: duration)
    }

    /// Removes or re-installs the mainMixerNode audio tap so background / non-visualizer playback
    /// does not allocate and copy PCM buffers on every audio render slice.
    func setSpectrumTapEnabled(_ enabled: Bool) {
        guard spectrumTapEnabled != enabled else { return }
        spectrumTapEnabled = enabled
        guard let player else { return }
        if enabled {
            if let sampleSink, !player.frameFiltering.hasEntries {
                player.frameFiltering.add(entry: "coda.spectrum") { buffer, _ in sampleSink(buffer) }
            }
        } else {
            player.frameFiltering.remove(entry: "coda.spectrum")
        }
    }

    /// Enqueues the next track on the same `AudioPlayer` for sample-accurate 0ms gapless hand-over.
    func queueGapless(_ url: URL, identifier: Int) -> Bool {
        guard let player, isReady, queuedGapless == nil else { return false }
        let entryID = player.queue(url: url)
        queuedGapless = (entryID: entryID, identifier: identifier, url: url)
        return true
    }

    func cancelGaplessQueue() {
        guard queuedGapless != nil else { return }
        queuedGapless = nil
        player?.clearQueuedEntries()
    }

    func setAutoMixEqualizer(lowGain: Float, midGain: Float, highGain: Float) {
        let topologyChanged = autoMixEqualizer.setGains(low: lowGain, mid: midGain, high: highGain)
        if topologyChanged { syncEffectGraph() }
    }

    func resetAutoMixEqualizer() { setAutoMixEqualizer(lowGain: 0, midGain: 0, highGain: 0) }

    func pause(immediate: Bool = false) {
        wantsPlayback = false
        // A muted initial load or seek keeps decoding until it can settle at the requested sample,
        // unless an OS audio interruption requires immediately releasing hardware IO.
        if immediate || (!isSeeking && loadContinuation == nil) {
            player?.pause(immediate: immediate)
            if hasCurrentItem { transition(to: .paused) }
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let player else { initialSeek = max(seconds, 0); return }
        cancelGaplessQueue()
        isSeeking = true
        finishedPosition = nil
        player.setRenderGain(0, rampDuration: 0)
        transition(to: .loading)
        startSeekWatchdog(for: player)
        if player.state == .stopped, let source {
            initialSeek = max(seconds, 0)
            currentEntryID = nil
            player.play(url: source)
            return
        }
        player.seek(to: max(seconds, 0))
        player.resume()
    }

    /// Safety net guaranteeing a seek can never leave `isSeeking == true` permanently
    /// if the underlying audio engine settles to `.playing` without emitting a fresh transition.
    private func startSeekWatchdog(for targetPlayer: AudioPlayer) {
        seekWatchdog?.cancel()
        let startedAt = ContinuousClock.now
        seekWatchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled, let self, self.player === targetPlayer, self.isSeeking else { return }
                let elapsed = startedAt.duration(to: .now)
                if self.initialSeek == nil, targetPlayer.state == .playing,
                   (!targetPlayer.isSeeking || elapsed >= .seconds(2.5)) {
                    self.completePendingSeek(on: targetPlayer)
                    return
                }
                if elapsed >= .seconds(6.0) {
                    if targetPlayer.state == .playing || targetPlayer.state == .paused {
                        self.completePendingSeek(on: targetPlayer)
                    }
                    return
                }
            }
        }
    }

    private func completePendingSeek(on player: AudioPlayer) {
        seekWatchdog?.cancel()
        seekWatchdog = nil
        let completedSeek = isSeeking
        isSeeking = false
        if !wantsPlayback {
            player.pause()
            player.setRenderGain(1, rampDuration: 0)
        } else {
            player.setRenderGain(1, rampDuration: 0.020)
        }
        player.volume = outputVolume
        transition(to: wantsPlayback ? .playing : .paused)
        startingID = nil
        loadContinuation?.resume(returning: true)
        loadContinuation = nil
        if completedSeek { onSeekCompleted?() }
    }

    func clear() {
        seekWatchdog?.cancel()
        seekWatchdog = nil
        itemID = nil
        itemIdentifier = nil
        source = nil
        finishedPosition = nil
        currentEntryID = nil
        queuedGapless = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        initialSeek = nil
        isSeeking = false
        wantsPlayback = false
        deckTempoMultiplier = 1
        error = nil
        startingID = nil
        resetAutoMixEqualizer()
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
        transition(to: .idle)
    }

    private func transition(to newState: AudioPlaybackState) {
        guard state != newState else { return }
        state = newState
        onStateChanged?()
    }

    func audioPlayerDidStartPlaying(player: AudioPlayer, with entryId: AudioEntryId) {
        guard player === self.player else { return }
        if let queued = queuedGapless, queued.entryID == entryId {
            queuedGapless = nil
            currentEntryID = entryId
            itemID = UUID()
            itemIdentifier = queued.identifier
            source = queued.url
            finishedPosition = nil
            initialSeek = nil
            isSeeking = false
            onGaplessAdvanced?(queued.identifier)
            return
        }
        currentEntryID = entryId
        guard let target = initialSeek else {
            // If playback started cleanly without a pending initial seek, make sure
            // `isSeeking` can never remain stuck true and freeze the progress bar.
            if isSeeking {
                completePendingSeek(on: player)
            }
            return
        }
        initialSeek = nil
        player.seek(to: target)
        // Always guard initialSeek with the watchdog: if AudioPlayer stays in `.playing`
        // without emitting a second `.playing` transition, completePendingSeek still runs
        // so `currentPlaybackTime` and the UI scrubber never freeze until tapped.
        startSeekWatchdog(for: player)
    }

    func audioPlayerStateChanged(player: AudioPlayer,
                                 with newState: AudioPlayerState, previous: AudioPlayerState) {
        guard player === self.player else { return }
        switch newState {
        case .playing:
            guard initialSeek == nil, !player.isSeeking, player.state == .playing else { return }
            completePendingSeek(on: player)
        case .bufferring, .running:
            transition(to: .loading)
        case .paused:
            if !isSeeking { transition(to: .paused) }
        case .ready, .stopped, .error, .disposed:
            break
        }
    }

    func audioPlayerDidFinishPlaying(player: AudioPlayer, entryId: AudioEntryId,
                                     stopReason: AudioPlayerStopReason, progress: Double, duration: Double) {
        #if os(iOS)
        zzTrace("deck.didFinish reason=\(stopReason) progress=\(progress) duration=\(duration) same=\(player === self.player) entryMatch=\(currentEntryID == entryId)")
        #endif
        guard player === self.player, currentEntryID == entryId, stopReason == .eof else { return }
        finishedPosition = progress
        isSeeking = false
        wantsPlayback = false
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
        transition(to: .paused)
        onEnded?()
    }
    func audioPlayerUnexpectedError(player: AudioPlayer, error: AudioPlayerError) {
        guard player === self.player else { return }
        failStart(error, stopsPlayer: false)
    }

    /// The item cannot play: a player error, or no audio before the start deadline.
    private func failStart(_ error: Error, stopsPlayer: Bool) {
        startingID = nil
        if stopsPlayer {
            player?.delegate = nil
            player?.stop()
        }
        self.error = error
        isSeeking = false
        wantsPlayback = false
        transition(to: .paused)
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
        onFailure?(error)
    }
    func audioPlayerDidFinishBuffering(player: AudioPlayer, with entryId: AudioEntryId) {}
    func audioPlayerDidCancel(player: AudioPlayer, queuedItems: [AudioEntryId]) {}
    func audioPlayerDidReadMetadata(player: AudioPlayer, metadata: [String: String]) {}
}


/// The deck's three-band hand-over EQ (MeloX `AudioEqualizerProcessor`,
/// without the user equalizer Coda does not offer).
@MainActor
final class AutoMixEqualizerProcessor {
    private var equalizer: AVAudioUnitEQ?
    private var gains: (low: Float, mid: Float, high: Float) = (0, 0, 0)

    var activeNode: AVAudioUnitEQ? {
        let isActive = abs(gains.low) >= 0.05 || abs(gains.mid) >= 0.05 || abs(gains.high) >= 0.05
        guard isActive else { return nil }
        return ensureEqualizer()
    }

    func resetGains() {
        gains = (0, 0, 0)
        if let equalizer {
            for band in equalizer.bands { band.gain = 0 }
        }
    }

    /// Returns `true` when active topology changes (flat <-> engaged).
    @discardableResult
    func setGains(low: Float, mid: Float, high: Float) -> Bool {
        let wasActive = abs(gains.low) >= 0.05 || abs(gains.mid) >= 0.05 || abs(gains.high) >= 0.05
        gains = (low, mid, high)
        let isActive = abs(low) >= 0.05 || abs(mid) >= 0.05 || abs(high) >= 0.05
        if isActive {
            let eq = ensureEqualizer()
            for (band, gain) in zip(eq.bands, [low, mid, high]) { band.gain = gain }
        }
        return wasActive != isActive
    }

    private func ensureEqualizer() -> AVAudioUnitEQ {
        if let equalizer { return equalizer }
        let eq = AVAudioUnitEQ(numberOfBands: 3)
        for (band, frequency) in zip(eq.bands, [120.0, 1_500, 7_000]) {
            band.filterType = .parametric
            band.frequency = Float(frequency)
            band.bandwidth = 1.4
            band.gain = 0
            band.bypass = false
        }
        self.equalizer = eq
        return eq
    }
}
