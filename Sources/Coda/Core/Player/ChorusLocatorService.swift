import Combine
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Resolved musical climax / chorus section of a song.
struct ChorusSegment: Equatable, Sendable {
    enum Source: String, Sendable {
        case official = "官方副歌"
        case lyrics = "歌词识别"
        case estimated = "智能高潮"
    }

    let trackID: Int
    let startTime: TimeInterval
    let endTime: TimeInterval
    let source: Source

    func contains(_ time: TimeInterval) -> Bool {
        time >= max(0, startTime - 0.5) && time <= endTime
    }

    var formattedStart: String {
        let total = max(0, Int(startTime.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func fractionRange(duration: TimeInterval) -> ClosedRange<Double>? {
        guard duration.isFinite, duration > 10 else { return nil }
        let start = min(max(0.0, startTime / duration), 0.96)
        let end = min(max(start + 0.03, endTime / duration), 0.995)
        return start...end
    }
}

/// Where automatic chorus-preview continuous playback applies.
enum ChorusPreviewScope: String, CaseIterable, Identifiable, Sendable {
    case all
    case recommendationsOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部播放生效"
        case .recommendationsOnly: return "仅推荐与探索生效"
        }
    }

    var subtitle: String {
        switch self {
        case .all:
            return "开启后无论从推荐、歌单还是搜索切歌，均直达高潮并在播满设定时长后自动切下一首高潮"
        case .recommendationsOnly:
            return "仅在推荐页、每日推荐、私人漫游与探索发现中自动高潮连播，播放个人歌单时保留完整版"
        }
    }

    nonisolated func matches(isRecommendationPlayback: Bool) -> Bool {
        switch self {
        case .all: return true
        case .recommendationsOnly: return isRecommendationPlayback
        }
    }
}

/// Active auto-advance chorus listening window for the current track.
struct ChorusPreviewWindow: Equatable, Sendable {
    let trackID: Int
    let startTime: TimeInterval
    let endTime: TimeInterval
    let durationSeconds: Int

    /// True if a user seek stays inside (or within a small grace margin of) this preview window.
    nonisolated func containsForManualSeek(_ time: TimeInterval) -> Bool {
        time >= max(0, startTime - 3.5) && time <= endTime + 1.5
    }
}

/// Zero-idle-overhead multi-platform chorus / climax locator + automatic chorus-preview surfer.
///
/// Resolution priority (runs once per track change, cached in memory):
/// 1. Official millisecond chorus timestamps (`interface.music.163.com/api/song/chorus`) for NetEase tracks.
/// 2. Instant offline lyric hook/chorus repetition detector (works across QQ, Kugou, Qishui, Spotify, NetEase, etc.).
/// 3. Golden-section climax fallback (~32% of duration, snapped to nearest lyric line when available).
@MainActor
final class ChorusLocatorService: ObservableObject {
    static let shared = ChorusLocatorService()

    @Published private(set) var currentSegment: ChorusSegment?
    @Published private(set) var activePreviewWindow: ChorusPreviewWindow?
    @Published private(set) var previewRemainingSeconds: Int?
    @Published private(set) var isFullSongOverrideForCurrentTrack = false

    private var cache: [Int: ChorusSegment] = [:]
    private var cacheOrder: [Int] = []
    private let maxCacheSize = 256
    private var cancellables = Set<AnyCancellable>()
    private var resolveTask: Task<Void, Never>?
    private var previewArmTask: Task<Void, Never>?
    private var previewTimer: Timer?
    private var isStarted = false
    private var isInternalChorusSeek = false
    private var lastInternalSeekUptime: TimeInterval = 0
    private var lastAutoAdvanceTrackID: Int?
    private var lastAutoAdvanceUptime: TimeInterval = 0

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.0
        cfg.timeoutIntervalForResource = 5.0
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        return URLSession(configuration: cfg)
    }()

    private init() {
        startObservingIfNeeded()
    }

    var previewScope: ChorusPreviewScope {
        ChorusPreviewScope(rawValue: SettingsManager.shared.chorusPreviewScopeRaw) ?? .all
    }

    var isPreviewCountdownActive: Bool {
        activePreviewWindow != nil && previewRemainingSeconds != nil && !isFullSongOverrideForCurrentTrack
    }

