import CoreGraphics
import Foundation
import Testing
@testable import CodaCore

private func makeTestTrack(_ id: Int, name: String? = nil) throws -> Track {
    let payload: [String: Any] = ["id": id, "name": name ?? "Song \(id)", "dt": 180_000]
    return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: payload))
}

@Suite("CodaTweak v2.6 parity helpers")
struct CodaTweakParityTests {
    @Test func customBackgroundCenterClampsWithOverscan() {
        let clampedLow = CustomBackgroundStore.clampedCenter(
            scale: 1.0,
            centerX: -1.0,
            centerY: -1.0,
            imageSize: CGSize(width: 1000, height: 2000),
            viewportSize: CGSize(width: 390, height: 844),
            overscan: 4.0
        )
        #expect(clampedLow.x >= 0.0 && clampedLow.x <= 1.0)
        #expect(clampedLow.y >= 0.0 && clampedLow.y <= 1.0)

        let frame = CustomBackgroundStore.imageFrame(
            imageSize: CGSize(width: 1000, height: 2000),
            viewportSize: CGSize(width: 390, height: 844),
            scale: 1.0,
            centerX: 0.0,
            centerY: 1.0,
            overscan: 4.0
        )
        #expect(frame.minX <= -3.9)
        #expect(frame.maxX >= 393.9)
        #expect(frame.minY <= -3.9)
        #expect(frame.maxY >= 847.9)
    }

    @Test func widgetGroupResolutionFollowsAltThenProfileThenFallback() {
        let fromAlt = WidgetSyncBridge.resolvedGroupID(
            fallback: "group.wow.caicai.coda",
            altAppGroups: ["group.alt.TEAM"],
            profileGroups: ["group.profile.other"]
        )
        #expect(fromAlt.id == "group.alt.TEAM")
        #expect(fromAlt.source == "alt")

        let fromProfilePreferred = WidgetSyncBridge.resolvedGroupID(
            fallback: "group.wow.caicai.coda",
            altAppGroups: nil,
            profileGroups: ["group.other", "group.wow.caicai.coda"]
        )
        #expect(fromProfilePreferred.id == "group.wow.caicai.coda")
        #expect(fromProfilePreferred.source == "profile")

        let fromProfileFirst = WidgetSyncBridge.resolvedGroupID(
            fallback: "group.wow.caicai.coda",
            altAppGroups: nil,
            profileGroups: ["group.custom.cert"]
        )
        #expect(fromProfileFirst.id == "group.custom.cert")
        #expect(fromProfileFirst.source == "profile")

        let fallback = WidgetSyncBridge.resolvedGroupID(
            fallback: "group.wow.caicai.coda",
            altAppGroups: nil,
            profileGroups: nil
        )
        #expect(fallback.id == "group.wow.caicai.coda")
        #expect(fallback.source == "fallback")
    }

    @Test func widgetLyricScheduleSortsDropsBlanksAndMatchesLeadDirection() throws {
        let lines = [
            LyricLine(id: 2, time: 12.345, text: "Second line"),
            LyricLine(id: 1, time: 2.0, text: "  First line  "),
            LyricLine(id: 3, time: 5.0, text: "   ")
        ]
        // Positive offset (+0.5s) makes lyrics appear 0.5s earlier (`time - offset`).
        let leadJSON = WidgetSyncBridge.encodeLyricScheduleJSON(lines: lines, offset: 0.5)
        let leadRaw = try #require(try JSONSerialization.jsonObject(with: Data(leadJSON.utf8)) as? [[Any]])
        #expect(leadRaw.count == 2)
        #expect((leadRaw[0][0] as? Double) == 1.5)
        #expect((leadRaw[0][1] as? String) == "First line")
        #expect((leadRaw[1][0] as? Double) == 11.85)
        #expect((leadRaw[1][1] as? String) == "Second line")

        // Zero offset preserves raw timestamps; negative offset delays them.
        let zeroJSON = WidgetSyncBridge.encodeLyricScheduleJSON(lines: [LyricLine(id: 1, time: 10.0, text: "Ten")], offset: 0)
        let zeroRaw = try #require(try JSONSerialization.jsonObject(with: Data(zeroJSON.utf8)) as? [[Any]])
        #expect((zeroRaw[0][0] as? Double) == 10.0)

        let lagJSON = WidgetSyncBridge.encodeLyricScheduleJSON(lines: [LyricLine(id: 1, time: 10.0, text: "Ten")], offset: -0.5)
        let lagRaw = try #require(try JSONSerialization.jsonObject(with: Data(lagJSON.utf8)) as? [[Any]])
        #expect((lagRaw[0][0] as? Double) == 10.5)
    }

    @Test func widgetAdjacentTrackPredictionMatchesRepeatModes() throws {
        let queue = try [makeTestTrack(1), makeTestTrack(2), makeTestTrack(3)]

        let listed = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 0, repeatMode: .off, queueOrder: .listed)
        #expect(listed.prev == nil)
        #expect(listed.next?.id == 2)
        #expect(listed.repeatModeCode == 0)

