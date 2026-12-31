import SwiftUI

/// Unified 3-state song transition mode backed by `SettingsManager`'s mutually exclusive
/// `gaplessPlaybackEnabled` and `automixEnabled` booleans.
enum SongTransitionMode: Int, CaseIterable, Identifiable, Equatable {
    case off = 0
    case gapless = 1
    case autoMix = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: return "关闭"
        case .gapless: return "无间隙"
        case .autoMix: return "AutoMix"
        }
    }

    var hint: String {
        switch self {
        case .off: return "开启 AutoMix 后可进入「混音参数」调节节拍、曲线与时长。"
        case .gapless: return "0ms 单引擎无缝拼接下一首，适合 Live 与专辑，比 AutoMix 更省电。"
        case .autoMix: return "在歌曲间进行节拍匹配与平滑淡入淡出过渡。"
        }
    }

    @MainActor
    static func current(from settings: SettingsManager) -> SongTransitionMode {
        if settings.automixEnabled { return .autoMix }
        if settings.gaplessPlaybackEnabled { return .gapless }
        return .off
    }

    @MainActor
    func apply(to settings: SettingsManager) {
        switch self {
        case .off:
            settings.gaplessPlaybackEnabled = false
            settings.automixEnabled = false
        case .gapless:
            settings.gaplessPlaybackEnabled = true
        case .autoMix:
            settings.automixEnabled = true
        }
    }
}

/// Unified 3-state automatic playback mode for iPhone / iPad backed by
/// `SettingsManager.autoPlayOnLaunchEnabled` + `HostFeature.resumeOnReturn`.
enum AutoPlayModeOption: Int, CaseIterable, Identifiable, Equatable {
    case off = 0
    case firstLaunch = 1
    case everyOpen = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: return "关闭"
        case .firstLaunch: return "仅首次启动"
        case .everyOpen: return "每次打开"
        }
    }

    var summary: String {
        switch self {
        case .off: return "打开应用后等待手动播放。"
        case .firstLaunch: return "仅重新启动应用时继续播放，切后台回来不触发。"
        case .everyOpen: return "重启或从后台回到前台时自动续播（通话或麦克风占用时跳过）。"
        }
    }

    @MainActor
    static func current(autoPlayOnLaunch: Bool, resumeOnReturn: Bool) -> AutoPlayModeOption {
        guard autoPlayOnLaunch else { return .off }
        return resumeOnReturn ? .everyOpen : .firstLaunch
    }

    func resolvedFlags() -> (autoPlayOnLaunch: Bool, resumeOnReturn: Bool) {
        switch self {
        case .off: return (false, false)
        case .firstLaunch: return (true, false)
        case .everyOpen: return (true, true)
        }
    }
}

/// Lightweight router dispatching each of the 8 categories to a dedicated leaf view
/// so every expanded card only observes the specific stores it actually renders.
struct SettingsCategoryRows: View {
    let category: SettingsCategory
    let isSplitLayout: Bool
    @ObservedObject var studioPresentation: StudioSettingsPresentation

    var body: some View {
        switch category {
        case .playbackQuality:
            PlaybackQualityCategoryRows(studioPresentation: studioPresentation)
        case .audioStudio:
            AudioStudioCategoryRows(studioPresentation: studioPresentation)
        case .lyricsStage:
            LyricsStageCategoryRows()
        case .devicesCar:
            DevicesCarCategoryRows()
        case .appearanceLayout:
            AppearanceLayoutCategoryRows()
        case .accountsLibrary:
            AccountsLibraryCategoryRows(isSplitLayout: isSplitLayout, studioPresentation: studioPresentation)
        case .sourcesPlugins:
            SourcesPluginsCategoryRows()
        case .storageSystem:
            StorageSystemCategoryRows()
        }
    }
}

// MARK: - 1. 播放与音质 (Concise Inline + Named Subpages)

private struct PlaybackQualityCategoryRows: View {
    @ObservedObject var studioPresentation: StudioSettingsPresentation
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var autoMixPrefs = AutoMixPreferences.shared
    @ObservedObject private var sleepTimer = PlayerService.shared.sleepTimer
    @AppStorage(PlaybackEnhancements.quickQuality) private var quickQuality = false
    @AppStorage(PlaybackEnhancements.sizeLabels) private var sizeLabels = false

