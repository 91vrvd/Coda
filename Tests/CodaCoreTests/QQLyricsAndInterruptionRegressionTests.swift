import AppKit
import Foundation
import Testing
@testable import CodaCore

@Suite("QQ Plugin, Lyrics Cache & Smart Interruption Regressions", .serialized)
struct QQLyricsAndInterruptionRegressionTests {
    private func sampleTrack(id: Int = 88001, name: String = "晴天", artist: String = "周杰伦", durationMS: Int = 269000) throws -> Track {
        let json = """
        {"id":\(id),"name":"\(name)","ar":[{"id":1,"name":"\(artist)"}],"al":{"id":10,"name":"叶惠美"},"dt":\(durationMS)}
        """
        return try JSONDecoder().decode(Track.self, from: Data(json.utf8))
    }

    private func sampleCandidate(source: LyricsSource, verbatim: Bool = false) throws -> LyricsCandidate {
        let lrc = "[00:01.00]故事的小黄花\n[00:05.00]从出生那年就飘着\n[00:10.00]童年的荡秋千"
        let yrc = verbatim ? "[1000,4000](1000,1000,0)故事(2000,1000,0)的小(3000,2000,0)黄花\n[5000,4000](5000,2000,0)从出生(7000,2000,0)那年" : nil
        let resp = try AlternativeLyricsAPI.response(lrc: lrc, yrc: yrc)
        return LyricsCandidate(
            source: source, id: "qq-1", title: "晴天", artists: ["周杰伦"],
            album: "叶惠美", duration: 269, response: resp, matchedByID: true
        )
    }

    // MARK: - 1. All 8 Bundled Plugins Capability Registration & QQ v1.1.3 Auto-Upgrade

