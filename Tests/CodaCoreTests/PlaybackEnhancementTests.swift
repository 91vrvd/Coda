import Foundation
import Testing
#if os(macOS)
import AppKit
import SwiftUI
#endif
@testable import CodaCore

@Suite("Playback enhancements")
struct PlaybackEnhancementTests {
    private let policy = RebufferPolicy(threshold: 2, strategy: .otherSource)

    @Test func existingPreferencesKeepTheOriginalPaths() throws {
        let name = "coda.test.playback.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PlaybackEnhancements.recoveryPolicy(defaults) == nil)
        #expect(!defaults.bool(forKey: PlaybackEnhancements.quickQuality))
        #expect(!defaults.bool(forKey: PlaybackEnhancements.automaticQueries))
        #expect(!defaults.bool(forKey: PlaybackEnhancements.sizeLabels))
        #expect(PlaybackEnhancements.splitsNetworks(defaults))
        #expect(PlaybackEnhancements.usesLiveClock(defaults))
        defaults.set(true, forKey: PlaybackEnhancements.recovery)
        #expect(PlaybackEnhancements.recoveryPolicy(defaults)?.threshold == 3)
        defaults.set(99, forKey: PlaybackEnhancements.threshold)
        defaults.set("unknown", forKey: PlaybackEnhancements.strategy)
        #expect(PlaybackEnhancements.recoveryPolicy(defaults) == RebufferPolicy(threshold: 5, strategy: .otherSource))
        defaults.set(-1, forKey: PlaybackEnhancements.threshold)
        defaults.set("lowerTier", forKey: PlaybackEnhancements.strategy)
        #expect(PlaybackEnhancements.recoveryPolicy(defaults) == RebufferPolicy(threshold: 2, strategy: .lowerTier))
        defaults.set(false, forKey: PlaybackEnhancements.networkQuality)
        defaults.set(false, forKey: PlaybackEnhancements.liveClock)
        #expect(!PlaybackEnhancements.splitsNetworks(defaults))
        #expect(!PlaybackEnhancements.usesLiveClock(defaults))
    }

    @Test(arguments: 2...5) func onlyDistinctRebuffersCount(threshold: Int) {
        let rule = RebufferPolicy(threshold: threshold, strategy: .otherSource)
        var history = RebufferHistory()
        let initial = history.observe(.loading, at: 0, policy: rule)
        #expect(!initial)
        for i in 1...threshold {
            let now = Double(i * 3)
            let playing = history.observe(.playing, at: now, policy: rule)
            #expect(!playing)
            let triggered = history.observe(.loading, at: now + 1, policy: rule)
            #expect(triggered == (i == threshold))
            let duplicate = history.observe(.loading, at: now + 2, policy: rule)
            #expect(!duplicate)
        }
    }

    @Test func seekPauseStartupAndStablePlaybackResetTheWindow() {
        var history = RebufferHistory()
        history.interrupt(at: 1)
        _ = history.observe(.playing, at: 2, policy: policy)
        let ignoredDuringCooldown = history.observe(.loading, at: 3.49, policy: policy)
        #expect(!ignoredDuringCooldown)
        _ = history.observe(.playing, at: 4, policy: policy)
        let firstLoad = history.observe(.loading, at: 5, policy: policy)
        #expect(!firstLoad)
        _ = history.observe(.inactive, at: 6, policy: policy)
        _ = history.observe(.playing, at: 7, policy: policy)
        let afterInactive = history.observe(.loading, at: 9, policy: policy)
        #expect(!afterInactive)
        _ = history.observe(.playing, at: 10, policy: policy)
        let afterStable = history.observe(.loading, at: 25, policy: policy)
        #expect(!afterStable)
        _ = history.observe(.playing, at: 56, policy: policy)
        let afterWindow = history.observe(.loading, at: 57, policy: policy)
        #expect(!afterWindow)
        _ = history.observe(.playing, at: 58, policy: policy)
        let whenDisabled = history.observe(.loading, at: 59, policy: nil)
        #expect(!whenDisabled)
        _ = history.observe(.playing, at: 60, policy: policy)
        let afterReenable = history.observe(.loading, at: 61, policy: policy)
        #expect(!afterReenable)
    }

    @Test func repeatedFailureIsBounded() {
        var history = RebufferHistory()
        var attempts = 0
        for i in 0..<16 {
            let start = Double(i * 4)
            _ = history.observe(.playing, at: start, policy: policy)
            if history.observe(.loading, at: start + 1, policy: policy) { attempts += 1 }
        }
        #expect(attempts == 2)
    }