    private var sleepTimerSummary: String {
        switch sleepTimer.state {
        case .inactive: return "未开启"
        case .countdown: return sleepTimer.targetClockText.map { "\($0) 停止" } ?? "倒计时中"
        case .endOfCurrentTrack: return "本曲播完停止"
        }
    }

    private var qualityDisplaySummary: String {
        switch (quickQuality, sizeLabels) {
        case (true, true): return "浮层与体积"
        case (true, false): return "快捷浮层开"
        case (false, true): return "显示体积"
        case (false, false): return "默认"
        }
    }

    private var backgroundPolicySummary: String {
        var parts: [String] = []
        #if os(iOS)
        if settings.mixWithOtherApps { parts.append("智能切换") }
        #endif
        if settings.autoSkipUnplayableInBackground { parts.append("出错切歌") }
        if settings.backgroundTransitionKeepAlive { parts.append("防挂起") }
        return parts.isEmpty ? "已关闭" : parts.joined(separator: " · ")
    }

    var body: some View {
        Toggle("按网络分别设置音质", isOn: $settings.splitPlaybackQuality)
            .tint(Theme.accent)

        if settings.splitPlaybackQuality {
            Picker("Wi-Fi 音质", selection: $settings.wifiPlaybackQuality) {
                ForEach(PlaybackQualityLevel.allCases) { q in Text(q.title).tag(q) }
            }
            Picker("移动网络音质", selection: $settings.cellularPlaybackQuality) {
                ForEach(PlaybackQualityLevel.allCases) { q in Text(q.title).tag(q) }
            }
        } else {
            Picker("播放音质", selection: $settings.wifiPlaybackQuality) {
                ForEach(PlaybackQualityLevel.allCases) { q in Text(q.title).tag(q) }
            }
        }

        Picker("下载音质", selection: $settings.downloadQuality) {
            ForEach(DownloadQuality.allCases) { q in Text(q.displayName).tag(q) }
        }
        .accessibilityIdentifier("settingsDownloadQuality")

        #if os(iOS)
        AutoPlayModePickerRow(settings: settings)
        #else
        Toggle("打开应用自动继续播放", isOn: $settings.autoPlayOnLaunchEnabled)
            .tint(Theme.accent)
        #endif

        let transitionBinding = Binding<SongTransitionMode>(
            get: { SongTransitionMode.current(from: settings) },
            set: { $0.apply(to: settings) }
        )
        Picker("歌曲过渡", selection: transitionBinding) {
            ForEach(SongTransitionMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }

        if settings.automixEnabled {
            SettingsPageLink(page: .subpage(.autoMixParameters), title: "混音参数", systemImage: "slider.horizontal.below.rectangle") {
                Text(autoMixPrefs.mode == .smart ? "智能混音" : "固定 \(Int(autoMixPrefs.fixedDuration)) 秒")
            }
        }

        settingsActionRow(
            "自定义睡眠定时",
            icon: "moon.zzz.fill",
            trailing: sleepTimerSummary,
            trailingTint: sleepTimer.state.isActive ? Theme.accent : .secondary
        ) {
            studioPresentation.activeSheet = .customSleepTimer
        }

        SettingsPageLink(page: .subpage(.chorusPreview), title: "高潮速听连播", systemImage: "flame.fill") {
            Text(settings.chorusPreviewModeEnabled ? "已开 · \(settings.chorusPreviewDurationSeconds) 秒" : "已关闭")
        }

        SettingsPageLink(page: .subpage(.qualityDisplay), title: "音质显示选项", systemImage: "dial.medium") {
            Text(qualityDisplaySummary)
        }

        SettingsPageLink(page: .subpage(.backgroundPlayback), title: "后台播放策略", systemImage: "arrow.triangle.2.circlepath") {
            Text(backgroundPolicySummary)
        }
    }
}

// MARK: - 2. 音效与 K 歌 (Short & Flat, Combined AI Stems Entry)

private struct AudioStudioCategoryRows: View {
    @ObservedObject var studioPresentation: StudioSettingsPresentation
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var stemModels = StemModelManager.shared
    @ObservedObject private var recordings = KaraokeRecordingStore.shared

    private var stemsStatus: String {
        guard settings.aiStemsEnabled else { return "已关闭" }
        return stemModels.activeInstalledModel != nil ? "已开 · 模型就绪" : "已开 · 未下载"
    }

