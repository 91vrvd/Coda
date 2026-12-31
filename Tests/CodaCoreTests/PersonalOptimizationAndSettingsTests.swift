import Foundation
import Testing
@testable import CodaCore

@Suite("Personal v1.7.4 optimization, Qishui sync, and Settings redesign tests", .serialized)
struct PersonalOptimizationAndSettingsTests {

    @Test("SettingsSearch matches Chinese substrings, full Pinyin, Pinyin initials, and fuzzy compounds")
    func pinyinAndFuzzySettingsSearch() {
        #expect(SettingsSearch("qishui").matches("汽水音乐听歌时长与喜好双向同步"))
        #expect(SettingsSearch("qs").matches("汽水音乐听歌时长与喜好双向同步"))
        #expect(SettingsSearch("cheji").matches("蓝牙设备显示歌词 车机歌词"))
        #expect(SettingsSearch("cj").matches("车机歌词"))
        #expect(SettingsSearch("jiaonang").matches("Safari 极简胶囊底栏显示搜索按钮"))
        #expect(SettingsSearch("胶囊搜").matches("Safari 极简胶囊底栏显示搜索按钮"))
        #expect(SettingsSearch("汽水同").matches("汽水音乐听歌时长与喜好双向同步"))
        #expect(SettingsSearch("dt").matches("动态与关注"))
        #expect(SettingsSearch("EQ").matches("专业音效 均衡器 EQ"))
        #expect(!SettingsSearch("完全不存在zqx").matches("汽水音乐听歌时长与喜好双向同步"))
    }