    @Test func localCachedRestrictedAndOfflineMediaAreNeverSwitched() {
        let remote = URL(string: "https://example.invalid/test")
        func eligible(_ url: URL?, downloaded: Bool = false, cached: Bool = false,
                      trial: Bool = false, cloud: Bool = false, connected: Bool = true) -> Bool {
            RebufferHistory.permitsMedia(url: url, downloaded: downloaded, cached: cached, trial: trial,
                                         cloud: cloud, connected: connected)
        }
        #expect(eligible(remote))
        #expect(!eligible(nil))
        #expect(!eligible(URL(fileURLWithPath: "/test.flac")))
        #expect(!eligible(remote, downloaded: true))
        #expect(!eligible(remote, cached: true))
        #expect(!eligible(remote, trial: true))
        #expect(!eligible(remote, cloud: true))
        #expect(!eligible(remote, connected: false))
    }

    @Test func choosesOnlyPermittedAlternativesAndRespectsMeteredCeiling() {
        let own = RebufferPolicy.candidates(from: [
            AudioQualityOption(quality: .standard, title: ""),
            AudioQualityOption(quality: .exhigh, title: ""),
            AudioQualityOption(quality: .lossless, title: "")
        ], source: nil, currentSource: nil)
        let others = RebufferPolicy.candidates(from: [
            AudioQualityOption(quality: .jymaster, title: "", restriction: "未登录"),
            AudioQualityOption(quality: .hires, title: ""),
            AudioQualityOption(quality: .lossless, title: "", actual: .standard)
        ], source: .qq, currentSource: nil)
        let all = own + others
        let lower = RebufferPolicy(threshold: 3, strategy: .lowerTier)
        #expect(others.count == 2)
        #expect(policy.select(from: all, current: .lossless, ceiling: nil)?.choice == .platform(.qq, .hires))
        #expect(lower.select(from: all, current: .lossless, ceiling: nil)?.choice == .official(.exhigh))
        #expect(policy.select(from: all, current: .lossless, ceiling: .higher)?.choice == .official(.standard))
        #expect(lower.select(from: own, current: .standard, ceiling: nil) == nil)
        #expect(policy.select(from: [], current: .hires, ceiling: nil) == nil)
        #expect(policy.select(from: own, current: nil, ceiling: nil) == nil)
        #expect(policy.select(from: [.init(choice: .cached, quality: .hires, sameSource: false)], current: .exhigh, ceiling: nil) == nil)
    }

    @Test func clockBoundsAllowManualBackwardSeekAndPauses() {
        #expect(NowPlayingClockSnapshot(elapsed: 32.6, rate: 1.25, duration: 100).elapsed == 32.6)
        let paused = NowPlayingClockSnapshot(elapsed: 4, rate: 0, duration: 100)
        #expect(paused.elapsed == 4 && paused.rate == 0)
        let invalid = NowPlayingClockSnapshot(elapsed: .infinity, rate: .nan, duration: nil)
        #expect(invalid.elapsed == 0 && invalid.rate == 0)
        #expect(NowPlayingClockSnapshot(elapsed: 201, rate: 1, duration: 200).elapsed == 200)
        #expect(NowPlayingClockSnapshot(elapsed: 8, rate: 1, duration: 0).elapsed == 8)
        #expect(!NowPlayingManager.shouldPushElapsedUpdate(elapsed: 35, rate: 1, lastElapsed: 32, lastRate: 1, secondsSinceLastPush: 3))
        #expect(NowPlayingManager.shouldPushElapsedUpdate(elapsed: 4, rate: 0, lastElapsed: 32, lastRate: 1, secondsSinceLastPush: 3))
    }

    @Test func qualityLabelSeparatesMeasuredAndEstimatedBytes() {
        let option = AudioQualityOption(quality: .exhigh, title: "", byteCount: 8_388_608)
        #expect(option.fileSizeText(duration: 0) == "8 MB")
        let unknown = AudioQualityOption(quality: .exhigh, title: "", bitrate: 320_000)
        #expect(unknown.fileSizeText(duration: 180)?.hasPrefix("约 ") == true)
        #expect(unknown.fileSizeText(duration: 0) == nil)
    }

    @Test func threeBandEditsPreserveTheOtherBandsAndClampBoosts() {
        let original: [Float] = [1, 2, 3, -1, 0, -2, -1, 11, 10, 12]
        let bass = StudioToneBand.bass.adjusting(original, to: 5)
        #expect(Array(bass.prefix(3)) == [4, 5, 6])
        #expect(bass.dropFirst(3) == original.dropFirst(3))
        #expect(StudioToneBand.middle.level(in: original) == -1)
        let treble = StudioToneBand.treble.adjusting(original, to: 12)
        #expect(treble.allSatisfy { (-12...12).contains($0) })
        #expect(StudioToneBand.bass.adjusting(original, to: .nan) == original)
        #expect(StudioToneBand.bass.adjusting([1], to: 2) == [1])
    }

