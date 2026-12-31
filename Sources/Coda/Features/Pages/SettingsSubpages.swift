import SwiftUI

/// Shared dependency actions used identically by Settings subpages, Settings Search,
/// and `FeatureControlsPage` so searching or toggling from any entry point always runs
/// the exact same dependency side-effects (and merely searching/opening never mutates state).
enum SettingsFeatureActions {
    @MainActor
    static func setCueImport(
        _ enabled: Bool,
        settings: SettingsManager? = nil,
        defaults: UserDefaults = .standard
    ) {
        let settings = settings ?? .shared
        defaults.set(enabled, forKey: HostFeature.cueImport.key)
        if enabled {
            if !settings.enhancedFeaturesEnabled { settings.enhancedFeaturesEnabled = true }
            if !settings.localAudioLibraryEnabled { settings.localAudioLibraryEnabled = true }
        }
    }

    @MainActor
    static func setM3UPlaylistFiles(
        _ enabled: Bool,
        settings: SettingsManager? = nil,
        defaults: UserDefaults = .standard
    ) {
        let settings = settings ?? .shared
        defaults.set(enabled, forKey: HostFeature.playlistFiles.key)
        if enabled {
            if !settings.enhancedFeaturesEnabled { settings.enhancedFeaturesEnabled = true }
            if !settings.localAudioLibraryEnabled { settings.localAudioLibraryEnabled = true }
            if !settings.localPlaylistsEnabled { settings.localPlaylistsEnabled = true }
        }
    }

    /// Mutually exclusive Cover Flow behavior toggles: enabling "5s return" automatically
    /// disables "play on settle" so the two can never silently fight each other.
    @MainActor
    static func setCoverFlowReturnToTrack(
        _ enabled: Bool,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: HostFeature.returnToTrack.key)
        if enabled {
            defaults.set(false, forKey: HostFeature.playOnSettle.key)
        }
    }

    @MainActor
    static func setCoverFlowPlayOnSettle(
        _ enabled: Bool,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: HostFeature.playOnSettle.key)
        if enabled {
            defaults.set(false, forKey: HostFeature.returnToTrack.key)
        }
    }

    #if os(macOS)
    @MainActor
    static func setCustomDownloadDirectoryEnabled(
        _ enabled: Bool,
        settings: SettingsManager? = nil
    ) {
        let settings = settings ?? .shared
        settings.customDownloadDirectoryEnabled = enabled
        guard !enabled, settings.customDownloadDirectoryPath != nil else { return }
        Task { @MainActor in
            do {
                _ = try await DownloadManager.shared.changeDownloadDirectory(to: nil, migrateExisting: false)
                settings.customDownloadDirectoryPath = nil
            } catch {
                ToastCenter.shared.show("恢复默认目录失败：\(error.localizedDescription)")
            }
        }
    }
    #endif
}

/// One-level dedicated subpages for long Settings categories.
/// Every entry opens directly to actionable controls (never a nested directory).
enum SettingsSubpage: String, Hashable, Identifiable, CaseIterable {
    // 1. 外观与显示
    case backgroundAndTypography
    case bottomBarAndNavigation
    case playerAndListBehavior
    case coverAndMotion
    case mvPlayback

    // 2. 设备与车载
    case headphonesAndVolume
    case bluetoothAndDriving
    case carInterconnectAndCast
    case bluetoothLyricsCalibration
    #if os(iOS)
    case carPlay
    case lockScreenAndIsland
    #endif

    // 3. 账号与音乐库
    case homeAndLibraryDisplay
    case localMusicAndPlaylists
    case likesAndMergedCollection
    case crossPlatformRoaming
    case syncAndBackup

    // 4. 播放与音质
    case autoMixParameters
    case chorusPreview
    case qualityDisplay
    case backgroundPlayback

    // 5. 音效 / 歌词 / 存储与系统
    case aiStemsAndModels
    case foliaStageAndBackground
    case lyricsFontAndShareCard
    case downloadPreferences
    case runtimeModeAndExtensions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .backgroundAndTypography: return "背景与字号"
        case .bottomBarAndNavigation: return "底栏与导航"
        case .playerAndListBehavior: return "播放页与列表"
        case .coverAndMotion: return "封面与动效"
        case .mvPlayback: return "MV 播放"
        case .headphonesAndVolume: return "耳机与音量"
        case .bluetoothAndDriving: return "蓝牙设备与驾驶模式"
        case .carInterconnectAndCast: return "车机互联与投屏"
        case .bluetoothLyricsCalibration: return "歌词位置与校准"
        #if os(iOS)
        case .carPlay: return "CarPlay"
        case .lockScreenAndIsland: return "锁屏与灵动岛"
        #endif
        case .homeAndLibraryDisplay: return "首页与音乐库显示"
        case .localMusicAndPlaylists: return "本地音乐与自建歌单"
        case .likesAndMergedCollection: return "喜欢与融合收藏"
        case .crossPlatformRoaming: return "跨平台漫游"
        case .syncAndBackup: return "同步与备份"
        case .autoMixParameters: return "混音参数"
        case .chorusPreview: return "高潮速听连播"
        case .qualityDisplay: return "音质显示选项"
        case .backgroundPlayback: return "后台播放策略"
        case .aiStemsAndModels: return "AI 分轨与模型"
        case .foliaStageAndBackground: return "舞台与背景"
        case .lyricsFontAndShareCard: return "歌词字体与分享卡"
        case .downloadPreferences: return "下载偏好"
        case .runtimeModeAndExtensions: return "运行模式与扩展"
        }
    }

    var parentCategory: SettingsCategory {
        switch self {
        case .backgroundAndTypography, .bottomBarAndNavigation, .playerAndListBehavior, .coverAndMotion, .mvPlayback:
            return .appearanceLayout
        case .headphonesAndVolume, .bluetoothAndDriving, .carInterconnectAndCast, .bluetoothLyricsCalibration:
            return .devicesCar
        #if os(iOS)
        case .carPlay, .lockScreenAndIsland:
            return .devicesCar
        #endif
        case .homeAndLibraryDisplay, .localMusicAndPlaylists, .likesAndMergedCollection, .crossPlatformRoaming, .syncAndBackup:
            return .accountsLibrary
        case .autoMixParameters, .chorusPreview, .qualityDisplay, .backgroundPlayback:
            return .playbackQuality
        case .aiStemsAndModels:
            return .audioStudio
        case .foliaStageAndBackground, .lyricsFontAndShareCard:
            return .lyricsStage
        case .downloadPreferences, .runtimeModeAndExtensions:
            return .storageSystem
        }
    }
}

/// Renders a concrete one-level Settings subpage and scrolls to + subtly highlights
/// `focusID` when opened directly from Settings Search.
struct SettingsSubpageView: View {
    let subpage: SettingsSubpage
    var focusID: String? = nil