    var body: some View {
        Toggle(isOn: $studio.fxEnabled) {
            settingsRowLabel(
                "专业音效",
                settings.lowPowerMode ? "轻量省电模式已暂停实时 DSP 音效。" : "10 段均衡器、空间混响与调音预设。"
            )
        }
        .tint(Theme.accent)

        Toggle(isOn: $studio.simpleEqualizer) {
            settingsRowLabel("简化 3 段均衡器视图", "开启时同步打开专业音效，保留原 10 段曲线。")
        }
        .tint(Theme.accent)
        .onChange(of: studio.simpleEqualizer) { isOn in
            if isOn && !studio.fxEnabled { studio.fxEnabled = true }
        }

        settingsActionRow(
            "均衡器与调音",
            icon: "slider.horizontal.3",
            trailing: settings.lowPowerMode ? "省电暂停" : (studio.fxEnabled ? "已开启" : "原声直通"),
            trailingTint: settings.lowPowerMode ? .green : (studio.fxEnabled ? Theme.accent : .secondary)
        ) {
            studioPresentation.activeSheet = .audioStudio
        }

        SettingsPageLink(page: .subpage(.aiStemsAndModels), title: "AI 分轨与模型", systemImage: "waveform.badge.mic") {
            Text(stemsStatus)
        }

        settingsActionRow("K 歌录音作品", icon: "mic.fill", trailing: "\(recordings.recordings.count) 首") {
            studioPresentation.activeSheet = .recordings
        }
    }
}

// MARK: - 3. 歌词与舞台 (4 Core Toggles + 2 Subpages)

private struct LyricsStageCategoryRows: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var fontLibrary = LyricFontLibrary.shared

    private var stageSummary: String {
        guard settings.foliaKineticLyricsEnabled else { return "已关闭" }
        return FoliaStageMode.resolve(settings.foliaStageModeRaw).displayName
    }

    private var fontSummary: String {
        if let selection = fontLibrary.selection,
           let face = fontLibrary.faces.first(where: { $0.id == selection }) {
            return face.label
        }
        return "系统字体"
    }

    var body: some View {
        Toggle("经典歌词逐字高亮", isOn: $settings.verbatimLyrics)
            .tint(Theme.accent)

        Toggle("默认显示歌词翻译", isOn: $settings.showLyricsTranslation)
            .tint(Theme.accent)

        Toggle("对唱自动右对齐", isOn: $settings.duetLyricsRightAligned)
            .tint(Theme.accent)

        #if os(macOS)
        Toggle("桌面歌词", isOn: $settings.showDesktopLyrics)
            .tint(Theme.accent)

        if settings.showDesktopLyrics {
            Toggle(isOn: $settings.desktopLyricsClickThrough) {
                settingsRowLabel("桌面歌词锁定鼠标穿透", "开启后点击歌词直接穿透到下层窗口，不遮挡操作。")
            }
            .tint(Theme.accent)
        }
        #endif

        Toggle(isOn: $settings.customLyricsSourceOrderEnabled) {
            settingsRowLabel("自定义歌词优选顺序", "开启后可拖拽排序与单独启停歌词来源。")
        }
        .tint(Theme.accent)
        .onChange(of: settings.customLyricsSourceOrderEnabled) { _ in
            Task<Void, Never> { await LyricsSelectionCache.shared.clear() }
        }

        if settings.customLyricsSourceOrderEnabled {
            SettingsPageLink(page: .lyricsSourcePreferences, title: "歌词优选顺序", systemImage: "arrow.up.arrow.down.circle") {
                Text(settings.lyricsSourceOrder.isEmpty ? "默认顺序" : "已自定义")
            }
        }

        Toggle("Folia 动态歌词舞台", isOn: $settings.foliaKineticLyricsEnabled)
            .tint(Theme.accent)

        SettingsPageLink(page: .subpage(.foliaStageAndBackground), title: "舞台与背景", systemImage: "sparkles.tv") {
            Text(stageSummary)
        }

        SettingsPageLink(page: .subpage(.lyricsFontAndShareCard), title: "歌词字体与分享卡", systemImage: "textformat") {
            Text(fontSummary)
        }
    }
}

// MARK: - 4. 设备与车载 (2 Core Toggles + 5 Named Subpages)