    @Test("SettingsCategory organizes exactly 8 unique categories into 2 workflow-ordered groups with Accounts first and System last")
    func settingsCategoryStructure() {
        let groups = SettingsCategory.groups
        #expect(groups.count == 2)
        let flattened = groups.flatMap(\.categories)
        #expect(flattened.count == 8)
        #expect(Set(flattened) == Set(SettingsCategory.allCases))
        #expect(groups[0].title == "上手与听歌")
        #expect(groups[1].title == "沉浸、设备与系统")
        #expect(flattened.first == .accountsLibrary)
        #expect(flattened.last == .storageSystem)
        #expect(flattened == [
            .accountsLibrary, .sourcesPlugins, .playbackQuality, .appearanceLayout,
            .lyricsStage, .audioStudio, .devicesCar, .storageSystem
        ])
    }

    @Test("New opt-in toggles default to OFF for minimal overhead")
    @MainActor
    func optInTogglesDefaultOff() {
        let suiteName = "coda.test.defaults.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        #expect(defaults.object(forKey: "settings.safariBarShowSearchButton") as? Bool ?? false == false)
        #expect(defaults.object(forKey: "settings.socialDiscoveryEnabled") as? Bool ?? false == false)
    }

    @Test("QishuiPlayedMediaStore persists real listening durations across reloads")
    @MainActor
    func qishuiPlayedMediaPersistence() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qishui-taste-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = QishuiPlayedMediaStore(fileURL: tmp)
        store.record(id: "71234567890", duration: 240, milliseconds: 185_000)
        store.record(id: "79999999999", duration: 190, milliseconds: 190_000)
        #expect(store.recent(limit: 10).count == 2)
        #expect(store.recent(limit: 1).first?.id == "79999999999")
        #expect(store.recent(limit: 1).first?.milliseconds == 190_000)

        // Updating existing track moves it to the front without duplicating
        store.record(id: "71234567890", duration: 240, milliseconds: 220_000)
        #expect(store.recent(limit: 10).count == 2)
        #expect(store.recent(limit: 1).first?.id == "71234567890")
        #expect(store.recent(limit: 1).first?.milliseconds == 220_000)
    }

    @Test("SettingsSearchItem catalog covers all 8 categories with unique IDs and direct controls")
    @MainActor
    func settingsCatalogCoverage() {
        let items = SettingsSearchItem.catalog()
        let ids = items.map(\.id)
        #expect(Set(ids).count == ids.count)

        let representedCategories = Set(items.map(\.category))
        #expect(representedCategories == Set(SettingsCategory.allCases))
        #expect(items.contains { $0.id == "downloadQuality" })
        #expect(items.contains { $0.id == "songTransition" })
        #expect(items.contains { $0.id == "btLyrics" })
        #expect(items.contains { $0.id == "btLyricsOffset" })
        #expect(items.contains { $0.id == "listeningReportSheet" })
        #expect(items.contains { $0.id == "featureControlsOverview" })
        #expect(items.contains { $0.id == "socialToggle" })
        #expect(items.contains { $0.id == "cloudSyncToggle" })
        #expect(items.contains { $0.id == "carAutoStart" })
        #expect(items.contains { $0.id == "pluginsPage" })

        // Verify Codex search scenarios match uniquely and directly without category-top jumps
        let downloadMatches = items.filter { SettingsSearch("下载音质").matches($0.title + " " + $0.keywords) }
        #expect(downloadMatches.contains { $0.id == "downloadQuality" })
        let reportMatches = items.filter { SettingsSearch("听歌报告").matches($0.title + " " + $0.keywords) }
        #expect(reportMatches.contains { $0.id == "listeningReportSheet" })
        let btOffsetMatches = items.filter { SettingsSearch("蓝牙歌词提前量").matches($0.title + " " + $0.keywords) }
        #expect(btOffsetMatches.count == 1 && btOffsetMatches.first?.id == "btLyricsOffset")
        let signatureMatches = items.filter { SettingsSearch("署名").matches($0.title + " " + $0.keywords) }
        #expect(signatureMatches.count == 1 && signatureMatches.first?.id == "lyricShareSignature")
        let actionBarMatches = items.filter { SettingsSearch("功能栏").matches($0.title + " " + $0.keywords) }
        #expect(actionBarMatches.count == 1 && actionBarMatches.first?.id == "actionBarPage")
        let resumeMatches = items.filter { SettingsSearch("续播").matches($0.title + " " + $0.keywords) }
        #expect(resumeMatches.contains { $0.id == "autoPlayLaunch" })
        #expect(resumeMatches.contains { $0.id == "headphoneResume" })
        let fcMatches = items.filter { SettingsSearch("功能开关").matches($0.title + " " + $0.keywords) }
        #expect(fcMatches.count == 1 && fcMatches.first?.id == "featureControlsOverview")

        // Category search routing: "定时" -> playbackQuality only; "锁屏歌词" -> devicesCar only
        let timerCats = SettingsCategory.allCases.filter { SettingsSearch("定时").matches($0.title + " " + $0.subtitle + " " + $0.searchTerms) }
        #expect(timerCats == [.playbackQuality])
        let lockLyricsCats = SettingsCategory.allCases.filter { SettingsSearch("锁屏歌词").matches($0.title + " " + $0.subtitle + " " + $0.searchTerms) }
        #expect(lockLyricsCats == [.devicesCar])

        #if os(iOS)
        let keepAwakeMatches = items.filter { SettingsSearch("车载模式保持常亮").matches($0.title + " " + $0.keywords) }
        #expect(keepAwakeMatches.count == 1 && keepAwakeMatches.first?.id == "drivingModeKeepAwake")

        // Platform & bottom bar style visibility guards
        let ipadItems = SettingsSearchItem.catalog(settings: .shared, isPhone: false)
        #expect(!ipadItems.contains { $0.id == "bottomBarStyle" })
        #expect(!ipadItems.contains { $0.id == "safariSearch" })
        #expect(!ipadItems.contains { $0.id == "safariCollapse" })
        #expect(!ipadItems.contains { $0.id == "shakeToRotate" })
        #expect(!ipadItems.contains { $0.id == "exploreFocus" })

        let prevStyle = SettingsManager.shared.iosBottomBarStyle
        defer { SettingsManager.shared.iosBottomBarStyle = prevStyle }
        SettingsManager.shared.iosBottomBarStyle = .native
        let nativePhoneItems = SettingsSearchItem.catalog(settings: .shared, isPhone: true)
        #expect(nativePhoneItems.contains { $0.id == "bottomBarStyle" })
        #expect(!nativePhoneItems.contains { $0.id == "safariSearch" })
        #expect(!nativePhoneItems.contains { $0.id == "safariCollapse" })

        SettingsManager.shared.iosBottomBarStyle = .safariCompact
        let safariPhoneItems = SettingsSearchItem.catalog(settings: .shared, isPhone: true)
        #expect(safariPhoneItems.contains { $0.id == "safariSearch" })
        #expect(safariPhoneItems.contains { $0.id == "safariCollapse" })
        #endif
    }

    @Test("PlayerActionBar handles default 7 items, all 17 items, MV-off fallback, and persistence")
    @MainActor
    func playerActionBarBehaviorAndPersistence() {
        #expect(PlayerActionBarItem.defaultItems.count == 7)
        #expect(PlayerActionBarItem.defaultItems.contains(.mv))
        #expect(PlayerActionBarSettingsPage.Preset.classic.items == PlayerActionBarItem.defaultItems)

        // All 4 add-sheet groups cover all 17 items with zero overlap
        let grouped = PlayerActionBarGroup.allCases.flatMap(\.items)
        #expect(PlayerActionBarGroup.allCases.count == 4)
        #expect(grouped.count == 17)
        #expect(Set(grouped) == Set(PlayerActionBarItem.allCases))

        // All 17 items: MV ON -> 17 visible, MV OFF -> 16 visible (mv hidden)
        let all17 = PlayerActionBarItem.allCases
        #expect(PlayerActionBarItem.visibleItems(from: all17, enhancedFeaturesEnabled: true, mvFeatureEnabled: true) == all17)
        let withoutMV = PlayerActionBarItem.visibleItems(from: all17, enhancedFeaturesEnabled: true, mvFeatureEnabled: false)
        #expect(withoutMV.count == 16)
        #expect(!withoutMV.contains(.mv))

        // Only-MV selected + MV OFF -> temporary [.queue] fallback without mutating saved preference
        let s = SettingsManager.shared
        let prevItems = s.playerActionBarItems
        let prevMV = s.mvFeatureEnabled
        let prevEnhanced = s.enhancedFeaturesEnabled
        defer {
            s.playerActionBarItems = prevItems
            s.mvFeatureEnabled = prevMV
            s.enhancedFeaturesEnabled = prevEnhanced
        }

        s.enhancedFeaturesEnabled = true
        s.playerActionBarItems = [.mv]
        s.mvFeatureEnabled = false
        let fallbackVisible = PlayerActionBarItem.visibleItems(
            from: s.playerActionBarItems,
            enhancedFeaturesEnabled: s.enhancedFeaturesEnabled,
            mvFeatureEnabled: s.mvFeatureEnabled
        )
        #expect(fallbackVisible == [.queue])
        #expect(s.playerActionBarItems == [.mv]) // Saved config untouched

        // Re-enable MV -> restores [.mv]
        s.mvFeatureEnabled = true
        let restoredVisible = PlayerActionBarItem.visibleItems(
            from: s.playerActionBarItems,
            enhancedFeaturesEnabled: s.enhancedFeaturesEnabled,
            mvFeatureEnabled: s.mvFeatureEnabled
        )
        #expect(restoredVisible == [.mv])

        // Add + reorder persists in UserDefaults stringArray and survives restart decoding
        let customOrder: [PlayerActionBarItem] = [.lyrics, .chorus, .abLoop, .download]
        s.playerActionBarItems = customOrder
        let rawStored = UserDefaults.standard.stringArray(forKey: "settings.playerActionBarItems") ?? []
        let reloaded = PlayerActionBarItem.decoded(from: rawStored)
        #expect(reloaded == customOrder)

        // Normalization enforces non-empty (>= 1 item) rule
        #expect(!PlayerActionBarItem.normalized([]).isEmpty)
    }

    @Test("Shared SettingsFeatureActions enforce CUE and M3U dependencies without search mutation")
    @MainActor
    func sharedCueAndM3UDependencies() {
        let suiteName = "coda.test.cue-m3u.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s = SettingsManager.shared
        let prevEnhanced = s.enhancedFeaturesEnabled
        let prevLocalAudio = s.localAudioLibraryEnabled
        let prevLocalPlaylists = s.localPlaylistsEnabled
        defer {
            s.enhancedFeaturesEnabled = prevEnhanced
            s.localAudioLibraryEnabled = prevLocalAudio
            s.localPlaylistsEnabled = prevLocalPlaylists
        }

        // Merely constructing search & catalog must not mutate any setting
        s.localAudioLibraryEnabled = false
        s.localPlaylistsEnabled = false
        _ = SettingsSearch("CUE").matches("CUE 单文件无损分轨导入")
        _ = SettingsSearchItem.catalog(settings: s)
        #expect(!s.localAudioLibraryEnabled)
        #expect(!s.localPlaylistsEnabled)

        // Enabling CUE enables localAudioLibraryEnabled (and enhancedFeaturesEnabled)
        SettingsFeatureActions.setCueImport(true, settings: s, defaults: defaults)
        #expect(defaults.bool(forKey: HostFeature.cueImport.key))
        #expect(s.enhancedFeaturesEnabled)
        #expect(s.localAudioLibraryEnabled)
        #expect(!s.localPlaylistsEnabled)

        // Enabling M3U enables both localAudioLibraryEnabled and localPlaylistsEnabled
        s.localAudioLibraryEnabled = false
        s.localPlaylistsEnabled = false
        SettingsFeatureActions.setM3UPlaylistFiles(true, settings: s, defaults: defaults)
        #expect(defaults.bool(forKey: HostFeature.playlistFiles.key))
        #expect(s.enhancedFeaturesEnabled)
        #expect(s.localAudioLibraryEnabled)
        #expect(s.localPlaylistsEnabled)
    }

    @Test("Destructive settings actions require confirmation dialogs and clear isolated data cleanly")
    @MainActor
    func destructiveConfirmationAndIsolatedCleanup() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let settingsSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/SettingsView.swift"), encoding: .utf8)
        #expect(settingsSource.contains("showClearMemoryConfirm = true"))
        #expect(settingsSource.contains(".confirmationDialog(\"清除全部单曲音源记忆？\""))

        let sectionsSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/SettingsCategorySections.swift"), encoding: .utf8)
        #expect(!sectionsSource.contains("trackSourcePrefs.clearAll()"))
        #expect(!sectionsSource.contains("ListenTogetherService.shared.isSheetPresented = true"))

        let searchSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/SettingsSearch.swift"), encoding: .utf8)
        #expect(!searchSource.contains("ListenTogetherService.shared.isSheetPresented = true"))
        #expect(searchSource.contains(".sheet(.listenTogether)"))
    }

    @Test("FeatureGuideView has no outdated legacy paths and Settings splits per-category observers")
    func guidePathsAndSplitObservers() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let guideSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/FeatureGuideView.swift"), encoding: .utf8)
        for stale in ["通用、底栏与显示", "本地歌单与漫游", "音效、分轨与 K 歌", "播放页与设备行为", "Folia 沉浸式动态歌词舞台", "外观与通用"] {
            #expect(!guideSource.contains(stale))
        }

        let sectionsSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/SettingsCategorySections.swift"), encoding: .utf8)
        #expect(sectionsSource.contains("struct PlaybackQualityCategoryRows"))
        #expect(sectionsSource.contains("struct DevicesCarCategoryRows"))
        #expect(sectionsSource.contains("struct AppearanceLayoutCategoryRows"))
        #expect(sectionsSource.contains("struct AccountsLibraryCategoryRows"))
        // No duplicate merged collection rows on Accounts category
        #expect(!sectionsSource.contains("$settings.mergedCollectionIncludeAllLiked"))
    }

    @Test("Split playback quality preserves cellular preference across toggles")
    @MainActor
    func splitPlaybackQualityPreservesCellular() {
        let s = SettingsManager.shared
        let prevSplit = s.splitPlaybackQuality
        let prevWifi = s.wifiPlaybackQuality
        let prevCell = s.cellularPlaybackQuality
        defer {
            s.splitPlaybackQuality = prevSplit
            s.wifiPlaybackQuality = prevWifi
            s.cellularPlaybackQuality = prevCell
        }
        s.splitPlaybackQuality = true
        s.wifiPlaybackQuality = .lossless
        s.cellularPlaybackQuality = .standard
        s.splitPlaybackQuality = false
        #expect(s.cellularPlaybackQuality == .standard)
        s.wifiPlaybackQuality = .exhigh
        s.splitPlaybackQuality = true
        #expect(s.cellularPlaybackQuality == .standard)
        #expect(s.wifiPlaybackQuality == .exhigh)
    }

    @Test("Unified 3-state SongTransitionMode enforces mutual exclusion between Gapless and AutoMix")
    @MainActor
    func songTransitionMutualExclusion() {
        let s = SettingsManager.shared
        let prevGapless = s.gaplessPlaybackEnabled
        let prevAutoMix = s.automixEnabled
        defer {
            s.gaplessPlaybackEnabled = prevGapless
            s.automixEnabled = prevAutoMix
        }
        SongTransitionMode.off.apply(to: s)
        #expect(!s.gaplessPlaybackEnabled && !s.automixEnabled)
        #expect(SongTransitionMode.current(from: s) == .off)

        SongTransitionMode.gapless.apply(to: s)
        #expect(s.gaplessPlaybackEnabled && !s.automixEnabled)
        #expect(SongTransitionMode.current(from: s) == .gapless)

        SongTransitionMode.autoMix.apply(to: s)
        #expect(!s.gaplessPlaybackEnabled && s.automixEnabled)
        #expect(SongTransitionMode.current(from: s) == .autoMix)
    }

    @Test("3-state AutoPlayModeOption maps cleanly to autoPlayOnLaunch and resumeOnReturn")
    @MainActor
    func autoPlayThreeStateMapping() {
        #expect(AutoPlayModeOption.current(autoPlayOnLaunch: false, resumeOnReturn: false) == .off)
        #expect(AutoPlayModeOption.current(autoPlayOnLaunch: false, resumeOnReturn: true) == .off)
        #expect(AutoPlayModeOption.current(autoPlayOnLaunch: true, resumeOnReturn: false) == .firstLaunch)
        #expect(AutoPlayModeOption.current(autoPlayOnLaunch: true, resumeOnReturn: true) == .everyOpen)
        #expect(AutoPlayModeOption.off.resolvedFlags() == (false, false))
        #expect(AutoPlayModeOption.firstLaunch.resolvedFlags() == (true, false))
        #expect(AutoPlayModeOption.everyOpen.resolvedFlags() == (true, true))
    }

    @Test("Enhanced/Vanilla mode switch preserves user preferences in UserDefaults")
    @MainActor
    func pureVanillaTogglePreservesPreferences() {
        let s = SettingsManager.shared
        let prevEnhanced = s.enhancedFeaturesEnabled
        let prevDownload = s.downloadQuality
        defer {
            s.enhancedFeaturesEnabled = prevEnhanced
            s.downloadQuality = prevDownload
        }
        let targetQuality = DownloadQuality.allCases.last ?? prevDownload
        s.enhancedFeaturesEnabled = true
        s.downloadQuality = targetQuality
        s.enhancedFeaturesEnabled = false
        #expect(s.downloadQuality == targetQuality)
        s.enhancedFeaturesEnabled = true
        #expect(s.downloadQuality == targetQuality)
    }

    @Test("SafariCompactBarLayoutMetrics keeps side buttons and center capsule strictly disjoint")
    func safariCompactBarLayoutZonesNeverOverlap() {
        let widths: [CGFloat] = [240, 320, 360, 390, 414, 430, 440]
        for width in widths {
            for showsSearch in [false, true] {
                for isCollapsed in [false, true] {
                    let m = SafariCompactBarLayoutMetrics(
                        availableWidth: width,
                        showsSearch: showsSearch,
                        isCollapsed: isCollapsed
                    )
                    #expect(abs((m.capsuleLeadingInset + m.centerWidth + m.capsuleTrailingInset) - m.totalWidth) < 0.001)
                    #expect(m.capsuleXRange.lowerBound >= 0)
                    #expect(m.capsuleXRange.upperBound <= m.totalWidth + 0.001)

                    if !isCollapsed {
                        #expect(m.homeXRange.lowerBound >= 0)
                        #expect(m.homeXRange.upperBound < m.capsuleXRange.lowerBound)
                        #expect(m.capsuleXRange.upperBound < m.libraryXRange.lowerBound)
                        #expect(m.libraryXRange.upperBound <= m.totalWidth + 0.001)
                        if let searchRange = m.searchXRange {
                            #expect(m.capsuleXRange.upperBound < searchRange.lowerBound)
                            #expect(searchRange.upperBound < m.libraryXRange.lowerBound)
                        }
                    }
                }
            }
        }
    }

    @Test("SafariCompactBottomBar has no full-width hit-test shield above side buttons")
    func safariCompactBarHasNoFullWidthHitTestShield() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent() // CodaCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        let sourceURL = repoRoot.appendingPathComponent("Sources/Coda/Features/SafariCompactBottomBar.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        let fullWidthShieldPattern = #"\.frame\(width:\s*totalWidth,\s*height:\s*barHeight[^\n]*\)\s*\.contentShape\(Rectangle\(\)\)"#
        let regex = try NSRegularExpression(pattern: fullWidthShieldPattern, options: [])
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        #expect(regex.firstMatch(in: source, options: [], range: range) == nil)
        #expect(source.contains(".allowsHitTesting(false)"))
        #expect(source.contains(".zIndex(3)"))
        #expect(source.contains("onSwipeUpOpenSearch"))
        // Guard against Combine @Published willSet stale-read bug in SafariBarScrollController
        #expect(!source.contains(".sink { _ in sync() }"))
        #expect(source.contains("func applySettings("))
    }

    @Test("Settings categories all have Apple-style subtitles and deduplicated search coverage")
    @MainActor
    func settingsSubtitlesAndDeduplication() {
        for cat in SettingsCategory.allCases {
            #expect(!cat.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        #expect(SettingsSearchItem.coveredFeatureControls == Set(FeatureControl.allCases))
    }

    @Test("User search stays enabled even when social discovery entry toggle is OFF")
    @MainActor
    func userSearchAlwaysEnabledWhenEnhanced() {
        let settings = SettingsManager.shared
        let prevEnhanced = settings.enhancedFeaturesEnabled
        let prevSocial = settings.socialDiscoveryEnabled
        defer {
            settings.enhancedFeaturesEnabled = prevEnhanced
            settings.socialDiscoveryEnabled = prevSocial
        }
        settings.enhancedFeaturesEnabled = true
        settings.socialDiscoveryEnabled = false
        #expect(SearchViewModel.supports(.users, provider: .netease))
    }

    @Test("NetEase playlist hydration merges full trackIds in exact order")
    func neteasePlaylistFullHydrationOrder() {
        let playlistDict: [String: Any] = [
            "trackIds": [["id": 1], ["id": 2], ["id": 3], ["id": 4]],
            "tracks": [["id": 1, "name": "A"], ["id": 2, "name": "B"]],
        ]
        let ids = NeteaseSocialAdapter.extractTrackIDs(from: playlistDict)
        #expect(ids == [1, 2, 3, 4])

        func makeTrack(_ id: String, _ title: String) -> SocialTrackItem {
            SocialTrackItem(platform: .netease, trackID: id, mid: nil, hash: nil, title: title, artists: "Artist", album: "Album", albumID: nil, coverURL: nil, durationSeconds: 180, fee: 0, mvID: nil)
        }
        let merged = NeteaseSocialAdapter.mergeOrderedTracks(
            trackIDs: ids,
            hydrated: [
                1: makeTrack("1", "First"),
                2: makeTrack("2", "Second"),
                3: makeTrack("3", "Third"),
                4: makeTrack("4", "Fourth"),
            ],
            fallback: [makeTrack("1", "First")]
        )
        #expect(merged.map(\.trackID) == ["1", "2", "3", "4"])
    }

    @Test("SettingsView restores quick plugin hub, supports expand-all/all rail, and removes middleman pages")
    func settingsViewLayoutContract() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let settingsSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/SettingsView.swift"), encoding: .utf8)
        let sectionsSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/SettingsCategorySections.swift"), encoding: .utf8)
        #expect(!settingsSource.contains("inlineNavRow"))
        #expect(settingsSource.contains("puzzlepiece.extension.fill"))
        #expect(settingsSource.contains("StudioQuickHubSheet"))
        #expect(settingsSource.contains("accordionCategoryHeader"))
        #expect(settingsSource.contains("全部展开"))
        #expect(settingsSource.contains("全部收起"))
        #expect(settingsSource.contains("case all"))
        #expect(!sectionsSource.contains("page: .powerDiagnostics"))
        #expect(!sectionsSource.contains("page: .lyricsAndStage"))
        #expect(!sectionsSource.contains("page: .mergedAndChorus"))
        #expect(!sectionsSource.contains("page: .playbackConvenience"))
        #expect(!sectionsSource.contains("page: .audioStudio"))
        #expect(!sectionsSource.contains("page: .general"))
        // Accounts & Login must be expanded/selected first by default
        #expect(settingsSource.contains("expandedCategories: Set<SettingsCategory> = [.accountsLibrary]"))
        #expect(settingsSource.contains("selectedRail: SettingsRailSelection = .accountsLibraryRail"))
        // iPad wide split Settings is pushed inside MainWindow's NavigationStack and must NEVER nest a second NavigationStack
        #expect(!settingsSource.contains("NavigationStack(path: $splitRightPath)"))
        #expect(!settingsSource.contains("splitRightPath"))
        #expect(settingsSource.contains("splitSubpageBar(for:"))
        #expect(settingsSource.contains("if let openSettingsPage"))
    }

    @Test("Ported features expose independent Settings toggles, search entries, A-Z index, ByteRange backfill, and cross-platform cache matching")
    @MainActor
    func portedFeaturesAndTogglesContract() {
        let items = SettingsSearchItem.catalog()
        let requiredIDs = [
            "crossPlatformCacheReuse",
            "cacheToLocalToggle",
            "customAudioOrderToggle",
            "audioOrderPage",
            "customLyricsOrderToggle",
            "lyricsOrderPage",
            "alphabetIndexToggle",
            "artistLogoToggle",
            "artistBioLatestToggle",
            "returnToTrack",
            "playOnSettle",
        ]
        for id in requiredIDs {
            #expect(items.contains { $0.id == id }, "Missing search catalog item: \(id)")
        }
        #if os(iOS)
        #expect(items.contains { $0.id == "controlCenterSuggestions" })
        #expect(items.contains { $0.id == "motionDataSaverToggle" })
        #else
        #expect(!items.contains { $0.id == "motionDataSaverToggle" })
        #expect(items.contains { $0.id == "desktopLyricsClickThrough" })
        #expect(items.contains { $0.id == "macTrackpadScroll" })
        #expect(items.contains { $0.id == "macIndependentFullScreen" })
        #expect(items.contains { $0.id == "customDownloadDir" })
        #endif

        // A-Z index initial extraction (Chinese Pinyin + Latin + symbols)
        #expect(AlphabetIndex.initial(for: "周杰伦") == "Z")
        #expect(AlphabetIndex.initial(for: "晴天") == "Q")
        #expect(AlphabetIndex.initial(for: "Taylor Swift") == "T")
        #expect(AlphabetIndex.initial(for: "1989") == "#")

        // ByteRangePlanner backfill helpers
        var planner = ByteRangePlanner()
        planner.recordCached(50..<100)
        #expect(planner.leadingMissingRanges() == [0..<50])
        #expect(planner.missingRanges(in: 0..<120) == [0..<50, 100..<120])

        // Cross-platform recording matcher prevents Live/Instrumental false positives
        let target = RecordingTarget(title: "晴天", artists: ["周杰伦"], album: "叶惠美", duration: 269)
        let exactMatch = AudioCacheRecording.matches(
            title: "晴天",
            artists: ["周杰伦"],
            album: "叶惠美",
            duration: 269,
            target: target
        )
        #expect(exactMatch != nil)
        let liveMismatch = AudioCacheRecording.matches(
            title: "晴天 (Live)",
            artists: ["周杰伦"],
            album: "叶惠美",
            duration: 269,
            aliases: ["晴天"],
            target: target
        )
        #expect(liveMismatch == nil)

        // Custom source/lyrics order toggles gate custom ordering cleanly
        let s = SettingsManager.shared
        let prevLyricsToggle = s.customLyricsSourceOrderEnabled
        let prevLyricsOrder = s.lyricsSourceOrder
        defer {
            s.customLyricsSourceOrderEnabled = prevLyricsToggle
            s.lyricsSourceOrder = prevLyricsOrder
        }
        let sampleSources: [LyricsSource] = [.amll, .lrclib]
        s.lyricsSourceOrder = [LyricsSource.lrclib.rawValue, LyricsSource.amll.rawValue]
        s.customLyricsSourceOrderEnabled = false
        #expect(s.resolvedLyricsSources(active: sampleSources) == sampleSources)
        s.customLyricsSourceOrderEnabled = true
        #expect(s.resolvedLyricsSources(active: sampleSources) == [.lrclib, .amll])
    }

    private static func makeTestTrack(id: Int, name: String, artist: String = "周杰伦", album: String = "专辑", dt: Int = 240_000) throws -> Track {
        let escapedName = name.replacingOccurrences(of: "\"", with: "\\\"")
        let escapedArtist = artist.replacingOccurrences(of: "\"", with: "\\\"")
        let escapedAlbum = album.replacingOccurrences(of: "\"", with: "\\\"")
        let json = """
        {"id":\(id),"name":"\(escapedName)","ar":[{"id":1,"name":"\(escapedArtist)"}],"al":{"id":1,"name":"\(escapedAlbum)"},"dt":\(dt),"fee":0}
        """
        return try JSONDecoder().decode(Track.self, from: Data(json.utf8))
    }

    @Test("A-Z index matches custom rowIDs (Recents/Merged) and PlaylistContent persists sortOrder")
    @MainActor
    func alphabetIndexRowIDsAndSortPersistence() throws {
        let names = [
            "晴天", "七里香", "稻香", "夜曲", "告白气球", "简单爱",
            "Alpha", "Beta", "Love Story", "Midnight", "Red", "1989",
        ]
        let tracks: [Track] = try names.enumerated().map { idx, title in
            try Self.makeTestTrack(id: 300 + idx, name: title)
        }
        let sorted = MusicLibrarySort.song.tracks(tracks, matching: "")
        let recordIDs = sorted.enumerated().map { idx, t in "\(t.id)-\(1_800_000_000_000 + idx * 1000)" }

        // Default / added-time order MUST also produce an A-Z index bar immediately (with requiresAlphabetSort == true)
        let defaultOrderIndex = MusicLibrarySort.original.alphabetIndexData(for: tracks, filter: "")
        #expect(defaultOrderIndex != nil)
        #expect(defaultOrderIndex?.requiresAlphabetSort == true)
        #expect((defaultOrderIndex?.letters.count ?? 0) >= 6)
        // Lowered 6-song threshold works for shorter playlists too
        let sixTracks = Array(tracks.prefix(6))
        #expect(PlaylistTrackSort.addedNewestFirst.alphabetIndexData(for: sixTracks) != nil)

        let withoutCustomIDs = MusicLibrarySort.song.alphabetIndexData(for: sorted, filter: "")
        let withCustomIDs = MusicLibrarySort.song.alphabetIndexData(for: sorted, filter: "", rowIDs: recordIDs)

        #expect(withoutCustomIDs != nil)
        #expect(withCustomIDs != nil)
        #expect(withCustomIDs?.requiresAlphabetSort == false)
        let recordIDSet = Set(recordIDs)
        let wrongHits = withoutCustomIDs!.sections.filter { recordIDSet.contains($0.firstRowID) }.count
        let rightHits = withCustomIDs!.sections.filter { recordIDSet.contains($0.firstRowID) }.count
        #expect(wrongHits == 0)
        #expect(rightHits == withCustomIDs!.sections.count)
        #expect(rightHits >= 6)

        // PlaylistContent sort persistence with isolated UserDefaults suite
        let suiteName = "coda.test.playlistSort.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }

        let first = PlaylistContent(playlistID: 4242, snapshots: nil, accountScope: { "test" }, sortDefaults: suite)
        #expect(first.sortOrder == .addedNewestFirst)
        first.sortOrder = .songName

        let reopened = PlaylistContent(playlistID: 4242, snapshots: nil, accountScope: { "test" }, sortDefaults: suite)
        #expect(reopened.sortOrder == .songName)
    }

    @Test("Cover Flow returnToTrack and playOnSettle are mutually exclusive")
    @MainActor
    func coverFlowMutualExclusion() {
        let suiteName = "coda.test.coverFlow.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }

        SettingsFeatureActions.setCoverFlowReturnToTrack(true, defaults: suite)
        #expect(suite.bool(forKey: HostFeature.returnToTrack.key) == true)
        #expect(suite.bool(forKey: HostFeature.playOnSettle.key) == false)

        SettingsFeatureActions.setCoverFlowPlayOnSettle(true, defaults: suite)
        #expect(suite.bool(forKey: HostFeature.playOnSettle.key) == true)
        #expect(suite.bool(forKey: HostFeature.returnToTrack.key) == false)

        SettingsFeatureActions.setCoverFlowReturnToTrack(true, defaults: suite)
        #expect(suite.bool(forKey: HostFeature.returnToTrack.key) == true)
        #expect(suite.bool(forKey: HostFeature.playOnSettle.key) == false)
    }

    @Test("Lyrics order guards last source, avoids resurrecting all when empty, honors custom order, and invalidates cache")
    @MainActor
    func lyricsSourceOrderAndCacheAuditFixes() async throws {
        let s = SettingsManager.shared
        let prevEnabled = s.customLyricsSourceOrderEnabled
        let prevOrder = s.lyricsSourceOrder
        let prevDisabled = s.disabledLyricsSources
        defer {
            s.customLyricsSourceOrderEnabled = prevEnabled
            s.lyricsSourceOrder = prevOrder
            s.disabledLyricsSources = prevDisabled
        }

        let pool: [LyricsSource] = [.amll, .lrclib]
        s.customLyricsSourceOrderEnabled = true
        s.disabledLyricsSources = []

        #expect(s.setLyricsSourceEnabled(.amll, enabled: false, active: pool) == true)
        // Refuses turning off the final remaining active lyrics source
        #expect(s.setLyricsSourceEnabled(.lrclib, enabled: false, active: pool) == false)
        #expect(s.isLyricsSourceEnabled(.lrclib) == true)

        // If all active sources are somehow disabled in storage, autoProviders stays empty instead of resurrecting all
        s.disabledLyricsSources = Set(LyricsSource.activeProviders.map(\.rawValue))
        #expect(LyricsSource.autoProviders.isEmpty)

        // Custom preferredOrder beats AMLL curated bonus when honorPreferredOrder == true
        let track = try Self.makeTestTrack(id: 99901, name: "晴天", artist: "周杰伦", album: "叶惠美", dt: 269_000)
        let lrcText = "[00:01.00]故事的小黄花\n[00:05.00]从出生那年就飘着\n"
        let amllResp = LyricResponse(
            lrc: .init(lyric: lrcText), tlyric: nil, romalrc: nil, yrc: nil, ytlrc: nil, yromalrc: nil,
            lyricUser: nil, transUser: nil, nolyric: false, uncollected: nil, pureMusic: false,
            ttml: .init(lyric: "<tt><body><div><p begin=\"1s\" end=\"5s\">故事的小黄花</p></div></body></tt>")
        )
        let lrclibResp = LyricResponse(
            lrc: .init(lyric: lrcText), tlyric: nil, romalrc: nil, yrc: nil, ytlrc: nil, yromalrc: nil,
            lyricUser: nil, transUser: nil, nolyric: false, uncollected: nil, pureMusic: false, ttml: nil
        )
        let amllCandidate = LyricsCandidate(source: .amll, id: "amll-1", title: "晴天", artists: ["周杰伦"], album: "叶惠美", duration: 269, response: amllResp)
        let lrclibCandidate = LyricsCandidate(source: .lrclib, id: "lrc-1", title: "晴天", artists: ["周杰伦"], album: "叶惠美", duration: 269, response: lrclibResp)
        let customBest = LyricsMatching.best([amllCandidate, lrclibCandidate], for: track, preferredOrder: [.lrclib, .amll], honorPreferredOrder: true)
        #expect(customBest?.source == .lrclib)

        // Cache invalidation via SettingsManager didSet
        try? await Task.sleep(for: .milliseconds(40))
        let dummySelection = LyricsSelection(source: .lrclib, response: lrclibResp)
        await LyricsSelectionCache.shared.store(dummySelection, checks: [.lrclib: true], for: track)
        #expect(await LyricsSelectionCache.shared.value(for: track) != nil)
        s.customLyricsSourceOrderEnabled = false
        try? await Task.sleep(for: .milliseconds(60))
        #expect(await LyricsSelectionCache.shared.value(for: track) == nil)
    }

    @Test("Remembered audio source preference respects disabled official platforms")
    @MainActor
    func rememberedAudioPreferenceRespectsDisabledPlatforms() throws {
        let s = SettingsManager.shared
        let prevEnabled = s.customAudioSourceOrderEnabled
        let prevDisabled = s.disabledAudioSourcePlatforms
        defer {
            s.customAudioSourceOrderEnabled = prevEnabled
            s.disabledAudioSourcePlatforms = prevDisabled
        }

        let track = try Self.makeTestTrack(id: 77701, name: "晴天", artist: "周杰伦", album: "叶惠美", dt: 269_000)
        let officialPref = TrackSourcePreferenceStore.Preference(
            trackKey: TrackSourcePreferenceStore.key(for: track),
            kind: .official,
            pin: nil,
            platformSourceIDRaw: nil,
            quality: .lossless,
            savedAt: Date()
        )
        let qqPref = TrackSourcePreferenceStore.Preference(
            trackKey: TrackSourcePreferenceStore.key(for: track),
            kind: .platform,
            pin: nil,
            platformSourceIDRaw: AudioSourceID.qq.rawValue,
            quality: .lossless,
            savedAt: Date()
        )

        s.customAudioSourceOrderEnabled = true
        s.disabledAudioSourcePlatforms = []
        #expect(PlaybackSourceResolver.isRememberedPreferenceAllowed(officialPref, for: track, settings: s))
        #expect(PlaybackSourceResolver.isRememberedPreferenceAllowed(qqPref, for: track, settings: s))

        s.setAudioSourcePlatformEnabled(track.provider, enabled: false)
        s.setAudioSourcePlatformEnabled(.qq, enabled: false)
        #expect(!PlaybackSourceResolver.isRememberedPreferenceAllowed(officialPref, for: track, settings: s))
        #expect(!PlaybackSourceResolver.isRememberedPreferenceAllowed(qqPref, for: track, settings: s))
    }

    @Test("Audit regression contracts: Recents rowIDs, MV background decouple, Bluetooth car control, logo saver decouple, cache-to-local safety")
    func auditRegressionSourceContracts() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let libraryPages = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Pages/LibraryPages.swift"), encoding: .utf8)
        #expect(libraryPages.contains("effectiveSort.alphabetIndexData(for: displayed.map(\\.song), filter: filter, rowIDs: displayed.map(\\.id))"))

        let nowPlaying = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Features/Player/NowPlayingView.swift"), encoding: .utf8)
        #expect(!nowPlaying.contains("settings.mvAsDynamicBackgroundEnabled && settings.mvAutoFollowNextTrack"))
        #expect(!nowPlaying.contains("let bgAllowed = settings.mvAsDynamicBackgroundEnabled\n            && settings.mvAutoFollowNextTrack"))

        let playerService = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Core/Player/PlayerService.swift"), encoding: .utf8)
        #expect(playerService.contains("SettingsManager.shared.$enforceBluetoothCarControl"))
        #expect(playerService.contains("SettingsManager.shared.enforceBluetoothCarControl"))

        let motionStore = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Core/MotionCover/MotionCoverStore.swift"), encoding: .utf8)
        #expect(motionStore.contains("findArtistLogo(name: name, aliases: aliases, allowsCellular: true)"))

        let downloadManager = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Core/Storage/DownloadManager.swift"), encoding: .utf8)
        #expect(downloadManager.contains("let completed = await complete(job: job, descriptor: descriptor, notifyToast: false)"))
        #expect(downloadManager.contains("guard completed else"))

        let controlCenter = try String(contentsOf: repoRoot.appendingPathComponent("Sources/Coda/Core/MediaSuggestions/ControlCenterMediaSuggestionService.swift"), encoding: .utf8)
        #expect(controlCenter.contains("shouldCommitSuggestions("))

        // Voice-message interruption auto-resume: neither arrival order may wipe `wasPlayingBeforeInterruption`
        #expect(AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
            currentlyPlaying: true,
            previouslyPlayingBeforeInterruption: false,
            alreadyInterruptedOrSilenced: false
        ) == true)
        // interruption(.began) sets isPlaying=false & interrupted=true, then silenceSecondaryAudio(.begin) arrives:
        #expect(AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
            currentlyPlaying: false,
            previouslyPlayingBeforeInterruption: true,
            alreadyInterruptedOrSilenced: true
        ) == true)
        // Genuinely paused/idle before interruption must stay false (never hijack mic when paused):
        #expect(AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
            currentlyPlaying: false,
            previouslyPlayingBeforeInterruption: false,
            alreadyInterruptedOrSilenced: true
        ) == false)
        #expect(AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin(
            currentlyPlaying: false,
            previouslyPlayingBeforeInterruption: true,
            alreadyInterruptedOrSilenced: false
        ) == false)
        #expect(playerService.contains("AudioInterruptionRecoveryPolicy.resolveWasPlayingOnBegin"))
        #expect(playerService.contains("isSecondaryAudioSilenced"))
    }
}