    var body: some View {
        switch subpage {
        case .backgroundAndTypography:
            BackgroundAndTypographySubpage(focusID: focusID)
        case .bottomBarAndNavigation:
            BottomBarAndNavigationSubpage(focusID: focusID)
        case .playerAndListBehavior:
            PlayerAndListBehaviorSubpage(focusID: focusID)
        case .coverAndMotion:
            CoverAndMotionSubpage(focusID: focusID)
        case .mvPlayback:
            MVPlaybackSubpage(focusID: focusID)
        case .headphonesAndVolume:
            HeadphonesAndVolumeSubpage(focusID: focusID)
        case .bluetoothAndDriving:
            BluetoothAndDrivingSubpage(focusID: focusID)
        case .carInterconnectAndCast:
            CarInterconnectAndCastSubpage(focusID: focusID)
        case .bluetoothLyricsCalibration:
            BluetoothLyricsCalibrationSubpage(focusID: focusID)
        #if os(iOS)
        case .carPlay:
            CarPlaySubpage(focusID: focusID)
        case .lockScreenAndIsland:
            LockScreenAndIslandSubpage(focusID: focusID)
        #endif
        case .homeAndLibraryDisplay:
            HomeAndLibraryDisplaySubpage(focusID: focusID)
        case .localMusicAndPlaylists:
            LocalMusicAndPlaylistsSubpage(focusID: focusID)
        case .likesAndMergedCollection:
            LikesAndMergedCollectionSubpage(focusID: focusID)
        case .crossPlatformRoaming:
            CrossPlatformRoamingSubpage(focusID: focusID)
        case .syncAndBackup:
            SyncAndBackupSubpage(focusID: focusID)
        case .autoMixParameters:
            AutoMixParametersSubpage(focusID: focusID)
        case .chorusPreview:
            ChorusPreviewSubpage(focusID: focusID)
        case .qualityDisplay:
            QualityDisplaySubpage(focusID: focusID)
        case .backgroundPlayback:
            BackgroundPlaybackSubpage(focusID: focusID)
        case .aiStemsAndModels:
            StemModelsManagementPage()
        case .foliaStageAndBackground:
            FoliaStageAndBackgroundSubpage(focusID: focusID)
        case .lyricsFontAndShareCard:
            LyricsFontAndShareCardSubpage(focusID: focusID)
        case .downloadPreferences:
            DownloadPreferencesSubpage(focusID: focusID)
        case .runtimeModeAndExtensions:
            RuntimeModeAndExtensionsSubpage(focusID: focusID)
        }
    }
}

// MARK: - Focus Scroll & Shared Row Helpers

private struct SettingsFocusForm<Content: View>: View {
    let title: String
    let focusID: String?
    @ViewBuilder var content: (String?) -> Content

    @State private var activeHighlight: String?

    var body: some View {
        ScrollViewReader { proxy in
            SettingsPageForm {
                content(activeHighlight)
            }
            .settingsPageTitle(LocalizedStringKey(title))
            .onAppear {
                guard let focusID else { return }
                activeHighlight = focusID
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.easeOut(duration: 0.22)) {
                        proxy.scrollTo(focusID, anchor: .center)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    withAnimation(.easeOut(duration: 0.4)) {
                        if activeHighlight == focusID {
                            activeHighlight = nil
                        }
                    }
                }
            }
        }
    }
}

private extension View {
    func settingsFocusRow(_ rowID: String, highlightedID: String?) -> some View {
        self
            .id(rowID)
            .listRowBackground(
                highlightedID == rowID
                    ? Theme.accent.opacity(0.12)
                    : nil
            )
    }
}

func settingsRowLabel(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(detail)
            .font(Theme.Typography.caption)
            .foregroundStyle(.secondary)
    }
}

func settingsActionRow(
    _ title: String,
    icon: String,
    trailing: String = "",
    trailingTint: Color = .secondary,
    action: @escaping () -> Void
) -> some View {
    Button(action: action) {
        HStack {
            Label(title, systemImage: icon)
                .foregroundStyle(.primary)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(trailingTint)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}

func settingsSliderRow(
    _ title: String,
    value: Binding<Double>,
    in range: ClosedRange<Double>,
    step: Double,
    format: @escaping (Double) -> String
) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        HStack {
            Text(title)
            Spacer()
            Text(format(value.wrappedValue))
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        Slider(value: value, in: range, step: step)
            .tint(Theme.accent)
    }
}

// MARK: - 1. 外观与显示 Subpages

private struct BackgroundAndTypographySubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var customBackground = CustomBackgroundStore.shared

    var body: some View {
        SettingsFocusForm(title: "背景与字号", focusID: focusID) { highlighted in
            Section("背景") {
                Toggle(isOn: $settings.showMainWindowAmbientBackground) {
                    settingsRowLabel(
                        "主界面跟随封面染色",
                        settings.showMainWindowAmbientBackground ? "按正在播放的封面染上氛围底色。" : "开启后可调节染色强度。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("ambientBackground", highlightedID: highlighted)

                if settings.showMainWindowAmbientBackground {
                    settingsSliderRow(
                        "染色强度",
                        value: $settings.mainWindowAmbientBackgroundIntensity,
                        in: SettingsManager.mainWindowAmbientBackgroundIntensityRange,
                        step: 0.05
                    ) {
                        "\(Int(($0 * 100).rounded()))%"
                    }
                    .settingsFocusRow("ambientIntensity", highlightedID: highlighted)
                }

                SettingsPageLink(page: .customBackground, title: "自定义背景", systemImage: "photo.on.rectangle.angled") {
                    Text(customBackground.isActive ? "已开启" : "已关闭")
                }
                .settingsFocusRow("customBackground", highlightedID: highlighted)
            }

            Section("字号与缩放") {
                NavigationControls(item: .reading)
                    .settingsFocusRow("readingSize", highlightedID: highlighted)
                #if os(macOS)
                NavigationControls(item: .scale)
                    .settingsFocusRow("interfaceScale", highlightedID: highlighted)
                #endif
            }
        }
    }
}

private struct BottomBarAndNavigationSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    #if os(iOS)
    @AppStorage(HostFeature.exploreFocus.key) private var exploreFocus = false
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    #endif

    var body: some View {
        SettingsFocusForm(title: "底栏与导航", focusID: focusID) { highlighted in
            #if os(iOS)
            if isPhone {
                Section("底部导航栏") {
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("底部导航栏样式", selection: $settings.iosBottomBarStyle) {
                            ForEach(IOSBottomBarStyle.allCases) { Text($0.title).tag($0) }
                        }
                        Text(settings.iosBottomBarStyle.summary)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    .settingsFocusRow("bottomBarStyle", highlightedID: highlighted)

                    if settings.iosBottomBarStyle == .appleMusicCollapsible || settings.iosBottomBarStyle == .safariCompact {
                        Toggle(isOn: $settings.safariBarScrollCollapseEnabled) {
                            settingsRowLabel(
                                "底栏随页面滚动自动收缩",
                                settings.iosBottomBarStyle == .safariCompact
                                    ? "下滑收窄贴底，上滑或轻点展开，修改实时生效。"
                                    : "下滑收成一行，上滑或轻点展开，修改实时生效。"
                            )
                        }
                        .tint(Theme.accent)
                        .settingsFocusRow("safariBarScrollCollapse", highlightedID: highlighted)

                        if settings.iosBottomBarStyle == .safariCompact {
                            Toggle(isOn: $settings.safariBarShowSearchButton) {
                                settingsRowLabel("底栏显示搜索按钮", "关闭时保持对称胶囊，仍可上滑胶囊进入探索。")
                            }
                            .tint(Theme.accent)
                            .settingsFocusRow("safariBarShowSearchButton", highlightedID: highlighted)
                        }

                        if settings.iosBottomBarStyle == .appleMusicCollapsible {
                            if #available(iOS 26.0, *) {
                                Toggle(isOn: $settings.appleMusicBarSymmetricCollapse) {
                                    settingsRowLabel("收缩时保持对称三段式", "关闭后使用系统两段式布局。")
                                }
                                .tint(Theme.accent)
                                .settingsFocusRow("appleMusicBarSymmetricCollapse", highlightedID: highlighted)
                            }
                            let usesCustomCollapsible: Bool = {
                                if #available(iOS 26.0, *) { return settings.appleMusicBarSymmetricCollapse }
                                return true
                            }()
                            if usesCustomCollapsible {
                                Toggle(isOn: $settings.appleMusicBarShowSearchTab) {
                                    settingsRowLabel("底栏显示独立「搜索」标签", "关闭时只显示「推荐」和「探索」。")
                                }
                                .tint(Theme.accent)
                                .settingsFocusRow("appleMusicBarShowSearchTab", highlightedID: highlighted)
                            }
                        }
                    }

                    Toggle(isOn: $settings.appleMusicBarLiveLyricsEnabled) {
                        settingsRowLabel("底栏实时同步歌词", "在迷你播放条显示当前句歌词。")
                    }
                    .tint(Theme.accent)
                    .settingsFocusRow("bottomBarLiveLyrics", highlightedID: highlighted)

                    if settings.appleMusicBarLiveLyricsEnabled {
                        BottomBarLyricColorPickerRow(settings: settings)
                            .settingsFocusRow("bottomBarLyricColor", highlightedID: highlighted)
                    }

                    Toggle(isOn: $exploreFocus) {
                        settingsRowLabel("再点探索自动聚焦搜索框", "适用于 iPhone 自定义底栏。")
                    }
                    .tint(Theme.accent)
                    .settingsFocusRow("exploreFocus", highlightedID: highlighted)
                }
            }
            #endif

            Section("启动页与标签顺序") {
                NavigationControls(item: .navigation)
                    .settingsFocusRow("customNavigation", highlightedID: highlighted)
            }
        }
    }
}

private struct PlayerAndListBehaviorSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @AppStorage(HostFeature.returnToTrack.key) private var returnToTrack = false
    @AppStorage(HostFeature.playOnSettle.key) private var playOnSettle = false

    var body: some View {
        SettingsFocusForm(title: "播放页与列表", focusID: focusID) { highlighted in
            Section("播放页交互") {
                Toggle(isOn: $settings.titleMarqueeEnabled) {
                    settingsRowLabel("长歌名与歌手平滑跑马灯", "过长文字自动滚动，长按歌名可复制。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("titleMarquee", highlightedID: highlighted)

                #if os(iOS)
                Toggle(isOn: $settings.unifiedPlaybackControlsEnabled) {
                    settingsRowLabel("新版播放模式与快捷歌单按钮", "关闭则恢复经典随机/循环双按钮。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("unifiedPlaybackControls", highlightedID: highlighted)

                Toggle(isOn: $settings.lockPortraitLyricsControls) {
                    settingsRowLabel("锁定歌词页底部播控栏", "开启后滚动歌词也不隐藏进度条与按钮。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("lockPortraitLyricsControls", highlightedID: highlighted)

                if !settings.lockPortraitLyricsControls {
                    Picker("歌词页自动全屏时间", selection: $settings.lyricsAutoFullscreenSeconds) {
                        ForEach(SettingsManager.lyricsAutoFullscreenOptions, id: \.self) { sec in
                            Text(SettingsManager.lyricsAutoFullscreenLabel(sec)).tag(sec)
                        }
                    }
                    .settingsFocusRow("lyricsAutoFullscreenSeconds", highlightedID: highlighted)
                }

                Toggle("歌词页点小封面切回大封面", isOn: $settings.lyricsTapMiniCoverReturnsToCover)
                    .tint(Theme.accent)
                    .settingsFocusRow("lyricsTapMiniCover", highlightedID: highlighted)

                Toggle(isOn: $settings.tapArtworkToToggleLyrics) {
                    settingsRowLabel("大封面页点封面切至歌词页", "关闭则点封面打开专辑详情。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("tapArtworkToToggleLyrics", highlightedID: highlighted)

                Toggle(isOn: $settings.keepNowPlayingAwake) {
                    settingsRowLabel("播放页常亮", "停留在播放页时屏幕不自动锁定。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("keepNowPlayingAwake", highlightedID: highlighted)

                if UIDevice.current.userInterfaceIdiom == .phone {
                    Toggle(isOn: $settings.shakeToRotate) {
                        settingsRowLabel("摇一摇切换横竖屏", "系统锁竖屏时也能摇一摇进入横屏封面流。")
                    }
                    .tint(Theme.accent)
                    .settingsFocusRow("shakeToRotate", highlightedID: highlighted)
                }
                #endif

                Picker("高潮区间进度条样式", selection: $settings.chorusHighlightStyle) {
                    ForEach(ChorusHighlightStyle.allCases) { Text($0.title).tag($0) }
                }
                .settingsFocusRow("chorusHighlightStyle", highlightedID: highlighted)
            }

            Section("列表与封面流") {
                Toggle(isOn: $settings.alphabetIndexBarEnabled) {
                    settingsRowLabel("列表右侧 A-Z 字母索引栏", "在歌单、喜欢、最近播放、云盘、已下载、融合收藏与本地列表右侧常驻 A-Z 索引，轻点或滑动即可定位（默认顺序下点击自动按歌名排序）。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("alphabetIndexBar", highlightedID: highlighted)

                Toggle(isOn: $settings.artistWordmarkLogoEnabled) {
                    settingsRowLabel("歌手页官方艺术字 Logo", "歌手详情页头图优先展示艺人官方艺术字 Logo。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("artistWordmarkLogo", highlightedID: highlighted)

                Toggle(isOn: $settings.artistBioAndLatestReleaseEnabled) {
                    settingsRowLabel("歌手简介与最新发布卡片", "歌手详情页展示「最新发布」卡片及简介弹层入口。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("artistBioAndLatestRelease", highlightedID: highlighted)

                #if os(macOS)
                Toggle(isOn: $settings.macTrackpadScrollAdjustEnabled) {
                    settingsRowLabel("触控板双指滑与滚轮微调", "在播放页进度条与音量条上支持双指滑动和滚轮精细调节。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("macTrackpadScrollAdjust", highlightedID: highlighted)

                Toggle(isOn: $settings.macIndependentFullScreenPlayerEnabled) {
                    settingsRowLabel("独立全屏播放空间（Space 2）", "播放页右上角支持在独立桌面空间全屏显示，不遮挡主窗口。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("macIndependentFullScreenPlayer", highlightedID: highlighted)
                #endif

                #if os(iOS)
                Toggle(isOn: $settings.compactIPhoneTrackSubtitle) {
                    settingsRowLabel("iPhone 列表精简副标题", "竖屏窄屏只显示歌手名。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("compactIPhoneTrackSubtitle", highlightedID: highlighted)
                #endif

                Toggle(isOn: Binding(
                    get: { returnToTrack },
                    set: { SettingsFeatureActions.setCoverFlowReturnToTrack($0) }
                )) {
                    settingsRowLabel("封面流停留 5 秒回到当前歌", "滑动浏览松手 5 秒自动归位；与「停稳自动切歌」互斥。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("returnToTrack", highlightedID: highlighted)

                Toggle(isOn: Binding(
                    get: { playOnSettle },
                    set: { SettingsFeatureActions.setCoverFlowPlayOnSettle($0) }
                )) {
                    settingsRowLabel("封面墙滑动停稳自动切歌", "关闭后浏览封面墙不打断当前播放；与「停留 5 秒归位」互斥。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("playOnSettle", highlightedID: highlighted)
            }
        }
    }
}

private struct CoverAndMotionSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsFocusForm(title: "封面与动效", focusID: focusID) { highlighted in
            #if os(iOS)
            Section("切歌封面过渡") {
                Picker("切歌封面过渡", selection: $settings.coverTransitionStyle) {
                    ForEach(CoverTransitionStyle.allCases) { Text($0.title).tag($0) }
                }
                .settingsFocusRow("coverTransitionStyle", highlightedID: highlighted)

                if settings.coverTransitionStyle == .ripple2 {
                    settingsSliderRow("波纹强度", value: $settings.ripple2Strength, in: 5...60, step: 1) { "\(Int($0))" }
                        .settingsFocusRow("ripple2Params", highlightedID: highlighted)
                    settingsSliderRow("波纹密度", value: $settings.ripple2Density, in: 5...45, step: 1) { "\(Int($0))" }
                    settingsSliderRow("扩散时长", value: $settings.ripple2Duration, in: 0.6...4.0, step: 0.1) { String(format: "%.1fs", $0) }
                    settingsSliderRow("边缘柔化", value: $settings.ripple2Softness, in: 20...240, step: 5) { "\(Int($0))" }
                    Button("恢复水波纹默认参数") {
                        settings.ripple2Strength = 25
                        settings.ripple2Density = 20
                        settings.ripple2Duration = 2.0
                        settings.ripple2Softness = 100
                    }
                }
            }
            #endif

            Section("动态封面") {
                Toggle(isOn: $settings.motionCoverEnabled) {
                    settingsRowLabel(
                        "动态封面（Apple Music 匹配）",
                        settings.motionCoverEnabled ? "播放页与锁屏循环播放动态封面，省电时暂停。" : "开启后可配置轻呼吸兜底与详情页动态头图。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("motionCover", highlightedID: highlighted)

                if settings.motionCoverEnabled {
                    #if os(iOS)
                    Toggle(isOn: $settings.motionCoverDataSaverEnabled) {
                        settingsRowLabel("动态封面蜂窝省流模式", "移动网络或个人热点下不下载新动态封面视频，已缓存视频与歌手艺术字 Logo 不受影响。")
                    }
                    .tint(Theme.accent)
                    .settingsFocusRow("motionCoverDataSaver", highlightedID: highlighted)
                    #endif

                    Toggle(isOn: $settings.motionCoverFallbackBreathingEnabled) {
                        settingsRowLabel("无视频时轻呼吸动效兜底", "无官方动态封面时缓慢缩放静态封面。")
                    }
                    .tint(Theme.accent)
                    #if os(iOS)
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Toggle(isOn: $settings.detailMotionCoversEnabled) {
                            settingsRowLabel("专辑与歌手详情页动态头图", "离开屏幕或进入播放页自动暂停。")
                        }
                        .tint(Theme.accent)
                    }
                    #endif
                }
            }
        }
    }
}

private struct MVPlaybackSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsFocusForm(title: "MV 播放", focusID: focusID) { highlighted in
            Section {
                Toggle(isOn: $settings.mvFeatureEnabled) {
                    settingsRowLabel(
                        "多平台 MV",
                        settings.mvFeatureEnabled ? "播放页显示 MV 入口；关闭立即释放视频资源。" : "开启后可配置清晰度、声音来源与动态背景。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("mvFeatureEnabled", highlightedID: highlighted)

                if settings.mvFeatureEnabled {
                    Picker("点按「MV」默认方式", selection: $settings.mvPresentationStyle) {
                        ForEach(MVPresentationStyle.allCases) { Text($0.displayName).tag($0) }
                    }
                    Toggle("MV 同步进度条与歌词", isOn: $settings.mvSyncWithLyricsAndProgress).tint(Theme.accent)
                    Toggle("切歌自动跟随播放下一首 MV", isOn: $settings.mvAutoFollowNextTrack).tint(Theme.accent)
                    Picker("MV 声音来源", selection: $settings.mvAudioSourceMode) {
                        ForEach(MVAudioSourceMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("MV 默认清晰度", selection: $settings.mvPreferredQuality) {
                        ForEach(MVPreferredQuality.allCases) { Text($0.displayName).tag($0) }
                    }
                    Toggle(isOn: $settings.mvAsDynamicBackgroundEnabled) {
                        settingsRowLabel("MV 作为播放页动态背景", "省电、后台或 Folia 舞台开启时自动暂停。")
                    }
                    .tint(Theme.accent)
                }
            } footer: {
                Text("长按播放页「MV」可切换背景或原声音轨；关闭 MV 后预览与播放页会自动隐藏该按钮。")
            }
        }
    }
}

// MARK: - 2. 设备与车载 Subpages

private struct BluetoothLyricsCalibrationSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    private var resolvedFocusID: String? {
        guard focusID == "bluetoothLyricsOffset" else { return focusID }
        if !settings.bluetoothDeviceLyricsEnabled {
            return "bluetoothDeviceLyricsEnabled"
        }
        if settings.carLyricOffset == nil {
            return "bluetoothLyricsAutoOffset"
        }
        return focusID
    }

    var body: some View {
        SettingsFocusForm(title: "歌词位置与校准", focusID: resolvedFocusID) { highlighted in
            Section {
                Toggle(isOn: $settings.bluetoothDeviceLyricsEnabled) {
                    settingsRowLabel("蓝牙设备显示歌词", "向车载蓝牙发送 AVRCP 实时歌词，关闭立即清残留并刷回歌名。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("bluetoothDeviceLyricsEnabled", highlightedID: highlighted)

                if settings.bluetoothDeviceLyricsEnabled {
                    Picker("蓝牙歌词显示位置", selection: $settings.carBluetoothLyricsMode) {
                        ForEach(CarBluetoothLyricsMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsFocusRow("bluetoothLyricsPosition", highlightedID: highlighted)

                    Toggle("自动预补偿", isOn: Binding(
                        get: { settings.carLyricOffset == nil },
                        set: { settings.carLyricOffset = $0 ? nil : 0.5 }
                    ))
                    .tint(Theme.accent)
                    .settingsFocusRow("bluetoothLyricsAutoOffset", highlightedID: highlighted)

                    if settings.carLyricOffset != nil {
                        settingsSliderRow(
                            "蓝牙歌词提前量",
                            value: Binding(
                                get: { settings.carLyricOffset ?? 0.5 },
                                set: { settings.carLyricOffset = $0 }
                            ),
                            in: -2...5,
                            step: 0.1
                        ) {
                            String(format: "%+.1f 秒", $0)
                        }
                        .settingsFocusRow("bluetoothLyricsOffset", highlightedID: highlighted)
                    }
                }
            } footer: {
                Text("蓝牙歌词独立于 CarPlay、锁屏文字歌词与锁屏封面歌词，互不干扰。")
            }
        }
    }
}

private struct HeadphonesAndVolumeSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared
    @StateObject private var studioPresentation = StudioSettingsPresentation()
    #if os(iOS)
    @AppStorage(HostFeature.shortcuts.key) private var siriShortcuts = true
    #endif

    var body: some View {
        SettingsFocusForm(title: "耳机与音量", focusID: focusID) { highlighted in
            Section("音量控制") {
                Toggle(isOn: $settings.showInAppVolumeControl) {
                    settingsRowLabel("应用内显示音量控制", "在播放页与车载界面显示音量滑块。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("showInAppVolumeControl", highlightedID: highlighted)

                #if os(iOS)
                Toggle(isOn: $settings.preferSystemVolumeHUD) {
                    settingsRowLabel("独立应用内音量增益", "建议关闭以直连物理按键与车机绝对音量。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("preferSystemVolumeHUD", highlightedID: highlighted)

                settingsActionRow(
                    "三层音量诊断",
                    icon: "speaker.wave.2.circle",
                    trailing: bluetooth.outputDeviceName.isEmpty ? "本机扬声器" : bluetooth.outputDeviceName
                ) {
                    studioPresentation.activeSheet = .volumeDiagnostics
                }
                .settingsFocusRow("volumeDiagnostics", highlightedID: highlighted)
                #endif
            }

            Section("耳机与系统联动") {
                Toggle(isOn: $settings.autoResumeOnHeadphonesReconnect) {
                    settingsRowLabel("摘下耳机暂停 · 戴上自动续播", "15 分钟内回连耳机自动续播，不打断通话。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("autoResumeOnHeadphonesReconnect", highlightedID: highlighted)

                #if os(iOS)
                Toggle(isOn: $siriShortcuts) {
                    settingsRowLabel("允许 Siri 与快捷指令控播", "支持语音切歌、跳高潮与打开歌单。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("siriShortcuts", highlightedID: highlighted)
                #endif
            }
        }
        .modifier(StudioSettingsPresenter(presentation: studioPresentation))
    }
}

private struct BluetoothAndDrivingSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared

    var body: some View {
        SettingsFocusForm(title: "蓝牙设备与驾驶模式", focusID: focusID) { highlighted in
            Section("蓝牙设备分类") {
                LabeledContent {
                    Text(bluetooth.isRouteBluetoothOrCar
                         ? "\(bluetooth.activeDeviceKind.shortBadge) · \(bluetooth.outputDeviceName)"
                         : (bluetooth.outputDeviceName.isEmpty ? "本机扬声器" : bluetooth.outputDeviceName))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(bluetooth.isRouteBluetoothOrCar ? .green : .secondary)
                } label: {
                    Label("当前音频输出", systemImage: bluetooth.isRouteBluetoothOrCar ? bluetooth.activeDeviceKind.systemImage : "speaker.wave.2.fill")
                }

                Picker("车载驾驶模式触发", selection: $settings.bluetoothDrivingTriggerMode) {
                    ForEach(BluetoothDrivingTriggerMode.allCases) { Text($0.displayName).tag($0) }
                }
                .settingsFocusRow("bluetoothDrivingTriggerMode", highlightedID: highlighted)

                if !settings.knownBluetoothDevices.isEmpty {
                    ForEach(settings.knownBluetoothDevices, id: \.self) { device in
                        let currentKind = settings.classification(forBluetoothDevice: device, isCarAudioPort: false)
                        HStack(spacing: 8) {
                            Image(systemName: currentKind.systemImage)
                                .foregroundStyle(currentKind == .car ? .green : .secondary)
                            Text(device)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Picker("", selection: Binding(
                                get: { currentKind },
                                set: { settings.setBluetoothDeviceKind($0, for: device) }
                            )) {
                                Text("车载").tag(BluetoothDeviceKind.car)
                                Text("耳机").tag(BluetoothDeviceKind.headphones)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 120)
                        }
                    }
                } else {
                    Text("连上车机或耳机蓝牙后，可在此分别标记为「车载」或「耳机」。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("车载驾驶界面") {
                Toggle(isOn: $settings.drivingModeHideLyrics) {
                    settingsRowLabel("车载模式隐藏全屏歌词", "减少驾驶分心；关闭时顶部保留单行歌词。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("drivingModeHideLyrics", highlightedID: highlighted)

                #if os(iOS)
                Toggle(isOn: $settings.drivingModeKeepAwake) {
                    settingsRowLabel("车载模式保持常亮", "处于车载驾驶界面时不自动息屏。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("drivingModeKeepAwake", highlightedID: highlighted)
                #endif

                Toggle(isOn: $settings.enforceBluetoothCarControl) {
                    settingsRowLabel("车机切歌与歌名保护", "保持长音频通道，确保方向盘切歌与歌名稳定。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("enforceBluetoothCarControl", highlightedID: highlighted)
            }
        }
    }
}

private struct CarInterconnectAndCastSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var castServer = FoliaCastServer.shared
    @StateObject private var studioPresentation = StudioSettingsPresentation()
    @State private var lastRestoreStatus: String?

    var body: some View {
        SettingsFocusForm(title: "车机互联与投屏", focusID: focusID) { highlighted in
            Section {
                Toggle(isOn: $settings.carAutoInterconnectEnabled) {
                    settingsRowLabel("车载蓝牙 / 热点自动互联", "连上车载蓝牙或个人热点时自动开启局域网车机互联。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("carAutoInterconnectEnabled", highlightedID: highlighted)
            } header: {
                Text("车机互联策略")
            }

            Section("无线投屏与状态") {
                settingsActionRow(
                    "无线投屏与车机互联",
                    icon: "tv.and.hifispeaker.fill",
                    trailing: castServer.isRunning
                        ? "运行中 · \(castServer.connectedClientsCount) 连接"
                        : "未开启",
                    trailingTint: castServer.isRunning ? .green : .secondary
                ) {
                    studioPresentation.activeSheet = .foliaCast
                }
                .settingsFocusRow("foliaCast", highlightedID: highlighted)

                if castServer.isRunning, let url = castServer.castURLString {
                    LabeledContent("当前连接地址") {
                        Text(url)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    #if os(iOS)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    #endif
                    let summary = player.refreshCarBluetoothNowPlaying(userInitiated: true)
                    lastRestoreStatus = summary
                    ToastCenter.shared.show(summary)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label("立即恢复锁屏与车机显示", systemImage: "arrow.triangle.2.circlepath")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("手动修复")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Theme.accent)
                        }
                        if let lastRestoreStatus {
                            Text(lastRestoreStatus)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(settings.lowPowerMode ? .orange : .green)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .settingsFocusRow("restoreCarNowPlaying", highlightedID: highlighted)
            }
        }
        .modifier(StudioSettingsPresenter(presentation: studioPresentation))
    }
}

#if os(iOS)
private struct CarPlaySubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsFocusForm(title: "CarPlay", focusID: focusID) { highlighted in
            Section {
                Toggle(isOn: $settings.carPlayNowPlayingLyricsEnabled) {
                    settingsRowLabel("CarPlay 实时歌词与「词」按钮", "在 CarPlay 播放页同步显示歌词并添加词页入口。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("carPlayLyrics", highlightedID: highlighted)

                Toggle(isOn: $settings.carPlayDynamicLyricsPromptEnabled) {
                    settingsRowLabel("连 CarPlay 时提醒手机开动态歌词", "连接 CarPlay 后在手机端给出快捷提示。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("carPlayPrompt", highlightedID: highlighted)
            } footer: {
                Text("CarPlay 歌词开关与蓝牙歌词、锁屏歌词相互独立。")
            }
        }
    }
}

private struct LockScreenAndIslandSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    private var resolvedFocusID: String? {
        guard focusID == "lockScreenLyricsOffset" else { return focusID }
        if !settings.lockScreenLyricsEnabled {
            return "lockScreenLyrics"
        }
        if settings.lockScreenLyricOffset == nil {
            return "lockScreenLyricsAutoOffset"
        }
        return focusID
    }

    var body: some View {
        SettingsFocusForm(title: "锁屏与灵动岛", focusID: resolvedFocusID) { highlighted in
            Section("锁屏播控与封面") {
                Picker("锁屏播控栏左侧按钮", selection: $settings.lockScreenLeftActionStyle) {
                    ForEach(LockScreenLeftActionStyle.allCases) { Text($0.displayName).tag($0) }
                }
                .settingsFocusRow("lockScreenLeftActionStyle", highlightedID: highlighted)

                Toggle(isOn: $settings.lockScreenFullScreenArtworkEnabled) {
                    settingsRowLabel(
                        "锁屏全屏封面（iOS 26+）",
                        settings.lockScreenFullScreenArtworkEnabled
                            ? "推送高清 3:4 全屏封面，搭配动态封面时同步推送视频。"
                            : "开启后可配置人脸智能构图。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("lockScreenFullScreenArtwork", highlightedID: highlighted)

                if settings.lockScreenFullScreenArtworkEnabled {
                    if settings.lowPowerMode {
                        HStack {
                            Text("省电模式已暂停锁屏全屏封面")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("关闭省电") { settings.lowPowerMode = false }
                                .font(Theme.Typography.caption.weight(.semibold))
                                .buttonStyle(.borderless)
                        }
                    }
                    Toggle(isOn: $settings.lockScreenFaceFramingEnabled) {
                        settingsRowLabel("人脸 / 主体智能构图", "裁成竖版锁屏封面时优先保留主体。")
                    }
                    .tint(Theme.accent)
                }
            }

            Section("锁屏歌词与实时活动") {
                Toggle(isOn: $settings.lockScreenLyricsEnabled) {
                    settingsRowLabel(
                        "锁屏与灵动岛文字歌词",
                        settings.lockScreenLyricsEnabled
                            ? "仅在文字栏滚动歌词，不改封面图标。"
                            : "开启后可独立调整显示位置与同步偏移。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("lockScreenLyrics", highlightedID: highlighted)

                if settings.lockScreenLyricsEnabled {
                    Picker("锁屏歌词位置", selection: $settings.lockScreenLyricsMode) {
                        ForEach(CarBluetoothLyricsMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    Toggle("自动微调提前 (+0.18s)", isOn: Binding(
                        get: { settings.lockScreenLyricOffset == nil },
                        set: { settings.lockScreenLyricOffset = $0 ? nil : 0.18 }
                    ))
                    .tint(Theme.accent)
                    .settingsFocusRow("lockScreenLyricsAutoOffset", highlightedID: highlighted)
                    if settings.lockScreenLyricOffset != nil {
                        settingsSliderRow(
                            "锁屏歌词偏移",
                            value: Binding(
                                get: { settings.lockScreenLyricOffset ?? 0.18 },
                                set: { settings.lockScreenLyricOffset = $0 }
                            ),
                            in: -2.0...3.0,
                            step: 0.1
                        ) {
                            abs($0) < 0.05 ? "0.0 秒" : String(format: "%+.1f 秒", $0)
                        }
                        .settingsFocusRow("lockScreenLyricsOffset", highlightedID: highlighted)
                    }
                }

                Toggle(isOn: $settings.lockScreenCoverLyricsEnabled) {
                    settingsRowLabel("锁屏封面三行歌词", "与 iOS 26+ 锁屏全屏封面互斥，默认关闭更省电。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("lockScreenCoverLyrics", highlightedID: highlighted)

                Toggle(isOn: $settings.lockScreenLiveActivityControlsEnabled) {
                    settingsRowLabel("锁屏额外底部实时活动卡片", "默认关闭，保持灵动岛简洁且无锁屏底部黑条。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("lockScreenLiveActivityControls", highlightedID: highlighted)
            }
        }
    }
}
#endif

// MARK: - 3. 账号与音乐库 Subpages

private struct HomeAndLibraryDisplaySubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @AppStorage(HostFeature.podcastLibrary.key) private var podcasts = true
    @AppStorage(HostFeature.podcastQueue.key) private var podcastQueue = false
    @StateObject private var studioPresentation = StudioSettingsPresentation()

    var body: some View {
        let hiddenCount = settings.hiddenLibraryPlaylistIDs.count + settings.hiddenLibraryPodcastIDs.count
        SettingsFocusForm(title: "首页与音乐库显示", focusID: focusID) { highlighted in
            Section("首页推荐") {
                Toggle("隐藏首页推荐歌单与电台", isOn: $settings.hideHomePlaylistsAndRadios)
                    .tint(Theme.accent)
                    .settingsFocusRow("hideHomePlaylists", highlightedID: highlighted)
                Toggle("音乐库显示「最近播放」栏", isOn: $settings.showRecentCollectionsSection)
                    .tint(Theme.accent)
                    .settingsFocusRow("showRecentCollections", highlightedID: highlighted)
                Toggle("专属精选推荐小方块模式", isOn: $settings.compactFeaturedCards)
                    .tint(Theme.accent)
                    .settingsFocusRow("compactFeaturedCards", highlightedID: highlighted)
                if !settings.featuredCardOrder.isEmpty {
                    Button("恢复专属精选推荐默认排序") {
                        settings.resetFeaturedCardOrder()
                        ToastCenter.shared.show("已恢复专属精选推荐默认排序")
                    }
                }
            }

            Section("歌单与播客显示") {
                settingsActionRow(
                    "管理歌单与分区显示",
                    icon: "eye",
                    trailing: hiddenCount > 0 ? "已隐藏 \(hiddenCount) 项" : ""
                ) {
                    studioPresentation.activeSheet = .libraryVisibility
                }
                .settingsFocusRow("libraryVisibility", highlightedID: highlighted)

                if hiddenCount > 0 {
                    Button("恢复被隐藏的歌单与播客（\(hiddenCount) 项）") {
                        settings.restoreAllHiddenLibraryItems()
                        ToastCenter.shared.show("已恢复全部 \(hiddenCount) 项隐藏内容")
                    }
                }

                Toggle(isOn: $podcastQueue) {
                    settingsRowLabel("长按网易云播客节目加入待播", "在播客详情页长按单期即可插队下一首。")
                }
                .tint(Theme.accent)
                .disabled(!podcasts)
                .settingsFocusRow("podcastQueue", highlightedID: highlighted)
            }
        }
        .modifier(StudioSettingsPresenter(presentation: studioPresentation))
    }
}

private struct LocalMusicAndPlaylistsSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var localAudio = LocalAudioLibraryStore.shared
    @ObservedObject private var localPlaylists = LocalPlaylistStore.shared
    @AppStorage(HostFeature.cueImport.key) private var cueImport = false
    @AppStorage(HostFeature.playlistFiles.key) private var playlistFiles = false
    @StateObject private var studioPresentation = StudioSettingsPresentation()

    var body: some View {
        let cueBinding = Binding<Bool>(
            get: { cueImport },
            set: { SettingsFeatureActions.setCueImport($0, settings: settings) }
        )
        let m3uBinding = Binding<Bool>(
            get: { playlistFiles },
            set: { SettingsFeatureActions.setM3UPlaylistFiles($0, settings: settings) }
        )

        SettingsFocusForm(title: "本地音乐与自建歌单", focusID: focusID) { highlighted in
            Section("本地音乐") {
                Toggle(isOn: $settings.localAudioLibraryEnabled) {
                    settingsRowLabel(
                        "本地音乐库",
                        settings.localAudioLibraryEnabled ? "读取本机音频、内嵌封面与同名歌词。" : "开启后可管理扫描目录并导入 CUE 分轨。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("localAudioLibrary", highlightedID: highlighted)

                if settings.localAudioLibraryEnabled {
                    settingsActionRow("管理本地音乐与扫描目录", icon: "music.note.house.fill", trailing: "\(localAudio.items.count) 首") {
                        studioPresentation.activeSheet = .localAudio
                    }
                }

                Toggle(isOn: cueBinding) {
                    settingsRowLabel("CUE 单文件无损分轨导入", "开启时自动启用本地音乐库，保留原文件。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("cueImport", highlightedID: highlighted)
            }

            Section("离线自建歌单") {
                Toggle(isOn: $settings.localPlaylistsEnabled) {
                    settingsRowLabel(
                        "离线自建歌单",
                        settings.localPlaylistsEnabled ? "免账号把在线与已下载歌曲混排进同一张歌单。" : "开启后可管理自建歌单并导入导出 M3U。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("localPlaylists", highlightedID: highlighted)

                if settings.localPlaylistsEnabled {
                    settingsActionRow("管理离线自建歌单", icon: "folder.badge.plus", trailing: "\(localPlaylists.playlists.count) 个") {
                        studioPresentation.activeSheet = .localPlaylists
                    }
                }

                Toggle(isOn: m3uBinding) {
                    settingsRowLabel("M3U / M3U8 本地歌单导入导出", "开启时自动启用本地音乐库与自建歌单。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("m3uImport", highlightedID: highlighted)
            }
        }
        .modifier(StudioSettingsPresenter(presentation: studioPresentation))
    }
}

private struct LikesAndMergedCollectionSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsFocusForm(title: "喜欢与融合收藏", focusID: focusID) { highlighted in
            Section("喜欢与红心") {
                Toggle(isOn: $settings.directLikeToTrackPlatform) {
                    settingsRowLabel("点喜欢默认收藏到歌曲所属平台", "长按红心可任选目标歌单。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("directLikeToTrackPlatform", highlightedID: highlighted)

                Toggle(isOn: $settings.syncLikeToAllSignedInPlatforms) {
                    settingsRowLabel("点喜欢同步收藏到所有已登录平台", "同时尝试在其他已登录平台红心。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("syncLikeToAllSignedInPlatforms", highlightedID: highlighted)
            }

            MergedCollectionSettingsSections(includeChorusSection: false)
                .settingsFocusRow("mergedCollection", highlightedID: highlighted)
        }
    }
}

private struct CrossPlatformRoamingSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var roaming = AggregateRoamingService.shared
    @StateObject private var studioPresentation = StudioSettingsPresentation()

    var body: some View {
        SettingsFocusForm(title: "跨平台漫游", focusID: focusID) { highlighted in
            Section {
                Toggle(isOn: $settings.aggregateRoamingEnabled) {
                    settingsRowLabel(
                        "跨平台聚合漫游",
                        settings.aggregateRoamingEnabled ? roaming.activeSourcesSummary : "开启后可配置参与漫游的平台与模式（含汽水）。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("aggregateRoaming", highlightedID: highlighted)

                if settings.aggregateRoamingEnabled {
                    settingsActionRow("配置漫游平台与模式", icon: "dot.radiowaves.left.and.right", trailing: roaming.activeSourcesSummary) {
                        studioPresentation.activeSheet = .roamingConfig
                    }
                    .settingsFocusRow("roamingConfig", highlightedID: highlighted)
                }
            } footer: {
                Text("合并已登录平台的私人 FM、日推、汽水喜好与猜你喜欢，去重后按权重随机播放。")
            }
        }
        .modifier(StudioSettingsPresenter(presentation: studioPresentation))
    }
}

private struct SyncAndBackupSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var cloudSync = PlatformCloudSyncManager.shared
    @ObservedObject private var qishuiTaste = QishuiPlayedMediaStore.shared

    var body: some View {
        SettingsFocusForm(title: "同步与备份", focusID: focusID) { highlighted in
            Section("平台云端听歌同步") {
                Toggle(isOn: $settings.platformCloudSyncEnabled) {
                    settingsRowLabel("平台听歌时长与喜好自动双向同步", "自动与网易云、汽水等同步听歌记录，已记汽水口味 \(qishuiTaste.items.count) 首。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("platformCloudSync", highlightedID: highlighted)

                Button {
                    Task {
                        let summary = await cloudSync.syncAllBidirectional(forcePull: true)
                        ToastCenter.shared.show(summary)
                    }
                } label: {
                    HStack {
                        Label(cloudSync.isBidirectionalSyncing ? "正在双向同步…" : "立即双向同步听歌时长与喜好", systemImage: "arrow.triangle.2.circlepath.circle")
                            .foregroundStyle(.primary)
                        Spacer()
                        if cloudSync.isBidirectionalSyncing {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("已记 \(qishuiTaste.items.count) 首")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(cloudSync.isBidirectionalSyncing)
                .settingsFocusRow("syncBidirectionalNow", highlightedID: highlighted)

                Toggle(isOn: $settings.listeningStatsEnabled) {
                    settingsRowLabel("本机听歌时长统计", "记录每日听歌时长与常听排行；关闭更省电。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("listeningStatsEnabled", highlightedID: highlighted)
            }

            Section("本地同步与备份") {
                SyncSettingsLink()
                    .settingsFocusRow("localSync", highlightedID: highlighted)
            }
        }
    }
}

// MARK: - 4. 播放与音质 Subpages

private struct AutoMixParametersSubpage: View {
    let focusID: String?
    @ObservedObject private var autoMixPrefs = AutoMixPreferences.shared

    var body: some View {
        SettingsFocusForm(title: "混音参数", focusID: focusID) { highlighted in
            Section("混音方式") {
                Picker("混音方式", selection: $autoMixPrefs.mode) {
                    ForEach(AutoMixMode.allCases) { Text($0.title).tag($0) }
                }
                .settingsFocusRow("autoMixMode", highlightedID: highlighted)

                if autoMixPrefs.mode == .smart {
                    Picker("过渡长度", selection: $autoMixPrefs.transitionBars) {
                        ForEach(AutoMixTransitionBars.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("提前结束", selection: $autoMixPrefs.tailCutBars) {
                        ForEach(AutoMixTailCutBars.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle(isOn: $autoMixPrefs.tempoMatchingEnabled) {
                        settingsRowLabel("速度匹配", "过渡期间微调速度对齐节拍。")
                    }
                    .tint(Theme.accent)
                    if autoMixPrefs.tempoMatchingEnabled {
                        settingsSliderRow(
                            "最大速度调整",
                            value: $autoMixPrefs.maximumTempoAdjustmentPercent,
                            in: AutoMixPreferences.maximumTempoAdjustmentPercentRange,
                            step: 0.5
                        ) {
                            $0.formatted(.number.precision(.fractionLength(0...1))) + "%"
                        }
                    }
                    Toggle("跳过安静的开头", isOn: $autoMixPrefs.skipsQuietOpening).tint(Theme.accent)
                    Toggle(isOn: $autoMixPrefs.analyzesStreamingTracks) {
                        settingsRowLabel("分析在线歌曲", "关闭后只分析已缓存或已下载歌曲以节省流量。")
                    }
                    .tint(Theme.accent)
                    settingsSliderRow(
                        "最低分析置信度",
                        value: $autoMixPrefs.minimumAnalysisConfidence,
                        in: AutoMixPreferences.minimumAnalysisConfidenceRange,
                        step: 0.02
                    ) {
                        $0.formatted(.percent.precision(.fractionLength(0)))
                    }
                    Picker("分析失败时", selection: $autoMixPrefs.fallbackBehavior) {
                        ForEach(AutoMixFallbackBehavior.allCases) { Text($0.title).tag($0) }
                    }
                } else {
                    settingsSliderRow(
                        "交叉淡化时长",
                        value: $autoMixPrefs.fixedDuration,
                        in: AutoMixPreferences.fixedDurationRange,
                        step: 1
                    ) {
                        "\(Int($0)) 秒"
                    }
                }
            }

            Section("曲线与预加载") {
                Picker("淡化曲线", selection: $autoMixPrefs.fadeCurve) {
                    ForEach(AutoMixFadeCurve.allCases) { Text($0.title).tag($0) }
                }
                settingsSliderRow(
                    "提前准备",
                    value: $autoMixPrefs.preloadLeadTime,
                    in: AutoMixPreferences.preloadLeadTimeRange,
                    step: 10
                ) {
                    "结束前 \(Int($0)) 秒"
                }
                Button("恢复 AutoMix 默认参数") { autoMixPrefs.reset() }
            }
        }
    }
}

private struct ChorusPreviewSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        let scopeBinding = Binding<ChorusPreviewScope>(
            get: { ChorusPreviewScope(rawValue: settings.chorusPreviewScopeRaw) ?? .all },
            set: { settings.chorusPreviewScopeRaw = $0.rawValue }
        )
        let durationBinding = Binding<Double>(
            get: { Double(settings.chorusPreviewDurationSeconds) },
            set: { settings.chorusPreviewDurationSeconds = Int($0.rounded()) }
        )

        SettingsFocusForm(title: "高潮速听连播", focusID: focusID) { highlighted in
            Section {
                Toggle(isOn: $settings.chorusPreviewModeEnabled) {
                    settingsRowLabel(
                        "高潮速听连播",
                        settings.chorusPreviewModeEnabled
                            ? "切歌直达高潮段，播满 \(settings.chorusPreviewDurationSeconds) 秒自动切下一首。"
                            : "开启后可配置生效范围与高潮连播时长。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("chorusPreview", highlightedID: highlighted)

                if settings.chorusPreviewModeEnabled {
                    Picker("高潮速听范围", selection: scopeBinding) {
                        ForEach(ChorusPreviewScope.allCases) { Text($0.title).tag($0) }
                    }
                    .settingsFocusRow("chorusScope", highlightedID: highlighted)

                    settingsSliderRow("高潮播放时长", value: durationBinding, in: 10...180, step: 5) {
                        "\(Int($0)) 秒"
                    }
                    .settingsFocusRow("chorusDuration", highlightedID: highlighted)
                }
            } footer: {
                Text("长按播放页「🔥 火苗」可随时切换连播时长或本首听完整版。")
            }
        }
    }
}

private struct QualityDisplaySubpage: View {
    let focusID: String?
    @AppStorage(PlaybackEnhancements.quickQuality) private var quickQuality = false
    @AppStorage(PlaybackEnhancements.sizeLabels) private var sizeLabels = false

    var body: some View {
        SettingsFocusForm(title: "音质显示选项", focusID: focusID) { highlighted in
            Section {
                Toggle(isOn: $quickQuality) {
                    settingsRowLabel("音质快捷浮层", "点播放页音质标记直接切换音质。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("quickQuality", highlightedID: highlighted)

                Toggle(isOn: $sizeLabels) {
                    settingsRowLabel("显示音质文件大小", "在音源优选里标注每档音质实测或估算体积。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("sizeLabels", highlightedID: highlighted)
            }
        }
    }
}

private struct BackgroundPlaybackSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsFocusForm(title: "后台播放策略", focusID: focusID) { highlighted in
            Section {
                #if os(iOS)
                Toggle(isOn: $settings.mixWithOtherApps) {
                    settingsRowLabel("与其他应用智能切换播放", "发语音、接电话或播短视频时自动暂停让出，结束后自动恢复播放。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("mixWithOtherApps", highlightedID: highlighted)
                #endif

                Toggle(isOn: $settings.autoSkipUnplayableInBackground) {
                    settingsRowLabel("后台播放出错自动切下一首", "锁屏遇到异常歌曲时自动换源或跳过。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("autoSkipUnplayable", highlightedID: highlighted)

                Toggle(isOn: $settings.backgroundTransitionKeepAlive) {
                    settingsRowLabel("后台切歌防系统挂起", "切歌解析期间维持音频会话活跃。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("backgroundTransitionKeepAlive", highlightedID: highlighted)
            }
        }
    }
}

// MARK: - 5. 歌词与舞台 / 存储与系统 Subpages

private struct FoliaStageAndBackgroundSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsFocusForm(title: "舞台与背景", focusID: focusID) { highlighted in
            Section("Folia 动态歌词舞台") {
                Toggle(isOn: $settings.foliaKineticLyricsEnabled) {
                    settingsRowLabel(
                        "Folia 动态歌词舞台",
                        settings.foliaKineticLyricsEnabled
                            ? "19 套沉浸舞台与 6 套背景，关闭可释放图形资源。"
                            : "开启后可选择默认舞台、背景与全屏自动隐藏时长。"
                    )
                }
                .tint(Theme.accent)
                .settingsFocusRow("foliaStageToggle", highlightedID: highlighted)

                if settings.foliaKineticLyricsEnabled {
                    Picker("默认舞台", selection: $settings.foliaStageModeRaw) {
                        ForEach(FoliaStageMode.allCases) { mode in
                            Text("\(mode.badgeNumber) · \(mode.displayName)").tag(mode.rawValue)
                        }
                    }
                    .settingsFocusRow("foliaStageMode", highlightedID: highlighted)

                    Picker("默认背景", selection: $settings.foliaBackgroundModeRaw) {
                        ForEach(FoliaBackgroundMode.allCases) { bg in
                            Text(bg.displayName).tag(bg.rawValue)
                        }
                    }
                    .settingsFocusRow("foliaBackgroundMode", highlightedID: highlighted)

                    Picker("全屏自动隐藏", selection: $settings.foliaImmersiveAutoHideSeconds) {
                        ForEach(SettingsManager.foliaImmersiveAutoHideOptions, id: \.self) { sec in
                            Text(sec == 15 ? "\(sec) 秒（默认）" : "\(sec) 秒").tag(sec)
                        }
                    }
                    .settingsFocusRow("foliaAutoHide", highlightedID: highlighted)
                }
            }

            #if os(macOS)
            Section("桌面歌词") {
                Toggle("桌面歌词", isOn: $settings.showDesktopLyrics).tint(Theme.accent)
                if settings.showDesktopLyrics {
                    Toggle("桌面歌词水平居中", isOn: $settings.desktopLyricsCentered).tint(Theme.accent)
                }
            }
            #endif
        }
    }
}

private struct LyricsFontAndShareCardSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @StateObject private var fileImporter = FilePicker()

    var body: some View {
        SettingsFocusForm(title: "歌词字体与分享卡", focusID: focusID) { highlighted in
            Section("歌词自定义字体") {
                LyricFontSettingsRows()
                    .settingsFocusRow("lyricFont", highlightedID: highlighted)
            }

            Section("歌词分享卡") {
                TextField("分享卡自定义署名（默认 7obu，留空隐藏）", text: $settings.lyricShareCustomSignature)
                    .settingsFocusRow("lyricShareSignature", highlightedID: highlighted)
                LabeledContent("作者固定标识") {
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.callout.weight(.semibold).monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .filePickerHost(fileImporter)
    }
}

private struct DownloadPreferencesSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @AppStorage(PlaybackEnhancements.downloadLyrics) private var downloadLyrics = false
    @AppStorage(DownloadControlKeys.collectionDownload) private var collectionDownload = true
    @AppStorage(DownloadControlKeys.batchManagement) private var batchManagement = true

    var body: some View {
        SettingsFocusForm(title: "下载偏好", focusID: focusID) { highlighted in
            Section("格式与元数据") {
                Toggle(isOn: $settings.unifiedMP3Download) {
                    settingsRowLabel("统一 MP3 格式下载", "优先 320k/128k MP3，体积小且车机兼容性好。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("unifiedMP3Download", highlightedID: highlighted)

                Toggle(isOn: $settings.embedAudioMetadataOnDownload) {
                    settingsRowLabel("下载自动写入标签与封面", "自动嵌入歌名、歌手、专辑与高清封面。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("embedAudioMetadata", highlightedID: highlighted)

                Toggle(isOn: $downloadLyrics) {
                    settingsRowLabel("下载歌曲时同步保存 .lrc 歌词", "自动优先逐字/带翻译歌词，存在歌曲同目录。")
                }
                .tint(Theme.accent)
                .settingsFocusRow("downloadLyrics", highlightedID: highlighted)
            }

            Section("批量操作") {
                Toggle("歌单与专辑批量 / 多选下载", isOn: $collectionDownload)
                    .tint(Theme.accent)
                    .settingsFocusRow("collectionDownload", highlightedID: highlighted)
                Toggle("下载任务批量管理", isOn: $batchManagement)
                    .tint(Theme.accent)
                    .settingsFocusRow("batchManagement", highlightedID: highlighted)
            }
        }
    }
}

private struct RuntimeModeAndExtensionsSubpage: View {
    let focusID: String?
    @EnvironmentObject private var settings: SettingsManager
    @State private var showVanillaConfirm = false
    @State private var showResetExtensionsConfirm = false
    @State private var defaultsRevision = 0

    var body: some View {
        let _ = defaultsRevision
        let enabledOptIn = FeatureControlsPage.countEnabledOptIn()
        SettingsFocusForm(title: "运行模式与扩展", focusID: focusID) { highlighted in
            Section {
                Button(role: .destructive) {
                    showVanillaConfirm = true
                } label: {
                    HStack {
                        settingsRowLabel("切换为纯净原版模式", "隐藏全部增强设置与界面；连点「关于 › 版本」3 次可恢复。")
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .settingsFocusRow("pureVanillaMode", highlightedID: highlighted)
            } header: {
                Text("运行模式")
            }

            Section {
                LabeledContent("已开启的新增扩展", value: "\(enabledOptIn) 项")
                    .monospacedDigit()
                    .settingsFocusRow("optInExtensionCount", highlightedID: highlighted)

                Button(role: .destructive) {
                    showResetExtensionsConfirm = true
                } label: {
                    Label("关闭全部新增扩展", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .disabled(enabledOptIn == 0)
                .accessibilityIdentifier("resetOptInExtensions")
                .settingsFocusRow("resetOptInExtensions", highlightedID: highlighted)
            } header: {
                Text("新增扩展")
            } footer: {
                Text("仅关闭新增扩展开关，不会删除账号、插件、歌单、下载或核心偏好。")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            defaultsRevision &+= 1
        }
        .confirmationDialog("确定切换为纯净原版模式？", isPresented: $showVanillaConfirm, titleVisibility: .visible) {
            Button("确认切换至纯净原版模式", role: .destructive) {
                settings.enterPureVanillaMode()
                ToastCenter.shared.show("🍃 已切换至纯净原版模式（连点「关于 › 版本」3 次可随时恢复增强版）")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将隐藏所有增强版界面与设置，实时音效切回原声直通。账号、歌单与本地配置不会丢失，连点「关于 › 版本」3 次随时恢复。")
        }
        .confirmationDialog("恢复清爽默认？", isPresented: $showResetExtensionsConfirm, titleVisibility: .visible) {
            Button("关闭全部新增扩展", role: .destructive) {
                FeatureControlsPage.resetAllOptInExtensions()
                defaultsRevision &+= 1
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只会关闭所有新增扩展开关，不会删你的账号、插件、歌单、下载或核心偏好。")
        }
    }
}