private struct DevicesCarCategoryRows: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared
    @ObservedObject private var castServer = FoliaCastServer.shared

    private var bluetoothCalibrationSummary: String {
        let fullMode = settings.carBluetoothLyricsMode.displayName
        let shortMode = fullMode.components(separatedBy: "（").first ?? fullMode
        if let offset = settings.carLyricOffset {
            return "\(shortMode) · \(String(format: "%+.1fs", offset))"
        }
        return "\(shortMode) · 自动"
    }

    private var castSummary: String {
        if castServer.isRunning { return "运行中" }
        return settings.carAutoInterconnectEnabled ? "自动互联" : "未开启"
    }

    #if os(iOS)
    private var lockScreenSummary: String {
        var parts: [String] = []
        if settings.lockScreenFullScreenArtworkEnabled { parts.append("全屏封面") }
        if settings.lockScreenLyricsEnabled { parts.append("文字歌词") }
        if settings.lockScreenCoverLyricsEnabled { parts.append("封面三行") }
        return parts.isEmpty ? "默认" : parts.joined(separator: " · ")
    }
    #endif

    var body: some View {
        Toggle("蓝牙设备显示歌词", isOn: $settings.bluetoothDeviceLyricsEnabled)
            .tint(Theme.accent)

        if settings.bluetoothDeviceLyricsEnabled {
            SettingsPageLink(page: .subpage(.bluetoothLyricsCalibration), title: "歌词位置与校准", systemImage: "tuningfork") {
                Text(bluetoothCalibrationSummary)
            }
        }

        #if os(iOS)
        Toggle("锁屏与灵动岛文字歌词", isOn: $settings.lockScreenLyricsEnabled)
            .tint(Theme.accent)

        Toggle(isOn: Binding(
            get: { SiriCapabilityDiagnostics.shared.hasSiriEntitlement && settings.controlCenterMediaSuggestionsEnabled },
            set: { settings.controlCenterMediaSuggestionsEnabled = $0 }
        )) {
            settingsRowLabel(
                "控制中心与锁屏歌单推荐卡片",
                SiriCapabilityDiagnostics.shared.hasSiriEntitlement
                    ? "连上蓝牙耳机或下拉控制中心长按媒体卡可后台一键起播。"
                    : "当前免费证书不含 Siri 权限，巨魔或带 Siri 权限证书签入后自动启用。"
            )
        }
        .tint(Theme.accent)
        .disabled(!SiriCapabilityDiagnostics.shared.hasSiriEntitlement)
        #endif

        SettingsPageLink(page: .subpage(.headphonesAndVolume), title: "耳机与音量", systemImage: "headphones") {
            Text(bluetooth.outputDeviceName.isEmpty ? "本机扬声器" : bluetooth.outputDeviceName)
        }

        SettingsPageLink(page: .subpage(.bluetoothAndDriving), title: "蓝牙设备与驾驶模式", systemImage: "car.fill") {
            Text(settings.bluetoothDrivingTriggerMode.shortTitle)
        }

        SettingsPageLink(page: .subpage(.carInterconnectAndCast), title: "车机互联与投屏", systemImage: "tv.and.hifispeaker.fill") {
            Text(castSummary)
        }

        #if os(iOS)
        SettingsPageLink(page: .subpage(.carPlay), title: "CarPlay", systemImage: "carplay") {
            Text(settings.carPlayNowPlayingLyricsEnabled ? "歌词开" : "默认")
        }

        SettingsPageLink(page: .subpage(.lockScreenAndIsland), title: "锁屏与灵动岛", systemImage: "lock.iphone") {
            Text(lockScreenSummary)
        }
        #endif
    }
}

// MARK: - 5. 外观与显示 (Theme + ActionBar Right Below + 7 Named Subpages)

