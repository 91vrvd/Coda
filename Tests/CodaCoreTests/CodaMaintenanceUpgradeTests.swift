import Foundation
import Testing
@testable import CodaCore

@Suite("Coda 1.6.4 Maintenance Upgrades")
struct CodaMaintenanceUpgradeTests {
    // MARK: - Bluetooth & Volume Routing Policy

    @Test("System volume slider is controllable on Bluetooth A2DP and CarAudio when writable")
    func bluetoothVolumeControllable() {
        let bt = BluetoothVolumeRoutingPolicy.evaluate(
            ports: [.bluetoothA2DP],
            deviceName: "Car BT",
            sliderIsEnabled: true,
            sliderIsHidden: false,
            sliderWidth: 180
        )
        #expect(bt == .systemControllable(routeLabel: "蓝牙"))

        let car = BluetoothVolumeRoutingPolicy.evaluate(
            ports: [.carAudio],
            deviceName: "My CarPlay",
            sliderIsEnabled: true,
            sliderIsHidden: false,
            sliderWidth: 180
        )
        #expect(car == .systemControllable(routeLabel: "车载"))
    }

    @Test("External fixed-volume outputs honestly downgrade to read-only notice")
    func externalVolumeFixedHonestNotice() {
        let carFixed = BluetoothVolumeRoutingPolicy.evaluate(
            ports: [.carAudio],
            deviceName: "BMW iDrive",
            sliderIsEnabled: false,
            sliderIsHidden: false,
            sliderWidth: 180
        )
        if case let .externalHardwareControlled(name, reason) = carFixed {
            #expect(name == "BMW iDrive")
            #expect(reason.contains("方向盘") || reason.contains("车机"))
        } else {
            Issue.record("Expected externalHardwareControlled for disabled car slider")
        }

        let hdmiFixed = BluetoothVolumeRoutingPolicy.evaluate(
            ports: [.hdmi],
            deviceName: "LivingRoom TV",
            sliderIsEnabled: true,
            sliderIsHidden: true,
            sliderWidth: 0
        )
        if case let .externalHardwareControlled(name, reason) = hdmiFixed {
            #expect(name == "LivingRoom TV")
            #expect(reason.contains("HDMI"))
        } else {
            Issue.record("Expected externalHardwareControlled for hidden HDMI slider")
        }
    }