    func isPreviewApplicable(in player: PlayerService) -> Bool {
        SettingsManager.shared.chorusPreviewModeEnabled
            && previewScope.matches(isRecommendationPlayback: player.isRecommendationPlayback)
    }

    func startObservingIfNeeded() {
        guard !isStarted else { return }
        isStarted = true
        let player = PlayerService.shared
        let settings = SettingsManager.shared

        player.$currentTrack
            .sink { [weak self] track in
                self?.scheduleResolve(track: track, lyrics: player.lyrics, duration: Self.effectiveDuration(track: track, playerDuration: player.duration))
            }
            .store(in: &cancellables)

        player.$lyrics
            .sink { [weak self] lyrics in
                guard let self, let track = player.currentTrack else { return }
                // Upgrade estimated fallback with lyric-detected chorus once lyrics arrive,
                // without overwriting a verified official chorus timestamp.
                if self.cache[track.id]?.source == .official { return }
                self.scheduleResolve(track: track, lyrics: lyrics, duration: Self.effectiveDuration(track: track, playerDuration: player.duration))
            }
            .store(in: &cancellables)

        player.$duration
            .removeDuplicates()
            .sink { [weak self] dur in
                guard let self, let track = player.currentTrack, dur > 10 else { return }
                if self.currentSegment?.trackID != track.id {
                    self.scheduleResolve(track: track, lyrics: player.lyrics, duration: dur)
                }
            }
            .store(in: &cancellables)

        player.$isPlaying
            .removeDuplicates()
            .sink { [weak self] playing in
                guard let self else { return }
                if !playing {
                    self.stopPreviewTimer()
                } else if self.activePreviewWindow != nil,
                          !self.isFullSongOverrideForCurrentTrack,
                          self.isPreviewApplicable(in: player) {
                    self.startPreviewTimerIfNeeded()
                }
            }
            .store(in: &cancellables)

        settings.$chorusPreviewModeEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    self.isFullSongOverrideForCurrentTrack = false
                    if let track = player.currentTrack, player.isPlaying,
                       self.isPreviewApplicable(in: player) {
                        let dur = Self.effectiveDuration(track: track, playerDuration: player.duration)
                        self.armPreviewWindow(for: track, duration: dur, waitForRefinement: false, in: player)
                    }
                } else {
                    self.clearPreviewWindow()
                }
            }
            .store(in: &cancellables)

        settings.$chorusPreviewScopeRaw
            .dropFirst()
            .sink { [weak self] _ in
                guard let self else { return }
                if !self.isPreviewApplicable(in: player) {
                    self.clearPreviewWindow()
                } else if self.activePreviewWindow == nil,
                          !self.isFullSongOverrideForCurrentTrack,
                          let track = player.currentTrack,
                          player.isPlaying {
                    let dur = Self.effectiveDuration(track: track, playerDuration: player.duration)
                    self.armPreviewWindow(for: track, duration: dur, waitForRefinement: false, in: player)
                }
            }
            .store(in: &cancellables)

        settings.$chorusPreviewDurationSeconds
            .dropFirst()
            .sink { [weak self] newDuration in
                guard let self, let current = self.activePreviewWindow,
                      let track = player.currentTrack, track.id == current.trackID else { return }
                let totalDur = Self.effectiveDuration(track: track, playerDuration: player.duration)
                let segment = ChorusSegment(
                    trackID: current.trackID,
                    startTime: current.startTime,
                    endTime: current.endTime,
                    source: self.currentSegment?.source ?? .estimated
                )
                if let updated = Self.computePreviewWindow(
                    segment: segment,
                    trackDuration: totalDur,
                    configuredDurationSeconds: newDuration
                ) {
                    self.activePreviewWindow = updated
                    let rem = max(0, updated.endTime - player.livePlaybackTime)
                    self.previewRemainingSeconds = Int(ceil(rem))
                }
            }
            .store(in: &cancellables)
    }

    func segment(for trackID: Int?) -> ChorusSegment? {
        guard let trackID else { return nil }
        if let current = currentSegment, current.trackID == trackID {
            return current
        }
        return cache[trackID]
    }

    /// Toggles automatic chorus-preview continuous playback on/off from any player or recommendation screen.
    func toggleChorusPreviewMode(in player: PlayerService) {
        let settings = SettingsManager.shared
        let next = !settings.chorusPreviewModeEnabled
        settings.chorusPreviewModeEnabled = next
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        #endif
        if next {
            let dur = settings.chorusPreviewDurationSeconds
            let scopeNote = previewScope == .recommendationsOnly ? "（仅推荐/探索）" : ""
            ToastCenter.shared.show("已开启高潮速听连播 · 每首 \(dur) 秒\(scopeNote)")
        } else {
            ToastCenter.shared.show("已关闭高潮速听连播，当前歌曲将播放完整版")
        }
    }

    /// Lets the user finish the current song in full without disabling chorus-preview mode for subsequent tracks.
    func listenFullCurrentTrack() {
        guard activePreviewWindow != nil || SettingsManager.shared.chorusPreviewModeEnabled else { return }
        isFullSongOverrideForCurrentTrack = true
        clearPreviewWindow()
        ToastCenter.shared.show("本首将播放完整版，下一首继续高潮速听")
    }

    /// Jumps playback directly to the song's chorus / climax drop.
    func jumpToChorus(in player: PlayerService) {
        guard let track = player.currentTrack else { return }
        let duration = Self.effectiveDuration(track: track, playerDuration: player.duration)
        guard duration > 10 else {
            ToastCenter.shared.show("当前曲目时长过短，无法定位高潮段落")
            return
        }

        let target = resolvedBestSegment(for: track, duration: duration, lyrics: player.lyrics)
        let clampedStart = min(max(0, target.startTime), max(0, duration - 4))
        performInternalSeek(to: clampedStart, in: player)
        if !player.isPlaying {
            player.togglePlayPause()
        }
        // If chorus preview mode is active, re-arm the countdown from this chorus jump.
        if isPreviewApplicable(in: player), !player.isTrial,
           let window = Self.computePreviewWindow(
               segment: target,
               trackDuration: duration,
               configuredDurationSeconds: SettingsManager.shared.chorusPreviewDurationSeconds
           ) {
            isFullSongOverrideForCurrentTrack = false
            activePreviewWindow = window
            previewRemainingSeconds = max(1, Int(ceil(window.endTime - clampedStart)))
            startPreviewTimerIfNeeded()
        }
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        #endif
        ToastCenter.shared.show("已直达高潮 \(target.formattedStart) · \(target.source.rawValue)")
    }

    // MARK: - Player Lifecycle Hooks

    /// Called immediately when `PlayerService` begins loading a new track.
    func onTrackWillStart(track: Track) {
        previewArmTask?.cancel()
        previewArmTask = nil
        isFullSongOverrideForCurrentTrack = false
        clearPreviewWindow()
        let duration = Self.effectiveDuration(track: track, playerDuration: 0)
        if duration > 10 {
            scheduleResolve(track: track, lyrics: nil, duration: duration)
        }
    }

    /// Called once the audio stream/file is loaded and ready to render (or adopted via AutoMix).
    func onAudioReady(track: Track, duration: TimeInterval, resumeAt: TimeInterval, in player: PlayerService) {
        // Respect explicit mid-song resumes (e.g., restored session or mid-stream error recovery).
        guard resumeAt <= 3.0 else { return }
        guard isPreviewApplicable(in: player), !player.isTrial, !isFullSongOverrideForCurrentTrack else { return }
        let effectiveDur = Self.effectiveDuration(track: track, playerDuration: duration)
        guard effectiveDur > 15 else { return }
        armPreviewWindow(for: track, duration: effectiveDur, waitForRefinement: true, in: player)
    }

    /// Called whenever `PlayerService.seek(to:)` runs. Distinguishes our internal chorus jumps
    /// from genuine user scrubbing; scrubbing outside the chorus window switches this song to full playback.
    func onUserManualSeek(to target: TimeInterval) {
        guard !isInternalChorusSeek else { return }
        guard let window = activePreviewWindow else { return }
        if !window.containsForManualSeek(target) {
            isFullSongOverrideForCurrentTrack = true
            clearPreviewWindow()
            ToastCenter.shared.show("本首切换完整播放，下一首继续高潮速听")
        } else {
            let rem = max(0, window.endTime - target)
            previewRemainingSeconds = Int(ceil(rem))
        }
    }

    // MARK: - Pure Preview Window Math

    /// Computes the exact start/end preview window for a song given its chorus segment and user-configured seconds.
    nonisolated static func computePreviewWindow(
        segment: ChorusSegment,
        trackDuration: TimeInterval,
        configuredDurationSeconds: Int
    ) -> ChorusPreviewWindow? {
        guard trackDuration.isFinite, trackDuration > 15 else { return nil }
        let desired = SettingsManager.normalizedChorusPreviewDurationSeconds(configuredDurationSeconds)
        let maxEnd = max(8.0, trackDuration - 1.5)
        let start = min(max(0, segment.startTime), max(0, maxEnd - 8.0))
        let end = min(maxEnd, start + Double(desired))
        guard end > start + 4.0 else { return nil }
        return ChorusPreviewWindow(
            trackID: segment.trackID,
            startTime: start,
            endTime: end,
            durationSeconds: desired
        )
    }

    // MARK: - Preview Arming & Timer

    private func armPreviewWindow(
        for track: Track,
        duration: TimeInterval,
        waitForRefinement: Bool,
        in player: PlayerService
    ) {
        previewArmTask?.cancel()
        let trackID = track.id
        previewArmTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if waitForRefinement {
                // Allow a brief window (<= 360ms) for NetEase official chorus timestamps or cached lyrics
                // to arrive so the very first jump lands directly on the exact chorus without double-seeking.
                let maxWaitSteps = track.provider == .netease ? 9 : 4
                for _ in 0..<maxWaitSteps {
                    if Task.isCancelled { return }
                    if track.provider == .netease, self.cache[trackID]?.source == .official { break }
                    if track.provider != .netease, self.cache[trackID]?.source == .lyrics { break }
                    try? await Task.sleep(nanoseconds: 40_000_000)
                }
            }
            guard !Task.isCancelled,
                  player.currentTrack?.id == trackID,
                  player.isPlaying,
                  !player.isTrial,
                  !self.isFullSongOverrideForCurrentTrack,
                  self.isPreviewApplicable(in: player) else { return }

            let liveDuration = Self.effectiveDuration(track: track, playerDuration: player.duration > 10 ? player.duration : duration)
            guard liveDuration > 15 else { return }

            let segment = self.resolvedBestSegment(for: track, duration: liveDuration, lyrics: player.lyrics)
            guard let window = Self.computePreviewWindow(
                segment: segment,
                trackDuration: liveDuration,
                configuredDurationSeconds: SettingsManager.shared.chorusPreviewDurationSeconds
            ) else { return }

            // Jump to chorus start if we aren't already inside the chorus opening.
            let currentPos = player.livePlaybackTime
            if abs(currentPos - window.startTime) > 1.5 {
                self.performInternalSeek(to: window.startTime, in: player)
            }
            self.activePreviewWindow = window
            let remaining = max(1, Int(ceil(window.endTime - window.startTime)))
            self.previewRemainingSeconds = remaining
            self.startPreviewTimerIfNeeded()
        }
    }

    private func resolvedBestSegment(for track: Track, duration: TimeInterval, lyrics: ParsedLyrics?) -> ChorusSegment {
        if let existing = segment(for: track.id),
           existing.source == .official || existing.source == .lyrics {
            return existing
        }
        if let fromLyrics = Self.detectFromLyrics(trackID: track.id, lyrics: lyrics, duration: duration, trackTitle: track.name) {
            store(fromLyrics)
            currentSegment = fromLyrics
            return fromLyrics
        }
        if let existing = segment(for: track.id) {
            return existing
        }
        let fallback = Self.estimatedFallback(trackID: track.id, lyrics: lyrics, duration: duration)
        store(fallback)
        currentSegment = fallback
        return fallback
    }

    private func performInternalSeek(to seconds: TimeInterval, in player: PlayerService) {
        isInternalChorusSeek = true
        lastInternalSeekUptime = ProcessInfo.processInfo.systemUptime
        player.seek(to: seconds)
        isInternalChorusSeek = false
    }

    private func startPreviewTimerIfNeeded() {
        guard previewTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickPreviewWatcher()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        previewTimer = timer
    }

    private func stopPreviewTimer() {
        previewTimer?.invalidate()
        previewTimer = nil
    }

    private func clearPreviewWindow() {
        previewArmTask?.cancel()
        previewArmTask = nil
        stopPreviewTimer()
        if activePreviewWindow != nil { activePreviewWindow = nil }
        if previewRemainingSeconds != nil { previewRemainingSeconds = nil }
    }

    private func tickPreviewWatcher() {
        let player = PlayerService.shared
        guard let window = activePreviewWindow,
              isPreviewApplicable(in: player),
              !isFullSongOverrideForCurrentTrack,
              player.isPlaying,
              player.currentTrack?.id == window.trackID else {
            if !player.isPlaying {
                stopPreviewTimer()
            } else {
                clearPreviewWindow()
            }
            return
        }
        guard !player.isScrubbing, !player.isBuffering else { return }

        let nowUptime = ProcessInfo.processInfo.systemUptime
        let liveTime = player.livePlaybackTime
        let remaining = max(0, window.endTime - liveTime)
        let wholeSec = Int(ceil(remaining))
        if previewRemainingSeconds != wholeSec {
            previewRemainingSeconds = wholeSec
        }

        // Wait at least 1.2s after our automatic seek so stale pre-seek timestamps can never misfire.
        guard nowUptime - lastInternalSeekUptime >= 1.2 else { return }
        guard liveTime >= window.endTime - 0.25 else { return }

        // Prevent double-advancing the same track.
        if lastAutoAdvanceTrackID == window.trackID, nowUptime - lastAutoAdvanceUptime < 3.0 {
            return
        }
        lastAutoAdvanceTrackID = window.trackID
        lastAutoAdvanceUptime = nowUptime
        clearPreviewWindow()
        player.advanceFromChorusPreview()
    }

    // MARK: - Resolution Pipeline

    private func scheduleResolve(track: Track?, lyrics: ParsedLyrics?, duration: TimeInterval) {
        resolveTask?.cancel()
        guard let track else {
            currentSegment = nil
            return
        }
        guard duration > 10 else {
            currentSegment = nil
            return
        }

        // Instant hit if we already have an official or lyric-verified entry cached.
        if let cached = cache[track.id],
           cached.source == .official || (cached.source == .lyrics && track.provider != .netease) {
            currentSegment = cached
            return
        }

        // Immediate offline lyric or golden-section estimate so UI marker appears without waiting on network.
        let instant = Self.detectFromLyrics(trackID: track.id, lyrics: lyrics, duration: duration, trackTitle: track.name)
            ?? Self.estimatedFallback(trackID: track.id, lyrics: lyrics, duration: duration)
        store(instant)
        currentSegment = instant

        // For NetEase tracks, asynchronously upgrade to exact official millisecond chorus timestamps.
        guard track.provider == .netease, track.id > 0 else { return }
        let trackID = track.id
        resolveTask = Task { [weak self] in
            guard let official = await Self.fetchOfficialNeteaseChorus(songID: trackID, duration: duration),
                  !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, PlayerService.shared.currentTrack?.id == trackID else { return }
                self.store(official)
                self.currentSegment = official
            }
        }
    }

    private func store(_ segment: ChorusSegment) {
        if cache[segment.trackID] == nil {
            cacheOrder.append(segment.trackID)
            if cacheOrder.count > maxCacheSize, let oldest = cacheOrder.first {
                cacheOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
        cache[segment.trackID] = segment
    }

    private static func effectiveDuration(track: Track?, playerDuration: TimeInterval) -> TimeInterval {
        if playerDuration.isFinite && playerDuration > 10 { return playerDuration }
        if let t = track, t.duration.isFinite && t.duration > 10 { return t.duration }
        return 0
    }

    // MARK: - Layer 1: NetEase Official Millisecond Chorus API

    nonisolated static func fetchOfficialNeteaseChorus(songID: Int, duration: TimeInterval) async -> ChorusSegment? {
        guard songID > 0,
              let url = URL(string: "https://interface.music.163.com/api/song/chorus?ids=%5B\(songID)%5D") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return parseOfficialChorusJSON(data, trackID: songID, duration: duration)
    }

    nonisolated static func parseOfficialChorusJSON(_ data: Data, trackID: Int, duration: TimeInterval) -> ChorusSegment? {
        struct Entry: Decodable {
            let id: Int?
            let startTime: Double?
            let endTime: Double?
        }
        struct Payload: Decodable {
            let code: Int?
            let chorus: [Entry]?
            let data: [Entry]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        let entries = decoded.chorus ?? decoded.data ?? []
        guard let first = entries.first,
              let startMS = first.startTime,
              startMS.isFinite else {
            return nil
        }
        let startSec = startMS / 1000.0
        let rawEndSec = (first.endTime ?? (startMS + 35_000)) / 1000.0
        guard startSec >= 4.0, startSec < max(12.0, duration - 6.0) else { return nil }
        let endSec = min(max(startSec + 12.0, rawEndSec), max(startSec + 12.0, duration - 1.0))
        return ChorusSegment(trackID: trackID, startTime: startSec, endTime: endSec, source: .official)
    }

    // MARK: - Layer 2: Universal Offline Lyric Chorus Repetition Detector

    nonisolated static func detectFromLyrics(
        trackID: Int,
        lyrics: ParsedLyrics?,
        duration: TimeInterval,
        trackTitle: String
    ) -> ChorusSegment? {
        guard let lines = lyrics?.lines, lines.count >= 6, duration > 25 else { return nil }

        let normalizedTitle = normalizeLine(trackTitle)
        var cleaned: [(time: TimeInterval, key: String)] = []
        cleaned.reserveCapacity(lines.count)
        for line in lines {
            guard line.time.isFinite, line.time >= 0, line.time < duration - 4 else { continue }
            let norm = normalizeLine(line.text)
            guard norm.count >= 4, !isCreditLine(line.text) else { continue }
            cleaned.append((line.time, norm))
        }
        guard cleaned.count >= 6 else { return nil }

        var frequency: [String: Int] = [:]
        for item in cleaned {
            frequency[item.key, default: 0] += 1
        }

        let minChorusTime = max(12.0, duration * 0.14)
        let maxChorusTime = min(duration - 16.0, duration * 0.78)
        guard maxChorusTime > minChorusTime else { return nil }

        // Score sliding 4-line windows starting on a repeated chorus line.
        var bestScore = 0.0
        var bestIndex: Int?
        for i in 0..<cleaned.count {
            let t = cleaned[i].time
            guard t >= minChorusTime, t <= maxChorusTime else { continue }
            guard (frequency[cleaned[i].key] ?? 1) >= 2 else { continue }
            let windowEnd = min(cleaned.count, i + 4)
            var repeatScore = 0.0
            var repeatedLines = 0
            var titleBonus = 0.0
            for j in i..<windowEnd {
                let count = frequency[cleaned[j].key] ?? 1
                if count >= 2 {
                    repeatedLines += 1
                    repeatScore += Double(count) * 1.4
                }
                if !normalizedTitle.isEmpty, normalizedTitle.count >= 2,
                   cleaned[j].key.contains(normalizedTitle) {
                    titleBonus += 2.2
                }
            }
            guard repeatedLines >= 2 else { continue }
            // Favor the first chorus appearance (typically 15%–58% into the track).
            let posFrac = t / duration
            let positionWeight: Double = (posFrac >= 0.15 && posFrac <= 0.58) ? 1.25 : 0.92
            let totalScore = (repeatScore + titleBonus) * positionWeight
            if totalScore > bestScore + 0.05 {
                bestScore = totalScore
                bestIndex = i
            }
        }

        guard var startIdx = bestIndex else { return nil }
        // Walk back to the opening line of the repeated chorus stanza so jump lands cleanly on beat 1.
        while startIdx > 0,
              cleaned[startIdx - 1].time >= minChorusTime,
              (frequency[cleaned[startIdx - 1].key] ?? 1) >= 2,
              cleaned[startIdx].time - cleaned[startIdx - 1].time <= 10.0 {
            startIdx -= 1
        }
        let startTime = cleaned[startIdx].time
        let endIdx = min(cleaned.count - 1, startIdx + 7)
        let candidateEnd = cleaned[endIdx].time + 3.5
        let clampedEnd = min(duration - 2.0, max(startTime + 20.0, min(startTime + 50.0, candidateEnd)))
        return ChorusSegment(trackID: trackID, startTime: startTime, endTime: clampedEnd, source: .lyrics)
    }

    // MARK: - Layer 3: Smart Golden-Section Climax Fallback

    nonisolated static func estimatedFallback(
        trackID: Int,
        lyrics: ParsedLyrics?,
        duration: TimeInterval
    ) -> ChorusSegment {
        let rawTarget = min(max(14.0, duration * 0.32), max(14.0, duration - 18.0))
        var snappedStart = rawTarget
        if let lines = lyrics?.lines, !lines.isEmpty {
            let validLines = lines.filter { $0.time.isFinite && $0.time >= 10 && $0.time < duration - 12 && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if let nearest = validLines.min(by: { abs($0.time - rawTarget) < abs($1.time - rawTarget) }),
               abs(nearest.time - rawTarget) <= 12.0 {
                snappedStart = nearest.time
            }
        }
        let endTime = min(duration - 2.0, snappedStart + 34.0)
        return ChorusSegment(trackID: trackID, startTime: snappedStart, endTime: max(snappedStart + 12.0, endTime), source: .estimated)
    }

    nonisolated private static func normalizeLine(_ raw: String) -> String {
        raw.lowercased()
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || (0x4E00...0x9FFF).contains($0.value) || (0x3040...0x30FF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }
            .map(String.init)
            .joined()
    }

    nonisolated private static func isCreditLine(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["作词", "作曲", "编曲", "制作人", "混音", "母带", "录音", "和声", "吉他", "贝斯", "词：", "曲：", "词:", "曲:", "OP", "SP"]
        return prefixes.contains { trimmed.hasPrefix($0) }
    }
}

/// Shared native popup menu items for the Chorus flame button across NowPlaying, Folia,
/// Driving Mode, and Recommendations (triggered by long-press on iOS and right-click on macOS).
struct ChorusQuickMenuItems: View {
    let player: PlayerService
    var includeJumpToChorus: Bool = true
    var onAction: (() -> Void)? = nil

    @ObservedObject private var chorusLocator = ChorusLocatorService.shared
    @ObservedObject private var settings = SettingsManager.shared

    var body: some View {
        let previewOn = settings.chorusPreviewModeEnabled
        let previewActive = chorusLocator.isPreviewCountdownActive
        let canJump = player.currentTrack != nil && player.duration > 10

        if includeJumpToChorus && canJump {
            Button {
                chorusLocator.jumpToChorus(in: player)
                onAction?()
            } label: {
                Label("一键直达本首高潮", systemImage: "flame.fill")
            }
        }

        Button {
            chorusLocator.toggleChorusPreviewMode(in: player)
            onAction?()
        } label: {
            Label(
                previewOn ? "关闭高潮速听连播" : "开启高潮速听连播（\(settings.chorusPreviewDurationSeconds == 60 ? "1 分钟" : "\(settings.chorusPreviewDurationSeconds) 秒")）",
                systemImage: previewOn ? "stop.circle" : "repeat.circle.fill"
            )
        }

        if previewActive {
            Button {
                chorusLocator.listenFullCurrentTrack()
                onAction?()
            } label: {
                Label("本首听完整版", systemImage: "music.note")
            }
        }

        Divider()

        ForEach(SettingsManager.chorusPreviewDurationPresets, id: \.self) { sec in
            let title = sec == 60 ? "1 分钟" : "\(sec) 秒"
            let selected = settings.chorusPreviewDurationSeconds == sec
            Button {
                settings.chorusPreviewDurationSeconds = sec
                if !settings.chorusPreviewModeEnabled {
                    settings.chorusPreviewModeEnabled = true
                }
                ToastCenter.shared.show("高潮速听时长已设为 \(title)")
                onAction?()
            } label: {
                if selected {
                    Label("高潮连播 \(title)", systemImage: "checkmark")
                } else {
                    Text("高潮连播 \(title)")
                }
            }
        }
    }
}