private struct AppearanceLayoutCategoryRows: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var customBackground = CustomBackgroundStore.shared

    private var backgroundSummary: String {
        if customBackground.isActive { return "自定义背景" }
        if settings.showMainWindowAmbientBackground { return "封面染色" }
        return "默认"
    }

    private var bottomBarSummary: String {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            return settings.iosBottomBarStyle.title
        }
        #endif
        return "启动页与标签"
    }

    private var coverMotionSummary: String {
        if settings.motionCoverEnabled { return "动态封面开" }
        #if os(iOS)
        return settings.coverTransitionStyle.title
        #else
        return "静态封面"
        #endif
    }

    var body: some View {
        Picker("外观主题", selection: $settings.appearance) {
            ForEach(AppAppearance.allCases) { Text($0.displayName).tag($0) }
        }

        SettingsPageLink(page: .playerActionBar, title: "播放页功能栏", systemImage: "square.grid.2x2") {
            Text("已选 \(settings.playerActionBarItems.count) 项")
        }

        SettingsPageLink(page: .subpage(.backgroundAndTypography), title: "背景与字号", systemImage: "paintpalette") {
            Text(backgroundSummary)
        }

        SettingsPageLink(page: .subpage(.bottomBarAndNavigation), title: "底栏与导航", systemImage: "dock.rectangle") {
            Text(bottomBarSummary)
        }

        SettingsPageLink(page: .subpage(.playerAndListBehavior), title: "播放页与列表", systemImage: "music.note.list") {
            Text(settings.titleMarqueeEnabled ? "跑马灯开" : "默认")
        }

        SettingsPageLink(page: .subpage(.coverAndMotion), title: "封面与动效", systemImage: "sparkles") {
            Text(coverMotionSummary)
        }

        SettingsPageLink(page: .subpage(.mvPlayback), title: "MV 播放", systemImage: "play.rectangle.fill") {
            Text(settings.mvFeatureEnabled ? "已开启" : "已关闭")
        }

        #if os(iOS)
        SettingsPageLink(page: .widget, title: "桌面小组件", systemImage: "square.grid.2x2.fill") {
            Text(WidgetSyncBridge.shared.backgroundMode.title)
        }
        #endif
    }
}

// MARK: - 6. 账号与音乐库 (Accounts + Social + Report + ListenTogether + 5 Subpages)

private struct AccountsLibraryCategoryRows: View {
    let isSplitLayout: Bool
    @ObservedObject var studioPresentation: StudioSettingsPresentation
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var listeningLog = ListeningLog.shared
    @ObservedObject private var localAudio = LocalAudioLibraryStore.shared
    @ObservedObject private var localPlaylists = LocalPlaylistStore.shared
    @ObservedObject private var mergedStore = MergedCollectionStore.shared
    @ObservedObject private var roaming = AggregateRoamingService.shared
    @ObservedObject private var listenTogether = ListenTogetherService.shared
    @ObservedObject private var syncService = SyncService.shared

    private var localSummary: String {
        if !settings.localAudioLibraryEnabled && !settings.localPlaylistsEnabled { return "未开启" }
        return "\(localAudio.items.count) 首 · \(localPlaylists.playlists.count) 歌单"
    }

    private var syncSummary: String {
        switch (settings.platformCloudSyncEnabled, syncService.enabled) {
        case (true, true): return "云端与本地"
        case (true, false): return "云端自动同步"
        case (false, true): return "本地同步开"
        case (false, false): return "未开启"
        }
    }

    var body: some View {
        if !isSplitLayout {
            SettingsPageLink(page: .accounts, title: "音乐账号", systemImage: "person.2.fill") {
                AccountSummary()
            }
        }

        Toggle(isOn: $settings.socialDiscoveryEnabled) {
            settingsRowLabel("动态与关注入口", "关闭后仍可在搜索页直接搜用户。")
        }
        .tint(Theme.accent)

        settingsActionRow(
            "听歌报告与时长统计",
            icon: "chart.bar.fill",
            trailing: settings.listeningStatsEnabled ? "今日 \(ListeningReport.durationText(listeningLog.todaySeconds()))" : "已关闭"
        ) {
            studioPresentation.activeSheet = .listeningStats
        }
        .task { await listeningLog.load() }

        settingsActionRow(
            "一起听",
            icon: "person.2.wave.2.fill",
            trailing: listenTogether.isActive ? "房间中" : "局域网 / 远程",
            trailingTint: listenTogether.isActive ? Theme.accent : .secondary
        ) {
            studioPresentation.activeSheet = .listenTogether
        }

        let hiddenCount = settings.hiddenLibraryPlaylistIDs.count + settings.hiddenLibraryPodcastIDs.count
        SettingsPageLink(page: .subpage(.homeAndLibraryDisplay), title: "首页与音乐库显示", systemImage: "eye") {
            Text(hiddenCount > 0 ? "隐藏 \(hiddenCount) 项" : "默认")
        }

        SettingsPageLink(page: .subpage(.localMusicAndPlaylists), title: "本地音乐与自建歌单", systemImage: "music.note.house") {
            Text(localSummary)
        }

        SettingsPageLink(page: .subpage(.likesAndMergedCollection), title: "喜欢与融合收藏", systemImage: "heart.text.square") {
            Text(settings.mergedCollectionEnabled ? "已开 · \(mergedStore.tracks.count) 首" : "未开启")
        }

        SettingsPageLink(page: .subpage(.crossPlatformRoaming), title: "跨平台漫游", systemImage: "dot.radiowaves.left.and.right") {
            Text(settings.aggregateRoamingEnabled ? roaming.activeSourcesSummary : "已关闭")
        }

        SettingsPageLink(page: .subpage(.syncAndBackup), title: "同步与备份", systemImage: "arrow.triangle.2.circlepath.circle") {
            Text(syncSummary)
        }
    }
}

