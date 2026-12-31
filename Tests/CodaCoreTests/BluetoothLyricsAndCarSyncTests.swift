import AudioToolbox
import Foundation
import Testing
@testable import CodaCore

@Suite("Bluetooth Device Lyrics Switch, Call Interruption & Folia Bidirectional Sync")
struct BluetoothLyricsAndCarSyncTests {

    // MARK: - 1. Independent "蓝牙设备显示歌词" Switch & Residual Clearing

    @Test("Closing Bluetooth lyrics NEVER leaks Lock Screen lyrics over Bluetooth AVRCP")
    func bluetoothOffBlocksLockScreenLeak() {
        // Synthetic copyright-free track metadata & lyric line
        let display = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: "夜航测试曲 Alpha",
            baseArtist: "Coda Synthetic Lab",
            baseAlbum: "Test Suite EP",
            lyricLine: "星河映过前风挡",
            lockScreenEnabled: true,          // Lock Screen text lyrics is ON by default on iOS!
            lockScreenMode: .artist,
            carBluetoothEnabled: false,       // Independent "蓝牙设备显示歌词" is OFF
            carBluetoothMode: .title,
            isBluetoothOrCar: true,           // Connected to car Bluetooth
            isPlaying: true
        )
        #expect(display.title == "夜航测试曲 Alpha")
        #expect(display.artist == "Coda Synthetic Lab")
        #expect(display.album == "Test Suite EP")

