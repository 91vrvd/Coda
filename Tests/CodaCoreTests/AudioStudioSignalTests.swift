import AVFoundation
import Accelerate
import AudioToolbox
import Combine
import Foundation
import Testing
@testable import CodaCore

@Suite("Studio audio and timing regression")
struct AudioStudioSignalTests {
    @Test func spatialUnitRegistersForSandboxedHosts() throws {
        CodaSpatialAUAudioUnit.registerIfNeeded()
        var request = CodaSpatialAUAudioUnit.componentDescription
        let registered = try #require(AudioComponentFindNext(nil, &request))
        var description = AudioComponentDescription()
        #expect(AudioComponentGetDescription(registered, &description) == noErr)
        #expect(AudioComponentFlags(rawValue: description.componentFlags).contains(.sandboxSafe))
        #expect(CodaSpatialAUAudioUnit.makeEffectNode().auAudioUnit is CodaSpatialAUAudioUnit)
    }

    @Test func offsetAndSeeking() {
        #expect(abs(NowPlayingManager.carAdvance(manual: nil, outputLatency: 0.2) - 0.55) < 0.0001)
        #expect(NowPlayingManager.carAdvance(manual: 99, outputLatency: 0) == 5)
        #expect(NowPlayingManager.carAdvance(manual: -99, outputLatency: 0) == -2)
        let lines = [0.4, 1.9, 3].map { TimedLyricLine(time: $0, text: "Test") }
        #expect(NowPlayingManager.carLine(at: 0.3, lines: lines) == nil)
        #expect(NowPlayingManager.carLine(at: 1.9, lines: lines) == 1)
        #expect(NowPlayingManager.carLine(at: 3.4, lines: lines) == 2)
        #expect(NowPlayingManager.carLine(at: 1, lines: lines) == 0)
    }

    @Test func selectionCapsBothDirectionsAndRejectsInvalidRows() {
        #expect(LyricExcerpt.range(anchor: 7, end: 40, count: 14) == 7...13)
        #expect(LyricExcerpt.range(anchor: 8, end: 0, count: 14) == 1...8)
        #expect(LyricExcerpt.range(anchor: 7, end: 40, count: 14, maxLines: 6) == 7...12)
        #expect(LyricExcerpt.range(anchor: 8, end: 0, count: 14, maxLines: 6) == 3...8)
        #expect(LyricExcerpt.range(anchor: 0, end: -9, count: 1) == 0...0)
        #expect(LyricExcerpt.range(anchor: 0, end: 0, count: 0) == nil)
    }

    @Test @MainActor func fontImportRejectsInvalidFiles() throws {
        #expect(LyricFontLibrary.accepts(ext: "TTC", bytes: 1024))
        #expect(!LyricFontLibrary.accepts(ext: "zip", bytes: 1024))
        #expect(!LyricFontLibrary.accepts(ext: "otf", bytes: 65 * 1024 * 1024))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dest = root.appendingPathComponent("fonts", isDirectory: true)
        let file = root.appendingPathComponent("invalid.ttf")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let name = "studio.test." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let library = LyricFontLibrary(directory: dest, defaults: defaults)
        try Data("Not a font".utf8).write(to: file)
        #expect(throws: (any Error).self) { try library.add(file) }
        #expect(library.faces.isEmpty)
        let contents = try FileManager.default.contentsOfDirectory(atPath: dest.path)
        #expect(contents.isEmpty)
    }