// MARK: - 7. 音源与插件 (Short & Flat)

private struct SourcesPluginsCategoryRows: View {
    @EnvironmentObject private var settings: SettingsManager
    @AppStorage(PlaybackEnhancements.customFallbackOfficial) private var customFallbackOfficial = true
    @AppStorage(PlaybackEnhancements.recovery) private var recovery = false
    @AppStorage(PlaybackEnhancements.automaticQueries) private var automaticQueries = false

    var body: some View {
        Toggle(isOn: $settings.customAudioSourceOrderEnabled) {
            settingsRowLabel("自定义音源优选顺序", "开启后可拖拽排序与单独开关官方平台及第三方音源。")
        }
        .tint(Theme.accent)

        if settings.customAudioSourceOrderEnabled {
            SettingsPageLink(page: .audioSourcePreferences, title: "音源优选顺序", systemImage: "arrow.up.arrow.down.circle") {
                Text(settings.audioSourceOrder.isEmpty && settings.disabledAudioSourcePlatforms.isEmpty ? "默认顺序" : "已自定义")
            }
        }

        Toggle(isOn: $settings.preferOriginPlatformSource) {
            settingsRowLabel("原平台音源优先", "先试歌曲所属原平台，音质达标不消耗自定义源额度。")
        }
        .tint(Theme.accent)

        Toggle(isOn: $settings.preferHighestQualityOverSpeed) {
            settingsRowLabel("最高音质优先", "高音质等待自定义源择优返回并记住单曲偏好。")
        }
        .tint(Theme.accent)

        Toggle("自定义源未命中时回退原平台", isOn: $customFallbackOfficial)
            .tint(Theme.accent)

        Toggle("连续卡顿时自动换源或降级", isOn: $recovery)
            .tint(Theme.accent)

        Toggle("打开音源优选自动查询自定义源", isOn: $automaticQueries)
            .tint(Theme.accent)

        SettingsPageLink(page: .customSources, title: "自定义音源管理", systemImage: "waveform.badge.plus")
        PluginsSettingsLink()
    }
}

// MARK: - 8. 存储与系统 (Core Entries + New Cache/Download Toggles + Low-Priority Items at Bottom)