    @Test("Public build ships zero bundled .codaplugin archives")
    func allBundledPluginsRegisterEveryDeclaredCapability() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bundledDir = repoRoot.appendingPathComponent("Sources/Coda/Core/Plugins/BundledPlugins")
        #expect(!FileManager.default.fileExists(atPath: bundledDir.path))
    }

    // MARK: - 2. Lyrics Failure Classification & Offline Cache Protection

    @Test("All-timeout and partial-timeout lyrics searches throw transientFailure, never noMatch")
    func lyricsTimeoutsThrowTransientFailureNotNoMatch() async throws {
        let track = try sampleTrack()

        // Case A: All providers throw URLError(.timedOut)
        do {
            _ = try await AlternativeLyricsAPI.automatic(
                track: track, timeout: 0.2, providers: [.qqMusic, .netease]
            ) { _ in throw URLError(.timedOut) }
            Issue.record("Expected transientFailure on all timeouts")
        } catch let failure as AlternativeLyricsAPI.Failure {
            #expect(failure == .transientFailure)
        }

        // Case B: One provider hits deadline timeout, another returns empty []
        do {
            _ = try await AlternativeLyricsAPI.automatic(
                track: track, timeout: 0.05, providers: [.qqMusic, .netease]
            ) { source in
                if source == .qqMusic {
                    try await Task.sleep(nanoseconds: 500_000_000)
                    return []
                }
                return []
            }
            Issue.record("Expected transientFailure on partial timeout + empty")
        } catch let failure as AlternativeLyricsAPI.Failure {
            #expect(failure == .transientFailure)
        }

        // Case C: Provider reports auth-required (no transient errors) -> unauthorized
        do {
            _ = try await AlternativeLyricsAPI.automatic(
                track: track, timeout: 0.2, providers: [.qqMusic]
            ) { _ in throw PluginError.host("auth-required", "QQ 登录已过期") }
            Issue.record("Expected unauthorized on auth-required")
        } catch let failure as AlternativeLyricsAPI.Failure {
            #expect(failure == .unauthorized)
        }

        // Case D: One provider times out, another returns valid lyrics -> valid hit preserved
        let good = try sampleCandidate(source: .qqMusic, verbatim: true)
        let selection = try await AlternativeLyricsAPI.automatic(
            track: track, timeout: 0.05, providers: [.netease, .qqMusic]
        ) { source in
            if source == .netease {
                try await Task.sleep(nanoseconds: 500_000_000)
                return []
            }
            return [good]
        }
        #expect(selection.source == .qqMusic)
        #expect(selection.response.yrc?.lyric?.isEmpty == false)

        // Case E: All providers definitively return empty -> noMatch
        do {
            _ = try await AlternativeLyricsAPI.automatic(
                track: track, timeout: 0.2, providers: [.qqMusic, .netease]
            ) { _ in [] }
            Issue.record("Expected noMatch when all providers definitively return empty")
        } catch let failure as AlternativeLyricsAPI.Failure {
            #expect(failure == .noMatch)
        }
    }

    @Test("pluginCandidates propagates transient and auth errors from fetchLyrics instead of swallowing them")
    func pluginCandidatesPropagatesTransientAndAuthErrors() async throws {
        let track = try sampleTrack()
        let song = ProviderSong(id: 1, name: "晴天", artists: "周杰伦", album: "叶惠美", coverURL: nil, duration: 269, source: .qq, qqMid: "abc")

        do {
            _ = try await AlternativeLyricsAPI.pluginCandidates(
                track: track, provider: .qq, source: .qqMusic, ownSong: nil, canSearch: true,
                search: { _, _ in [song] },
                fetchLyrics: { _ in throw URLError(.timedOut) }
            )
            Issue.record("Expected transientFailure when fetchLyrics times out")
        } catch let failure as AlternativeLyricsAPI.Failure {
            #expect(failure == .transientFailure)
        }

        do {
            _ = try await AlternativeLyricsAPI.pluginCandidates(
                track: track, provider: .qq, source: .qqMusic, ownSong: nil, canSearch: true,
                search: { _, _ in [song] },
                fetchLyrics: { _ in throw PluginError.host("auth-required", "expired") }
            )
            Issue.record("Expected unauthorized when fetchLyrics reports auth-required")
        } catch let failure as AlternativeLyricsAPI.Failure {
            #expect(failure == .unauthorized)
        }
    }

    @Test("OfflineLyrics v3 invalidates legacy v2 poisoned miss caches, respects account changes, and never overwrites valid lyrics")
    func offlineLyricsMissProtectionAndLegacyRecovery() async throws {
        let now = Date()
        let twentyThreeHoursAgo = now.addingTimeInterval(-23 * 3600)

        // Legacy v2 empty miss written before fix must NOT be treated as fresh
        let legacyJSON = """
        {"requested":"automatic","checks":{},"activeProviders":["amll","lrclib"],"version":2,"savedAt":\(twentyThreeHoursAgo.timeIntervalSinceReferenceDate)}
        """
        let legacyMiss = try JSONDecoder().decode(OfflineLyrics.self, from: Data(legacyJSON.utf8))
        #expect(!legacyMiss.isFresh(at: now, activeProviders: [.amll, .lrclib], accountSignature: "netease"))

        // Empty miss with empty checks is never fresh
        let emptyChecksMiss = OfflineLyrics(
            requested: .automatic, selection: nil, checks: [:],
            activeProviders: [.amll, .lrclib], accountSignature: "netease", definitiveMiss: true, savedAt: now
        )
        #expect(!emptyChecksMiss.isFresh(at: now, activeProviders: [.amll, .lrclib], accountSignature: "netease"))

        // Definitive miss before QQ login becomes stale immediately after QQ login changes accountSignature
        let confirmedMiss = OfflineLyrics(
            requested: .automatic, selection: nil, checks: [.amll: false, .netease: false],
            activeProviders: [.amll, .netease], accountSignature: "netease", definitiveMiss: true, savedAt: now
        )
        #expect(confirmedMiss.isFresh(at: now, activeProviders: [.amll, .netease], accountSignature: "netease"))
        #expect(!confirmedMiss.isFresh(at: now, activeProviders: [.amll, .netease], accountSignature: "netease,qq"))

        // Saving a nil miss MUST NOT overwrite already-saved valid offline lyrics
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("offline-lyrics-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = OfflineMetadataStore(directory: tempDir)
        let goodCandidate = try sampleCandidate(source: .qqMusic)
        let goodSelection = LyricsSelection(source: .qqMusic, response: goodCandidate.response)
        let validEntry = OfflineLyrics(
            requested: .automatic, selection: goodSelection, checks: [.qqMusic: true],
            activeProviders: [.qqMusic], accountSignature: "netease,qq", definitiveMiss: false
        )
        try await store.saveLyrics(validEntry, trackID: 88001, scope: "test-scope")
        try await store.saveLyrics(confirmedMiss, trackID: 88001, scope: "test-scope")
        let loaded = try #require(await store.lyrics(trackID: 88001, scope: "test-scope"))
        #expect(loaded.response != nil)
        #expect(loaded.source == LyricsSource.qqMusic.rawValue)
    }

    // MARK: - 3. Smart Audio Coexistence: Consecutive Voice, Background Task Ownership & Mic Guard

    @Test("Consecutive short voice messages preserve resume intent while paused/idle stays false")
    func consecutiveVoiceInterruptionsPreserveResumeIntent() {
        // Playing -> began #1 -> ended #1 (recovery task scheduled, interrupted=false, silenced=false) -> began #2 50ms later
        #expect(AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
            currentlyPlaying: false,
            previouslyPlayingBeforeInterruption: true,
            alreadyInterruptedOrSilenced: false,
            hasPendingRecovery: true
        ) == true)

        // Genuinely paused (no pending recovery, not already interrupted) must NEVER auto-resume
        #expect(AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
            currentlyPlaying: false,
            previouslyPlayingBeforeInterruption: true,
            alreadyInterruptedOrSilenced: false,
            hasPendingRecovery: false
        ) == false)

        // User explicitly paused during interruption (previouslyPlayingBeforeInterruption cleared to false)
        #expect(AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
            currentlyPlaying: false,
            previouslyPlayingBeforeInterruption: false,
            alreadyInterruptedOrSilenced: true,
            hasPendingRecovery: true
        ) == false)

        // Entering background with pending interruption recovery must not deactivate audio session
        #expect(!AudioSessionActivationPolicy.shouldDeactivateOnBackground(
            isPlaying: false,
            hasPendingHeadphoneAutoResume: false,
            hasPendingInterruptionRecovery: true
        ))
    }

    @Test("OwnedBackgroundTaskTracker prevents cancelled old task defer/expiry from killing new task and leaks zero tokens")
    func ownedBackgroundTaskTrackerIsolatesOldAndNewTasks() {
        var tracker = OwnedBackgroundTaskTracker<Int>()
        let oldOwner = UUID()
        let newOwner = UUID()

        #expect(tracker.begin(ownerID: oldOwner, token: 101) == nil)
        #expect(tracker.isCurrent(ownerID: oldOwner))
        #expect(tracker.activeTokens == [101])

        // New task supersedes old task: returns old token 101 to end immediately
        let superseded = tracker.begin(ownerID: newOwner, token: 202)
        #expect(superseded == 101)
        #expect(!tracker.isCurrent(ownerID: oldOwner))
        #expect(tracker.isCurrent(ownerID: newOwner))
        #expect(tracker.activeTokens == [202])

        // Delayed old task defer executes AFTER new task started: must NOT touch newOwner or token 202!
        let oldFinishReturn = tracker.finish(ownerID: oldOwner, token: 101)
        #expect(oldFinishReturn == nil)
        #expect(tracker.isCurrent(ownerID: newOwner))
        #expect(tracker.activeTokens == [202])

        // New task finishes cleanly: returns 202 once, zero leaks remaining
        #expect(tracker.finish(ownerID: newOwner, token: 202) == 202)
        #expect(tracker.finish(ownerID: newOwner, token: 202) == nil)
        #expect(tracker.current == nil)
        #expect(tracker.activeTokens.isEmpty)
    }

    @Test("Coexistence watcher never hijacks active voice recording and distinguishes media-stopped recovery")
    func watcherNeverHijacksMicAndRecoversCleanlyWhenMediaStops() {
        // Active voice recording (interrupted=true, sawOtherAudioActive=false): NEVER hijack even after 10 silent ticks
        #expect(!AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
            consecutiveSilentTicks: 10,
            otherAudioPlaying: false,
            smartCoexistence: true,
            sawOtherAudioActive: false,
            isAudioSessionInterrupted: true,
            hasVoiceMicRoute: false,
            secondaryAudioShouldBeSilenced: false,
            allowMediaStoppedWhileInterrupted: true
        ))

        // Active voice mic route or silence hint: NEVER hijack even if other audio was seen before
        #expect(!AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
            consecutiveSilentTicks: 5,
            otherAudioPlaying: false,
            smartCoexistence: true,
            sawOtherAudioActive: true,
            isAudioSessionInterrupted: false,
            hasVoiceMicRoute: true,
            secondaryAudioShouldBeSilenced: false,
            allowMediaStoppedWhileInterrupted: true
        ))
        #expect(!AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
            consecutiveSilentTicks: 5,
            otherAudioPlaying: false,
            smartCoexistence: true,
            sawOtherAudioActive: true,
            isAudioSessionInterrupted: false,
            hasVoiceMicRoute: false,
            secondaryAudioShouldBeSilenced: true,
            allowMediaStoppedWhileInterrupted: true
        ))

        // Media app genuinely played audio and stopped without sending .ended:
        // needs extra confirmation tick (3 ticks) when still interrupted
        #expect(!AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
            consecutiveSilentTicks: 2,
            otherAudioPlaying: false,
            smartCoexistence: true,
            sawOtherAudioActive: true,
            isAudioSessionInterrupted: true,
            hasVoiceMicRoute: false,
            secondaryAudioShouldBeSilenced: false,
            allowMediaStoppedWhileInterrupted: true
        ))
        #expect(AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
            consecutiveSilentTicks: 3,
            otherAudioPlaying: false,
            smartCoexistence: true,
            sawOtherAudioActive: true,
            isAudioSessionInterrupted: true,
            hasVoiceMicRoute: false,
            secondaryAudioShouldBeSilenced: false,
            allowMediaStoppedWhileInterrupted: true
        ))
    }

    // MARK: - 4. PlatformLoginSession Stage Logging Guard

    @Test("PlatformLoginSession never logs 登录成功 before account persistence completes")
    func loginSessionLogsStagesNotPrematureSuccess() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Shared/PlatformLoginSession.swift"), encoding: .utf8)
        #expect(!src.contains("登录成功，"))
        #expect(src.contains("授权已返回"))
        #expect(src.contains("账号保存完成"))
        #expect(src.contains("歌单能力="))
        #expect(src.contains("歌词能力="))
    }

    @Test("AggregateMode.toggle does not call adoptBase unconditionally when enabling a secondary platform")
    func aggregateTogglePreservesPrimaryPlatform() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Core/Storage/AggregateMode.swift"), encoding: .utf8)
        #expect(src.contains("if !account.hasAuthCookie {\n                await adoptBase()\n            }"))
        #expect(src.contains("if item.provider == account.provider {\n                await adoptBase()\n            }"))
    }

    @MainActor
    @Test("PlaylistContent defaults to newest-first and temporary A-Z sort never overwrites persisted sort order")
    func playlistDefaultSortAndTemporaryAZJump() throws {
        let suiteName = "coda.test.sort.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let playlistID = 987654321
        let model = PlaylistContent(playlistID: playlistID, snapshots: nil, sortDefaults: defaults)
        #expect(model.sortOrder == .addedNewestFirst)

        // Tapping A-Z bar switches temporarily without persisting to UserDefaults
        model.applyTemporarySortOrder(.songName)
        #expect(model.sortOrder == .songName)
        #expect(defaults.string(forKey: PlaylistContent.sortStorageKey(for: playlistID)) == nil)

        // Reopening the playlist stays in default 添加时间（由新到旧）!
        let reopened = PlaylistContent(playlistID: playlistID, snapshots: nil, sortDefaults: defaults)
        #expect(reopened.sortOrder == .addedNewestFirst)

        // Explicit user selection still persists
        reopened.sortOrder = .artistName
        #expect(defaults.string(forKey: PlaylistContent.sortStorageKey(for: playlistID)) == PlaylistTrackSort.artistName.rawValue)

        // LikedSongsView reads content.tracks rather than double-sorting via content.orderedTracks
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let likedSrc = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/LikedSongsView.swift"), encoding: .utf8)
        #expect(likedSrc.contains("shown.map(\\.content.tracks)"))
        #expect(!likedSrc.contains("shown.map(\\.content.orderedTracks)"))
    }

    @Test("Liked playlist cover strips #coda-liked-cover and renders unobstructed original image without center white heart")
    func likedCoverDoesNotDrawCenterWhiteHeart() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-img-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Build a solid dark-red 64x64 PNG so any white heart drawn in the center would spike green channel > 200
        let side = 64
        let ctx = try #require(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.65, green: 0.08, blue: 0.08, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let cg = try #require(ctx.makeImage())
        let rep = NSBitmapImageRep(cgImage: cg)
        let pngData = try #require(rep.representation(using: .png, properties: [:]))

        let cache = ImageCache(directory: tempDir, offlineArtwork: { _ in pngData })
        let legacyMarkedURL = try #require(URL(string: "https://p3.music.126.net/test-cat-cover.jpg#coda-liked-cover"))
        #expect(legacyMarkedURL.isLikedPlaylistCover)

        let loaded = try #require(await cache.image(for: legacyMarkedURL))
        let renderedCG = try #require(loaded.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let renderedRep = NSBitmapImageRep(cgImage: renderedCG)
        let centerColor = try #require(renderedRep.colorAt(x: side / 2, y: side / 2)?.usingColorSpace(.deviceRGB))
        // Clean original dark red cover: center must NOT be bright white (>0.8) from a heart overlay!
        #expect(centerColor.greenComponent < 0.25)
        #expect(centerColor.blueComponent < 0.25)
    }
}