    @MainActor @Test func customSourceStatsDeferAndRecoverOnSuccess() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stats = CustomSourceStats(fileURL: dir.appendingPathComponent("stats.json"))
        let scriptID = "test-source"
        let platform = "netease"
        #expect(!stats.shouldDefer(scriptID, platform: platform))
        stats.note(scriptID, platform: platform, token: "flac", found: false)
        #expect(!stats.shouldDefer(scriptID, platform: platform))
        stats.note(scriptID, platform: platform, token: "flac", found: false)
        #expect(stats.shouldDefer(scriptID, platform: platform))
        stats.note(scriptID, platform: platform, token: "flac", found: true)
        #expect(!stats.shouldDefer(scriptID, platform: platform))
    }

    @Test func publicBuildShipsNoBundledPluginsOrStudioSources() async throws {
        let (urls, sourcesURL) = await MainActor.run {
            (PluginManager.bundledPluginURLs, CustomSourceStore.bundledStudioSourcesURL)
        }
        #expect(urls.isEmpty)
        #expect(sourcesURL == nil)
    }

    @Test func qualityProbeRejectsInvalidAndHonorsTimeout() async {
        let invalid = await AudioQualityCheck.remoteProbe(url: "not-a-valid-url", session: .shared, timeout: 0.25)
        #expect(invalid == nil)
        let start = Date()
        let unreachable = await AudioQualityCheck.remoteProbe(url: "http://127.0.0.1:1/track.flac", session: .shared, timeout: 0.25)
        #expect(unreachable == nil)
        #expect(Date().timeIntervalSince(start) < 2.0)
    }

    @MainActor @Test func foliaKineticAndShareSignatureDefaults() {
        #expect(FoliaKineticPolicy.shouldAnimate(enabled: true, isPlaying: true, isActive: true, lowPowerMode: false, reduceMotion: false, windowVisible: true))
        #expect(!FoliaKineticPolicy.shouldAnimate(enabled: false, isPlaying: true, isActive: true, lowPowerMode: false, reduceMotion: false, windowVisible: true))
        #expect(!FoliaKineticPolicy.shouldAnimate(enabled: true, isPlaying: false, isActive: true, lowPowerMode: false, reduceMotion: false, windowVisible: true))
        #expect(!FoliaKineticPolicy.shouldAnimate(enabled: true, isPlaying: true, isActive: false, lowPowerMode: false, reduceMotion: false, windowVisible: true))
        #expect(!FoliaKineticPolicy.shouldAnimate(enabled: true, isPlaying: true, isActive: true, lowPowerMode: true, reduceMotion: false, windowVisible: true))
        #expect(!FoliaKineticPolicy.shouldAnimate(enabled: true, isPlaying: true, isActive: true, lowPowerMode: false, reduceMotion: true, windowVisible: true))
        #expect(!FoliaKineticPolicy.shouldAnimate(enabled: true, isPlaying: true, isActive: true, lowPowerMode: false, reduceMotion: false, windowVisible: false))

        let settings = SettingsManager.shared
        let prevSig = settings.lyricShareCustomSignature
        defer { settings.lyricShareCustomSignature = prevSig }
        settings.lyricShareCustomSignature = "  7obu Studio  "
        #expect(settings.effectiveLyricShareSignature == "7obu Studio")
        settings.lyricShareCustomSignature = "   "
        #expect(settings.effectiveLyricShareSignature.isEmpty)
    }

    @MainActor @Test func builtInPresetsContainAllThirtyEightUnique() {
        let presets = AudioEffectPreset.builtInPresets
        #expect(presets.count == 38)
        #expect(Set(presets.map(\.id)).count == 38)
    }

    @Test func foliaNineteenStageModesSixBackgroundsAndOfflineBundle() throws {
        #expect(FoliaStageMode.allCases.count == 19)
        #expect(Set(FoliaStageMode.allCases.map(\.rawValue)).count == 19)
        #expect(FoliaStageMode.fromDigitKey(1) == .diorama)
        #expect(FoliaStageMode.fromDigitKey(2) == .sonnet)
        #expect(FoliaStageMode.fromDigitKey(5) == .pendolo)
        #expect(FoliaStageMode.fromDigitKey(9) == .classic)
        #expect(FoliaStageMode.fromDigitKey(0) == nil)
        #expect(FoliaStageMode.fromDigitKey(10) == nil)
        #expect(FoliaStageMode.resolve("unknown-stage") == .diorama)
        #expect(FoliaStageMode.resolve("cantus") == .partita)
        #expect(FoliaStageMode.resolve("nimbus") == .classic)
        #expect(FoliaStageMode.resolve("nebbia") == .nebbia)
        #expect(FoliaStageMode.resolve("pendolo") == .pendolo)

        #expect(FoliaBackgroundMode.allCases.count == 6)
        #expect(FoliaBackgroundMode.resolve("latent") == .latent)
        #expect(FoliaBackgroundMode.resolve("transparent") == .transparent)
        #expect(FoliaBackgroundMode.resolve("sora") == .sora)
        #expect(FoliaBackgroundMode.resolve("invalid") == .latent)

        // Verify authentic folia-major offline stage HTML bundle is present in Bundle.module.
        let htmlURL = try #require(FoliaBundleSchemeHandler.entryHTMLFileURL)
        let htmlText = try String(contentsOf: htmlURL, encoding: .utf8)
        #expect(htmlText.contains("Coda Folia Stage"))
        #expect(FoliaBundleSchemeHandler.mimeType(forPathExtension: "js").contains("javascript"))
        #expect(FoliaBundleSchemeHandler.mimeType(forPathExtension: "fpx") == "application/octet-stream")
    }

    @Test func foliaLyricPayloadBuilderPreservesVerbatimTimingAndCapsInterludes() throws {
        var parsed = ParsedLyrics()
        parsed.lines = [
            // Verbatim line followed by a 20-second instrumental interlude: endTime must stay tight near last syllable.
            LyricLine(
                id: 0,
                time: 10.0,
                text: "晴天",
                translation: "Sunny Day",
                words: [
                    LyricWord(text: "晴", start: 10.0, duration: 0.4),
                    LyricWord(text: "天", start: 10.4, duration: 0.6),
                ]
            ),
            // Plain LRC line followed by a 25-second gap: word timings should span vocal duration, not 25s!
            LyricLine(
                id: 1,
                time: 30.0,
                text: "故事的小黄花",
                translation: nil,
                words: nil
            ),
            LyricLine(
                id: 2,
                time: 55.0,
                text: "从出生那年就飘着",
                translation: nil,
                words: nil
            ),
        ]

        let built = FoliaLyricPayloadBuilder.buildLines(from: parsed, duration: 180.0)
        #expect(built.count == 3)

        // Line 0 keeps exact verbatim timestamps and doesn't drag across the 20s interlude.
        #expect(built[0].words.count == 2)
        #expect(abs(built[0].words[0].startTime - 10.0) < 0.001)
        #expect(abs(built[0].words[1].endTime - 11.0) < 0.001)
        #expect(built[0].endTime <= 11.5)

        // Line 1 synthesizes 6 CJK tokens spanning estimated vocal duration (not 25s gap).
        #expect(built[1].words.count == 6)
        let line1LastWord = try #require(built[1].words.last)
        #expect(line1LastWord.endTime < 36.0)
        #expect(built[1].endTime < 37.0)
    }

    @Test func lyricExcerptFreeMultiLineSelectionAndCompactCardHeight() {
        let s1 = LyricExcerpt.toggle(index: 1, in: [5], count: 20)
        #expect(s1.selection == [1, 5])
        #expect(!s1.reachedLimit)

        let s2 = LyricExcerpt.toggle(index: 5, in: s1.selection, count: 20)
        #expect(s2.selection == [1])

        // Respects maxLines cap (12) without silently truncating existing selection
        let full = Set(0..<12)
        let capped = LyricExcerpt.toggle(index: 15, in: full, count: 20)
        #expect(capped.selection == full)
        #expect(capped.reachedLimit)

        // Card height scales proportionally with no huge blank gap for short lyrics
        let h1 = LyricExcerpt.cardHeight(forLines: ["晴天"])
        let h4 = LyricExcerpt.cardHeight(forLines: ["故事的小黄花", "从出生那年就飘着", "童年的荡秋千", "随记忆一直晃到现在"])
        let h10 = LyricExcerpt.cardHeight(forLines: Array(repeating: "这是一句稍微长一点的自定义歌词文本测试", count: 10))
        #expect(h1 >= 296 && h1 < 360)
        #expect(h4 > h1 && h4 < 500)
        #expect(h10 >= h4 && h10 <= 620)
    }

    @Test func neteasePodcastWeapiEncryptionAndParsing() throws {
        let eapiHex = try #require(NeteasePodcastClient.encryptEapiParams(
            apiPath: "/api/djradio/get/subed",
            jsonText: #"{"limit":100,"offset":0,"total":true}"#
        ))
        #expect(!eapiHex.isEmpty)
        #expect(eapiHex.count % 32 == 0)
        #expect(eapiHex.allSatisfy { $0.isHexDigit && (!$0.isLetter || $0.isUppercase) })

        let form = try #require(NeteasePodcastClient.encryptWeapiForm(jsonText: #"{"limit":20,"offset":0,"csrf_token":""}"#))
        #expect(!form.params.isEmpty)
        #expect(Data(base64Encoded: form.params) != nil)
        #expect(form.encSecKey.count == 256)

        let radioDict: [String: Any] = [
            "id": 987654,
            "name": "深夜播客电台",
            "picUrl": "http://p1.music.126.net/cover.jpg",
            "desc": "每日睡前故事",
            "category": "人文历史",
            "programCount": 42,
            "subCount": 1200,
            "dj": ["userId": 123, "nickname": "主播A", "avatarUrl": "http://p1.music.126.net/a.jpg"]
        ]
        let radio = try #require(NeteasePodcastClient.parseRadio(radioDict, defaultSubscribed: true))
        #expect(radio.id == 987654)
        #expect(radio.picURL == "https://p1.music.126.net/cover.jpg")
        #expect(radio.djName == "主播A")
        #expect(radio.isSubscribed)

        let epDict: [String: Any] = [
            "id": 555001,
            "name": "第 1 期：开篇",
            "duration": 185000,
            "coverUrl": "http://p1.music.126.net/ep.jpg",
            "listenerCount": 3456,
            "serialNum": 1,
            "mainSong": ["id": 777888, "name": "第 1 期：开篇"],
            "radio": ["id": 987654, "name": "深夜播客电台"],
            "dj": ["userId": 123, "nickname": "主播A"]
        ]
        let ep = try #require(NeteasePodcastClient.parseEpisode(epDict, fallbackRadioID: 987654))
        #expect(ep.mainSongID == 777888)
        #expect(ep.coverURL == "https://p1.music.126.net/ep.jpg")
        #expect(abs(ep.durationSeconds - 185.0) < 0.01)

        // Reject episode missing mainSong ID
        #expect(NeteasePodcastClient.parseEpisode(["id": 1, "name": "Invalid"], fallbackRadioID: 1) == nil)
    }

    @MainActor @Test func listeningLogQuickKPIsAndEcoRecordingGate() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("log-kpi-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = ListeningLog(directory: dir, device: ListeningDevice(id: "test-dev", name: "TestMac", kind: .mac))
        await log.load()

        let track = try JSONDecoder().decode(Track.self, from: Data(#"{"id":5001,"name":"Test Song","dt":180000}"#.utf8))
        let now = Date()
        let cal = Calendar.current
        let yesterday = try #require(cal.date(byAdding: .day, value: -1, to: now))

        log.record(ListeningEvent(id: UUID(), trackID: track.id, startedAt: yesterday, seconds: 120, duration: 180), track: track)
        log.record(ListeningEvent(id: UUID(), trackID: track.id, startedAt: now, seconds: 90, duration: 180), track: track)

        #expect(abs(log.todaySeconds(now: now, calendar: cal) - 90) < 0.1)
        #expect(abs(log.trailingDaysSeconds(days: 7, now: now, calendar: cal) - 210) < 0.1)
        #expect(log.currentStreakDays(now: now, calendar: cal) == 2)
        #expect(log.distinctTrackCount == 1)

        // Verify eco gate stops writing when disabled
        let gatedDir = FileManager.default.temporaryDirectory.appendingPathComponent("log-gated-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: gatedDir) }
        let gatedLog = ListeningLog(directory: gatedDir, device: ListeningDevice(id: "dev-2", name: "TestMac", kind: .mac))
        await gatedLog.load()
        var uptime: TimeInterval = 10
        let recorder = LocalHistoryRecorder(
            history: LocalPlaybackHistory(file: gatedDir.appendingPathComponent("h.json")),
            log: gatedLog,
            clock: { uptime },
            now: { now },
            isLoggingEnabled: { false }
        )
        recorder.begin(track)
        recorder.sample(position: 0, advancing: true)
        uptime += 40
        recorder.sample(position: 40, advancing: true)
        recorder.finish()
        #expect(gatedLog.events.isEmpty)
    }

    @Test func trackLocateHelperFindsExactAndCustomRowIDs() throws {
        let t1 = try JSONDecoder().decode(Track.self, from: Data(#"{"id":101,"name":"Song A","dt":1000}"#.utf8))
        let t2 = try JSONDecoder().decode(Track.self, from: Data(#"{"id":202,"name":"Song B","dt":1000}"#.utf8))
        let t3 = try JSONDecoder().decode(Track.self, from: Data(#"{"id":303,"name":"Song C","dt":1000}"#.utf8))
        let tracks = [t1, t2, t3]

        #expect(TrackLocateHelper.findTarget(in: tracks, rowIDs: nil, playingTrackID: 202) == TrackLocateTarget(rowID: "202", trackID: 202))
        #expect(TrackLocateHelper.findTarget(in: tracks, rowIDs: ["r0", "r1", "r2"], playingTrackID: 303) == TrackLocateTarget(rowID: "r2", trackID: 303))
        #expect(TrackLocateHelper.findTarget(in: tracks, rowIDs: nil, playingTrackID: 999) == nil)
        #expect(TrackLocateHelper.findTarget(in: tracks, rowIDs: nil, playingTrackID: nil) == nil)
    }

    @Test func customAudioSourceParallelScriptLoadDoesNotCrash() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("custom-parallel-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = await MainActor.run { CustomSourceStore(fileURL: dir.appendingPathComponent("sources.json")) }
        for index in 1...3 {
            let script = """
            /**
             * @name Stub Source \(index)
             * @version 1.0.0
             */
            const { EVENT_NAMES, on, send } = globalThis.lx
            on(EVENT_NAMES.request, ({ action }) => {
              if (action !== 'musicUrl') return Promise.reject(new Error('unsupported'))
              return Promise.reject(new Error('no stream \(index)'))
            })
            send(EVENT_NAMES.inited, {
              sources: { wy: { name: 'wy', type: 'music', actions: ['musicUrl'], qualitys: ['128k'] } }
            })
            """
            _ = try? await store.importScript(Data(script.utf8), fileName: "stub-\(index).js")
        }
        let query = AudioSourceQuery(origin: .netease, title: "ParallelTest", artists: ["Tester"], album: "", durationMS: 1000, neteaseID: 1)
        let stream = try? await CustomAudioSource().resolve(query, quality: .standard, store: store, window: 1.5)
        #expect(stream == nil)
    }

    @Test func audioMatrix() async throws {
        let cases: [StudioRenderConfiguration] = await MainActor.run {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let manager = AudioStudioManager(fileURL: dir.appendingPathComponent("studio.json"))
            var built: [StudioRenderConfiguration] = [.bypass]
            let presets = AudioEffectPreset.builtInPresets
            #expect(presets.count == 38)
            #expect(Set(presets.map(\.id)).count == presets.count)
            for preset in presets {
                #expect(preset.eqGains.count == 10)
                manager.selectPreset(preset)
                built.append(manager.currentRenderConfiguration)
            }
            for profile in DeviceOptimizationProfile.allCases {
                manager.deviceProfile = profile
                built.append(manager.currentRenderConfiguration)
            }
            return built
        }
        for rate in [44100.0, 48000.0, 96000.0] {
            for config in cases {
                try render(config, rate: rate, channels: 2)
            }
            try render(.bypass, rate: rate, channels: 1)
        }
    }

    private nonisolated func render(_ config: StudioRenderConfiguration, rate: Double, channels: AVAudioChannelCount) throws {
        let engine = AVAudioEngine()
        let chain = StudioAudioChain(includeOutputLimiter: true)
        let input = AVAudioPlayerNode()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
        let count: AVAudioFrameCount = 4096
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        let result = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        for c in 0..<Int(channels) {
            for i in 0..<Int(count) {
                buffer.floatChannelData![c][i] = Float(0.15 * sin(2 * Double.pi * Double(320 + c * 120) * Double(i) / rate))
            }
        }
        chain.apply(config)
        let nodes = chain.streamingNodes(for: config)
        #expect(nodes.contains(chain.reverb) == config.isReverbActive)
        if !config.hasAnyActiveNode { #expect(nodes.isEmpty) }
        engine.attach(input)
        var last: AVAudioNode = input
        for node in nodes {
            engine.attach(node)
            engine.connect(last, to: node, format: format)
            last = node
        }
        engine.connect(last, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: count)
        defer { engine.stop(); engine.disableManualRenderingMode() }
        try engine.start()
        input.scheduleBuffer(buffer, at: nil, options: .loops)
        input.play()
        let status = try engine.renderOffline(count, to: result)
        try #require(status == .success)
        for c in 0..<Int(channels) {
            let samples = UnsafeBufferPointer(start: result.floatChannelData![c], count: Int(result.frameLength))
            #expect(samples.allSatisfy { $0.isFinite })
            let peak = samples.reduce(Float.zero) { max($0,abs($1)) }
            #expect(peak > 0.001 && peak < 1.0)
        }
    }

    @Test("LibraryPlaylistsCache persists and reloads playlists per provider without credentials")
    func libraryPlaylistsCacheRoundtrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-libcache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = LibraryPlaylistsCache(directory: dir)

        let liked = PlaylistSummary(
            id: 1001,
            name: "7obu 喜欢的音乐",
            coverURL: "https://example.com/a.jpg",
            playCount: 999,
            trackCount: 42,
            updateTime: nil,
            copywriter: nil,
            creator: nil,
            specialType: 5,
            privacy: 0,
            subscribed: false
        )
        let custom = PlaylistSummary(
            id: 1002,
            name: "深夜开车歌单",
            coverURL: "https://example.com/b.jpg",
            playCount: 120,
            trackCount: 18,
            updateTime: nil,
            copywriter: nil,
            creator: nil,
            specialType: 0,
            privacy: 0,
            subscribed: false
        )

        cache.save(
            provider: .netease,
            userID: "889900",
            playlists: [liked, custom],
            likedTrackIDs: [10, 20, 30],
            synchronous: true
        )

        let loaded = try #require(cache.load(provider: .netease, userID: "889900"))
        #expect(loaded.playlists.count == 2)
        #expect(loaded.playlists.first?.id == 1001)
        #expect(Set(loaded.likedTrackIDs) == Set([10, 20, 30]))
        #expect(cache.load(provider: .netease, userID: "other") == nil)
        #expect(cache.load(provider: .qq, userID: "889900") == nil)
    }

    @Test("Folia immersive auto-hide delay defaults to 15s and clamps within bounds")
    func foliaImmersiveAutoHideSettingsNormalization() {
        #expect(SettingsManager.foliaImmersiveAutoHideOptions.contains(15))
        #expect(SettingsManager.normalizedFoliaImmersiveAutoHideSeconds(1) == 3)
        #expect(SettingsManager.normalizedFoliaImmersiveAutoHideSeconds(15) == 15)
        #expect(SettingsManager.normalizedFoliaImmersiveAutoHideSeconds(999) == 120)
    }

    @Test("LyricCardTheme covers all 19 Folia stage modes and detachSilently emits zero Combine updates")
    @MainActor
    func lyricCardThemesCoverage() {
        let foliaThemes = LyricCardTheme.allFoliaThemes
        #expect(foliaThemes.count == 19)
        let allIDs = Set(foliaThemes.map(\.id))
        #expect(allIDs.count == 19)
        #expect(LyricCardTheme.folia(.fume).isLightCard)
        #expect(!LyricCardTheme.folia(.diorama).isLightCard)
        #expect(LyricCardTheme.folia(.cappella).extraVerticalPadding > 0)
        #expect(LyricExcerpt.cardHeight(forLines: ["Line 1", "Line 2"], extraVerticalPadding: 64) >= 340)

        // Regression guard for SIGABRT exclusivity crash on sheet dismissal:
        // detaching during dismantleNSView/dismantleUIView must NEVER fire objectWillChange.
        let controller = FoliaShareStageController()
        controller.markReady(true)
        var emitted = 0
        let cancellable = controller.objectWillChange.sink { _ in emitted += 1 }
        controller.detachSilently(from: nil)
        #expect(emitted == 0)
        _ = cancellable
    }

    @Test("FoliaCastServer HTML injection, HTTP path safety, SSE framing, and QR generation")
    func foliaCastServerProtocolHelpers() {
        let html = "<html><head><title>Stage</title></head><body><div id=\"root\"></div></body></html>"
        let injected = FoliaCastServer.injectCastClient(into: html)
        #expect(injected.contains("/cast-client.js"))
        #expect(injected.contains("#08090e"))

        #expect(FoliaCastServer.parseHTTPRequestPath(from: "GET / HTTP/1.1\r\nHost: x\r\n\r\n") == "/")
        #expect(FoliaCastServer.parseHTTPRequestPath(from: "GET /assets/stage.js?v=1 HTTP/1.1\r\n\r\n") == "/assets/stage.js")
        #expect(FoliaCastServer.parseHTTPRequestPath(from: "GET /../../etc/passwd HTTP/1.1\r\n\r\n") == nil)
        #expect(FoliaCastServer.parseHTTPRequestPath(from: "POST /events HTTP/1.1\r\n\r\n") == nil)

        let sse = String(decoding: FoliaCastServer.formatSSEEvent(event: "mode", data: "{\"mode\":\"hanabi\"}"), as: UTF8.self)
        #expect(sse == "event: mode\ndata: {\"mode\":\"hanabi\"}\n\n")

        #expect(FoliaCastServer.cleanBonjourDeviceName("AABBCC112233@客厅 Apple TV", type: "_raop._tcp") == "客厅 Apple TV")
        #expect(FoliaCastServer.cleanBonjourDeviceName("卧室电视", type: "_airplay._tcp") == "卧室电视")
        #expect(FoliaCastServer.makeQRCodeImage(from: "http://192.168.1.10:18765/") != nil)

        let upnpXML = """
        <?xml version="1.0"?>
        <root><device><friendlyName>客厅小米电视 &amp; Pro</friendlyName></device></root>
        """
        #expect(FoliaCastServer.extractUPnPFriendlyName(from: upnpXML) == "客厅小米电视 & Pro")
        #expect(FoliaCastServer.extractUPnPFriendlyName(from: "<root></root>") == nil)
    }

    @Test("Recognition pipeline filters aliasing, normalizes quiet mic audio, and downmixes 4ch buffers for Shazam")
    func recognitionPipelineAntiAliasAndCanonicalShazamBuffer() throws {
        // 1. Anti-aliasing filter attenuates 12 kHz alias frequency while preserving 1 kHz tone at 48 kHz
        let sr = 48_000.0
        let n = 4_800
        var lowTone = (0..<n).map { i in Float(sin(2.0 * Double.pi * 1_000.0 * Double(i) / sr)) * 0.5 }
        var highTone = (0..<n).map { i in Float(sin(2.0 * Double.pi * 12_000.0 * Double(i) / sr)) * 0.5 }
        NeteaseAudioFingerprint.applyAntiAliasLowPass(&lowTone, sampleRate: sr, cutoffHz: 3_600)
        NeteaseAudioFingerprint.applyAntiAliasLowPass(&highTone, sampleRate: sr, cutoffHz: 3_600)
        let lowPeak = lowTone.suffix(2_400).reduce(Float.zero) { max($0, abs($1)) }
        let highPeak = highTone.suffix(2_400).reduce(Float.zero) { max($0, abs($1)) }
        #expect(lowPeak > 0.40)
        #expect(highPeak < 0.08)

        // 2. Quiet room audio gets clean RMS lift without clipping
        var quiet = (0..<1_000).map { i in Float(sin(Double(i) * 0.1)) * 0.008 }
        NeteaseAudioFingerprint.normalizeLevel(&quiet)
        let boostedPeak = quiet.reduce(Float.zero) { max($0, abs($1)) }
        #expect(boostedPeak > 0.10 && boostedPeak < 0.99)

        // 3. 4-channel Float32 hardware mic buffer converts into canonical 1-channel Shazam buffer
        let layout4ch = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 4))
        let format4ch = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            interleaved: false,
            channelLayout: layout4ch
        )
        let buf4 = try #require(AVAudioPCMBuffer(pcmFormat: format4ch, frameCapacity: 1_024))
        buf4.frameLength = 1_024
        for ch in 0..<4 {
            let ptr = buf4.floatChannelData![ch]
            for i in 0..<1_024 {
                ptr[i] = ch == 0 ? 0.4 : 0.0
            }
        }
        let mono = try #require(SongRecognitionService.extractCanonicalMonoSamples(from: buf4))
        #expect(mono.count == 1_024)
        #expect(abs(mono[0] - 0.1) < 0.001)

        let shazamBuf = try #require(SongRecognitionService.makeCanonicalShazamBuffer(fromMono: mono, sampleRate: 48_000))
        #expect(shazamBuf.format.channelCount == 1)
        #expect(shazamBuf.format.sampleRate == 48_000)
        #expect(shazamBuf.frameLength == 1_024)
    }

    @Test("StudioAudioChain avoids double-limiting with spatial DSP and keeps limiter PreGain at 0 dB")
    func studioAudioChainNoDoubleLimitingAndZeroPreGain() throws {
        let chain = StudioAudioChain(includeOutputLimiter: true)
        var spatialConfig = StudioRenderConfiguration()
        spatialConfig.fxEnabled = true
        spatialConfig.eqGains = [1.5, 0, 0, 0, 0, 0, 0, 0, 0, 1.0]
        spatialConfig.antiClippingEnabled = true
        spatialConfig.spatialSnapshot = StudioDSPSnapshot(
            stereoWidth: 1.15,
            softLimiterEnabled: true
        )
        let spatialNodes = chain.streamingNodes(for: spatialConfig)
        #expect(spatialNodes.contains { $0 === chain.spatial })
        #expect(!spatialNodes.contains { $0 === chain.limiter })

        var eqOnlyConfig = StudioRenderConfiguration()
        eqOnlyConfig.fxEnabled = true
        eqOnlyConfig.eqGains = [2.0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        eqOnlyConfig.antiClippingEnabled = true
        eqOnlyConfig.spatialSnapshot = .identity
        let eqOnlyNodes = chain.streamingNodes(for: eqOnlyConfig)
        #expect(eqOnlyNodes.contains { $0 === chain.limiter })

        if let limiter = chain.limiter {
            var preGain: AudioUnitParameterValue = -99
            let status = AudioUnitGetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, &preGain)
            #expect(status == noErr)
            #expect(abs(preGain) < 0.001)
        }
    }

    @Test("FoliaShareStagePayloadBuilder generates valid timed excerpt states for all 19 modes")
    func foliaShareStagePayloadBuilderAllModes() throws {
        let trackJSON = Data(#"{"id":42,"name":"夜枕青山","ar":[{"id":1,"name":"刘森"}],"al":{"id":1,"name":"夜枕青山"},"dt":180000}"#.utf8)
        let track = try JSONDecoder().decode(Track.self, from: trackJSON)
        for mode in FoliaStageMode.allCases {
            let state = FoliaShareStagePayloadBuilder.buildState(
                mode: mode,
                backgroundMode: .transparent,
                track: track,
                selectedLines: ["山风吹过旧窗台", "月色落在吉他弦上"],
                focusOffset: 1,
                beatPhase: 2,
                coverURLString: nil,
                paletteHex: ["#334455", "#112233"],
                customFontURLString: nil,
                customFontFamily: nil
            )
            #expect(state.mode == mode.rawValue)
            #expect(state.backgroundMode == FoliaBackgroundMode.latent.rawValue)
            #expect(state.lines.count == 2)
            #expect(!state.lines[0].words.isEmpty)
            #expect(state.time > state.lines[1].startTime)
        }
    }

    @Test("FoliaThermalBudget caps mobile WebGL load and steps down cleanly under thermal pressure")
    func foliaThermalBudgetScaling() {
        let mobileNominal = FoliaThermalBudget.limits(thermalState: .nominal, userLowPower: false, isMobile: true)
        let mobileFair = FoliaThermalBudget.limits(thermalState: .fair, userLowPower: false, isMobile: true)
        let mobileSerious = FoliaThermalBudget.limits(thermalState: .serious, userLowPower: false, isMobile: true)
        let mobileCritical = FoliaThermalBudget.limits(thermalState: .critical, userLowPower: false, isMobile: true)
        let mobileLowPower = FoliaThermalBudget.limits(thermalState: .nominal, userLowPower: true, isMobile: true)

        #expect(mobileNominal.maxDPR <= 1.5 && mobileNominal.targetFPS <= 45)
        #expect(mobileFair.targetFPS < mobileNominal.targetFPS)
        #expect(mobileSerious.forceLowPowerShader && mobileSerious.targetFPS < mobileFair.targetFPS)
        #expect(mobileCritical.maxDPR == 1.0 && mobileCritical.targetFPS <= 20)
        #expect(mobileLowPower.forceLowPowerShader && mobileLowPower.targetFPS <= 24)
    }

    @Test("Stepless pitch-speed compensation preserves exact total pitch and renders clean audio when pitching down")
    func steplessVarispeedCompensationMathAndRender() throws {
        // 1. Verify backward-compatible JSON decoding when pitchSpeedCompensation is absent
        let legacyJSON = Data(#"{"semitones":-3,"cents":0,"speed":1.0,"formantShift":0,"balance":0,"stereoWidth":1.0,"dspVocalSuppression":0,"abLoopEnabled":false}"#.utf8)
        let decoded = try JSONDecoder().decode(ProTuningSettings.self, from: legacyJSON)
        #expect(decoded.semitones == -3)
        #expect(decoded.pitchSpeedCompensation == 0.0)
        #expect(decoded.varispeedRate == 1.0)
        #expect(abs(decoded.residualPitchCents - (-300.0)) < 0.1)

        // 2. Verify stepless split across 0%, 50%, 100% for -4 semitones
        for comp in [0.0, 0.35, 0.5, 0.75, 1.0] {
            var t = ProTuningSettings()
            t.semitones = -4
            t.pitchSpeedCompensation = comp
            let achievedByVarispeed = 1200.0 * log2(Double(t.varispeedRate))
            let totalPerceived = achievedByVarispeed + Double(t.residualPitchCents)
            #expect(abs(totalPerceived - (-400.0)) < 0.5)
            if comp == 0.0 {
                #expect(abs(t.varispeedRate - 1.0) < 0.0001)
                #expect(abs(t.residualPitchCents - (-400.0)) < 0.1)
            } else if comp == 1.0 {
                #expect(abs(Double(t.varispeedRate) - pow(2.0, -4.0 / 12.0)) < 0.001)
                #expect(t.residualPitchCents == 0.0)
            }
        }

        // 3. Real AVAudioEngine manual render test with varispeed + high-overlap TimePitch pitching down
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)

        var phase = 0.0
        let inputBuffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        let ok = engine.inputNode.setManualRenderingInputPCMFormat(format) { frameCount in
            inputBuffer.frameLength = frameCount
            let l = inputBuffer.floatChannelData![0]
            let r = inputBuffer.floatChannelData![1]
            let inc = 2.0 * Double.pi * 440.0 / 44_100.0
            for i in 0..<Int(frameCount) {
                let s = Float(sin(phase)) * 0.35
                l[i] = s
                r[i] = s
                phase += inc
            }
            return inputBuffer.audioBufferList
        }
        try #require(ok)

        let varispeed = AVAudioUnitVarispeed()
        varispeed.rate = Float(pow(2.0, -2.0 / 12.0))
        let timePitch = AVAudioUnitTimePitch()
        timePitch.pitch = -200.0
        timePitch.overlap = 32.0
        engine.attach(varispeed)
        engine.attach(timePitch)
        AudioPlayer.wire(engine: engine, format: format, varispeed: varispeed, timePitch: timePitch, effects: [])
        try engine.start()

        let out = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048))
        var maxPeak: Float = 0
        for _ in 0..<6 {
            let status = try engine.renderOffline(2048, to: out)
            try #require(status == .success)
            let l = UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength))
            #expect(l.allSatisfy { $0.isFinite })
            for s in l { maxPeak = max(maxPeak, abs(s)) }
        }
        #expect(maxPeak > 0.05 && maxPeak < 1.0)
        engine.stop()
    }

    @Test("ChorusLocatorService parses official chorus JSON, detects repeated lyric choruses, and clamps fallback")
    func chorusLocatorMultiLayerDetection() throws {
        // 1. Official NetEase millisecond chorus JSON
        let json = Data(#"{"code":200,"chorus":[{"id":186016,"startTime":84498,"endTime":142301,"ugcLocked":1}]}"#.utf8)
        let official = try #require(ChorusLocatorService.parseOfficialChorusJSON(json, trackID: 186016, duration: 240))
        #expect(official.source == .official)
        #expect(abs(official.startTime - 84.498) < 0.01)
        #expect(abs(official.endTime - 142.301) < 0.01)
        #expect(official.formattedStart == "1:24")
        #expect(official.contains(90.0))
        #expect(!official.contains(20.0))

        // 2. Offline lyric repetition detector (QQ/Kugou/Qishui/Spotify/NetEase universal)
        let lrc = """
        [00:02.00]作词：测试
        [00:12.00]第一段主歌慢慢铺垫情绪
        [00:22.00]窗外微风吹过安静的夜晚
        [00:35.00]夜空中最亮的星请照亮我前行
        [00:42.00]我祈祷拥有一颗透明的心灵
        [00:50.00]和会流泪的眼睛
        [01:15.00]第二段主歌换了新的故事
        [01:30.00]夜空中最亮的星请照亮我前行
        [01:37.00]我祈祷拥有一颗透明的心灵
        [01:45.00]和会流泪的眼睛
        """
        let responseJSON = try JSONSerialization.data(withJSONObject: ["lrc": ["lyric": lrc]])
        let lyricResp = try JSONDecoder().decode(LyricResponse.self, from: responseJSON)
        let parsed = LyricsParser.parse(lyricResp)
        let lyricChorus = try #require(ChorusLocatorService.detectFromLyrics(trackID: 99, lyrics: parsed, duration: 210, trackTitle: "夜空中最亮的星"))
        #expect(lyricChorus.source == ChorusSegment.Source.lyrics)
        #expect(abs(lyricChorus.startTime - 35.0) < 0.5)

        // 3. Golden-section fallback for instrumentals
        let est = ChorusLocatorService.estimatedFallback(trackID: 100, lyrics: nil, duration: 200)
        #expect(est.source == .estimated)
        #expect(est.startTime >= 50 && est.startTime <= 75)
        #expect(est.fractionRange(duration: 200) != nil)
    }

    @Test("Chorus preview window clamping, duration normalization, scope matching, and manual-seek override")
    func chorusPreviewWindowAndScope() throws {
        // Duration clamping 10...180s
        #expect(SettingsManager.normalizedChorusPreviewDurationSeconds(3) == 10)
        #expect(SettingsManager.normalizedChorusPreviewDurationSeconds(30) == 30)
        #expect(SettingsManager.normalizedChorusPreviewDurationSeconds(60) == 60)
        #expect(SettingsManager.normalizedChorusPreviewDurationSeconds(999) == 180)

        // Scope matching
        #expect(ChorusPreviewScope.all.matches(isRecommendationPlayback: false))
        #expect(ChorusPreviewScope.all.matches(isRecommendationPlayback: true))
        #expect(!ChorusPreviewScope.recommendationsOnly.matches(isRecommendationPlayback: false))
        #expect(ChorusPreviewScope.recommendationsOnly.matches(isRecommendationPlayback: true))

        // Standard 30s & 60s window
        let seg = ChorusSegment(trackID: 42, startTime: 65.0, endTime: 100.0, source: .official)
        let w30 = try #require(ChorusLocatorService.computePreviewWindow(segment: seg, trackDuration: 220.0, configuredDurationSeconds: 30))
        #expect(abs(w30.startTime - 65.0) < 0.01)
        #expect(abs(w30.endTime - 95.0) < 0.01)
        #expect(w30.containsForManualSeek(75.0))
        #expect(!w30.containsForManualSeek(5.0)) // Dragging back to intro triggers full-song override

        // Clamping when custom duration exceeds remaining track length
        let wLong = try #require(ChorusLocatorService.computePreviewWindow(segment: seg, trackDuration: 100.0, configuredDurationSeconds: 60))
        #expect(abs(wLong.startTime - 65.0) < 0.01)
        #expect(abs(wLong.endTime - 98.5) < 0.01)

        // Ultra-short track skipped cleanly
        #expect(ChorusLocatorService.computePreviewWindow(segment: seg, trackDuration: 12.0, configuredDurationSeconds: 30) == nil)
    }

    @Test("MergedCollectionStore interleaving, cross-platform dedup, selection logic, and backward-compatible Codable")
    func mergedCollectionMergingAndSelection() throws {
        func makeTrack(id: Int, name: String, artist: String, source: MusicProvider) throws -> Track {
            if source == .netease {
                let raw: [String: Any] = [
                    "id": id,
                    "name": name,
                    "ar": [["id": id * 10, "name": artist]],
                    "al": ["id": id * 100, "name": "Album"],
                    "dt": 210_000,
                ]
                let data = try JSONSerialization.data(withJSONObject: raw)
                return try JSONDecoder().decode(Track.self, from: data)
            }
            let raw: [String: Any] = [
                "id": id,
                "name": name,
                "ar": [["id": id * 10, "name": artist]],
                "al": ["id": id * 100, "name": "Album"],
                "dt": 210_000,
                "platformSong": [
                    "source": source.rawValue,
                    "id": id,
                    "name": name,
                    "artists": artist,
                    "album": "Album",
                    "duration": 210.0,
                    "fee": 0,
                ],
            ]
            let data = try JSONSerialization.data(withJSONObject: raw)
            return try JSONDecoder().decode(Track.self, from: data)
        }

        let neRef = MergedPlaylistRef(provider: .netease, playlistID: 1, name: "我喜欢的音乐", trackCount: 2, isLikedPlaylist: true)
        let qqRef = MergedPlaylistRef(provider: .qq, playlistID: 2, name: "QQ喜欢", trackCount: 3, isLikedPlaylist: true)
        let extraRef = MergedPlaylistRef(provider: .kugou, playlistID: 3, name: "开车燃曲", trackCount: 1, isLikedPlaylist: false)

        let ne1 = try makeTrack(id: 101, name: "晴天", artist: "周杰伦", source: .netease)
        let ne2 = try makeTrack(id: 102, name: "稻香", artist: "周杰伦", source: .netease)
        let qqDup = try makeTrack(id: 201, name: "晴 天", artist: "周杰伦", source: .qq)
        let qqLive = try makeTrack(id: 202, name: "晴天 (Live)", artist: "周杰伦", source: .qq)
        let qqUnique = try makeTrack(id: 203, name: "七里香", artist: "周杰伦", source: .qq)

        let buckets = [
            MergedPlaylistTrackBucket(ref: neRef, tracks: [ne1, ne2]),
            MergedPlaylistTrackBucket(ref: qqRef, tracks: [qqDup, qqLive, qqUnique]),
        ]

        // Interleaved + dedup keeps NetEase "晴天", removes QQ duplicate "晴 天", keeps "(Live)" distinct.
        let interleaved = MergedCollectionStore.mergeTracks(buckets: buckets, dedupSameSong: true, sortMode: .interleaved)
        #expect(interleaved.map(\.id) == [101, 102, 202, 203])

        // Without cross-platform dedup, both "晴天" versions remain.
        let noDedup = MergedCollectionStore.mergeTracks(buckets: buckets, dedupSameSong: false, sortMode: .platformOrder)
        #expect(noDedup.map(\.id) == [101, 102, 201, 202, 203])

        // Selection rules: default includes all Liked playlists and excludes extra unless checked.
        var sel = MergedCollectionSelection()
        #expect(MergedCollectionStore.isPlaylistSelected(neRef, selection: sel, includeAllLiked: true))
        #expect(MergedCollectionStore.isPlaylistSelected(qqRef, selection: sel, includeAllLiked: true))
        #expect(!MergedCollectionStore.isPlaylistSelected(extraRef, selection: sel, includeAllLiked: true))

        // Excluding one Liked playlist and adding one extra playlist.
        sel.excludedLikedKeys.insert(qqRef.id)
        sel.includedExtraPlaylists.append(extraRef)
        #expect(MergedCollectionStore.isPlaylistSelected(neRef, selection: sel, includeAllLiked: true))
        #expect(!MergedCollectionStore.isPlaylistSelected(qqRef, selection: sel, includeAllLiked: true))
        #expect(MergedCollectionStore.isPlaylistSelected(extraRef, selection: sel, includeAllLiked: true))

        // Backward-compatible empty JSON decode
        let decodedSel = try JSONDecoder().decode(MergedCollectionSelection.self, from: Data("{}".utf8))
        #expect(decodedSel.excludedLikedKeys.isEmpty && decodedSel.includedExtraPlaylists.isEmpty)
        let decodedRef = try JSONDecoder().decode(MergedPlaylistRef.self, from: Data("{}".utf8))
        #expect(decodedRef.playlistID == 0 && !decodedRef.isLikedPlaylist)

        // Pinned non-editable GitHub author watermark
        #expect(AppAboutInfo.fixedGitHubWatermark == "GitHub:91vrvd")

        // Portrait lyrics auto-fullscreen delay normalization (0 = never, otherwise 3...300s)
        #expect(SettingsManager.normalizedLyricsAutoFullscreenSeconds(0) == 0)
        #expect(SettingsManager.normalizedLyricsAutoFullscreenSeconds(-5) == 0)
        #expect(SettingsManager.normalizedLyricsAutoFullscreenSeconds(1) == 3)
        #expect(SettingsManager.normalizedLyricsAutoFullscreenSeconds(20) == 20)
        #expect(SettingsManager.normalizedLyricsAutoFullscreenSeconds(30) == 30)
        #expect(SettingsManager.normalizedLyricsAutoFullscreenSeconds(999) == 300)
    }

    @Test("Headphone remove/reconnect auto-resume policy handles window, manual pause, and route guards")
    func headphoneAutoResumePolicy() {
        let base = Date(timeIntervalSince1970: 1_750_000_000)

        // Resumes cleanly within 15-minute window when headphones reconnect.
        #expect(HeadphoneAutoResumePolicy.shouldAutoResume(
            enabled: true,
            pausedByHeadphoneRemovalAt: base,
            now: base.addingTimeInterval(120),
            hasCurrentTrack: true,
            isPlaying: false,
            isHeadphoneRoute: true,
            otherAudioPlaying: false
        ))

        // Manual pause (pausedByHeadphoneRemovalAt == nil) never triggers auto-resume.
        #expect(!HeadphoneAutoResumePolicy.shouldAutoResume(
            enabled: true,
            pausedByHeadphoneRemovalAt: nil,
            now: base.addingTimeInterval(5),
            hasCurrentTrack: true,
            isPlaying: false,
            isHeadphoneRoute: true,
            otherAudioPlaying: false
        ))

        // Expired after 15 minutes does not surprise-resume later.
        #expect(!HeadphoneAutoResumePolicy.shouldAutoResume(
            enabled: true,
            pausedByHeadphoneRemovalAt: base,
            now: base.addingTimeInterval(950),
            hasCurrentTrack: true,
            isPlaying: false,
            isHeadphoneRoute: true,
            otherAudioPlaying: false
        ))

        // Never resumes on built-in speaker or while another app is playing audio or when disabled.
        #expect(!HeadphoneAutoResumePolicy.shouldAutoResume(
            enabled: true,
            pausedByHeadphoneRemovalAt: base,
            now: base.addingTimeInterval(10),
            hasCurrentTrack: true,
            isPlaying: false,
            isHeadphoneRoute: false,
            otherAudioPlaying: false
        ))
        #expect(!HeadphoneAutoResumePolicy.shouldAutoResume(
            enabled: true,
            pausedByHeadphoneRemovalAt: base,
            now: base.addingTimeInterval(10),
            hasCurrentTrack: true,
            isPlaying: false,
            isHeadphoneRoute: true,
            otherAudioPlaying: true
        ))
        #expect(!HeadphoneAutoResumePolicy.shouldAutoResume(
            enabled: false,
            pausedByHeadphoneRemovalAt: base,
            now: base.addingTimeInterval(10),
            hasCurrentTrack: true,
            isPlaying: false,
            isHeadphoneRoute: true,
            otherAudioPlaying: false
        ))
    }

    @Test("Folia thermal budget enforces pixel caps on iPad Air large displays and legacy devices")
    func foliaThermalBudgetTabletAndLegacyGuards() {
        // Large iPad Air 7 13" display (1366x1024 pt): pixel cap keeps DPR near 1.0 instead of 1.5+.
        let ipadNominal = FoliaThermalBudget.limits(
            thermalState: .nominal,
            userLowPower: false,
            isMobile: true,
            viewportSize: CGSize(width: 1366, height: 1024),
            physicalMemoryBytes: 8_000_000_000,
            isLegacyOS: false
        )
        #expect(ipadNominal.maxDPR <= 1.05)
        #expect(ipadNominal.targetFPS <= 36)

        // Legacy 4 GB RAM iPhone / older iPad forces low-power shaders and low DPR/FPS automatically.
        let legacyPhone = FoliaThermalBudget.limits(
            thermalState: .nominal,
            userLowPower: false,
            isMobile: true,
            viewportSize: CGSize(width: 390, height: 844),
            physicalMemoryBytes: 4_000_000_000,
            isLegacyOS: false
        )
        #expect(legacyPhone.forceLowPowerShader)
        #expect(legacyPhone.maxDPR <= 1.15)
        #expect(legacyPhone.targetFPS <= 24)

        // Legacy iOS 16 device also activates low-power shader protection.
        let legacyOS = FoliaThermalBudget.limits(
            thermalState: .nominal,
            userLowPower: false,
            isMobile: true,
            viewportSize: CGSize(width: 430, height: 932),
            physicalMemoryBytes: 6_000_000_000,
            isLegacyOS: true
        )
        #expect(legacyOS.forceLowPowerShader)
    }

    @Test("PlayerActionBarItem customization normalizes duplicates, empties, and unknown persisted keys")
    func playerActionBarItemCustomization() {
        #expect(PlayerActionBarItem.defaultItems == [.chorus, .folia, .driving, .comments, .queue, .lyrics, .mv])
        #expect(PlayerActionBarItem.normalized([]) == PlayerActionBarItem.defaultItems)
        #expect(PlayerActionBarItem.normalized([.audioStudio, .karaoke, .audioStudio, .abLoop]) == [.audioStudio, .karaoke, .abLoop])
        #expect(PlayerActionBarItem.decoded(from: ["audioStudio", "nonexistent_key", "sleepTimer", "audioStudio"]) == [.audioStudio, .sleepTimer])
        #expect(PlayerActionBarItem.decoded(from: ["invalid"]) == PlayerActionBarItem.defaultItems)

        for item in PlayerActionBarItem.allCases {
            #expect(!item.title.isEmpty)
            #expect(!item.subtitle.isEmpty)
            #expect(!item.systemImage.isEmpty)
        }
    }

    @Test("AudioSpectrum demand and thermal bypasses cleanly gate FFT sampling")
    @MainActor
    func audioSpectrumDemandAndThermalBypass() {
        let spectrum = AudioSpectrum.shared
        spectrum.setBackgroundBypass(false)
        spectrum.setPowerSaverBypass(false)
        spectrum.setThermalBypass(false)
        spectrum.setDemandBypass(false)
        #expect(AudioSpectrum.isSamplingEnabled)

        spectrum.setDemandBypass(true)
        #expect(!AudioSpectrum.isSamplingEnabled)

        spectrum.setDemandBypass(false)
        spectrum.setThermalBypass(true)
        #expect(!AudioSpectrum.isSamplingEnabled)

        spectrum.setThermalBypass(false)
        #expect(AudioSpectrum.isSamplingEnabled)
    }

    @Test("BluetoothDeviceClassifier distinguishes headphones vs car, honors overrides and dismissal session lock")
    func bluetoothDeviceClassifierAndDismissalSessionLock() {
        #expect(BluetoothDeviceClassifier.inferKind(name: "AirPods Pro 2", isCarAudioPort: false) == .headphones)
        #expect(BluetoothDeviceClassifier.inferKind(name: "Sony WH-1000XM5", isCarAudioPort: false) == .headphones)
        #expect(BluetoothDeviceClassifier.inferKind(name: "BYD DiLink", isCarAudioPort: false) == .car)
        #expect(BluetoothDeviceClassifier.inferKind(name: "Tesla Model Y", isCarAudioPort: false) == .car)
        #expect(BluetoothDeviceClassifier.inferKind(name: "BMW 325i", isCarAudioPort: false) == .car)
        #expect(BluetoothDeviceClassifier.inferKind(name: "Custom BT Receiver", isCarAudioPort: true) == .car)

        // User override beats heuristic inference.
        let overrides: [String: BluetoothDeviceKind] = ["AirPods Pro 2": .car, "BYD DiLink": .headphones]
        #expect(BluetoothDeviceClassifier.effectiveKind(deviceName: "AirPods Pro 2", isCarAudioPort: false, overrides: overrides) == .car)
        #expect(BluetoothDeviceClassifier.effectiveKind(deviceName: "BYD DiLink", isCarAudioPort: false, overrides: overrides) == .headphones)

        // carDevicesOnly triggers for cars, never for headphones.
        #expect(BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: true,
            triggerMode: .carDevicesOnly,
            isBluetoothOrCarConnected: true,
            deviceKind: .car,
            dismissedSessionKey: nil,
            currentSessionKey: "session-1"
        ))
        #expect(!BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: true,
            triggerMode: .carDevicesOnly,
            isBluetoothOrCarConnected: true,
            deviceKind: .headphones,
            dismissedSessionKey: nil,
            currentSessionKey: "session-1"
        ))

        // allBluetooth triggers for headphones too, unless user dismissed this session or manualOnly / vanilla mode.
        #expect(BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: true,
            triggerMode: .allBluetooth,
            isBluetoothOrCarConnected: true,
            deviceKind: .headphones,
            dismissedSessionKey: nil,
            currentSessionKey: "session-1"
        ))
        #expect(!BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: true,
            triggerMode: .allBluetooth,
            isBluetoothOrCarConnected: true,
            deviceKind: .car,
            dismissedSessionKey: "session-1",
            currentSessionKey: "session-1"
        ))
        // New Bluetooth session after reconnect re-enables auto-entry.
        #expect(BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: true,
            triggerMode: .carDevicesOnly,
            isBluetoothOrCarConnected: true,
            deviceKind: .car,
            dismissedSessionKey: "session-1",
            currentSessionKey: "session-2"
        ))
        #expect(!BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: true,
            triggerMode: .manualOnly,
            isBluetoothOrCarConnected: true,
            deviceKind: .car,
            dismissedSessionKey: nil,
            currentSessionKey: "session-2"
        ))
        #expect(!BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: false,
            triggerMode: .allBluetooth,
            isBluetoothOrCarConnected: true,
            deviceKind: .car,
            dismissedSessionKey: nil,
            currentSessionKey: "session-2"
        ))
    }

    @Test("VanillaModeEasterEggTracker fires only on 3 taps within 2.5s window")
    func vanillaModeEasterEggRequiresThreeTapsWithinWindow() {
        var tracker = VanillaModeEasterEggTracker()
        let base = Date(timeIntervalSince1970: 1_000)

        let t1 = tracker.registerTap(at: base)
        let t2 = tracker.registerTap(at: base.addingTimeInterval(0.6))
        let t3 = tracker.registerTap(at: base.addingTimeInterval(1.2))
        #expect(!t1)
        #expect(!t2)
        #expect(t3)

        // Resets after triggering; slow taps (> 2.5s apart) must not fire.
        let s1 = tracker.registerTap(at: base.addingTimeInterval(2.0))
        let s2 = tracker.registerTap(at: base.addingTimeInterval(3.0))
        let s3 = tracker.registerTap(at: base.addingTimeInterval(5.0)) // first tap expired
        let s4 = tracker.registerTap(at: base.addingTimeInterval(5.2)) // 3.0, 5.0, 5.2 all within 2.5s
        #expect(!s1)
        #expect(!s2)
        #expect(!s3)
        #expect(s4)
    }

    @Test("SafariBarScrollCollapsePolicy collapses on sustained downward drag and expands on upward drag or near top")
    func safariBarScrollCollapsePolicyHysteresis() {
        var policy = SafariBarScrollCollapsePolicy()
        #expect(!policy.isCollapsed)

        // Near top always stays expanded.
        let r1 = policy.update(relativeOffsetY: 10, isUserInteracting: true)
        #expect(!r1)
        // Non-interactive programmatic jump does not collapse.
        let r2 = policy.update(relativeOffsetY: 120, isUserInteracting: false)
        #expect(!r2)
        // Small downward jitter (< 28pt) does not collapse.
        let r3 = policy.update(relativeOffsetY: 135, isUserInteracting: true)
        #expect(!r3)
        // Sustained downward scroll >= 28pt collapses.
        let r4 = policy.update(relativeOffsetY: 160, isUserInteracting: true)
        #expect(r4)
        // Small upward jitter (< 16pt) stays collapsed.
        let r5 = policy.update(relativeOffsetY: 150, isUserInteracting: true)
        #expect(r5)
        // Sustained upward scroll >= 16pt expands.
        let r6 = policy.update(relativeOffsetY: 130, isUserInteracting: true)
        #expect(!r6)
        // Collapse again, then reaching top <= 14pt forces expand even non-interactively.
        let r7 = policy.update(relativeOffsetY: 180, isUserInteracting: true)
        let r8 = policy.update(relativeOffsetY: 8, isUserInteracting: false)
        #expect(r7)
        #expect(!r8)
    }

    @Test("LocalPlaylistStore supports CRUD, deduplication, reorder, and disk persistence")
    @MainActor
    func localPlaylistStoreCRUDDedupReorderAndPersistence() throws {
        func makeTrack(id: Int, name: String, artist: String) throws -> Track {
            let raw: [String: Any] = [
                "id": id,
                "name": name,
                "ar": [["id": id * 10, "name": artist]],
                "al": ["id": id * 100, "name": "LocalAlbum", "picUrl": "https://example.com/\(id).jpg"],
                "dt": 200_000,
            ]
            return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: raw))
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-localpl-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("local-playlists.json")

        let t1 = try makeTrack(id: 5001, name: "夜曲", artist: "周杰伦")
        let t2 = try makeTrack(id: 5002, name: "晴天", artist: "周杰伦")
        let t3 = try makeTrack(id: 5003, name: "稻香", artist: "周杰伦")

        let store = LocalPlaylistStore(fileURL: fileURL)
        let created = store.createPlaylist(name: "通勤歌单", note: "离线自建", initialTracks: [t1, t1, t2])
        #expect(created.tracks.map(\.id) == [5001, 5002])

        let added = store.addTracks([t2, t3], to: created.id)
        #expect(added == 1)
        #expect(store.playlist(id: created.id)?.tracks.map(\.id) == [5001, 5002, 5003])

        store.renamePlaylist(id: created.id, name: "夜跑歌单", note: "更新备注")
        #expect(store.playlist(id: created.id)?.name == "夜跑歌单")

        store.moveTracks(in: created.id, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(store.playlist(id: created.id)?.tracks.map(\.id) == [5003, 5001, 5002])

        store.removeTrack(trackID: 5001, from: created.id)
        #expect(store.playlist(id: created.id)?.tracks.map(\.id) == [5003, 5002])

        // Reload from disk verifies persistence.
        let reloaded = LocalPlaylistStore(fileURL: fileURL)
        #expect(reloaded.playlists.count == 1)
        #expect(reloaded.playlists.first?.name == "夜跑歌单")
        #expect(reloaded.playlists.first?.tracks.map(\.id) == [5003, 5002])
        #expect(reloaded.playlists.first?.collageArtworkURLs.count == 2)

        reloaded.deletePlaylist(id: created.id)
        #expect(reloaded.playlists.isEmpty)
    }

    @Test("AggregateRoamingService interleaves across platforms and deduplicates identical songs")
    func aggregateRoamingInterleaveAndDeduplicate() throws {
        func makeTrack(id: Int, name: String, artist: String) throws -> Track {
            let raw: [String: Any] = [
                "id": id,
                "name": name,
                "ar": [["id": id * 10, "name": artist]],
                "al": ["id": id * 100, "name": "Album"],
                "dt": 210_000,
            ]
            return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: raw))
        }

        let a1 = try makeTrack(id: 6001, name: "七里香", artist: "周杰伦")
        let a2 = try makeTrack(id: 6002, name: "搁浅", artist: "周杰伦")
        let b1 = try makeTrack(id: 7001, name: "七里香", artist: "周杰伦") // duplicate signature across platforms
        let b2 = try makeTrack(id: 7002, name: "富士山下", artist: "陈奕迅")
        let c1 = try makeTrack(id: 8001, name: "红豆", artist: "王菲")
        let c2 = try makeTrack(id: 8002, name: "排除曲", artist: "测试")

        let merged = AggregateRoamingService.interleaveAndDeduplicate(
            buckets: [[a1, a2], [b1, b2], [c1, c2]],
            excludingIDs: [8002],
            limit: 4
        )
        // Deduplicating b1 (7001) must not waste bucket B's round-1 quota, so b2 (7002) advances fairly.
        #expect(merged.map(\.id) == [6001, 7002, 8001, 6002])
    }

    @Test("Gapless/AutoMix mutual exclusion, Pure Vanilla dry DSP bypass, and ByteRangePlanner merging")
    @MainActor
    func gaplessAutoMixMutualExclusionAndByteRangePlanner() {
        let settings = SettingsManager.shared
        let prevGapless = settings.gaplessPlaybackEnabled
        let prevAutomix = settings.automixEnabled
        let prevEnhanced = settings.enhancedFeaturesEnabled
        defer {
            settings.gaplessPlaybackEnabled = prevGapless
            settings.automixEnabled = prevAutomix
            settings.enhancedFeaturesEnabled = prevEnhanced
        }

        settings.automixEnabled = true
        settings.gaplessPlaybackEnabled = true
        #expect(settings.gaplessPlaybackEnabled)
        #expect(!settings.automixEnabled)

        settings.automixEnabled = true
        #expect(settings.automixEnabled)
        #expect(!settings.gaplessPlaybackEnabled)

        // Pure Vanilla Mode forces dry bypass in AudioStudioManager even if a preset is active.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-vanilla-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let studio = AudioStudioManager(fileURL: dir.appendingPathComponent("studio.json"))
        if let preset = AudioEffectPreset.builtInPresets.first(where: { $0.id != AudioEffectPreset.flat.id }) {
            studio.selectPreset(preset)
        }
        settings.enhancedFeaturesEnabled = true
        #expect(studio.currentRenderConfiguration.hasAnyActiveNode)
        settings.enhancedFeaturesEnabled = false
        #expect(!studio.currentRenderConfiguration.hasAnyActiveNode)

        // ByteRangePlanner merges cached ranges and schedules only missing slices.
        var planner = ByteRangePlanner()
        planner.recordCached(0..<100)
        planner.recordCached(100..<200)
        #expect(planner.cachedByteCount == 200)
        #expect(planner.cachedRange(containing: 150) == 0..<200)
        let missing = planner.scheduleMissingRanges(in: 0..<500)
        #expect(missing.map(\.range) == [200..<500])
        planner.recordCached(200..<500)
        #expect(planner.isComplete(contentLength: 500))
    }

    @Test("RemoteAnnouncementPolicy filters disabled, dismissed, expired, and version-bounded announcements")
    func remoteAnnouncementPolicyEligibility() {
        let now = RemoteAnnouncementPolicy.parseISO8601("2026-12-25T12:00:00Z")!

        let active = RemoteAnnouncement(
            id: "2026-xmas",
            enabled: true,
            title: "圣诞节快乐",
            message: "感谢支持！",
            badge: "节日",
            ctaTitle: "主页",
            ctaURL: "https://github.com/91vrvd",
            imageURL: nil,
            minVersion: "0.1.7",
            maxVersion: "2.0.0",
            expiresAt: "2026-12-27T00:00:00Z",
            showOnce: true
        )
        #expect(RemoteAnnouncementPolicy.shouldPresent(announcement: active, currentVersion: "0.1.7", dismissedIDs: [], now: now))
        #expect(!RemoteAnnouncementPolicy.shouldPresent(announcement: active, currentVersion: "0.1.7", dismissedIDs: ["2026-xmas"], now: now))
        #expect(!RemoteAnnouncementPolicy.shouldPresent(announcement: active, currentVersion: "0.1.6", dismissedIDs: [], now: now))
        #expect(!RemoteAnnouncementPolicy.shouldPresent(announcement: active, currentVersion: "3.0.0", dismissedIDs: [], now: now))

        let expiredNow = RemoteAnnouncementPolicy.parseISO8601("2026-12-28T00:00:00Z")!
        #expect(!RemoteAnnouncementPolicy.shouldPresent(announcement: active, currentVersion: "0.1.7", dismissedIDs: [], now: expiredNow))

        let disabled = RemoteAnnouncement(id: "x", enabled: false, title: "Hi", message: "Body")
        #expect(!RemoteAnnouncementPolicy.shouldPresent(announcement: disabled, currentVersion: "0.1.7", dismissedIDs: [], now: now))
    }

    @Test("LocalAudioFileMatcher & LocalAudioLibraryStore scan local audio files and sidecar .lrc lyrics")
    @MainActor
    func localAudioFileMatcherAndStoreScanning() async throws {
        #expect(LocalAudioFileMatcher.isSupportedAudioFile(URL(fileURLWithPath: "/tmp/song.mp3")))
        #expect(LocalAudioFileMatcher.isSupportedAudioFile(URL(fileURLWithPath: "/tmp/lossless.FLAC")))
        #expect(LocalAudioFileMatcher.isSupportedAudioFile(URL(fileURLWithPath: "/tmp/voice.m4a")))
        #expect(LocalAudioFileMatcher.isSupportedAudioFile(URL(fileURLWithPath: "/tmp/master.wav")))
        #expect(!LocalAudioFileMatcher.isSupportedAudioFile(URL(fileURLWithPath: "/tmp/.hidden.mp3")))
        #expect(!LocalAudioFileMatcher.isSupportedAudioFile(URL(fileURLWithPath: "/tmp/notes.txt")))

        let parsed1 = LocalAudioFileMatcher.parseFilenameFallback("周杰伦 - 晴天.flac")
        #expect(parsed1.artist == "周杰伦")
        #expect(parsed1.title == "晴天")
        let parsed2 = LocalAudioFileMatcher.parseFilenameFallback("01 - 林俊杰 - 江南.mp3")
        #expect(parsed2.artist == "林俊杰")
        #expect(parsed2.title == "江南")

        let idA = LocalAudioFileMatcher.deterministicTrackID(for: "/music/a.mp3")
        let idB = LocalAudioFileMatcher.deterministicTrackID(for: "/music/b.mp3")
        #expect(idA < 0 && idB < 0 && idA != idB)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("coda-local-audio-\(UUID().uuidString)")
        let musicDir = root.appendingPathComponent("Music", isDirectory: true)
        let supportDir = root.appendingPathComponent("Support", isDirectory: true)
        try FileManager.default.createDirectory(at: musicDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let mp3URL = musicDir.appendingPathComponent("测试歌手 - 本地曲目.mp3")
        let lrcURL = musicDir.appendingPathComponent("测试歌手 - 本地曲目.lrc")
        try Data([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]).write(to: mp3URL)
        try Data("[00:01.00]本地歌词第一句\n[00:05.00]本地歌词第二句".utf8).write(to: lrcURL)

        let store = LocalAudioLibraryStore(managedMusicDirectory: musicDir, supportDirectory: supportDir)
        await store.rescan()
        #expect(store.items.count == 1)
        let item = try #require(store.items.first)
        #expect(item.title == "本地曲目")
        #expect(item.artist == "测试歌手")
        #expect(item.formatBadge == "MP3")
        #expect(store.playableFileURL(for: item.id)?.standardizedFileURL == mp3URL.standardizedFileURL)
        let sidecar = store.sidecarLyrics(for: item.id)
        #expect(sidecar?.contains("本地歌词第一句") == true)
    }

    @Test("About page custom links point to 91vrvd/Coda and all 3 iPhone bottom bar styles exist")
    func aboutInfoCustomLinksAndBottomBarStyles() {
        let info = AppAboutInfo()
        #expect(info.customWebsiteURL?.absoluteString == "https://github.com/91vrvd")
        #expect(info.customRepositoryURL?.absoluteString == "https://github.com/91vrvd/Coda")
        #expect(info.customIssuesURL?.absoluteString == "https://github.com/91vrvd/Coda/issues")
        #expect(info.customReleasesURL?.absoluteString == "https://github.com/91vrvd/Coda/releases")
        #expect(info.customSponsorURL?.absoluteString == "https://ifdian.net/a/91vrvd")
        #expect(AppAboutInfo.SponsorTier.all.count == 4)
        #expect(IOSBottomBarStyle.allCases == [.native, .appleMusicCollapsible, .safariCompact])
    }

    @Test("CustomSourceStore sorts enabled sources fastest-first by latency and protects Safari bar against bottom bounce")
    func customSourceLatencySortingAndBottomBounceProtection() {
        func makeSource(_ id: String, enabled: Bool = true, savedMs: Int? = nil) -> CustomSource {
            CustomSource(
                id: id,
                name: id,
                summary: "",
                version: "1.0",
                author: "",
                homepage: "",
                script: "// lx",
                sourceURL: nil,
                isEnabled: enabled,
                importedAt: Date(),
                capabilities: nil,
                lastLatencyMs: savedMs
            )
        }

        let input = [
            makeSource("disabled_fast", enabled: false, savedMs: 50),
            makeSource("failed_live", enabled: true),
            makeSource("slow_live", enabled: true),
            makeSource("unmeasured", enabled: true),
            makeSource("saved_only", enabled: true, savedMs: 320),
            makeSource("fast_live", enabled: true),
        ]
        let latencies: [String: CustomSourceStore.Latency] = [
            "failed_live": .failed("timeout"),
            "slow_live": .measured(milliseconds: 980),
            "fast_live": .measured(milliseconds: 185),
        ]

        let sorted = CustomSourceStore.sortedByLatency(input, latencies: latencies)
        #expect(sorted.map(\.id) == [
            "fast_live",
            "slow_live",
            "saved_only",
            "unmeasured",
            "failed_live",
            "disabled_fast",
        ])
        #expect(CustomSourceStore.latencyScoreBonus(milliseconds: 185) > CustomSourceStore.latencyScoreBonus(milliseconds: 980))

        // Bottom bounce near maxScrollableOffset must not falsely expand a collapsed bar.
        var policy = SafariBarScrollCollapsePolicy()
        _ = policy.update(relativeOffsetY: 100, isUserInteracting: true, maxScrollableOffset: 600)
        _ = policy.update(relativeOffsetY: 590, isUserInteracting: true, maxScrollableOffset: 600)
        #expect(policy.isCollapsed)
        let afterBounce = policy.update(relativeOffsetY: 615, isUserInteracting: true, maxScrollableOffset: 600)
        #expect(afterBounce)
        let afterBounceBack = policy.update(relativeOffsetY: 598, isUserInteracting: true, maxScrollableOffset: 600)
        #expect(afterBounceBack)
    }

    @Test("CodaResourceBundle resolves Contents/Resources on packaged macOS apps without fatal Bundle.module fallback")
    func resourceBundleResolvesPackagedMacOSAndIOSSafely() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("coda-bundle-res-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        func makeMinimalBundle(at url: URL, id: String, executable: String? = nil) throws {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            var dict: [String: Any] = [
                "CFBundleIdentifier": id,
                "CFBundleInfoDictionaryVersion": "6.0",
                "CFBundlePackageType": executable != nil ? "APPL" : "BNDL",
                "CFBundleVersion": "1"
            ]
            if let executable {
                dict["CFBundleExecutable"] = executable
            }
            let plistData = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
            let contents = executable != nil && url.path.contains("MockMac.app")
                ? url.appendingPathComponent("Contents", isDirectory: true)
                : url
            try fm.createDirectory(at: contents, withIntermediateDirectories: true)
            try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        }

        // 1. Packaged macOS .app layout: Coda.app/Contents/Resources/Coda_CodaCore.bundle
        let macAppURL = root.appendingPathComponent("MockMac.app", isDirectory: true)
        try makeMinimalBundle(at: macAppURL, id: "com.test.mockmac", executable: "Coda")
        let macResources = macAppURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let macResourceBundleURL = macResources.appendingPathComponent(CodaResourceBundle.bundleDirectoryName, isDirectory: true)
        try makeMinimalBundle(at: macResourceBundleURL, id: "com.test.codacore.mac")

        let macMainBundle = try #require(Bundle(url: macAppURL))
        let resolvedMac = CodaResourceBundle.resolveBundle(
            mainBundle: macMainBundle,
            anchorBundle: nil,
            allowModuleFallback: false
        )
        #expect(resolvedMac?.bundleURL.standardizedFileURL == macResourceBundleURL.standardizedFileURL)

        // 2. Packaged iOS .app layout: CodaIOS.app/Coda_CodaCore.bundle
        let iosAppURL = root.appendingPathComponent("MockIOS.app", isDirectory: true)
        try makeMinimalBundle(at: iosAppURL, id: "com.test.mockios", executable: "CodaIOS")
        let iosResourceBundleURL = iosAppURL.appendingPathComponent(CodaResourceBundle.bundleDirectoryName, isDirectory: true)
        try makeMinimalBundle(at: iosResourceBundleURL, id: "com.test.codacore.ios")

        let iosMainBundle = try #require(Bundle(url: iosAppURL))
        let resolvedIOS = CodaResourceBundle.resolveBundle(
            mainBundle: iosMainBundle,
            anchorBundle: nil,
            allowModuleFallback: false
        )
        #expect(resolvedIOS?.bundleURL.standardizedFileURL == iosResourceBundleURL.standardizedFileURL)

        // 3. Packaged .app missing Coda_CodaCore.bundle returns nil safely without triggering fatal Bundle.module.
        let emptyAppURL = root.appendingPathComponent("EmptyApp.app", isDirectory: true)
        try makeMinimalBundle(at: emptyAppURL, id: "com.test.emptyapp", executable: "Empty")
        let emptyMainBundle = try #require(Bundle(url: emptyAppURL))
        let resolvedEmpty = CodaResourceBundle.resolveBundle(mainBundle: emptyMainBundle, anchorBundle: nil)
        #expect(resolvedEmpty == nil)
    }

    @Test("Voice recording interruption never hijacks microphone and resumes cleanly on ended")
    func voiceRecordingInterruptionNeverHijacks() {
        // While WeChat/QQ is recording a voice message, `isOtherAudioPlaying` stays `false`
        // and `sawOtherAudioActive` is `false` — watcher MUST NOT hijack or resume mid-recording!
        #expect(!AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
            consecutiveSilentTicks: 10,
            otherAudioPlaying: false,
            smartCoexistence: true,
            sawOtherAudioActive: false,
            isAudioSessionInterrupted: false
        ))
        // Even if active interruption is still in progress, never reclaim Now Playing.
        #expect(!AudioInterruptionRecoveryPolicy.shouldReclaimNowPlaying(
            smartCoexistence: true,
            hasCurrentTrack: true,
            otherAudioPlaying: false,
            isAudioSessionInterrupted: true
        ))
        // Once another app WAS actively playing audio and then stopped, watcher fallback is allowed.
        #expect(AudioInterruptionRecoveryPolicy.shouldTriggerWatcherRecovery(
            consecutiveSilentTicks: 2,
            otherAudioPlaying: false,
            smartCoexistence: true,
            sawOtherAudioActive: true,
            isAudioSessionInterrupted: false
        ))
        // Once voice recording finishes (`.interruptionNotification(.ended)`), music auto-resumes seamlessly.
        #expect(AudioInterruptionRecoveryPolicy.shouldAutoResume(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: false,
            interruptionDuration: 28,
            otherAudioPlaying: false
        ))
    }

    @Test("Linwf2004 AI Stems mirror sources, fuzzy stem cache matching, and Gradio URL parsing")
    func aiStemsEngineHelpers() {
        let sources = StemModelManager.mirrorFirstSources(
            for: "https://huggingface.co/dexxdean/htdemucs-coreml/resolve/main/HTDemucs_CoreML_FP16.mlpackage/Manifest.json"
        )
        #expect(sources.count == 2)
        #expect(sources[0].url.host == "hf-mirror.com")
        #expect(sources[1].url.host == "huggingface.co")

        let meta = AccompanimentCoordinator.StemCacheMeta(
            trackKey: "netease_123",
            title: "七里香 (Live)",
            artist: "周杰伦",
            duration: 299.0
        )
        #expect(AccompanimentCoordinator.fuzzyMatches(meta: meta, title: "七里香", artist: "周杰伦", duration: 300.5))
        #expect(!AccompanimentCoordinator.fuzzyMatches(meta: meta, title: "晴天", artist: "周杰伦", duration: 299.0))
        #expect(!AccompanimentCoordinator.fuzzyMatches(meta: meta, title: "七里香", artist: "周杰伦", duration: 240.0))

        let spaceURL = OnlineStemSeparator.spaceBaseURL("owiedotch/demucs-stem-separation")
        #expect(spaceURL?.absoluteString == "https://owiedotch-demucs-stem-separation.hf.space")

        let extracted = OnlineStemSeparator.extractStemURLs(from: [
            "vocals_url": "https://example.com/v.mp3",
            "no_vocals": "https://example.com/acc.mp3",
        ])
        #expect(extracted["vocals"]?.absoluteString == "https://example.com/v.mp3")
        #expect(extracted["accompaniment"]?.absoluteString == "https://example.com/acc.mp3")
    }

    @Test("Heartbeat 1:1 core ports: Lock Screen framing, Ripple tuning, WASM AFP bundle, bottom bar pruning & announcement CTA")
    func heartbeatPortedPolicies() throws {
        // Face near the right edge of a 1000x1000 cover cropped to 3:4 (750x1000) should shift crop right, clamped to x=250.
        let rightFace = ArtworkFraming.Detection(
            point: CGPoint(x: 0.9, y: 0.35),
            source: .face,
            faceUnion: nil,
            largestFaceCenter: CGPoint(x: 0.9, y: 0.35)
        )
        let crop = ArtworkFraming.cropRect(
            imageSize: CGSize(width: 1000, height: 1000),
            targetAspect: 3.0 / 4.0,
            detection: rightFace
        )
        #expect(abs(crop.width - 750) < 0.01)
        #expect(abs(crop.height - 1000) < 0.01)
        #expect(abs(crop.minX - 250) < 0.01)

        // Exact Heartbeat Ripple defaults & styles
        #expect(CoverTransitionStyle.allCases == [.normal, .ripple, .ripple2])
        #expect(RippleCoverTransitionTuning.standard.rippleDuration == 2.0)
        #expect(RippleCoverTransitionTuning.standard.rippleAmplitude == 25)
        #expect(RippleCoverTransitionTuning.standard.rippleFrequency == 20)
        #expect(RippleCoverTransitionTuning.standard.revealDuration == 0.45)
        #expect(RippleCoverTransitionTuning.standard.revealFeather == 100)

        // Heartbeat official NetEase WASM AFP resources must be bundled in CodaResourceBundle
        #expect(NeteaseAudioFingerprintGenerator.hasBundledResources())

        // Clean 3 verified iPhone bottom bar styles (Native, Apple Music Collapsible, Safari Compact)
        #expect(IOSBottomBarStyle.allCases == [.native, .appleMusicCollapsible, .safariCompact])
        #expect(ChorusHighlightStyle.allCases.count == 4)

        // Remote announcement multi-button actions + backward-compatible legacy CTA
        let ann = RemoteAnnouncement(
            id: "test-3btn",
            enabled: true,
            title: "T",
            message: "M",
            ctaTitle: "主页",
            ctaURL: "https://github.com/91vrvd",
            secondaryCTATitle: "反馈",
            secondaryCTAURL: "https://github.com/91vrvd/Coda/issues"
        )
        #expect(ann.resolvedCTAURL?.absoluteString == "https://github.com/91vrvd")
        #expect(ann.resolvedSecondaryCTAURL?.absoluteString == "https://github.com/91vrvd/Coda/issues")
        #expect(ann.resolvedActions.count == 2)
        #expect(ann.resolvedActions[0].emphasis == .primary)
        #expect(ann.resolvedActions[1].emphasis == .secondary)

        let multiJSON = Data(#"""
        {
          "id": "multi-btn-2026",
          "enabled": true,
          "title": "版本提示",
          "message": "支持任意多按钮与安全协议白名单",
          "ctaTitle": "兼容旧版",
          "ctaURL": "https://github.com/91vrvd",
          "dismissTitle": "稍后再说",
          "actions": [
            { "title": "关注我的 GitHub", "url": "https://github.com/91vrvd", "icon": "person.crop.circle.badge.plus", "style": "primary", "dismissOnTap": false },
            { "title": "AltStore 一键安装", "url": "altstore://source?url=https://github.com/91vrvd/Coda/releases/latest/download/altstore.json", "icon": "arrow.down.circle.fill", "style": "secondary", "dismissOnTap": false },
            { "title": "提交问题", "url": "https://github.com/91vrvd/Coda/issues", "style": "subtle" },
            { "title": "爱发电支持", "url": "https://ifdian.net/a/91vrvd", "icon": "heart.fill", "style": "subtle" },
            { "title": "恶意协议应过滤", "url": "javascript:alert(1)" }
          ]
        }
        """#.utf8)
        let multi = try JSONDecoder().decode(RemoteAnnouncement.self, from: multiJSON)
        #expect(multi.effectiveDismissTitle == "稍后再说")
        #expect(multi.resolvedActions.count == 4)
        #expect(multi.resolvedActions[0].emphasis == .primary)
        #expect(multi.resolvedActions[0].dismissOnTap == false)
        #expect(multi.resolvedActions[1].url.scheme == "altstore")
        #expect(multi.resolvedActions[1].emphasis == .secondary)
        #expect(multi.resolvedActions[2].emphasis == .subtle)
        #expect(multi.resolvedActions[3].icon == "heart.fill")
    }

    @Test("iOS audio session policy never hijacks WeChat/QQ voice input or system dictation")
    func audioSessionMicrophoneCoexistencePolicy() {
        // 1. Route `.categoryChange` / `.override` (fired the instant WeChat/QQ/dictation opens mic)
        // MUST NEVER reactivate `.playback` — whether Coda is playing OR paused!
        #expect(!AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
            kind: .categoryChange, isPlaying: false, isInterrupted: false, hasVoiceMicRoute: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
            kind: .categoryChange, isPlaying: true, isInterrupted: false, hasVoiceMicRoute: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
            kind: .override, isPlaying: true, isInterrupted: false, hasVoiceMicRoute: false
        ))

        // 2. `.newDeviceAvailable` (e.g. AirPods switching to HFP voice mic for WeChat) MUST NOT
        // reactivate when paused, interrupted, or when a voice mic route is active.
        #expect(!AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
            kind: .newDeviceAvailable, isPlaying: false, isInterrupted: false, hasVoiceMicRoute: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
            kind: .newDeviceAvailable, isPlaying: true, isInterrupted: true, hasVoiceMicRoute: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
            kind: .newDeviceAvailable, isPlaying: true, isInterrupted: false, hasVoiceMicRoute: true
        ))
        #expect(AudioSessionActivationPolicy.shouldReactivateOnRouteChange(
            kind: .newDeviceAvailable, isPlaying: true, isInterrupted: false, hasVoiceMicRoute: false
        ))

        // 3. Entering background while paused/idle MUST deactivate the audio session unless waiting on headphone ear-in.
        #expect(AudioSessionActivationPolicy.shouldDeactivateOnBackground(
            isPlaying: false, hasPendingHeadphoneAutoResume: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldDeactivateOnBackground(
            isPlaying: true, hasPendingHeadphoneAutoResume: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldDeactivateOnBackground(
            isPlaying: false, hasPendingHeadphoneAutoResume: true
        ))

        // 4. Automatic car/Bluetooth refresh NEVER activates session when paused or interrupted.
        #expect(!AudioSessionActivationPolicy.shouldActivateOnCarRefresh(
            userInitiated: false, isPlaying: false, isInterrupted: false, isAppActive: false, hasVoiceMicRoute: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldActivateOnCarRefresh(
            userInitiated: false, isPlaying: true, isInterrupted: true, isAppActive: false, hasVoiceMicRoute: false
        ))
        #expect(AudioSessionActivationPolicy.shouldActivateOnCarRefresh(
            userInitiated: true, isPlaying: false, isInterrupted: false, isAppActive: true, hasVoiceMicRoute: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldActivateOnCarRefresh(
            userInitiated: true, isPlaying: false, isInterrupted: false, isAppActive: true, hasVoiceMicRoute: true
        ))

        // 5. Interruption end resumes ONLY when previously playing AND no voice mic / secondary silence hint is active.
        #expect(!AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: false,
            hasShouldResumeOption: true,
            interruptionDuration: 2,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: false
        ))
        #expect(!AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: true,
            interruptionDuration: 4,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: true
        ))
        #expect(!AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: false,
            interruptionDuration: 4,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: true,
            hasVoiceMicRoute: false
        ))
        #expect(AudioSessionActivationPolicy.shouldResumeAfterInterruptionEnd(
            smartCoexistence: true,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: true,
            interruptionDuration: 8,
            otherAudioPlaying: false,
            secondaryAudioShouldBeSilenced: false,
            hasVoiceMicRoute: false
        ))

        // 6. Background reclaim is strictly forbidden so Coda never hijacks another app's mic transition.
        #expect(!AudioInterruptionRecoveryPolicy.shouldReclaimNowPlaying(
            smartCoexistence: true,
            hasCurrentTrack: true,
            otherAudioPlaying: false,
            isAudioSessionInterrupted: false,
            isAppActive: false,
            hasVoiceMicRoute: false
        ))
    }

    @Test("Real-signal FFT & transient crest symmetry for pitch-up and pitch-down through AudioPlayer.wire")
    func symmetricPitchShiftFFTAndTransientIntegrity() throws {
        let sr = 44_100.0
        let outFmt = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr, channels: 2, interleaved: true))

        func measure(semitones: Double, compensation: Double) throws -> (freqHz: Double, rms: Double, crest: Double) {
            let engine = AVAudioEngine()
            try engine.enableManualRenderingMode(.realtime, format: outFmt, maximumFrameCount: 8192)

            var sampleIdx = 0
            let maxCap = 8192 * 4
            let rawPtr = UnsafeMutablePointer<Float>.allocate(capacity: maxCap * 2)
            let abl = AudioBufferList.allocate(maximumBuffers: 1)
            abl[0].mNumberChannels = 2
            abl[0].mData = UnsafeMutableRawPointer(rawPtr)
            defer {
                rawPtr.deallocate()
                abl.unsafeMutablePointer.deallocate()
            }

            let ok = engine.inputNode.setManualRenderingInputPCMFormat(outFmt) { frameCount in
                for i in 0..<Int(frameCount) {
                    let t = Double(sampleIdx) / sr
                    var s = 0.35 * sin(2 * .pi * 220.0 * t)
                          + 0.20 * sin(2 * .pi * 440.0 * t)
                          + 0.12 * sin(2 * .pi * 660.0 * t)
                    let beatPos = sampleIdx % Int(sr * 0.25)
                    if beatPos < 200 {
                        s += 0.45 * Foundation.exp(-Double(beatPos) / 40.0) * sin(2 * .pi * 1200.0 * Double(beatPos) / sr)
                    }
                    sampleIdx += 1
                    rawPtr[i * 2] = Float(s)
                    rawPtr[i * 2 + 1] = Float(s)
                }
                abl[0].mDataByteSize = frameCount * 8
                return UnsafePointer(abl.unsafeMutablePointer)
            }
            try #require(ok)

            var tuning = ProTuningSettings()
            tuning.semitones = Int(semitones)
            tuning.pitchSpeedCompensation = compensation

            let varispeed = AVAudioUnitVarispeed()
            varispeed.rate = tuning.varispeedRate
            let timePitch = AVAudioUnitTimePitch()
            timePitch.rate = 1.0
            timePitch.pitch = tuning.residualPitchCents

            let useVarispeed = abs(tuning.varispeedRate - 1.0) >= 0.001
            let useTimePitch = abs(tuning.residualPitchCents) >= 0.1
            if useVarispeed { engine.attach(varispeed) }
            if useTimePitch { engine.attach(timePitch) }
            AudioPlayer.wire(
                engine: engine,
                format: outFmt,
                varispeed: useVarispeed ? varispeed : nil,
                timePitch: useTimePitch ? timePitch : nil,
                effects: []
            )
            if useTimePitch {
                #expect(timePitch.overlap == 12.0)
            }
            engine.prepare()
            try engine.start()

            let rb = engine.manualRenderingBlock
            let slice: AVAudioFrameCount = 512
            let outPtr = UnsafeMutablePointer<Float>.allocate(capacity: Int(slice) * 2)
            let outABL = AudioBufferList.allocate(maximumBuffers: 1)
            outABL[0].mNumberChannels = 2
            outABL[0].mData = UnsafeMutableRawPointer(outPtr)
            defer {
                engine.stop()
                outPtr.deallocate()
                outABL.unsafeMutablePointer.deallocate()
            }

            var mono: [Float] = []
            mono.reserveCapacity(102_400)
            for _ in 0..<200 {
                outABL[0].mDataByteSize = slice * 8
                var status: OSStatus = noErr
                let renderStatus = rb(slice, outABL.unsafeMutablePointer, &status)
                #expect(renderStatus == .success && status == noErr)
                let frames = Int(outABL[0].mDataByteSize) / 8
                for i in 0..<frames { mono.append(outPtr[i * 2]) }
            }

            let seg = Array(mono[44_100..<(44_100 + 32_768)])
            let peak = seg.map { abs($0) }.max() ?? 0
            let rms = sqrt(seg.reduce(0.0) { $0 + Double($1 * $1) } / Double(seg.count))
            let crest = Double(peak) / max(rms, 1e-6)

            let nFFT = 16_384
            var x = Array(seg[0..<nFFT])
            var win = [Float](repeating: 0, count: nFFT)
            vDSP_hann_window(&win, vDSP_Length(nFFT), Int32(vDSP_HANN_NORM))
            vDSP_vmul(x, 1, win, 1, &x, 1, vDSP_Length(nFFT))
            let log2n = vDSP_Length(log2(Double(nFFT)))
            let setup = try #require(vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)))
            defer { vDSP_destroy_fftsetup(setup) }
            var real = [Float](repeating: 0, count: nFFT / 2)
            var imag = [Float](repeating: 0, count: nFFT / 2)
            real.withUnsafeMutableBufferPointer { rBuf in
                imag.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    x.withUnsafeBytes { bytes in
                        vDSP_ctoz(bytes.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(nFFT / 2))
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                }
            }
            var peakIdx = 0
            var peakMag: Float = 0
            for k in 1..<(nFFT / 2) {
                let m = sqrt(real[k] * real[k] + imag[k] * imag[k])
                if m > peakMag { peakMag = m; peakIdx = k }
            }
            return (Double(peakIdx) * sr / Double(nFFT), rms, crest)
        }

        // Verify exact musical frequency AND symmetric RMS/crest for pitch-down vs pitch-up across 0%, 50%, 100% compensation
        for comp in [0.0, 0.5, 1.0] {
            let down4 = try measure(semitones: -4, compensation: comp)
            let up4 = try measure(semitones: +4, compensation: comp)
            let down2 = try measure(semitones: -2, compensation: comp)
            let up2 = try measure(semitones: +2, compensation: comp)

            #expect(abs(down4.freqHz - 220.0 * pow(2.0, -4.0 / 12.0)) < 3.5)
            #expect(abs(up4.freqHz - 220.0 * pow(2.0, 4.0 / 12.0)) < 3.5)
            #expect(abs(down2.freqHz - 220.0 * pow(2.0, -2.0 / 12.0)) < 3.5)
            #expect(abs(up2.freqHz - 220.0 * pow(2.0, 2.0 / 12.0)) < 3.5)

            // Symmetric energy and crisp preserved transients in both directions (no pitch-down collapse!)
            #expect(abs(down4.rms - up4.rms) < 0.03)
            #expect(down4.crest > 2.2 && up4.crest > 2.2)
            #expect(abs(down4.crest - up4.crest) < 0.35)
        }
    }

    @Test("AggregateFeedMixer 2.0 weighted interleave, conservative sameRecording dedup, tail patching & error roll-up")
    func aggregateFeedMixerWeightedDeduplicationAndTailPatching() throws {
        func makeTrack(id: Int, name: String, artist: String, durationSec: Int = 210, source: MusicProvider = .netease) throws -> Track {
            var raw: [String: Any] = [
                "id": id,
                "name": name,
                "ar": [["id": id * 10, "name": artist]],
                "al": ["id": id * 100, "name": "Album"],
                "dt": durationSec * 1000,
            ]
            if source != .netease {
                raw["platformSong"] = [
                    "source": source.rawValue,
                    "id": id,
                    "name": name,
                    "artists": artist,
                    "album": "Album",
                    "duration": Double(durationSec),
                    "fee": 0,
                ]
            }
            let data = try JSONSerialization.data(withJSONObject: raw)
            return try JSONDecoder().decode(Track.self, from: data)
        }

        // 1. Conservative sameRecording dedup: studio duplicate collapses, Live/Remix/duration-mismatch stay distinct.
        let studioNE = try makeTrack(id: 1, name: "晴天", artist: "周杰伦", durationSec: 269, source: .netease)
        let studioQQ = try makeTrack(id: 2, name: "晴 天 (Remastered)", artist: "周杰伦", durationSec: 271, source: .qq)
        let liveQQ = try makeTrack(id: 3, name: "晴天 (Live)", artist: "周杰伦", durationSec: 270, source: .qq)
        let diffDurQQ = try makeTrack(id: 4, name: "晴天", artist: "周杰伦", durationSec: 295, source: .qq)
        #expect(AggregateTrackMatcher.sameRecording(studioNE, studioQQ))
        #expect(!AggregateTrackMatcher.sameRecording(studioNE, liveQQ))
        #expect(!AggregateTrackMatcher.sameRecording(studioNE, diffDurQQ))

        // 2. Weighted round-robin: lane 0 weight 2, lane 1 weight 1; deduped track MUST NOT waste lane 1's quota!
        let n1 = try makeTrack(id: 101, name: "晴天", artist: "周杰伦", durationSec: 269, source: .netease)
        let n2 = try makeTrack(id: 102, name: "七里香", artist: "周杰伦", durationSec: 299, source: .netease)
        let n3 = try makeTrack(id: 103, name: "夜曲", artist: "周杰伦", durationSec: 226, source: .netease)
        let qDup = try makeTrack(id: 201, name: "晴天", artist: "周杰伦", durationSec: 270, source: .qq)
        let qFresh = try makeTrack(id: 202, name: "稻香", artist: "周杰伦", durationSec: 223, source: .qq)

        let mixed = AggregateFeedMixer.interleave(batches: [[n1, n2, n3], [qDup, qFresh]], weights: [2, 1])
        #expect(mixed.map(\.id) == [101, 102, 202, 103])

        // 3. Tail-only replacement preserves current track, played history, and manually queued songs.
        let manual = try makeTrack(id: 999, name: "手动插播", artist: "王菲", durationSec: 210, source: .netease)
        let queue = [n1, n2, manual, qFresh, n3]
        let removals = AggregateFeedMixer.tailRemovalIndices(
            queue: queue,
            currentIndex: 1,
            replace: true,
            shuffled: false,
            playedTrackIDs: [101, 102],
            sessionTrackIDs: [101, 102, 202, 103]
        )
        #expect(removals == [3, 4])
        #expect(AggregateFeedMixer.tailRemovalIndices(
            queue: queue, currentIndex: 1, replace: true, shuffled: true,
            playedTrackIDs: [101], sessionTrackIDs: [101, 102, 202, 103]
        ).isEmpty)

        // 4. Platform error only surfaces when ALL lanes on that platform fail.
        let neHeart = AggregateRoamingLane.laneKey(provider: "netease", modeID: "heartbeat")
        let neDaily = AggregateRoamingLane.laneKey(provider: "netease", modeID: "daily")
        let qqDaily = AggregateRoamingLane.laneKey(provider: "qq", modeID: "daily")
        let errors = AggregateFeedMixer.failedSourceErrors(
            selection: ["netease": ["heartbeat", "daily"], "qq": ["daily"]],
            laneErrors: [neHeart: "超时", qqDaily: "未登录"]
        )
        #expect(errors["netease"] == nil)
        #expect(errors["qq"] == "未登录")
        let allNeteaseFailed = AggregateFeedMixer.failedSourceErrors(
            selection: ["netease": ["heartbeat", "daily"]],
            laneErrors: [neHeart: "心动失败", neDaily: "日推失败"]
        )
        #expect(allNeteaseFailed["netease"] == "心动失败")
    }

    @Test("UserTasteProfile boosts liked & completed artists, penalizes skips/recents, and spreads consecutive artists")
    func userTasteProfileRankingAndArtistSpread() throws {
        func makeTrack(id: Int, name: String, artist: String, durationSec: Int = 220) throws -> Track {
            let raw: [String: Any] = [
                "id": id,
                "name": name,
                "ar": [["id": id * 10, "name": artist]],
                "al": ["id": id * 100, "name": "Album"],
                "dt": durationSec * 1000,
            ]
            let data = try JSONSerialization.data(withJSONObject: raw)
            return try JSONDecoder().decode(Track.self, from: data)
        }

        let now = Date()
        let likedJay = try makeTrack(id: 10, name: "晴天", artist: "周杰伦")
        let completedFaye = try makeTrack(id: 11, name: "红豆", artist: "王菲", durationSec: 250)
        let skippedArtist = try makeTrack(id: 12, name: "路人歌", artist: "冷门甲", durationSec: 200)
        let recentSong = try makeTrack(id: 13, name: "刚刚听过", artist: "周杰伦", durationSec: 210)
        let blockedSong = try makeTrack(id: 14, name: "拉黑曲", artist: "周杰伦", durationSec: 210)

        let profile = UserTasteProfile.build(
            likedTracks: [likedJay],
            listeningSamples: [
                .init(track: completedFaye, listenedSeconds: 220, duration: 250, playedAt: now.addingTimeInterval(-86400)),
                .init(track: skippedArtist, listenedSeconds: 5, duration: 200, playedAt: now.addingTimeInterval(-86400)),
                .init(track: recentSong, listenedSeconds: 180, duration: 210, playedAt: now.addingTimeInterval(-600)),
            ],
            recentTracks: [],
            dislikedTrackIDs: [14],
            now: now
        )

        #expect(profile.favoriteArtistCount >= 2)

        let candSkipped = try makeTrack(id: 301, name: "冷门新歌", artist: "冷门甲")
        let candFaye = try makeTrack(id: 302, name: "传奇", artist: "王菲")
        let candJay1 = try makeTrack(id: 303, name: "稻香", artist: "周杰伦")
        let candJay2 = try makeTrack(id: 304, name: "花海", artist: "周杰伦")
        let ranked = profile.rankLaneBatch([candSkipped, recentSong, blockedSong, candJay1, candJay2, candFaye])

        // Blocked track must be excluded completely.
        #expect(!ranked.contains(where: { $0.id == 14 }))
        // Recently played song (10 min ago) must be cooled down behind fresh liked/completed artists.
        let recentIdx = try #require(ranked.firstIndex(where: { $0.id == 13 }))
        let fayeIdx = try #require(ranked.firstIndex(where: { $0.id == 302 }))
        let jayIdx = try #require(ranked.firstIndex(where: { $0.id == 303 }))
        #expect(fayeIdx < recentIdx && jayIdx < recentIdx)
        // Spread consecutive artists so two Jay tracks don't clump at positions 0 and 1 when Faye is right there.
        #expect(ranked.first?.artistNames != ranked.dropFirst().first?.artistNames)
    }

    @Test("BottomBarLiveTrackLabels live lyric resolver and DisplayRefreshPolicy 120Hz ProMotion / Low-Power cadence")
    func bottomBarLiveLyricResolutionAndProMotionPolicy() {
        let lyrics = ParsedLyrics(
            lines: [
                LyricLine(id: 0, time: 0, text: "   "),
                LyricLine(id: 1, time: 12, text: "故事的小黄花"),
            ]
        )
        #expect(BottomBarLiveTrackLabels.resolvedLiveLyric(enabled: true, lyrics: lyrics, activeIndex: 1) == "故事的小黄花")
        #expect(BottomBarLiveTrackLabels.resolvedLiveLyric(enabled: true, lyrics: lyrics, activeIndex: 0) == nil)
        #expect(BottomBarLiveTrackLabels.resolvedLiveLyric(enabled: false, lyrics: lyrics, activeIndex: 1) == nil)
        #expect(BottomBarLiveTrackLabels.resolvedLiveLyric(enabled: true, lyrics: lyrics, activeIndex: 99) == nil)

        // 120Hz ProMotion on cool normal power
        let interactive120 = DisplayRefreshPolicy.cadence(
            for: .interactive, displayMaxFPS: 120, appLowPowerMode: false, systemLowPowerMode: false, thermalState: .nominal
        )
        #expect(interactive120.preferredFPS == 120 && interactive120.minimumFPS == 80)

        let marquee120 = DisplayRefreshPolicy.cadence(
            for: .marquee, displayMaxFPS: 120, appLowPowerMode: false, systemLowPowerMode: false, thermalState: .fair
        )
        #expect(marquee120.preferredFPS == 120 && marquee120.minimumFPS == 60)

        let fluidTransition120 = DisplayRefreshPolicy.cadence(
            for: .fluidBackdropTransition, displayMaxFPS: 120, appLowPowerMode: false, systemLowPowerMode: false, thermalState: .nominal
        )
        #expect(fluidTransition120.preferredFPS == 60)

        // 40Hz is an exact integer divisor of 120Hz (120 / 3 = 40), smooth without judder & low power.
        let fluidIdle120 = DisplayRefreshPolicy.cadence(
            for: .fluidBackdropIdle, displayMaxFPS: 120, appLowPowerMode: false, systemLowPowerMode: false, thermalState: .nominal
        )
        #expect(fluidIdle120.preferredFPS == 40)

        // Standard 60Hz display
        let interactive60 = DisplayRefreshPolicy.cadence(
            for: .interactive, displayMaxFPS: 60, appLowPowerMode: false, systemLowPowerMode: false, thermalState: .nominal
        )
        #expect(interactive60.preferredFPS == 60 && interactive60.maximumFPS == 60)

        // Eco/low-power & serious thermal keep fluid 60fps interaction; only critical thermal drops to 30fps.
        let ecoInteractive = DisplayRefreshPolicy.cadence(
            for: .interactive, displayMaxFPS: 120, appLowPowerMode: true, systemLowPowerMode: false, thermalState: .nominal
        )
        #expect(ecoInteractive.preferredFPS == 60)

        let criticalInteractive = DisplayRefreshPolicy.cadence(
            for: .interactive, displayMaxFPS: 120, appLowPowerMode: false, systemLowPowerMode: false, thermalState: .critical
        )
        #expect(criticalInteractive.preferredFPS == 30)

        let warmFluidIdle = DisplayRefreshPolicy.cadence(
            for: .fluidBackdropIdle, displayMaxFPS: 120, appLowPowerMode: false, systemLowPowerMode: false, thermalState: .serious
        )
        #expect(warmFluidIdle.preferredFPS == 24)
    }

    @Test("v1.5.0 #32 GitHub Token headers, jsDelivr fallback URLs, and friendly 403 rate-limit formatting")
    func gitHubTokenAndJSDelivrFallback() {
        let anonHeaders = SourceRepositorySubscriptions.gitHubAPIHeaders(token: nil)
        #expect(anonHeaders["Authorization"] == nil)
        #expect(anonHeaders["Accept"] == "application/vnd.github+json")

        let authHeaders = SourceRepositorySubscriptions.gitHubAPIHeaders(token: "  ghp_test123  ")
        #expect(authHeaders["Authorization"] == "Bearer ghp_test123")

        let trees = SourceRepositorySubscriptions.jsDelivrFlatTreeURLs(repo: "pdone/lx-music-source")
        #expect(trees.count == 3)
        #expect(trees[0].branch == "main")
        #expect(trees[0].url.absoluteString == "https://data.jsdelivr.com/v1/packages/gh/pdone/lx-music-source@main?structure=flat")

        let cdn = SourceRepositorySubscriptions.jsDelivrFileURL(repo: "pdone/lx-music-source", branch: "main", path: "/sixyin/latest.js")
        #expect(cdn?.absoluteString == "https://cdn.jsdelivr.net/gh/pdone/lx-music-source@main/sixyin/latest.js")

        let futureEpoch = String(Int(Date().timeIntervalSince1970) + 900)
        let anonMsg = SourceRepositorySubscriptions.rateLimitMessage(statusCode: 403, resetHeader: futureEpoch, hasToken: false)
        #expect(anonMsg.contains("HTTP 403"))
        #expect(anonMsg.contains("5000"))
        #expect(anonMsg.contains("分钟后恢复"))

        let authedMsg = SourceRepositorySubscriptions.rateLimitMessage(statusCode: 429, resetHeader: nil, hasToken: true)
        #expect(authedMsg.contains("HTTP 429"))
        #expect(authedMsg.contains("令牌"))
    }

    @Test("v1.5.0 #29 Highest-quality priority race timings and per-track source memory persistence")
    @MainActor
    func highestQualityPriorityAndTrackSourceMemory() throws {
        let hqGoal = QualityRace.Goal(wanted: .jymaster, strict: false, spatial: false)
        let hqTimings = PlaybackSourceResolver.effectiveRaceTimings(goal: hqGoal, preferHighestQuality: true, hasCustomSources: true)
        #expect(hqTimings.window == PlaybackSourceResolver.highQualityWindow)
        #expect(hqTimings.catchUp == PlaybackSourceResolver.highQualityCatchUp)
        #expect(hqTimings.catchUp > PlaybackSourceResolver.catchUp)

        let stdGoal = QualityRace.Goal(wanted: .exhigh, strict: true, spatial: false)
        let stdTimings = PlaybackSourceResolver.effectiveRaceTimings(goal: stdGoal, preferHighestQuality: true, hasCustomSources: true)
        #expect(stdTimings.catchUp == PlaybackSourceResolver.catchUp)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-pref-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let file = tmpDir.appendingPathComponent("prefs.json")

        let track = Track.localAudioFile(id: 90123, name: "晴天", artist: "周杰伦", album: "叶惠美", durationMS: 269_000, artworkFileURL: nil)
        let pin = CustomSourcePin(sourceID: "src-1", sourceName: "测试无损源", platform: "tx", token: "flac24bit")
        let store = TrackSourcePreferenceStore(fileURL: file, maxEntries: 50)
        store.remember(track: track, choice: .custom(pin), servedQuality: .hires)
        #expect(store.count == 1)

        let reloaded = TrackSourcePreferenceStore(fileURL: file, maxEntries: 50)
        let saved = try #require(reloaded.preference(for: track))
        #expect(saved.kind == .customPin)
        #expect(saved.pin == pin)
        #expect(saved.quality == .hires)
        reloaded.clearAll()
        #expect(reloaded.count == 0)
    }

    @Test("v1.5.0 #26 LocalFavoritesStore universal playlist/album save and #31 CacheExportService safe export")
    @MainActor
    func localFavoritesAndCacheExport() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-fav-exp-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // #26 LocalFavoritesStore
        let favFile = tmpDir.appendingPathComponent("favorites.json")
        let favStore = LocalFavoritesStore(fileURL: favFile)
        #expect(!favStore.isSaved(kind: .album, id: 777))
        let added = favStore.toggle(kind: .album, id: 777, provider: .netease, title: "范特西", subtitle: "周杰伦", coverURL: nil, trackCount: 10)
        #expect(added)
        #expect(favStore.isSaved(kind: .album, id: 777))
        #expect(favStore.albums.count == 1)

        let favReloaded = LocalFavoritesStore(fileURL: favFile)
        #expect(favReloaded.isSaved(kind: .album, id: 777))
        let removed = favReloaded.toggle(kind: .album, id: 777, provider: .netease, title: "范特西", subtitle: "周杰伦", coverURL: nil, trackCount: 10)
        #expect(!removed)
        #expect(favReloaded.items.isEmpty)

        // #31 CacheExportService sanitization & real file copy
        #expect(CacheExportService.sanitizedFilename("A/B:C*D?\"E<F>G|H", fallback: "x") == "A B C D E F G H")
        #expect(CacheExportService.stemRoleDisplayName(for: "vocals.m4a") == "人声")
        #expect(CacheExportService.stemRoleDisplayName(for: "accompaniment.wav") == "伴奏")

        let stemRoot = tmpDir.appendingPathComponent("StemCache/track_1", isDirectory: true)
        try FileManager.default.createDirectory(at: stemRoot, withIntermediateDirectories: true)
        try Data(#"{"title":"夜曲","artist":"周杰伦"}"#.utf8).write(to: stemRoot.appendingPathComponent("meta.json"))
        try Data("fake-vocals".utf8).write(to: stemRoot.appendingPathComponent("vocals.m4a"))
        try Data("fake-inst".utf8).write(to: stemRoot.appendingPathComponent("accompaniment.m4a"))

        let collected = CacheExportService.collectStemCacheFiles(in: tmpDir.appendingPathComponent("StemCache"))
        #expect(collected.count == 2)
        let exportDir = tmpDir.appendingPathComponent("ExportOut", isDirectory: true)
        let outcome = try CacheExportService.copyStemCacheFiles(collected, to: exportDir)
        #expect(outcome.exportedCount == 2)
        #expect(outcome.fileURLs.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test("v1.5.0 Feature A ListeningHistoryImporter dedup, Spotify/CSV parsing, isolated snapshot merge & taste boost")
    @MainActor
    func listeningHistoryImportAndIsolation() async throws {
        let idA = ListeningHistoryImporter.deterministicEventID(source: "netease", trackID: 1001, playedAtSeconds: 1_700_000_000)
        let idB = ListeningHistoryImporter.deterministicEventID(source: "netease", trackID: 1001, playedAtSeconds: 1_700_000_000)
        let idC = ListeningHistoryImporter.deterministicEventID(source: "kugou", trackID: 1001, playedAtSeconds: 1_700_000_000)
        #expect(idA == idB)
        #expect(idA != idC)

        let spotifyJSON = Data(#"""
        [
          { "endTime": "2026-12-01 10:15", "artistName": "陈奕迅", "trackName": "十年", "msPlayed": 205000 },
          { "ts": "2026-12-02T12:30:00Z", "master_metadata_artist_name": "周杰伦", "master_metadata_album_artist_name": "周杰伦", "master_metadata_track_name": "晴天", "ms_played": 269000 },
          { "endTime": "2026-12-02 12:35", "artistName": "Skip", "trackName": "TooShort", "msPlayed": 1000 }
        ]
        """#.utf8)
        let parsedSpotify = try #require(ListeningHistoryImporter.parseSpotifyHistoryJSON(spotifyJSON))
        #expect(parsedSpotify.events.count == 2)

        let csv = """
        歌名,歌手,专辑,时间,时长
        稻香,周杰伦,魔杰座,2026-12-05 20:00:00,223
        七里香,周杰伦,七里香,2026-12-06 21:00:00,299
        """
        let parsedCSV = try #require(ListeningHistoryImporter.parseCSVHistory(csv))
        #expect(parsedCSV.events.count == 2)

        // Test isolated virtual snapshot merge & removal without touching local device listening log
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-log-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let localDevice = ListeningDevice(id: "local-dev", name: "MyMac", kind: .mac)
        let testLog = ListeningLog(directory: tmpDir.appendingPathComponent("log"), device: localDevice)
        await testLog.load()

        let localTrack = Track.localAudioFile(id: 55, name: "本地听歌", artist: "本地歌手", album: "本地专辑", durationMS: 200_000, artworkFileURL: nil)
        testLog.record(ListeningEvent(id: UUID(), trackID: 55, startedAt: Date(), seconds: 120, duration: 200), track: localTrack)
        #expect(testLog.events.count == 1)

        let importer = ListeningHistoryImporter(fileURL: tmpDir.appendingPathComponent("archives.json"))
        let importedCount1 = try await importer.importExternalFileData(spotifyJSON, fileName: "StreamingHistory.json", into: testLog)
        #expect(importedCount1 == 2)
        #expect(testLog.events.count == 3)
        // Re-importing exact same Spotify file MUST NOT duplicate events
        let importedCount2 = try await importer.importExternalFileData(spotifyJSON, fileName: "StreamingHistory.json", into: testLog)
        #expect(importedCount2 == 2)
        #expect(testLog.events.count == 3)

        // Taste profile receives boosted samples from imported archive
        #expect(!importer.tasteBoostSamples().isEmpty)

        // Removing imported archive leaves local listening intact
        if let arch = importer.archives.first {
            await importer.removeArchive(arch, from: testLog)
        }
        #expect(testLog.events.count == 1)
        #expect(testLog.events.first?.trackID == 55)
    }

    @Test("v1.5.0 Feature B MusicVideoService variant selection, MV background gating & #28 Lock Screen motion policy")
    func musicVideoAndLockScreenMotionPolicies() {
        let v480 = MusicVideoVariant(resolution: 480, url: URL(string: "https://example.com/480.mp4")!)
        let v720 = MusicVideoVariant(resolution: 720, url: URL(string: "https://example.com/720.mp4")!)
        let v1080 = MusicVideoVariant(resolution: 1080, url: URL(string: "https://example.com/1080.mp4")!)
        let all = [v480, v1080, v720]

        #expect(MusicVideoService.selectVariant(from: all, preferred: .p1080)?.resolution == 1080)
        #expect(MusicVideoService.selectVariant(from: all, preferred: .p720)?.resolution == 720)
        #expect(MusicVideoService.selectVariant(from: all, preferred: .p480)?.resolution == 480)
        #expect(MusicVideoService.selectVariant(from: [v480, v720], preferred: .p1080)?.resolution == 720)

        // MV background respects user toggle, Low Power Mode, Folia stage, and foreground active state
        #expect(MusicVideoService.shouldPlayMVBackground(
            mvFeatureEnabled: true, mvBackgroundEnabled: true, lowPowerMode: false,
            foliaEnabled: false, sceneActive: true, isPlaying: true, hasVideo: true
        ))
        #expect(!MusicVideoService.shouldPlayMVBackground(
            mvFeatureEnabled: true, mvBackgroundEnabled: false, lowPowerMode: false,
            foliaEnabled: false, sceneActive: true, isPlaying: true, hasVideo: true
        ))
        #expect(!MusicVideoService.shouldPlayMVBackground(
            mvFeatureEnabled: true, mvBackgroundEnabled: true, lowPowerMode: true,
            foliaEnabled: false, sceneActive: true, isPlaying: true, hasVideo: true
        ))
        #expect(!MusicVideoService.shouldPlayMVBackground(
            mvFeatureEnabled: true, mvBackgroundEnabled: true, lowPowerMode: false,
            foliaEnabled: true, sceneActive: true, isPlaying: true, hasVideo: true
        ))

        // PlayerActionBarItem includes `.mv`
        #expect(PlayerActionBarItem.allCases.contains(.mv))

        // #28 Lock Screen motion cover priority over frozen static still
        #expect(NowPlayingManager.resolvedLockScreenArtworkSource(
            hasMotionVideo: true, motionCoverEnabled: true, lockScreenFullScreenEnabled: true, lowPowerMode: false
        ) == .motionVideo)
        #expect(NowPlayingManager.resolvedLockScreenArtworkSource(
            hasMotionVideo: false, motionCoverEnabled: true, lockScreenFullScreenEnabled: true, lowPowerMode: false
        ) == .staticFullScreen)
        #expect(NowPlayingManager.resolvedLockScreenArtworkSource(
            hasMotionVideo: true, motionCoverEnabled: false, lockScreenFullScreenEnabled: true, lowPowerMode: false
        ) == .staticFullScreen)
        #expect(NowPlayingManager.resolvedLockScreenArtworkSource(
            hasMotionVideo: true, motionCoverEnabled: true, lockScreenFullScreenEnabled: true, lowPowerMode: true
        ) == .disabled)
    }

    @Test("v1.5.0+ Strict multi-platform MV scorer rejects wrong songs/covers & ranks cross-platform MVs + upgraded chorus precision")
    func strictMVMatchingAndUpgradedChorusPrecision() throws {
        // 1. Strict MV scorer MUST reject unrelated songs & fan covers (zero false positives)
        let wrongSongHit = MusicVideoSearchHit(
            id: "101", providerRaw: MusicProvider.netease.rawValue,
            title: "好想你 (Official MV)", artist: "朱主爱 四叶草", coverURL: nil, duration: 180
        )
        #expect(MusicVideoMatchScorer.score(
            hit: wrongSongHit, trackTitle: "想你和我们的以后", trackArtist: "苏运莹",
            trackDuration: 274, trackProvider: .kugou
        ) == nil)

        let fanCoverHit = MusicVideoSearchHit(
            id: "102", providerRaw: MusicProvider.qq.rawValue,
            title: "晴天 吉他弹唱翻唱", artist: "周杰伦", coverURL: nil, duration: 269
        )
        #expect(MusicVideoMatchScorer.score(
            hit: fanCoverHit, trackTitle: "晴天", trackArtist: "周杰伦",
            trackDuration: 269, trackProvider: .kugou
        ) == nil)

        // 2. Cross-platform genuine MVs (Kugou track matched on NetEase + QQ) rank official direct first
        let neteaseOfficial = MusicVideoSearchHit(
            id: "201", providerRaw: MusicProvider.netease.rawValue,
            title: "晴天", artist: "周杰伦", coverURL: nil, duration: 275, isOfficialDirect: true
        )
        let qqSearchMV = MusicVideoSearchHit(
            id: "w0026q7f01a", providerRaw: MusicProvider.qq.rawValue,
            title: "晴天 (官方版)", artist: "周杰伦", coverURL: nil, duration: 280, isOfficialDirect: false
        )
        let ranked = MusicVideoMatchScorer.rankCandidates(
            [qqSearchMV, wrongSongHit, fanCoverHit, neteaseOfficial],
            trackTitle: "晴天", trackArtist: "周杰伦", trackDuration: 269, trackProvider: .kugou
        )
        #expect(ranked.count == 2)
        #expect(ranked[0].hit.id == "201")
        #expect(ranked[1].hit.id == "w0026q7f01a")

        // 3. Default PlayerActionBarItem includes `.mv` as 7th scrollable slot
        #expect(PlayerActionBarItem.defaultItems.count == 7)
        #expect(PlayerActionBarItem.defaultItems.last == .mv)

        // 4. Structural Chorus Lyric Detector: ignores consecutive verse filler 3s apart,
        //    matches fuzzy 1-char variation chorus, and picks FIRST chorus (62s) over late repeat (148s).
        let lyrics = ParsedLyrics(lines: [
            LyricLine(id: 0, time: 5, text: "作词：方文山"),
            LyricLine(id: 1, time: 18, text: "夜色慢慢沉下来"),
            LyricLine(id: 2, time: 21, text: "夜色慢慢沉下来"), // Back-to-back 3s repeat in verse — NOT chorus!
            LyricLine(id: 3, time: 30, text: "风吹过旧街的站台"),
            LyricLine(id: 4, time: 45, text: "你站在雨里回头看"),
            // True Chorus 1 (starts at 62s)
            LyricLine(id: 5, time: 62, text: "故事的小黄花从出生那年就飘着"),
            LyricLine(id: 6, time: 68, text: "童年的荡秋千随记忆一直晃到现在"),
            LyricLine(id: 7, time: 74, text: "吹着前奏望着天空我想起花瓣试着掉落"),
            // Verse 2
            LyricLine(id: 8, time: 110, text: "为你翘课的那一天花落的那一天"),
            LyricLine(id: 9, time: 122, text: "教室的那一间我怎么看不见"),
            // True Chorus 2 (starts at 148s, with 1-char variation on line 10)
            LyricLine(id: 10, time: 148, text: "故事的小黄花从出生那年一直飘着"),
            LyricLine(id: 11, time: 154, text: "童年的荡秋千随记忆一直晃到现在"),
            LyricLine(id: 12, time: 160, text: "吹着前奏望着天空我想起花瓣试着掉落"),
        ])
        let detected = try #require(ChorusLocatorService.detectFromLyrics(
            trackID: 186016, lyrics: lyrics, duration: 240, trackTitle: "晴天"
        ))
        #expect(detected.source == .lyrics)
        #expect(detected.startTime == 62)

        // 5. Acoustic RMS Energy + Pre-Chorus Contrast finds exact sustained drop at 60s
        var curve = Array(repeating: 0.25, count: 200)
        for s in 52..<60 { curve[s] = 0.18 }     // Quiet pre-chorus build-up
        for s in 60..<85 { curve[s] = 0.95 }     // True high-energy sustained chorus drop!
        for s in 140..<165 { curve[s] = 0.90 }   // Late chorus
        let energyStart = try #require(ChorusLocatorService.bestChorusSecond(fromEnergyCurve: curve, duration: 200))
        #expect(abs(energyStart - 60.0) <= 2.0)
    }

    @Test("MV real-time sync timestamp & Launch Auto-Play gating")
    func mvSyncTargetTimeAndLaunchAutoPlayGating() {
        // Full-length MV stays strictly 1:1 locked to songTime
        #expect(MusicVideoService.syncedTargetTime(songTime: 74.5, songDuration: 274, mvDuration: 280) == 74.5)
        // Clamps safely near end when MV is slightly shorter than song
        #expect(abs(MusicVideoService.syncedTargetTime(songTime: 272, songDuration: 274, mvDuration: 270) - 269.85) < 0.01)
        // Short teaser clip wraps cleanly instead of freezing
        #expect(abs(MusicVideoService.syncedTargetTime(songTime: 85, songDuration: 240, mvDuration: 60) - 25.0) < 0.01)
        // Invalid/negative times safely return 0
        #expect(MusicVideoService.syncedTargetTime(songTime: -5, songDuration: 240, mvDuration: 240) == 0)
        #expect(MusicVideoService.syncedTargetTime(songTime: .nan, songDuration: 240, mvDuration: 240) == 0)

        // Launch Auto-Play gating checks
        #expect(PlayerService.shouldAutoPlayOnLaunch(
            enhancedFeaturesEnabled: true,
            autoPlayOnLaunchEnabled: true,
            hasRestoredTrack: true,
            alreadyPlaying: false,
            isRunningTests: false,
            voiceMicOrInterrupted: false
        ))
        #expect(!PlayerService.shouldAutoPlayOnLaunch(
            enhancedFeaturesEnabled: true,
            autoPlayOnLaunchEnabled: false,
            hasRestoredTrack: true,
            alreadyPlaying: false,
            isRunningTests: false,
            voiceMicOrInterrupted: false
        ))
        #expect(!PlayerService.shouldAutoPlayOnLaunch(
            enhancedFeaturesEnabled: true,
            autoPlayOnLaunchEnabled: true,
            hasRestoredTrack: true,
            alreadyPlaying: false,
            isRunningTests: true,
            voiceMicOrInterrupted: false
        ))
        #expect(!PlayerService.shouldAutoPlayOnLaunch(
            enhancedFeaturesEnabled: true,
            autoPlayOnLaunchEnabled: true,
            hasRestoredTrack: true,
            alreadyPlaying: false,
            isRunningTests: false,
            voiceMicOrInterrupted: true
        ))
        #expect(!PlayerService.shouldAutoPlayOnLaunch(
            enhancedFeaturesEnabled: true,
            autoPlayOnLaunchEnabled: true,
            hasRestoredTrack: false,
            alreadyPlaying: false,
            isRunningTests: false,
            voiceMicOrInterrupted: false
        ))

        // Studio timeline MV (duration ±2s) ranks ahead of mismatched Live festival MV (+45s) for studio track
        let liveFestivalMV = MusicVideoSearchHit(
            id: "live-1", providerRaw: MusicProvider.netease.rawValue,
            title: "日落计数器 (海浪电影周现场)", artist: "莫非定律乐团", coverURL: nil, duration: 292, isOfficialDirect: true
        )
        let studioSyncMV = MusicVideoSearchHit(
            id: "studio-1", providerRaw: MusicProvider.qq.rawValue,
            title: "日落计数器 (官方MV)", artist: "莫非定律乐团", coverURL: nil, duration: 248, isOfficialDirect: false
        )
        let teaserSpam = MusicVideoSearchHit(
            id: "teaser-1", providerRaw: MusicProvider.kugou.rawValue,
            title: "日落计数器 MV预告", artist: "莫非定律乐团", coverURL: nil, duration: 30, isOfficialDirect: false
        )
        let rankedTimeline = MusicVideoMatchScorer.rankCandidates(
            [liveFestivalMV, teaserSpam, studioSyncMV],
            trackTitle: "日落计数器", trackArtist: "莫非定律乐团", trackDuration: 247, trackProvider: .netease
        )
        #expect(rankedTimeline.count == 2)
        #expect(rankedTimeline[0].hit.id == "studio-1")
    }

    @Test("Lock Screen artwork preference reload policy ignores paused state but respects low-power & track presence")
    func lockScreenArtworkPreferenceReloadPolicy() {
        #expect(NowPlayingManager.shouldLoadLockScreenArtworkOnPreferenceChange(
            enabled: true, lowPowerMode: false, hasTrack: true
        ))
        #expect(!NowPlayingManager.shouldLoadLockScreenArtworkOnPreferenceChange(
            enabled: false, lowPowerMode: false, hasTrack: true
        ))
        #expect(!NowPlayingManager.shouldLoadLockScreenArtworkOnPreferenceChange(
            enabled: true, lowPowerMode: true, hasTrack: true
        ))
        #expect(!NowPlayingManager.shouldLoadLockScreenArtworkOnPreferenceChange(
            enabled: true, lowPowerMode: false, hasTrack: false
        ))
    }

    @Test("B130 regressions: LocalHistoryRecorder toggling stats mid-song never backfills muted seconds")
    @MainActor
    func localHistoryRecorderStatsToggleMidSong() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-hist-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let history = LocalPlaybackHistory(file: dir.appendingPathComponent("history.json"))
        let log = ListeningLog(
            directory: dir.appendingPathComponent("log"),
            device: .init(id: "test", name: "Test", kind: .other)
        )
        await history.load()
        await log.load()
        var now = 100.0
        var statsEnabled = false
        let recorder = LocalHistoryRecorder(
            history: history, log: log, clock: { now }, now: { Date(timeIntervalSince1970: now) },
            isLoggingEnabled: { statsEnabled }
        )

        let track = LocalAudioItem(
            id: 777001, filePath: "/mock/t.flac", fileName: "t.flac", folderName: "m",
            formatExtension: "flac", fileSize: 1000, modifiedAt: Date(timeIntervalSince1970: 1),
            title: "ToggleTest", artist: "ArtistA", album: "AlbumA", durationMS: 200_000,
            artworkPath: nil, isManagedCopy: true
        ).track

        // 0..40s with stats OFF, 40..50s with stats ON -> must record ~10s, NOT 50s.
        recorder.begin(track)
        for sec in 0...40 {
            now = 100.0 + Double(sec)
            recorder.sample(position: Double(sec), advancing: true)
        }
        #expect(history.tracks.count == 1)
        #expect(log.events.isEmpty)

        statsEnabled = true
        for sec in 41...50 {
            now = 100.0 + Double(sec)
            recorder.sample(position: Double(sec), advancing: true)
        }
        recorder.finish()
        let total = log.events.reduce(0.0) { $0 + $1.seconds }
        #expect(total >= 8.0 && total <= 11.0)
    }

    @Test("B130 perf: spreadConsecutiveArtists with limit handles 500 single-artist tracks cleanly")
    func spreadConsecutiveArtistsLimitPerf() {
        func makeItem(_ id: Int, artist: String) -> Track {
            LocalAudioItem(
                id: id, filePath: "/mock/\(id).flac", fileName: "\(id).flac", folderName: "m",
                formatExtension: "flac", fileSize: 1000, modifiedAt: Date(timeIntervalSince1970: 1),
                title: "Song \(id)", artist: artist, album: "Alb", durationMS: 180_000,
                artworkPath: nil, isManagedCopy: true
            ).track
        }
        let sameArtist = (1...500).map { makeItem($0, artist: "Solo") }
        let result = UserTasteProfile.spreadConsecutiveArtists(sameArtist, limit: 20)
        #expect(result.count == 20)
        #expect(result.map(\.id) == Array(1...20))

        // Mixed artists must still avoid consecutive duplicates when alternatives exist.
        let mixed = [
            makeItem(1, artist: "Jay"),
            makeItem(2, artist: "Jay"),
            makeItem(3, artist: "Faye"),
            makeItem(4, artist: "Eason"),
        ]
        let spreadMixed = UserTasteProfile.spreadConsecutiveArtists(mixed, limit: 4)
        #expect(spreadMixed.map(\.id) == [1, 3, 2, 4])
    }

    @Test("v1.6.1 Clean-install MV fallback providers, JSONP/protocol parsing & KuGou HTTP preservation")
    @MainActor
    func cleanInstallMVFallbackResolverAndProtocolSafety() {
        // 1. Even with zero `media.mv@1` plugins installed (public build default),
        //    availableMVProviders MUST return NetEase, QQ, and KuGou native fallback providers.
        let providers = MusicVideoService.shared.availableMVProviders(prioritizing: .qishui)
        #expect(providers.contains(.netease))
        #expect(providers.contains(.qq))
        #expect(providers.contains(.kugou))

        // 2. Display names stay localized even when platform plugins are absent.
        #expect(MusicVideoService.providerDisplayName(for: "netease") == "网易云")
        #expect(MusicVideoService.providerDisplayName(for: "qq").replacingOccurrences(of: " ", with: "") == "QQ音乐")
        #expect(MusicVideoService.providerDisplayName(for: "kugou") == "酷狗")

        // 3. NetEase song-linked + MV detail fallback parsing.
        let neSearchJSON: [String: Any] = [
            "result": [
                "songs": [
                    [
                        "name": "Test Song",
                        "mvid": 54321,
                        "duration": 215000,
                        "artists": [["name": "Sample Artist"]],
                        "album": ["picUrl": "http://img.example.local/cover.jpg"],
                    ]
                ]
            ]
        ]
        let neHits = NativeMusicVideoFallbackResolver.parseNetEaseSongSearchHits(neSearchJSON)
        #expect(neHits.count == 1)
        #expect(neHits[0].id == "54321")
        #expect(neHits[0].isOfficialDirect == true)
        #expect(neHits[0].coverURL == "https://img.example.local/cover.jpg")

        let neDetailJSON: [String: Any] = [
            "data": [
                "name": "Test Song",
                "artistName": "Sample Artist",
                "duration": 215000,
                "brs": [
                    "1080": "http://cdn.example.local/1080.mp4",
                    "720": "http://cdn.example.local/720.mp4",
                ]
            ]
        ]
        let neStream = NativeMusicVideoFallbackResolver.parseNetEaseMVDetailStream(
            neDetailJSON, mvID: "54321", fallbackTitle: "Test Song",
            fallbackArtist: "Sample Artist", fallbackCoverURL: nil, fallbackDuration: 0
        )
        #expect(neStream?.variants.count == 2)
        #expect(neStream?.variants.first?.url.scheme == "https")
        #expect(neStream?.variants.first?.headers["Referer"] == "https://music.163.com/")

        // 4. QQ JSONP unwrap, <em> stripping, and freeflow_url resolution (preserves HTTP when no HTTPS exists).
        let jsonp = Data("callback({\"data\":{\"mv\":{\"list\":[{\"v_id\":\"v001test\",\"mv_name\":\"<em>Demo</em> MV\",\"singer_name\":\"<em>Singer</em>\",\"duration\":200}]}}})".utf8)
        let unwrapped = NativeMusicVideoFallbackResolver.unwrapJSONP(jsonp)
        let qqSearchObj = (try? JSONSerialization.jsonObject(with: unwrapped)) as? [String: Any] ?? [:]
        let qqHits = NativeMusicVideoFallbackResolver.parseQQMVSearchHits(qqSearchObj)
        #expect(qqHits.count == 1)
        #expect(qqHits[0].id == "v001test")
        #expect(qqHits[0].title == "Demo MV")
        #expect(qqHits[0].artist == "Singer")

        let qqURLJSON: [String: Any] = [
            "getMvUrl": [
                "data": [
                    "v001test": [
                        "mp4": [
                            ["filetype": 40, "freeflow_url": ["http://mv.qq.example.local/1080.mp4"]],
                            ["filetype": 30, "freeflow_url": ["https://mv.qq.example.local/720.mp4"]],
                        ]
                    ]
                ]
            ]
        ]
        let qqStream = NativeMusicVideoFallbackResolver.parseQQMVUrlsStream(
            qqURLJSON, vid: "v001test", fallbackTitle: "Demo MV",
            fallbackArtist: "Singer", fallbackCoverURL: nil, fallbackDuration: 200
        )
        #expect(qqStream?.variants.count == 2)
        #expect(qqStream?.variants.first(where: { $0.resolution == 1080 })?.url.scheme == "http")
        #expect(qqStream?.variants.first(where: { $0.resolution == 720 })?.url.scheme == "https")

        // 5. KuGou MUST preserve original http:// CDN protocol (rewriting to https:// breaks TLS cert CN).
        let kgDetailJSON: [String: Any] = [
            "songname": "Demo Song",
            "singer": "Demo Singer",
            "mvdata": [
                "rq": ["downurl": "http://fsmvpc.kugou.com/demo1080.mp4"],
                "hd": ["downurl": "", "backupdownurl": ["http://fsmvpc.tx.kugou.com/demo720.mp4"]],
            ]
        ]
        let kgStream = NativeMusicVideoFallbackResolver.parseKugouMVDetailStream(
            kgDetailJSON, hash: "ABCDEF1234567890", fallbackTitle: "",
            fallbackArtist: "", fallbackCoverURL: nil, fallbackDuration: 190
        )
        #expect(kgStream?.variants.count == 2)
        #expect(kgStream?.variants.first(where: { $0.resolution == 1080 })?.url.absoluteString == "http://fsmvpc.kugou.com/demo1080.mp4")
        #expect(kgStream?.variants.first(where: { $0.resolution == 720 })?.url.absoluteString == "http://fsmvpc.tx.kugou.com/demo720.mp4")

        // 6. Traditional Chinese Spotify/Apple Music metadata + bilingual slash titles + English artist aliases
        //    (directly reproducing real user log failures for 《最偉大的作品》《晴天》《楓》《聽媽媽的話》).
        let bilingualGreatest = MusicVideoSearchHit(
            id: "i0043gp575k", providerRaw: MusicProvider.qq.rawValue,
            title: "最伟大的作品 / Greatest Works of Art", artist: "周杰伦", coverURL: nil, duration: 306
        )
        let promoBumper13s = MusicVideoSearchHit(
            id: "d00436yjt2l", providerRaw: MusicProvider.qq.rawValue,
            title: "周杰伦《最伟大的作品》QQ音乐正售ID-专辑", artist: "周杰伦", coverURL: nil, duration: 13
        )
        let rankedGreatest = MusicVideoMatchScorer.rankCandidates(
            [promoBumper13s, bilingualGreatest],
            trackTitle: "最偉大的作品", trackArtist: "周杰倫", trackDuration: 244, trackProvider: MusicProvider(rawValue: "spotify")!
        )
        #expect(rankedGreatest.count == 1)
        #expect(rankedGreatest.first?.hit.id == "i0043gp575k")

        let qingtianOfficial = MusicVideoSearchHit(
            id: "w0026q7f01a", providerRaw: MusicProvider.qq.rawValue,
            title: "晴天", artist: "周杰伦", coverURL: nil, duration: 317
        )
        let qingtianCover = MusicVideoSearchHit(
            id: "14514682", providerRaw: MusicProvider.netease.rawValue,
            title: "晴天", artist: "高伟", coverURL: nil, duration: 192
        )
        let rankedQingtian = MusicVideoMatchScorer.rankCandidates(
            [qingtianCover, qingtianOfficial],
            trackTitle: "晴天", trackArtist: "周杰倫", trackDuration: 269, trackProvider: MusicProvider(rawValue: "spotify")!
        )
        #expect(rankedQingtian.count == 1)
        #expect(rankedQingtian.first?.hit.id == "w0026q7f01a")

        // Single-char Traditional title "楓" matches Simplified "枫" and "周杰伦 - 枫"
        let mapleHit = MusicVideoSearchHit(
            id: "a0012fdgwi0", providerRaw: MusicProvider.qq.rawValue,
            title: "周杰伦 - 枫", artist: "周杰伦", coverURL: nil, duration: 283
        )
        #expect(MusicVideoMatchScorer.score(
            hit: mapleHit, trackTitle: "楓", trackArtist: "周杰倫",
            trackDuration: 275, trackProvider: MusicProvider(rawValue: "spotify")!
        ) != nil)

        // Traditional "聽媽媽的話" + English artist alias "Jay Chou"
        let mamaHit = MusicVideoSearchHit(
            id: "u0012xltd8y", providerRaw: MusicProvider.qq.rawValue,
            title: "听妈妈的话", artist: "周杰伦", coverURL: nil, duration: 264
        )
        #expect(MusicVideoMatchScorer.score(
            hit: mamaHit, trackTitle: "聽媽媽的話", trackArtist: "Jay Chou",
            trackDuration: 265, trackProvider: MusicProvider(rawValue: "spotify")!
        ) != nil)
    }
}