private struct StorageSystemCategoryRows: View {
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.openDestination) private var openDestination
    @ObservedObject private var logStore = RunLogStore.shared
    @State private var defaultsRevision = 0
    #if os(macOS)
    @State private var isMigratingDownloadDir = false
    #endif

    var body: some View {
        let _ = defaultsRevision
        let enabledOptIn = FeatureControlsPage.countEnabledOptIn()

        settingsActionRow("已下载歌曲", icon: "arrow.down.circle") {
            openDestination(.downloaded)
        }

        SettingsPageLink(page: .storage, title: "存储空间与缓存清理", systemImage: "internaldrive.fill")

        Toggle(isOn: $settings.crossPlatformCacheReuseEnabled) {
            settingsRowLabel("跨平台音频缓存与下载复用", "不同平台同一首歌直接复用已有缓存或下载，省流量不重复占空间。")
        }
        .tint(Theme.accent)

        Toggle(isOn: $settings.cacheToLocalEnabled) {
            settingsRowLabel("批量「缓存转本地」", "歌单与列表菜单提供一键转存为本地下载并自动释放重复缓存。")
        }
        .tint(Theme.accent)

        #if os(macOS)
        Toggle(isOn: $settings.customDownloadDirectoryEnabled) {
            settingsRowLabel(
                "自定义下载目录",
                settings.customDownloadDirectoryPath.flatMap { $0.isEmpty ? nil : $0 } ?? "开启后可指定本地下载文件夹并一键迁移已下载歌曲。"
            )
        }
        .tint(Theme.accent)
        .onChange(of: settings.customDownloadDirectoryEnabled) { enabled in
            if !enabled {
                restoreDefaultMacDownloadDirectory(migrate: false)
            }
        }

        if settings.customDownloadDirectoryEnabled {
            settingsActionRow(
                isMigratingDownloadDir ? "正在迁移下载目录…" : "选择下载目录并迁移",
                icon: "folder.badge.gearshape",
                trailing: settings.customDownloadDirectoryPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "未选择"
            ) {
                chooseMacDownloadDirectory()
            }
            .disabled(isMigratingDownloadDir)

            if settings.customDownloadDirectoryPath != nil {
                settingsActionRow("恢复默认下载目录", icon: "arrow.uturn.backward.circle") {
                    restoreDefaultMacDownloadDirectory(migrate: true)
                }
                .disabled(isMigratingDownloadDir)
            }
        }
        #endif

        SettingsPageLink(page: .subpage(.downloadPreferences), title: "下载偏好", systemImage: "arrow.down.doc") {
            Text(settings.unifiedMP3Download ? "统一 MP3" : "原格式")
        }

        Toggle(isOn: $settings.lowPowerMode) {
            settingsRowLabel("轻量省电模式", "停用动态封面、高刷动效、预缓存、实时音效与常亮。")
        }
        .tint(.green)

        SettingsPageLink(page: .subpage(.runtimeModeAndExtensions), title: "运行模式与扩展", systemImage: "switch.2") {
            Text(enabledOptIn == 0 ? "增强版 · 默认" : "增强版 · \(enabledOptIn) 项扩展")
        }

        #if os(macOS)
        SettingsPageLink(page: .shortcuts, title: "快捷键", systemImage: "keyboard")
        #endif

        SettingsPageLink(page: .runLog, title: "运行日志", systemImage: "list.bullet.rectangle") {
            Text("\(logStore.entries.count) 条")
        }

        SettingsPageLink(page: .featureGuide, title: "使用说明与功能百科", systemImage: "book.fill")

        SettingsPageLink(page: .sponsor, title: "赞助与定制", systemImage: "heart.fill") {
            Text("爱发电")
        }

        SettingsPageLink(page: .about, title: "关于 Coda", systemImage: "info.circle.fill") {
            Text("v\(ReleaseChecker.currentVersion)")
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            defaultsRevision &+= 1
        }
    }

    #if os(macOS)
    private func chooseMacDownloadDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择下载目录"
        guard panel.runModal() == .OK, let picked = panel.url else { return }
        isMigratingDownloadDir = true
        Task {
            defer { isMigratingDownloadDir = false }
            do {
                let moved = try await DownloadManager.shared.changeDownloadDirectory(to: picked, migrateExisting: true)
                settings.customDownloadDirectoryPath = picked.standardizedFileURL.path
                ToastCenter.shared.show(moved > 0 ? "已更改下载目录并迁移 \(moved) 首歌曲" : "已更改下载目录")
            } catch {
                ToastCenter.shared.show("更改下载目录失败：\(error.localizedDescription)")
            }
        }
    }

    private func restoreDefaultMacDownloadDirectory(migrate: Bool) {
        guard settings.customDownloadDirectoryPath != nil else { return }
        isMigratingDownloadDir = true
        Task {
            defer { isMigratingDownloadDir = false }
            do {
                let moved = try await DownloadManager.shared.changeDownloadDirectory(to: nil, migrateExisting: migrate)
                settings.customDownloadDirectoryPath = nil
                if migrate {
                    ToastCenter.shared.show(moved > 0 ? "已恢复默认下载目录并迁移 \(moved) 首歌曲" : "已恢复默认下载目录")
                }
            } catch {
                ToastCenter.shared.show("恢复默认目录失败：\(error.localizedDescription)")
            }
        }
    }
    #endif
}