    @Test("Interruption recovery retries while HFP voice route is still releasing")
    func interruptionRetryPolicy() {
        #expect(BluetoothVolumeRoutingPolicy.shouldRetryInterruptionRecovery(
            attempt: 1, maxAttempts: 4, isInterrupted: false,
            wasPlayingBeforeInterruption: true, hasVoiceMicRoute: true, otherAudioPlaying: false
        ))
        #expect(!BluetoothVolumeRoutingPolicy.shouldRetryInterruptionRecovery(
            attempt: 4, maxAttempts: 4, isInterrupted: false,
            wasPlayingBeforeInterruption: true, hasVoiceMicRoute: true, otherAudioPlaying: false
        ))
        #expect(!BluetoothVolumeRoutingPolicy.shouldRetryInterruptionRecovery(
            attempt: 1, maxAttempts: 4, isInterrupted: true,
            wasPlayingBeforeInterruption: true, hasVoiceMicRoute: true, otherAudioPlaying: false
        ))
        #expect(!BluetoothVolumeRoutingPolicy.shouldRetryInterruptionRecovery(
            attempt: 1, maxAttempts: 4, isInterrupted: false,
            wasPlayingBeforeInterruption: true, hasVoiceMicRoute: false, otherAudioPlaying: false
        ))
    }

    // MARK: - Unified 5-Mode Cycle

    @Test("5 playback modes form a complete single-tap cycle")
    func playbackModeSingleTapCycle() {
        var mode: PlaybackMode = .sequential
        var visited: [PlaybackMode] = [mode]
        for _ in 0..<5 {
            mode = mode.nextExternalCycle
            visited.append(mode)
        }
        #expect(visited == [.sequential, .listLoop, .singleLoop, .shuffle, .roaming, .sequential])
    }

    // MARK: - Platform Cloud Sync Capabilities, Outbox & NetEase Weblog

    @Test("Cloud sync capability matrix honestly differentiates platforms")
    func cloudSyncCapabilitiesHonest() {
        let netease = PlatformCloudSyncCapability.capability(for: .netease)
        #expect(netease.uploadsPlaybackLog)
        #expect(netease.usesNativeNeteaseFallback)

        let qq = PlatformCloudSyncCapability.capability(for: .qq)
        #expect(!qq.uploadsPlaybackLog)
        #expect(!qq.uploadsRecentPlay)
        #expect(qq.pullsRankingsAndStats)

        let bodian = PlatformCloudSyncCapability.capability(for: .bodian)
        #expect(!bodian.uploadsPlaybackLog)
        #expect(bodian.uploadsRecentPlay)
    }

    @Test("Outbox deduplication, account isolation, backoff, and auth failure detection")
    @MainActor
    func cloudSyncOutboxSafety() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let item1 = CloudSyncOutboxItem(
            eventID: UUID(),
            kind: .playbackLog,
            providerRaw: MusicProvider.netease.rawValue,
            accountUserID: "12345",
            trackID: 99,
            trackName: "Song A",
            sourceID: 1,
            heardSeconds: 120,
            durationSeconds: 200,
            completed: false,
            playedAt: now,
            nextRetryAt: now
        )
        let dupWindow = CloudSyncOutboxItem(
            eventID: UUID(),
            kind: .playbackLog,
            providerRaw: MusicProvider.netease.rawValue,
            accountUserID: "12345",
            trackID: 99,
            trackName: "Song A",
            sourceID: 1,
            heardSeconds: 125,
            durationSeconds: 200,
            completed: false,
            playedAt: now.addingTimeInterval(6),
            nextRetryAt: now
        )
        #expect(PlatformCloudSyncManager.isDuplicateOutboxItem(dupWindow, in: [item1]))
        #expect(PlatformCloudSyncManager.canSubmit(item: item1, activeAccountUserID: "12345"))
        #expect(!PlatformCloudSyncManager.canSubmit(item: item1, activeAccountUserID: "67890"))
        #expect(!PlatformCloudSyncManager.canSubmit(item: item1, activeAccountUserID: nil))
        #expect(PlatformCloudSyncManager.backoffDelay(forAttempt: 1) == 30)
        #expect(PlatformCloudSyncManager.backoffDelay(forAttempt: 2) == 60)
        #expect(PlatformCloudSyncManager.backoffDelay(forAttempt: 8) <= 3600)
        #expect(PlatformCloudSyncManager.isAuthFailureMessage("auth-required: 请重新登录"))
        #expect(PlatformCloudSyncManager.isAuthFailureMessage("返回错误（301）"))
        #expect(!PlatformCloudSyncManager.isAuthFailureMessage("network timeout"))
    }

    @Test("NetEase weblog payload produces valid JSON array")
    func neteaseWeblogPayload() throws {
        let payload = NeteaseCloudScrobbleClient.WeblogPayload(
            songID: 186016,
            sourceID: 3778678,
            heardSeconds: 180,
            completed: true,
            isWifi: true
        )
        let jsonText = try payload.makeLogsJSON()
        let parsed = try JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as? [[String: Any]]
        #expect(parsed?.count == 1)
        #expect(parsed?.first?["action"] as? String == "play")
        let inner = parsed?.first?["json"] as? [String: Any]
        #expect(inner?["id"] as? Int == 186016)
        #expect(inner?["time"] as? Int == 180)
        #expect(inner?["end"] as? String == "playend")
        #expect(inner?["wifi"] as? Int == 1)
    }

    // MARK: - Listening Report Day Period, Albums, Cross-Source Dedup & CSV

    @Test("ListeningReport computes day hourly buckets, album ranking, cross-source dedup, and UTF-8 CSV")
    @MainActor
    func listeningReportUpgrades() throws {
        let cal = Calendar(identifier: .gregorian)
        let anchor = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 15, minute: 0))!
        let song1 = ProviderSong(
            id: 101,
            name: "晴天",
            artists: "周杰伦",
            album: "叶惠美",
            coverURL: nil,
            duration: 269,
            reference: .netease
        )
        let song2 = ProviderSong(
            id: 202,
            name: "晴天",
            artists: "周杰伦",
            album: "叶惠美",
            coverURL: nil,
            duration: 269,
            reference: .netease
        )
        let track1 = Track(
            id: 101,
            song: song1,
            artists: [ArtistRef(id: 1, name: "周杰伦")],
            album: AlbumRef(id: 10, name: "叶惠美", picUrl: nil)
        )
        let track2 = Track(
            id: 202,
            song: song2,
            artists: [ArtistRef(id: 1, name: "周杰伦")],
            album: AlbumRef(id: 10, name: "叶惠美", picUrl: nil)
        )
        let ev1 = ListeningEvent(id: UUID(), trackID: 101, startedAt: anchor, seconds: 100, duration: 269)
        let ev2 = ListeningEvent(id: UUID(), trackID: 202, startedAt: anchor.addingTimeInterval(4), seconds: 220, duration: 269)
        let tracks = [101: track1, 202: track2]

        let report = ListeningReport(events: [ev1, ev2], tracks: tracks, period: .day, offset: 0, now: anchor, calendar: cal)
        #expect(report.bucketUnit == .hour)
        #expect(report.deduplicatedCount == 1)
        #expect(Int(report.totalSeconds.rounded()) == 220)
        #expect(report.albums.count == 1)
        #expect(report.albums.first?.name == "叶惠美")
        #expect(report.providers.first?.plays == 1)
        #expect(report.providers.first?.songCount == 1)

        let csv = ListeningReport.exportCSV(
            events: [ev2],
            tracks: tracks,
            eventDevices: [:],
            devices: [ListeningDevice(id: "d1", name: "iPhone", kind: .iPhone)]
        )
        #expect(csv.hasPrefix("\u{FEFF}时间,歌名,歌手,专辑,平台,实听秒数,计入播放,来源设备"))
        #expect(csv.contains("\"晴天\""))
        #expect(csv.contains("\"叶惠美\""))
    }

    // MARK: - iOS 16 SF Symbol Compatibility

    @Test("CodaSymbols selects iOS 16 compatible recognition icon on older OS")
    func codaSymbolsCompat() {
        #expect(CodaSymbols.songRecognition(isIOS17OrLater: true) == "waveform.badge.magnifyingglass")
        #expect(CodaSymbols.songRecognition(isIOS17OrLater: false) == "waveform.and.magnifyingglass")
    }
}