    @Test @MainActor func olderStudioSettingsAndPresetsSurviveEqualizerBypass() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("coda-eq-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{"fxEnabled":true,"eqGains":[1,2,3,4,5,6,7,8,9,10],"preampDB":-3}"#.utf8).write(to: file)
        let studio = AudioStudioManager(fileURL: file)
        #expect(studio.equalizerEnabled && !studio.simpleEqualizer)
        let saved = studio.saveCurrentAsCustomPreset(name: "Old")
        studio.simpleEqualizer = true
        studio.equalizerEnabled = false
        #expect(!studio.currentRenderConfiguration.isEQActive)
        let restored = AudioStudioManager(fileURL: file)
        #expect(restored.simpleEqualizer && !restored.equalizerEnabled && restored.fxEnabled)
        #expect(restored.eqGains == saved.eqGains)
        #expect(restored.preampDB == -3)
        #expect(restored.customPresets.first?.eqGains == saved.eqGains)
        restored.equalizerEnabled = true
        #expect(restored.eqGains == saved.eqGains)
    }

    @Test @MainActor func roamingFallbackSkipsEmptyAndFailingSources() async throws {
        let track = try JSONDecoder().decode(Track.self, from: Data(#"{"id":101,"name":"FallbackSong","ar":[{"id":1,"name":"Tester"}]}"#.utf8))
        var called: [String] = []
        let result = await AggregateRoamingService.Fallback.firstNonEmpty([
            { called.append("recommended"); return [] },
            { called.append("fm"); return [] },
            { called.append("daily"); return [track] },
            { called.append("should-not-run"); return [] }
        ])
        #expect(result.map(\.id) == [101])
        #expect(called == ["recommended", "fm", "daily"])

        let empty = await AggregateRoamingService.Fallback.firstNonEmpty([
            { [] },
            { [] }
        ])
        #expect(empty.isEmpty)
    }

    @Test @MainActor func playbackIssue37RaceTimingsAndFallbackDefaults() throws {
        let name = "coda.test.issue37.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PlaybackEnhancements.allowsCustomFallbackOfficial(defaults))
        #expect(!PlaybackEnhancements.downloadsLyricsWithSong(defaults))
        defaults.set(false, forKey: PlaybackEnhancements.customFallbackOfficial)
        defaults.set(true, forKey: PlaybackEnhancements.downloadLyrics)
        #expect(!PlaybackEnhancements.allowsCustomFallbackOfficial(defaults))
        #expect(PlaybackEnhancements.downloadsLyricsWithSong(defaults))

        let goal = QualityRace.Goal(wanted: .lossless, strict: false, spatial: false)
        let timings = PlaybackSourceResolver.effectiveRaceTimings(
            goal: goal, preferHighestQuality: true, hasCustomSources: true
        )
        #expect(timings.window == PlaybackSourceResolver.highQualityWindow)
        #expect(timings.catchUp == PlaybackSourceResolver.highQualityCatchUp)

        let exhighGoal = QualityRace.Goal(wanted: .exhigh, strict: true, spatial: false)
        let exhighTimings = PlaybackSourceResolver.effectiveRaceTimings(
            goal: exhighGoal, preferHighestQuality: true, hasCustomSources: true
        )
        #expect(exhighTimings.catchUp == PlaybackSourceResolver.catchUp)
    }

    @Test @MainActor func audioTagMetadataJoinsMultipleArtistsWithSlashAndFormatsSidecarLRC() throws {
        let track = try JSONDecoder().decode(
            Track.self,
            from: Data(#"{"id":202,"name":"Duet","ar":[{"id":1,"name":"Alice"},{"id":2,"name":"Bob"}],"al":{"id":9,"name":"Album"}}"#.utf8)
        )
        let meta = AudioTagMetadata(track: track, artworkData: nil)
        #expect(meta.artist == "Alice / Bob")
        #expect(meta.albumArtist == "Alice / Bob")

        let response = LyricResponse(
            lrc: .init(lyric: "[00:01.00]Hello"),
            tlyric: .init(lyric: "[00:01.00]你好"),
            romalrc: nil, yrc: nil, ytlrc: nil, yromalrc: nil,
            lyricUser: nil, transUser: nil, nolyric: false, uncollected: nil
        )
        let formatted = DownloadManager.formatSidecarLRC(response)
        #expect(formatted == "[00:01.00]Hello\n\n[00:01.00]你好\n")
        let empty = LyricResponse(
            lrc: .init(lyric: "   "), tlyric: nil, romalrc: nil, yrc: nil,
            ytlrc: nil, yromalrc: nil, lyricUser: nil, transUser: nil, nolyric: true, uncollected: nil
        )
        #expect(DownloadManager.formatSidecarLRC(empty) == nil)
    }

    #if os(macOS)
    @Test @MainActor func pageSectionDeliversButtonClicksAfterVerticalScroll() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        var hits: [String] = []
        let kind = "test-scenes-\(UUID().uuidString)"
        let root = ScrollView(.vertical) {
            PageSectionStack(spacing: 24) {
                Color.gray.frame(height: 500)
                VStack(alignment: .leading, spacing: 10) {
                    Text("听歌模式").frame(height: 26)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 10) {
                            ForEach(0..<10, id: \.self) { col in
                                VStack(spacing: 10) {
                                    ForEach(0..<4, id: \.self) { row in
                                        let id = "R\(row)"
                                        Button {
                                            if col == 0 { hits.append(id) }
                                        } label: {
                                            Color.blue
                                                .frame(width: 104, height: 104)
                                                .drawingGroup()
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .frame(height: 446, alignment: .top)
                        .padding(.vertical, 8)
                    }
                    .padding(.vertical, -8)
                    .scrollClipDisabled()
                }
                .pageSection(kind: kind, estimatedHeight: 498)
                Color.green.frame(height: 600)
            }
        }
        .frame(width: 1200, height: 800)

        let win = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 1200, height: 800),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.animationBehavior = .none
        defer {
            win.orderOut(nil)
            win.contentView = nil
            win.close()
        }
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        win.contentView = host
        win.orderBack(nil)
        win.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))

        func findScrollViews(in view: NSView) -> [NSScrollView] {
            var found: [NSScrollView] = []
            if let sv = view as? NSScrollView { found.append(sv) }
            for sub in view.subviews { found += findScrollViews(in: sub) }
            return found
        }

        let outerScroll = try #require(findScrollViews(in: host).first)
        for y in stride(from: 50, through: 500, by: 50) {
            outerScroll.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(y)))
            outerScroll.reflectScrolledClipView(outerScroll.contentView)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))