        let repeatAll = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 0, repeatMode: .all, queueOrder: .listed)
        #expect(repeatAll.prev?.id == 3)
        #expect(repeatAll.next?.id == 2)
        #expect(repeatAll.repeatModeCode == 1)

        let repeatOne = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, repeatMode: .one, queueOrder: .listed)
        #expect(repeatOne.prev?.id == 1)
        #expect(repeatOne.next?.id == 2)
        #expect(repeatOne.repeatModeCode == 2)

        let shuffled = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, repeatMode: .all, queueOrder: .shuffled)
        #expect(shuffled.prev == nil)
        #expect(shuffled.next == nil)

        // Inserted play-next track takes priority over queue order (except single-loop).
        let inserted = try makeTestTrack(99)
        let withInserted = WidgetSyncBridge.predictAdjacentTracks(
            queue: queue, currentIndex: 0, playbackMode: .listLoop, playNextList: [inserted]
        )
        #expect(withInserted.next?.id == 99)

        let singleLoopInserted = WidgetSyncBridge.predictAdjacentTracks(
            queue: queue, currentIndex: 0, playbackMode: .singleLoop, playNextList: [inserted]
        )
        #expect(singleLoopInserted.next?.id == 1)
    }

    @Test @MainActor func widgetDefaultsMatchCodaTweakV26() {
        #expect(WidgetBackgroundMode.blend.rawValue == 3)
        #expect(WidgetSpinMode.off.rawValue == 0)
        #expect(WidgetSpinMode.regular.rawValue == 2)
        #expect(WidgetSpinMode.faster.rawValue == 1)
    }

    @Test func listeningReportFiltersAllLocalAndCloudScopes() {
        let now = Date()
        let eLocal = ListeningEvent(id: UUID(), trackID: 1, startedAt: now, seconds: 120, duration: 180)
        let eSynced = ListeningEvent(id: UUID(), trackID: 2, startedAt: now, seconds: 240, duration: 240)
        let eImport = ListeningEvent(id: UUID(), trackID: 3, startedAt: now, seconds: 90, duration: 180)
        let map: [UUID: String] = [
            eLocal.id: "dev-mac",
            eSynced.id: "dev-iphone",
            eImport.id: "\(ListeningLog.importedDevicePrefix)netease"
        ]
        let all = [eLocal, eSynced, eImport]
        #expect(ListeningReportView.filterEvents(all, eventDevices: map, ownDeviceID: "dev-mac", filter: .all).count == 3)
        #expect(ListeningReportView.filterEvents(all, eventDevices: map, ownDeviceID: "dev-mac", filter: .localOnly).map(\.id) == [eLocal.id])
        #expect(ListeningReportView.filterEvents(all, eventDevices: map, ownDeviceID: "dev-mac", filter: .cloudOnly).map(\.id) == [eSynced.id, eImport.id])
    }

    @Test func crashReporterBuildsURLAndPreventsSpam() {
        let report = PendingCrashReport(
            id: "1",
            fingerprint: "abc12345",
            timestamp: "2026-12-26T23:50:00Z",
            kind: "NSException",
            detail: "This task has already been stopped",
            appVersion: "1.5.1",
            gitCommit: "ae6e1f0",
            osVersion: "iOS 18.0",
            deviceSummary: "iPhone"
        )
        let url = CrashReportManager.buildGitHubIssueURL(report: report, repository: "Wow-CaiCai/Coda")
        #expect(url != nil)
        #expect(url?.absoluteString.contains("github.com/Wow-CaiCai/Coda/issues/new") == true)
        #expect(url?.absoluteString.contains("abc12345") == true)

        let now = Date()
        #expect(CrashReportManager.shouldAutoPrompt(fingerprint: "abc", promptDisabled: true, lastFingerprint: nil, lastPromptDate: nil, now: now) == false)
        #expect(CrashReportManager.shouldAutoPrompt(fingerprint: "abc", promptDisabled: false, lastFingerprint: "abc", lastPromptDate: now.addingTimeInterval(-3600), now: now) == false)
        #expect(CrashReportManager.shouldAutoPrompt(fingerprint: "abc", promptDisabled: false, lastFingerprint: "abc", lastPromptDate: now.addingTimeInterval(-90_000), now: now) == true)
        #expect(CrashReportManager.shouldAutoPrompt(fingerprint: "xyz", promptDisabled: false, lastFingerprint: "abc", lastPromptDate: now.addingTimeInterval(-60), now: now) == true)
    }

    @Test func listenTogetherCompensationAndDriftThreshold() {
        let pos = ListenTogetherService.compensatedPosition(position: 30, isPlaying: true, sentAt: 100, now: 103.5, duration: 200)
        #expect(abs(pos - 33.5) < 0.01)
        let pausedPos = ListenTogetherService.compensatedPosition(position: 30, isPlaying: false, sentAt: 100, now: 110, duration: 200)
        #expect(abs(pausedPos - 30.0) < 0.01)
        #expect(ListenTogetherService.shouldSeek(localPosition: 30, targetPosition: 31.0) == false)
        #expect(ListenTogetherService.shouldSeek(localPosition: 30, targetPosition: 32.2) == true)

        let invite = ListenTogetherService.makeInviteURL(serverURL: "https://room.example.workers.dev", roomCode: "123456")
        #expect(invite?.scheme == "coda")
        #expect(invite?.host == "listen-together")
        #expect(invite?.absoluteString.contains("room=123456") == true)
    }

    @Test func customFallbackOfficialDefaultAndToggleWork() {
        let suiteName = "coda.test.fallback.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        #expect(PlaybackEnhancements.allowsCustomFallbackOfficial(defaults) == true)
        defaults.set(false, forKey: PlaybackEnhancements.customFallbackOfficial)
        #expect(PlaybackEnhancements.allowsCustomFallbackOfficial(defaults) == false)
    }
}