        // When Bluetooth lyrics is OFF (and cover lyrics is OFF), boundary lyric timer must NOT schedule
        #expect(!NowPlayingManager.shouldScheduleMetadataLyricBoundary(
            enhancedFeaturesEnabled: true,
            isPlaying: true,
            isBluetoothRoute: true,
            bluetoothDeviceLyricsEnabled: false,
            isCarPlay: false,
            carPlayLyricsEnabled: false,
            lockScreenLyricsEnabled: true,
            lockScreenCoverLyricsEnabled: false,
            lowPowerMode: false
        ))
    }

    @Test("Lifecycle: connect -> toggle during playback -> track switch -> disconnect -> reconnect")
    func bluetoothLyricsFullLifecycle() {
        let trackA = (title: "风行序曲", artist: "合成乐团 A", album: "测试辑一")
        let trackB = (title: "海湾微光", artist: "合成乐团 B", album: "测试辑二")

        // Step 1: Before connecting Bluetooth (phone speaker), Lock Screen lyrics works normally
        let beforeBT = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: trackA.title, baseArtist: trackA.artist, baseAlbum: trackA.album,
            lyricLine: "第一句合成歌词",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: false, isPlaying: true
        )
        #expect(beforeBT.title == trackA.title)
        #expect(beforeBT.artist == "第一句合成歌词")

        // Step 2: Connect car Bluetooth while switch is OFF -> immediately strips pre-BT Lock Screen lyric & forces clear
        let onConnect = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: trackA.title, baseArtist: trackA.artist, baseAlbum: trackA.album,
            lyricLine: "第一句合成歌词",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: true, isPlaying: true
        )
        #expect(onConnect.title == trackA.title)
        #expect(onConnect.artist == trackA.artist)
        #expect(NowPlayingManager.shouldForceClearResidualBluetoothLyrics(
            isBluetoothRoute: true,
            bluetoothDeviceLyricsEnabled: false,
            forceRepublish: false,
            currentPublishedTitle: beforeBT.title,
            currentPublishedArtist: beforeBT.artist,
            baseTitle: trackA.title,
            baseArtist: trackA.artist
        ))

        // Step 3: Toggle ON while playing on car Bluetooth -> car gets lyrics
        let toggledOn = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: trackA.title, baseArtist: trackA.artist, baseAlbum: trackA.album,
            lyricLine: "第二句合成歌词",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: true, carBluetoothMode: .title,
            isBluetoothOrCar: true, isPlaying: true
        )
        #expect(toggledOn.title == "第二句合成歌词")
        #expect(toggledOn.artist == "\(trackA.title) - \(trackA.artist)")

        // Step 4: Toggle OFF while playing -> immediately restores real title/artist & forces residual clear
        let toggledOff = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: trackA.title, baseArtist: trackA.artist, baseAlbum: trackA.album,
            lyricLine: "第二句合成歌词",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: true, isPlaying: true
        )
        #expect(toggledOff.title == trackA.title)
        #expect(toggledOff.artist == trackA.artist)
        #expect(NowPlayingManager.shouldForceClearResidualBluetoothLyrics(
            isBluetoothRoute: true,
            bluetoothDeviceLyricsEnabled: false,
            forceRepublish: true,
            currentPublishedTitle: toggledOn.title,
            currentPublishedArtist: toggledOn.artist,
            baseTitle: trackA.title,
            baseArtist: trackA.artist
        ))

        // Step 5: Track switch on car Bluetooth while switch is OFF -> real Track B metadata directly
        let afterSwitch = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: trackB.title, baseArtist: trackB.artist, baseAlbum: trackB.album,
            lyricLine: "新歌第一句词",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: true, isPlaying: true
        )
        #expect(afterSwitch.title == trackB.title)
        #expect(afterSwitch.artist == trackB.artist)

        // Step 6: Disconnect Bluetooth -> Lock Screen lyrics resumes automatically without changing user setting
        let disconnected = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: trackB.title, baseArtist: trackB.artist, baseAlbum: trackB.album,
            lyricLine: "新歌第二句词",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: false, isPlaying: true
        )
        #expect(disconnected.title == trackB.title)
        #expect(disconnected.artist == "新歌第二句词")

        // Step 7: Reconnect car Bluetooth while switch stays OFF -> clean real metadata + forced clear
        let reconnected = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: trackB.title, baseArtist: trackB.artist, baseAlbum: trackB.album,
            lyricLine: "新歌第三句词",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: true, isPlaying: true
        )
        #expect(reconnected.title == trackB.title)
        #expect(reconnected.artist == trackB.artist)
        #expect(NowPlayingManager.shouldForceClearResidualBluetoothLyrics(
            isBluetoothRoute: true,
            bluetoothDeviceLyricsEnabled: false,
            forceRepublish: true,
            currentPublishedTitle: trackB.title,
            currentPublishedArtist: trackB.artist,
            baseTitle: trackB.title,
            baseArtist: trackB.artist
        ))
    }

    @Test("Pure CarPlay remains independent from Bluetooth lyrics switch and does not leak Lock Screen lyrics")
    func pureCarPlayIndependentGating() {
        let carPlayOn = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: "曲目", baseArtist: "歌手", baseAlbum: "专辑",
            lyricLine: "CarPlay 歌词行",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: false, isPlaying: true,
            isCarPlay: true, carPlayLyricsEnabled: true
        )
        #expect(carPlayOn.title == "CarPlay 歌词行")

        let carPlayOff = NowPlayingManager.resolvedLiveLyricsDisplay(
            baseTitle: "曲目", baseArtist: "歌手", baseAlbum: "专辑",
            lyricLine: "CarPlay 歌词行",
            lockScreenEnabled: true, lockScreenMode: .artist,
            carBluetoothEnabled: false, carBluetoothMode: .title,
            isBluetoothOrCar: false, isPlaying: true,
            isCarPlay: true, carPlayLyricsEnabled: false
        )
        #expect(carPlayOff.title == "曲目")
        #expect(carPlayOff.artist == "歌手")
    }

    // MARK: - 2. Call / Third-Party Voice / Voice Message Interruption Recovery

    @Test("Paused music stays paused after system call, third-party voice call, or voice message")
    func pausedTrackNeverForceResumesAfterCallOrVoice() {
        // System phone call (with .shouldResume) while previously paused -> MUST stay paused
        #expect(!AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: false,
            hasShouldResumeOption: true,
            interruptionDuration: 120,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: false
        ))

        // Third-party VoIP call (e.g. WeChat 10 min, no .shouldResume) while previously paused -> MUST stay paused
        #expect(!AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: false,
            hasShouldResumeOption: false,
            interruptionDuration: 600,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: false
        ))

        // Car steering-wheel remote pause must NEVER arm headphone ear-removal auto-resume
        #expect(!HeadphoneAutoResumePolicy.shouldTreatRemotePauseAsEarRemoval(
            autoResumeEnabled: true,
            isHeadphonePort: true,
            isCarDevice: true
        ))
        // Non-car AirPods/headphones ear-removal still works as before
        #expect(HeadphoneAutoResumePolicy.shouldTreatRemotePauseAsEarRemoval(
            autoResumeEnabled: true,
            isHeadphonePort: true,
            isCarDevice: false
        ))
    }

    @Test("Previously playing music resumes cleanly after system call, long VoIP call, or voice message once HFP clears")
    func playingTrackResumesAfterCallOnceVoiceMicClears() {
        // While HFP voice mic is still tearing down, wait & retry (do not hijack)
        #expect(!AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: true,
            interruptionDuration: 45,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: true
        ))

        // After 10-min WeChat voice call (no .shouldResume) once HFP clears -> resumes Bluetooth music
        #expect(AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: false,
            interruptionDuration: 600,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: false
        ))

        // After short voice message (12s) -> resumes Bluetooth music
        #expect(AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: false,
            interruptionDuration: 12,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: false
        ))
    }

    // MARK: - 3. Folia Bidirectional Sync: Dedup, Receiver Identification & Live TCP Engine

    @Test("CommandId deduplication prevents duplicate remote execution within TTL window")
    func commandIdDeduplication() {
        let gate = FoliaRemoteSecurityGate()
        let t0 = Date()
        #expect(gate.shouldExecuteCommand(commandId: "seek-1", now: t0) == true)
        #expect(gate.shouldExecuteCommand(commandId: "seek-1", now: t0.addingTimeInterval(2.0)) == false)
        #expect(gate.shouldExecuteCommand(commandId: "seek-2", now: t0.addingTimeInterval(2.1)) == true)
        // After 15s TTL expires, same ID is allowed again
        #expect(gate.shouldExecuteCommand(commandId: "seek-1", now: t0.addingTimeInterval(20.0)) == true)
        // Legacy clients omitting commandId remain 100% compatible
        #expect(gate.shouldExecuteCommand(commandId: nil, now: t0) == true)
    }

    @Test("Receiver User-Agent classification distinguishes v0.2.1/v0.2.2 bidirectional seek from older read-only receivers")
    func receiverClassification() {
        let v022 = FoliaRemoteSecurityGate.classifyReceiverUserAgent("CodaCarFolia/0.2.2 (Android 7.1.1; 800x480)")
        #expect(v022.supportsBidirectionalSeek == true)
        #expect(v022.label.contains("v0.2.2"))

        let v021 = FoliaRemoteSecurityGate.classifyReceiverUserAgent("CodaCarFolia/0.2.1 (Android 7.1.1; 800x480)")
        #expect(v021.supportsBidirectionalSeek == true)
        #expect(v021.label.contains("v0.2.1"))

        let v020 = FoliaRemoteSecurityGate.classifyReceiverUserAgent("CodaCarFolia/0.2.0")
        #expect(v020.supportsBidirectionalSeek == false)

        let browser = FoliaRemoteSecurityGate.classifyReceiverUserAgent("Mozilla/5.0 AppleWebKit/537.36")
        #expect(browser.supportsBidirectionalSeek == false)
    }

    // MARK: - 4. Multi-Channel Surround (5.1/7.1 Atmos) Stereo Downmix Fix

    @Test("5.1 and 7.1 surround downmix folds Center lead vocal into stereo L+R instead of dropping it")
    func surround51And71DownmixPreservesCenterLeadVocal() throws {
        func measureCenterChannelStereoPeaks(channels: UInt32, applyDownmix: Bool) throws -> (configured: Bool, peakL: Float, peakR: Float) {
            var inFmt = AudioStreamBasicDescription(
                mSampleRate: 48_000,
                mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                mBytesPerPacket: channels * 4,
                mFramesPerPacket: 1,
                mBytesPerFrame: channels * 4,
                mChannelsPerFrame: channels,
                mBitsPerChannel: 32,
                mReserved: 0
            )
            var outFmt = AudioStreamBasicDescription(
                mSampleRate: 48_000,
                mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 8,
                mFramesPerPacket: 1,
                mBytesPerFrame: 8,
                mChannelsPerFrame: 2,
                mBitsPerChannel: 32,
                mReserved: 0
            )
            var conv: AudioConverterRef?
            let createStatus = AudioConverterNew(&inFmt, &outFmt, &conv)
            #expect(createStatus == noErr)
            let converter = try #require(conv)
            defer { AudioConverterDispose(converter) }

            let configured = applyDownmix
                ? AudioFileStreamProcessor.configureSurroundDownmix(
                    converter: converter,
                    inputFormat: inFmt,
                    outputFormat: outFmt,
                    fileStream: nil
                )
                : false

            let frameCount = 256
            var src = [Float](repeating: 0, count: frameCount * Int(channels))
            // Pure lead vocal placed strictly in Channel 2 (Center / FC) in FLAC/WAV 5.1 & 7.1 order
            for i in 0..<frameCount {
                src[i * Int(channels) + 2] = sin(2.0 * .pi * 440.0 * Float(i) / 48_000.0)
            }
            var dst = [Float](repeating: 0, count: frameCount * 2)
            var outSize = UInt32(dst.count * MemoryLayout<Float>.size)
            let convertStatus = src.withUnsafeBytes { sBuf in
                dst.withUnsafeMutableBytes { dBuf in
                    AudioConverterConvertBuffer(
                        converter,
                        UInt32(sBuf.count),
                        sBuf.baseAddress!,
                        &outSize,
                        dBuf.baseAddress!
                    )
                }
            }
            #expect(convertStatus == noErr)

            var peakL: Float = 0
            var peakR: Float = 0
            for i in 0..<frameCount {
                peakL = max(peakL, abs(dst[i * 2]))
                peakR = max(peakR, abs(dst[i * 2 + 1]))
            }
            return (configured, peakL, peakR)
        }

        // Baseline bug reproduction: without downmix, 5.1 Center vocal is completely dropped (0.0)
        let buggy51 = try measureCenterChannelStereoPeaks(channels: 6, applyDownmix: false)
        #expect(buggy51.peakL < 0.0001)
        #expect(buggy51.peakR < 0.0001)

        // Fixed 5.1 downmix: Center vocal is cleanly folded into both L & R channels
        let fixed51 = try measureCenterChannelStereoPeaks(channels: 6, applyDownmix: true)
        #expect(fixed51.configured == true)
        #expect(fixed51.peakL > 0.25)
        #expect(fixed51.peakR > 0.25)
        #expect(abs(fixed51.peakL - fixed51.peakR) < 0.001)

        // Fixed 7.1 downmix: Center vocal is also cleanly preserved
        let fixed71 = try measureCenterChannelStereoPeaks(channels: 8, applyDownmix: true)
        #expect(fixed71.configured == true)
        #expect(fixed71.peakL > 0.20)
        #expect(fixed71.peakR > 0.20)
        #expect(abs(fixed71.peakL - fixed71.peakR) < 0.001)

        // Fallback layout tag distinguishes FLAC/WAV channel order vs AAC channel order
        #expect(AudioFileStreamProcessor.fallbackInputChannelLayoutTag(channels: 6, formatID: kAudioFormatFLAC) == kAudioChannelLayoutTag_MPEG_5_1_A)
        #expect(AudioFileStreamProcessor.fallbackInputChannelLayoutTag(channels: 6, formatID: kAudioFormatMPEG4AAC) == kAudioChannelLayoutTag_MPEG_5_1_D)
        #expect(AudioFileStreamProcessor.fallbackInputChannelLayoutTag(channels: 8, formatID: kAudioFormatFLAC) == kAudioChannelLayoutTag_MPEG_7_1_C)
        #expect(AudioFileStreamProcessor.fallbackInputChannelLayoutTag(channels: 8, formatID: kAudioFormatMPEG4AAC) == kAudioChannelLayoutTag_MPEG_7_1_B)
    }

    // MARK: - 5. Zero-Tap Auto-Interconnect & Trusted Car Persistence

    @Test("Trusted car device persists across app restarts, authorizes across LAN IP changes, and revokes cleanly")
    func trustedCarDevicesPersistAcrossGateRestartsAndRevokeCleanly() throws {
        let suiteName = "wow.caicai.coda.test.trusted-car.\(UUID().uuidString)"
        let key = "folia.car.trustedDevices.test"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // First launch: pair & approve car once
        let gate1 = FoliaRemoteSecurityGate(persistenceDefaults: defaults, persistenceKey: key)
        gate1.setEnabled(true)
        let submit = gate1.submitPairing(code: gate1.currentPairingCode, deviceName: "Sylphy-v022", peerAddress: "172.20.10.3")
        guard case .pendingApproval(let reqId) = submit else {
            Issue.record("Expected pending approval, got \(submit)")
            return
        }
        let approved = try #require(gate1.approvePendingRequest(id: reqId))
        #expect(gate1.hasTrustedDevices == true)

        // Simulated relaunch: trusted car token survives and works on a new LAN IP once auto-armed
        let gate2 = FoliaRemoteSecurityGate(persistenceDefaults: defaults, persistenceKey: key)
        #expect(gate2.hasTrustedDevices == true)
        #expect(gate2.authorizedDevicesSnapshot.count == 1)
        if case .failure(let err) = gate2.validateAuthorized(bearerToken: approved.token, peerAddress: "192.168.50.18") {
            #expect(err == .remoteDisabled)
        } else {
            Issue.record("Disabled gate should reject before being armed")
        }
        gate2.setEnabled(true)
        if case .success(let dev) = gate2.validateAuthorized(bearerToken: approved.token, peerAddress: "192.168.50.18") {
            #expect(dev.deviceName == "Sylphy-v022")
        } else {
            Issue.record("Trusted car token should authorize across LAN IP changes after relaunch")
        }

        // Explicit revocation clears persisted storage permanently
        gate2.revokeAllDevices()
        let gate3 = FoliaRemoteSecurityGate(persistenceDefaults: defaults, persistenceKey: key)
        gate3.setEnabled(true)
        #expect(gate3.hasTrustedDevices == false)
        if case .failure(let err) = gate3.validateAuthorized(bearerToken: approved.token, peerAddress: "172.20.10.3") {
            #expect(err == .unauthorized)
        } else {
            Issue.record("Revoked token must no longer authorize after restart")
        }
    }

    @Test("CarAutoInterconnectPolicy auto-starts on car BT / hotspot / trusted Wi-Fi and respects manual stop")
    func carAutoInterconnectPolicyCoversBTWifiHotspotAndManualStop() {
        // Car BT connected -> auto-starts even on first drive before pairing
        #expect(CarAutoInterconnectPolicy.shouldAutoStartInterconnect(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: true,
            isHotspotInterfaceActive: false,
            isLocalWiFiActive: false,
            hasTrustedCarDevices: false,
            userExplicitlyStoppedInCurrentSession: false
        ) == true)

        // Hotspot or shared Wi-Fi with trusted car -> auto-starts with zero taps
        #expect(CarAutoInterconnectPolicy.shouldAutoStartInterconnect(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: false,
            isHotspotInterfaceActive: true,
            isLocalWiFiActive: false,
            hasTrustedCarDevices: true,
            userExplicitlyStoppedInCurrentSession: false
        ) == true)
        #expect(CarAutoInterconnectPolicy.shouldAutoStartInterconnect(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: false,
            isHotspotInterfaceActive: false,
            isLocalWiFiActive: true,
            hasTrustedCarDevices: true,
            userExplicitlyStoppedInCurrentSession: false
        ) == true)

        // Random Wi-Fi without any paired car -> does NOT auto-start unexpectedly
        #expect(CarAutoInterconnectPolicy.shouldAutoStartInterconnect(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: false,
            isHotspotInterfaceActive: false,
            isLocalWiFiActive: true,
            hasTrustedCarDevices: false,
            userExplicitlyStoppedInCurrentSession: false
        ) == false)

        // Manual stop in current session suppresses auto-restart until next session
        #expect(CarAutoInterconnectPolicy.shouldAutoStartInterconnect(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: true,
            isHotspotInterfaceActive: true,
            isLocalWiFiActive: true,
            hasTrustedCarDevices: true,
            userExplicitlyStoppedInCurrentSession: true
        ) == false)

        // Exiting Folia view keeps car interconnect alive while on car BT or receiver connected
        #expect(CarAutoInterconnectPolicy.shouldStopCastingOnExitingFolia(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: true,
            hasConnectedCarReceiver: false
        ) == false)
        #expect(CarAutoInterconnectPolicy.shouldStopCastingOnExitingFolia(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: false,
            hasConnectedCarReceiver: true
        ) == false)
        #expect(CarAutoInterconnectPolicy.shouldStopCastingOnExitingFolia(
            autoInterconnectEnabled: true,
            isCarBluetoothConnected: false,
            hasConnectedCarReceiver: false
        ) == true)
    }

    @Test("Live localhost TCP test of real FoliaCastNetworkEngine: SSE connect, pair, seek, dedup, stale-track 409, session_ended")
    func liveLocalhostNetworkEngineEndToEnd() async throws {
        let engine = FoliaCastNetworkEngine()
        engine.remoteGate.setEnabled(true)
        let code = engine.remoteGate.currentPairingCode
        let stateRevisionBox = LockedIntBox(1)
        let currentTrackIdBox = LockedStringBox("1001")
        let executedCommands = LockedArrayBox<String>()

        engine.broadcastState("{\"rev\":1,\"mode\":\"classic\",\"backgroundMode\":\"latent\",\"track\":{\"id\":\"1001\",\"title\":\"合成曲A\",\"artist\":\"CodaLab\",\"duration\":120},\"lines\":[],\"playing\":true,\"time\":10.0,\"rate\":1.0,\"duration\":120.0}")
        engine.broadcastClock("{\"time\":10.0,\"playing\":true,\"rate\":1.0,\"duration\":120.0,\"trackId\":\"1001\",\"rev\":1,\"seek\":false,\"bands\":[0,0,0,0,0,0]}")

        let connectedReceivers = LockedArrayBox<FoliaConnectedReceiverInfo>()
        let observedReceivers = LockedArrayBox<FoliaConnectedReceiverInfo>()
        engine.onReceiversChanged = { list in
            connectedReceivers.replace(with: list)
            if !list.isEmpty {
                observedReceivers.replace(with: list)
            }
        }

        engine.onRemoteCommand = { cmd, done in
            executedCommands.append(cmd.action)
            if cmd.action == "seek" {
                let activeTrack = currentTrackIdBox.get()
                if let expectedKey = cmd.trackKey, expectedKey != activeTrack {
                    done(false, "歌曲已切换，已忽略旧歌进度跳转", "STALE_TRACK", nil)
                    return
                }
                let rev = stateRevisionBox.increment()
                let t = cmd.seconds ?? 0
                let json = "{\"protocolVersion\":1,\"stateRevision\":\(rev),\"trackId\":\"\(activeTrack)\",\"time\":\(t),\"duration\":120,\"playing\":true,\"stageMode\":\"classic\",\"backgroundMode\":\"latent\",\"isLiked\":true,\"playbackMode\":\"listLoop\",\"playbackModeLabel\":\"循环\",\"queue\":[],\"audio\":{\"fxEnabled\":false,\"selectedPresetID\":\"builtin.flat\",\"selectedPresetName\":\"原声直通\",\"bassPunch\":0,\"detailExciter\":0,\"stereoWidth\":1,\"reverbKind\":\"关闭\",\"reverbWetMix\":0,\"spatialMode\":\"关闭\",\"spatialDepth\":0,\"semitones\":0,\"speed\":1,\"lowPowerBypassed\":false,\"presets\":[]}}"
                done(true, "ok", nil, json)
                return
            }
            let rev = stateRevisionBox.increment()
            let json = "{\"protocolVersion\":1,\"stateRevision\":\(rev),\"trackId\":\"\(currentTrackIdBox.get())\",\"time\":12,\"duration\":120,\"playing\":false,\"stageMode\":\"hanabi\",\"backgroundMode\":\"sora\",\"isLiked\":true,\"playbackMode\":\"shuffle\",\"playbackModeLabel\":\"随机\",\"queue\":[],\"audio\":{\"fxEnabled\":true,\"selectedPresetID\":\"builtin.deep_bass\",\"selectedPresetName\":\"超重低音\",\"bassPunch\":0.5,\"detailExciter\":0.2,\"stereoWidth\":1.2,\"reverbKind\":\"关闭\",\"reverbWetMix\":0,\"spatialMode\":\"关闭\",\"spatialDepth\":0,\"semitones\":0,\"speed\":1,\"lowPowerBypassed\":false,\"presets\":[]}}"
            done(true, "ok", nil, json)
        }

        let boundPort: UInt16 = try await withCheckedThrowingContinuation { cont in
            let resumed = LockedBoolBox(false)
            engine.onReady = { port in
                if resumed.compareAndSwap(expected: false, next: true) {
                    cont.resume(returning: port)
                }
            }
            engine.onFailed = { msg in
                if resumed.compareAndSwap(expected: false, next: true) {
                    cont.resume(throwing: NSError(domain: "FoliaTest", code: 1, userInfo: [NSLocalizedDescriptionKey: msg]))
                }
            }
            engine.start(preferredPort: 0)
        }
        defer { engine.stop(notifySessionEnded: true, reason: "test_done") }

        let base = "http://127.0.0.1:\(boundPort)"
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        // 1) Open real SSE stream with v0.2.1 car User-Agent and verify real receiver registration
        var sseReq = URLRequest(url: URL(string: "\(base)/events")!)
        sseReq.setValue("CodaCarFolia/0.2.1 (Android 7.1.1; 800x480)", forHTTPHeaderField: "User-Agent")
        let sseTask = Task {
            let (bytes, _) = try await session.bytes(for: sseReq)
            var collected = ""
            var sawClockHeader = false
            for try await line in bytes.lines {
                collected += line + "\n"
                if sawClockHeader && line.hasPrefix("data:") {
                    break
                }
                if line == "event: clock" {
                    sawClockHeader = true
                }
            }
            return collected
        }
        let initialSSE = try await sseTask.value
        #expect(initialSSE.contains("event: state"))
        #expect(initialSSE.contains("event: clock"))
        #expect(initialSSE.contains("\"trackId\":\"1001\""))
        var receiverRegistered = false
        let waitDeadline = Date().addingTimeInterval(0.6)
        while Date() < waitDeadline {
            if observedReceivers.snapshot().contains(where: { $0.supportsBidirectionalSeek && $0.clientLabel.contains("v0.2.1") }) {
                receiverRegistered = true
                break
            }
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(receiverRegistered)

        // 2) Inspect /api/remote/info -> verifies "seek" capability advertised
        let (infoData, infoResp) = try await session.data(from: URL(string: "\(base)/api/remote/info")!)
        #expect((infoResp as? HTTPURLResponse)?.statusCode == 200)
        let info = try JSONDecoder().decode(FoliaRemoteInfoDTO.self, from: infoData)
        #expect(info.remoteControlEnabled == true)
        #expect(info.capabilities.contains("seek"))

        // 3) Pair with 6-digit code -> approve on phone -> poll bearer token
        var pairReq = URLRequest(url: URL(string: "\(base)/api/remote/pair")!)
        pairReq.httpMethod = "POST"
        pairReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pairReq.httpBody = Data("{\"code\":\"\(code)\",\"deviceName\":\"SylphyTest\"}".utf8)
        let (pairData, pairResp) = try await session.data(for: pairReq)
        #expect((pairResp as? HTTPURLResponse)?.statusCode == 202)
        let pairObj = try JSONSerialization.jsonObject(with: pairData) as? [String: Any]
        let reqId = try #require(pairObj?["requestId"] as? String)
        #expect(engine.remoteGate.approvePendingRequest(id: reqId) != nil)

        let (pollData, pollResp) = try await session.data(from: URL(string: "\(base)/api/remote/pair-status?requestId=\(reqId)")!)
        #expect((pollResp as? HTTPURLResponse)?.statusCode == 200)
        let pollObj = try JSONSerialization.jsonObject(with: pollData) as? [String: Any]
        let token = try #require(pollObj?["token"] as? String)

        // 4) Send seek command with commandId -> 200 OK & confirmed time
        var seekReq = URLRequest(url: URL(string: "\(base)/api/remote/command")!)
        seekReq.httpMethod = "POST"
        seekReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        seekReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        seekReq.httpBody = Data("{\"action\":\"seek\",\"seconds\":48.5,\"trackKey\":\"1001\",\"commandId\":\"cmd-seek-1\"}".utf8)
        let (seekData, seekResp) = try await session.data(for: seekReq)
        #expect((seekResp as? HTTPURLResponse)?.statusCode == 200)
        let seekState = try JSONDecoder().decode(FoliaRemoteControlStateDTO.self, from: seekData)
        #expect(abs(seekState.time - 48.5) < 0.01)
        #expect(executedCommands.snapshot() == ["seek"])

        // 5) Re-send exact same commandId -> 200 OK deduplicated, handler NOT called a second time
        let (_, dupResp) = try await session.data(for: seekReq)
        #expect((dupResp as? HTTPURLResponse)?.statusCode == 200)
        #expect(executedCommands.snapshot() == ["seek"])

        // 6) Switch track to 1002 on phone, then car sends stale seek for track 1001 -> 409 STALE_TRACK
        currentTrackIdBox.set("1002")
        var staleSeekReq = seekReq
        staleSeekReq.httpBody = Data("{\"action\":\"seek\",\"seconds\":90.0,\"trackKey\":\"1001\",\"commandId\":\"cmd-seek-2\"}".utf8)
        let (staleData, staleResp) = try await session.data(for: staleSeekReq)
        #expect((staleResp as? HTTPURLResponse)?.statusCode == 409)
        let staleText = String(decoding: staleData, as: UTF8.self)
        #expect(staleText.contains("STALE_TRACK"))
    }

    @Test("Cross-process live TCP interop: real Swift FoliaCastNetworkEngine <-> compiled Android v0.2.1 Java client")
    func liveCrossProcessSwiftServerToAndroidJavaClient() async throws {
        #if os(macOS)
        let env = ProcessInfo.processInfo.environment
        guard let javaBin = env["CODA_INTEROP_JAVA_BIN"],
              let classpath = env["CODA_INTEROP_CLASSPATH"],
              FileManager.default.fileExists(atPath: javaBin) else {
            return
        }

        let engine = FoliaCastNetworkEngine()
        engine.remoteGate.setEnabled(true)
        let code = engine.remoteGate.currentPairingCode
        let revBox = LockedIntBox(1)
        let trackBox = LockedStringBox("1001")
        let timeBox = LockedDoubleBox(2.0)
        let playingBox = LockedBoolBox(true)
        let likedBox = LockedBoolBox(false)
        let stageBox = LockedStringBox("classic")
        let presetBox = LockedStringBox("builtin.flat")
        let executedActions = LockedArrayBox<String>()
        let connectedList = LockedArrayBox<FoliaConnectedReceiverInfo>()

        func makeTrackStateJSON(trackId: String, title: String, time: Double, playing: Bool, rev: Int, stage: String) -> String {
            """
            {"rev":\(rev),"mode":"\(stage)","backgroundMode":"latent","track":{"id":"\(trackId)","title":"\(title)","artist":"Coda Synthetic","duration":36.0},"lines":[{"id":"l0","startTime":1.0,"endTime":8.0,"fullText":"微风拂过海面","words":[{"text":"微","startTime":1.0,"endTime":2.5},{"text":"风","startTime":2.5,"endTime":4.5},{"text":"拂过海面","startTime":4.5,"endTime":8.0}]},{"id":"l1","startTime":9.0,"endTime":18.0,"fullText":"星光落满窗台","words":[{"text":"星","startTime":9.0,"endTime":11.5},{"text":"光","startTime":11.5,"endTime":14.0},{"text":"落满窗台","startTime":14.0,"endTime":18.0}]},{"id":"l2","startTime":19.0,"endTime":32.0,"fullText":"夜色与旋律同行","words":[{"text":"夜","startTime":19.0,"endTime":22.0},{"text":"色","startTime":22.0,"endTime":25.0},{"text":"与旋律同行","startTime":25.0,"endTime":32.0}]}],"paletteColors":["#FA2D48","#38BDF8"],"showTranslation":false,"showRomaji":false,"staticMode":false,"lowPower":false,"isDaylight":false,"playing":\(playing ? "true" : "false"),"time":\(time),"rate":1.0,"duration":36.0}
            """
        }

        func makeControlJSON(rev: Int) -> String {
            let tid = trackBox.get()
            let t = timeBox.get()
            let p = playingBox.get()
            let liked = likedBox.get()
            let stg = stageBox.get()
            let preset = presetBox.get()
            return """
            {"protocolVersion":1,"stateRevision":\(rev),"trackId":"\(tid)","time":\(t),"duration":36.0,"playing":\(p ? "true" : "false"),"stageMode":"\(stg)","backgroundMode":"latent","isLiked":\(liked ? "true" : "false"),"playbackMode":"listLoop","playbackModeLabel":"循环","queue":[{"upcomingIndex":null,"id":1001,"title":"合成曲一","artist":"Coda Synthetic","duration":36.0,"isCurrent":\(tid == "1001" ? "true" : "false")},{"upcomingIndex":0,"id":2002,"title":"合成曲二","artist":"Coda Synthetic","duration":36.0,"isCurrent":\(tid == "2002" ? "true" : "false")}],"audio":{"fxEnabled":\(preset != "builtin.flat" ? "true" : "false"),"selectedPresetID":"\(preset)","selectedPresetName":"\(preset)","bassPunch":0.4,"detailExciter":0.2,"stereoWidth":1.15,"reverbKind":"关闭","reverbWetMix":0,"spatialMode":"关闭","spatialDepth":0,"semitones":0,"speed":1.0,"lowPowerBypassed":false,"presets":[{"id":"builtin.flat","name":"原声直通","category":"音质","summary":"直通"},{"id":"builtin.deep_bass","name":"超重低音","category":"音质","summary":"低音"}]}}
            """
        }

        engine.broadcastState(makeTrackStateJSON(trackId: "1001", title: "合成曲一", time: 2.0, playing: true, rev: 1, stage: "classic"))
        engine.broadcastClock("{\"time\":2.0,\"playing\":true,\"rate\":1.0,\"duration\":36.0,\"trackId\":\"1001\",\"rev\":1,\"seek\":false,\"bands\":[0.2,0.3,0.2,0.1,0.1,0.1]}")

        engine.onReceiversChanged = { list in
            connectedList.replace(with: list)
        }
        engine.onRemoteGateUpdated = {
            for pending in engine.remoteGate.pendingApprovalsSnapshot {
                _ = engine.remoteGate.approvePendingRequest(id: pending.id)
            }
        }
        engine.onRemoteCommand = { cmd, done in
            executedActions.append(cmd.action)
            switch cmd.action {
            case "seek":
                let activeTrack = trackBox.get()
                if let expectedKey = cmd.trackKey, !expectedKey.isEmpty, expectedKey != activeTrack {
                    done(false, "歌曲已切换，已忽略旧歌进度跳转", "STALE_TRACK", nil)
                    return
                }
                let sec = max(0, min(36.0, cmd.seconds ?? 0))
                timeBox.set(sec)
                let rev = revBox.increment()
                let p = playingBox.get()
                engine.broadcastClock("{\"time\":\(sec),\"playing\":\(p ? "true" : "false"),\"rate\":1.0,\"duration\":36.0,\"trackId\":\"\(activeTrack)\",\"rev\":\(rev),\"seek\":true,\"bands\":[0,0,0,0,0,0]}")
                done(true, "ok", nil, makeControlJSON(rev: rev))
            case "pause":
                playingBox.set(false)
                let rev = revBox.increment()
                engine.broadcastClock("{\"time\":\(timeBox.get()),\"playing\":false,\"rate\":1.0,\"duration\":36.0,\"trackId\":\"\(trackBox.get())\",\"rev\":\(rev),\"seek\":false,\"bands\":[0,0,0,0,0,0]}")
                done(true, "ok", nil, makeControlJSON(rev: rev))
            case "toggleLike":
                likedBox.set(!likedBox.get())
                let rev = revBox.increment()
                let json = makeControlJSON(rev: rev)
                engine.broadcastControlState(json)
                done(true, "ok", nil, json)
            case "setStageMode":
                let nextStage = cmd.mode ?? "hanabi"
                stageBox.set(nextStage)
                let rev = revBox.increment()
                engine.broadcastMode(nextStage, revision: rev)
                done(true, "ok", nil, makeControlJSON(rev: rev))
            case "selectAudioPreset":
                presetBox.set(cmd.presetId ?? "builtin.deep_bass")
                let rev = revBox.increment()
                let json = makeControlJSON(rev: rev)
                engine.broadcastControlState(json)
                done(true, "ok", nil, json)
            case "next":
                trackBox.set("2002")
                timeBox.set(0.3)
                playingBox.set(true)
                let rev = revBox.increment()
                engine.broadcastState(makeTrackStateJSON(trackId: "2002", title: "合成曲二", time: 0.3, playing: true, rev: rev, stage: stageBox.get()))
                engine.broadcastClock("{\"time\":0.3,\"playing\":true,\"rate\":1.0,\"duration\":36.0,\"trackId\":\"2002\",\"rev\":\(rev),\"seek\":false,\"bands\":[0.2,0.2,0.1,0.1,0.1,0.1]}")
                done(true, "ok", nil, makeControlJSON(rev: rev))
            case "resetAudio":
                let rev = revBox.increment()
                done(true, "ok", nil, makeControlJSON(rev: rev))
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.08) {
                    engine.stop(notifySessionEnded: true, reason: "exited_folia")
                }
            default:
                let rev = revBox.increment()
                done(true, "ok", nil, makeControlJSON(rev: rev))
            }
        }

        let boundPort: UInt16 = try await withCheckedThrowingContinuation { cont in
            let resumed = LockedBoolBox(false)
            engine.onReady = { port in
                if resumed.compareAndSwap(expected: false, next: true) {
                    cont.resume(returning: port)
                }
            }
            engine.onFailed = { msg in
                if resumed.compareAndSwap(expected: false, next: true) {
                    cont.resume(throwing: NSError(domain: "FoliaInterop", code: 1, userInfo: [NSLocalizedDescriptionKey: msg]))
                }
            }
            engine.start(preferredPort: 0)
        }
        defer { engine.stop(notifySessionEnded: false, reason: "cleanup") }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: javaBin)
        proc.arguments = ["-cp", classpath, "CarFoliaLiveInteropDriver", "http://127.0.0.1:\(boundPort)", code]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()

        let stdout = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let stderr = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(proc.terminationStatus == 0, "Java live interop failed: stdout=\(stdout) stderr=\(stderr)")
        #expect(stdout.contains("LIVE_SWIFT_JAVA_INTEROP_PASS"))
        // Verify duplicate commandId was executed only ONCE (4 seeks sent: fwd, dup-fwd, back, paused, stale -> 4 executed, dup skipped)
        let seekCount = executedActions.snapshot().filter { $0 == "seek" }.count
        #expect(seekCount == 4)
        #endif
    }
}

private final class LockedDoubleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double
    init(_ initial: Double) { self.value = initial }
    func get() -> Double { lock.withLock { value } }
    func set(_ next: Double) { lock.withLock { value = next } }
}

private final class LockedIntBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int
    init(_ initial: Int) { self.value = initial }
    func increment() -> Int { lock.withLock { value += 1; return value } }
}

private final class LockedStringBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String
    init(_ initial: String) { self.value = initial }
    func get() -> String { lock.withLock { value } }
    func set(_ next: String) { lock.withLock { value = next } }
}

private final class LockedBoolBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool
    init(_ initial: Bool) { self.value = initial }
    func get() -> Bool { lock.withLock { value } }
    func set(_ next: Bool) { lock.withLock { value = next } }
    func compareAndSwap(expected: Bool, next: Bool) -> Bool {
        lock.withLock {
            guard value == expected else { return false }
            value = next
            return true
        }
    }
}

private final class LockedArrayBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []
    func append(_ item: T) { lock.withLock { items.append(item) } }
    func replace(with next: [T]) { lock.withLock { items = next } }
    func snapshot() -> [T] { lock.withLock { items } }
}