        let allScrolls = findScrollViews(in: host)
        let innerScroll = try #require(allScrolls.first(where: { $0 !== outerScroll }))
        let docView = try #require(innerScroll.documentView)
        for row in 0..<4 {
            let localY = docView.isFlipped ? (8 + CGFloat(row) * 114 + 52) : (docView.bounds.height - (8 + CGFloat(row) * 114 + 52))
            let ptInWin = docView.convert(NSPoint(x: 52, y: localY), to: nil)
            let now = ProcessInfo.processInfo.systemUptime
            let down = try #require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: ptInWin, modifierFlags: [],
                timestamp: now, windowNumber: win.windowNumber, context: nil,
                eventNumber: row * 2 + 1, clickCount: 1, pressure: 1
            ))
            let up = try #require(NSEvent.mouseEvent(
                with: .leftMouseUp, location: ptInWin, modifierFlags: [],
                timestamp: now + 0.02, windowNumber: win.windowNumber, context: nil,
                eventNumber: row * 2 + 2, clickCount: 1, pressure: 0
            ))
            win.sendEvent(down)
            win.sendEvent(up)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        }
        #expect(hits == ["R0", "R1", "R2", "R3"])
    }
    #endif

    @Test func lockScreenStateAndArtworkStayStableDuringSeekAndBuffering() {
        #expect(NowPlayingManager.resolvedLockScreenPlaybackState(isPlayingIntent: true, rate: 0) == .playing)
        #expect(NowPlayingManager.resolvedLockScreenPlaybackState(isPlayingIntent: true, rate: 1) == .playing)
        #expect(NowPlayingManager.resolvedLockScreenPlaybackState(isPlayingIntent: false, rate: 0) == .paused)
        #expect(NowPlayingManager.resolvedLockScreenPlaybackState(isPlayingIntent: false, rate: 1) == .playing)

        #expect(!NowPlayingManager.shouldStopLockScreenArtwork(isPlayingIntent: true, rate: 0))
        #expect(!NowPlayingManager.shouldStopLockScreenArtwork(isPlayingIntent: true, rate: 1))
        #expect(NowPlayingManager.shouldStopLockScreenArtwork(isPlayingIntent: false, rate: 0))
        #expect(!NowPlayingManager.shouldStopLockScreenArtwork(isPlayingIntent: false, rate: 1))

        #expect(NowPlayingManager.effectiveLyricDebounceInterval(hasFullScreenAnimatedArtwork: true, isBluetoothOrCar: false) >= 0.8)
        #expect(NowPlayingManager.effectiveLyricDebounceInterval(hasFullScreenAnimatedArtwork: true, isBluetoothOrCar: true) == 0.08)
        #expect(NowPlayingManager.effectiveLyricDebounceInterval(hasFullScreenAnimatedArtwork: false, isBluetoothOrCar: false) == 0.08)
    }
}
