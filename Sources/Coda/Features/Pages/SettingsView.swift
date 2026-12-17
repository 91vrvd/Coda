import SwiftUI

/// A second-level settings page. Pushed as `Destination.settings(_:)` on every
/// platform: the main column's stack on Mac and iPad, the sheet's own on iPhone.
enum SettingsPage: Hashable {
    /// Theme, bottom bar, display & general interaction.
    case general
    /// Lyrics appearance, Folia 19-mode stage, duet layout, custom font & share card.
    case lyricsAndStage
    case playerActionBar
    case mergedAndChorus
    case audioStudio
    case playbackConvenience
    case powerDiagnostics
    #if os(macOS)
    case shortcuts
    #endif
    case autoMix
    case customSources
    case plugins
    case pluginDetail(String)
    case pluginIndexes
    case storage
    case sync
    case runLog
    case sponsor
    case about
    case licenses
}

/// The settings root:
/// - In **Pure Vanilla Mode** (`enhancedFeaturesEnabled == false`): renders clean stock Coda
///   sections with zero enhanced clutter (tapping Version 3 times in About unlocks Enhanced Mode).
/// - In **Enhanced Studio Mode** (`enhancedFeaturesEnabled == true`): organized into 5 clean,
///   consistently styled sections with plain-Chinese explanations and full per-feature toggles.
struct SettingsView: View {
    @StateObject private var accountsPresentation = MusicAccountsPresentation()
    @StateObject private var studioPresentation = StudioSettingsPresentation()
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var stemModels = StemModelManager.shared
    @ObservedObject private var mergedStore = MergedCollectionStore.shared
    @ObservedObject private var localPlaylists = LocalPlaylistStore.shared
    #if os(iOS)
    /// Edit mode for the Form, read by the account cards.
    @State private var editMode: EditMode = .inactive
    #endif

    var body: some View {
        // The login sheet hangs off this plain container, not the Form: a sheet on
        // the Form is rebuilt when iOS snapshots the app on the way to the
        // background, which reset a QR login the user was scanning elsewhere.
        VStack(spacing: 0) {
            settingsForm
                .accessibilityIdentifier("settingsForm")
        }
        .toolbar {
            if settings.enhancedFeaturesEnabled {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        StudioQuickHubController.shared.open()
                    } label: {
                        Image(systemName: "puzzlepiece.extension.fill")
                    }
                    .accessibilityLabel("快捷插件面板")
                }
                #else
                ToolbarItem(placement: .navigation) {
                    Button {
                        StudioQuickHubController.shared.open()
                    } label: {
                        Label("快捷插件面板", systemImage: "puzzlepiece.extension.fill")
                    }
                    .help("打开快捷插件与极简交互控制面板")
                }
                #endif
            }
        }
        .modifier(MusicAccountsPresenter(presentation: accountsPresentation))
        .modifier(StudioSettingsPresenter(presentation: studioPresentation))
    }

    private var settingsForm: some View {
        SettingsPageForm {
            if settings.enhancedFeaturesEnabled {
                enhancedRootSections
            } else {
                vanillaRootSections
            }
        }
        #if os(iOS)
        .environment(\.editMode, $editMode)
        #endif
        // Leaving settings ends any reordering.
        .onDisappear { SettingsReordering.shared.target = nil }
    }

    // MARK: - Pure Vanilla Mode Root (Stock Clean Coda)

    @ViewBuilder
    private var vanillaRootSections: some View {
        MusicAccountsSection(presentation: accountsPresentation)

        Section {
            #if os(macOS)
            SettingsPageLink(page: .general, title: "外观与通用", systemImage: "paintbrush")
            SettingsPageLink(page: .shortcuts, title: "快捷键", systemImage: "keyboard")
            #else
            SettingsPageLink(page: .general, title: "通用", systemImage: "gearshape")
            #endif
            AutoMixSettingsLink()
        }

        Section {
            SettingsPageLink(page: .customSources, title: "自定义源管理", systemImage: "waveform.badge.plus")
            PluginsSettingsLink()
        }

        Section {
            SettingsPageLink(page: .storage, title: "存储空间", systemImage: "internaldrive")
            SyncSettingsLink()
        }

        Section {
            SettingsPageLink(page: .runLog, title: "运行日志", systemImage: "list.bullet.rectangle")
            SettingsPageLink(page: .sponsor, title: "赞助支持与专属定制", systemImage: "heart.circle.fill") {
                Text("爱发电")
            }
            SettingsPageLink(page: .about, title: "关于", systemImage: "info.circle")
        }
    }

    // MARK: - Enhanced Studio Mode Root (5 Clean Logical Groups)

    @ViewBuilder
    private var enhancedRootSections: some View {
        // 1. 账号与云同步
        MusicAccountsSection(presentation: accountsPresentation)

        Section("外观、歌词与交互") {
            #if os(macOS)
            SettingsPageLink(page: .general, title: "外观、布局与交互", systemImage: "paintbrush")
            #else
            SettingsPageLink(page: .general, title: "通用、底栏与显示", systemImage: "paintbrush")
            #endif
            SettingsPageLink(page: .lyricsAndStage, title: "歌词舞台、字体与分享", systemImage: "sparkles.tv") {
                Text(settings.foliaKineticLyricsEnabled ? "Folia 已开" : "经典歌词")
            }
            SettingsPageLink(page: .playerActionBar, title: "播放页功能栏自定义", systemImage: "square.grid.2x2") {
                Text("已选 \(settings.playerActionBarItems.count) 项")
            }
            #if os(macOS)
            SettingsPageLink(page: .shortcuts, title: "快捷键", systemImage: "keyboard")
            #endif
        }

        Section("播放、音效与歌单") {
            AutoMixSettingsLink()
            SettingsPageLink(page: .audioStudio, title: "专业音效、AI 分轨与 K 歌", systemImage: "slider.vertical.3") {
                Text(settings.lowPowerMode ? "省电暂挂" : (studio.fxEnabled ? "已开启" : (stemModels.aiStemsEnabled ? "AI 分轨就绪" : "原声直通")))
            }
            SettingsPageLink(page: .mergedAndChorus, title: "本地歌单、融合与聚合漫游", systemImage: "music.note.list") {
                Text(playlistAndChorusSummary)
            }
        }

        Section("车载、耳机与锁屏") {
            SettingsPageLink(page: .playbackConvenience, title: "蓝牙分级、CarPlay 与锁屏", systemImage: "car.fill") {
                Text(settings.lowPowerMode ? "省电模式" : settings.bluetoothDrivingTriggerMode.shortTitle)
            }
        }

        Section("音源、存储与系统") {
            SettingsPageLink(page: .customSources, title: "自定义源与原平台优先", systemImage: "waveform.badge.plus") {
                if settings.preferOriginPlatformSource {
                    Text("原平台优先")
                }
            }
            PluginsSettingsLink()
            #if os(macOS)
            Button {
                StudioQuickHubController.shared.open()
            } label: {
                HStack {
                    Label("快捷插件与极简控制面板", systemImage: "puzzlepiece.extension.fill")
                    Spacer()
                    Text("打开")
                        .foregroundStyle(.secondary)
                }
            }
            .pageFormNavigationRow()
            #endif
            SettingsPageLink(page: .storage, title: "存储、下载与预缓存", systemImage: "internaldrive")
            SyncSettingsLink()
            SettingsPageLink(page: .powerDiagnostics, title: "性能省电与纯净原版", systemImage: "leaf") {
                Text(settings.lowPowerMode ? "轻量省电" : "增强版")
            }
            SettingsPageLink(page: .runLog, title: "运行日志", systemImage: "list.bullet.rectangle")
            SettingsPageLink(page: .sponsor, title: "赞助支持与专属定制", systemImage: "heart.circle.fill") {
                Text("爱发电")
            }
            SettingsPageLink(page: .about, title: "关于", systemImage: "info.circle")
        }
    }

    private var playlistAndChorusSummary: String {
        if settings.chorusPreviewModeEnabled {
            return "高潮连播 \(settings.chorusPreviewDurationSeconds)s"
        }
        if !localPlaylists.playlists.isEmpty {
            return "本地 \(localPlaylists.playlists.count) 个"
        }
        if settings.mergedCollectionEnabled && !mergedStore.tracks.isEmpty {
            return "融合 \(mergedStore.tracks.count) 首"
        }
        return "已配置"
    }
}

/// The page behind `Destination.settings(_:)`.
struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .general: GeneralSettingsPage()
        case .lyricsAndStage: LyricsAndStageSettingsPage()
        case .playerActionBar: PlayerActionBarSettingsPage()
        case .mergedAndChorus: MergedCollectionAndChorusSettingsPage()
        case .audioStudio: AudioStudioSettingsPage()
        case .playbackConvenience: PlaybackConvenienceSettingsPage()
        case .powerDiagnostics: PowerDiagnosticsSettingsPage()
        #if os(macOS)
        case .shortcuts: ShortcutSettingsView()
        #endif
        case .autoMix: AutoMixSettingsPage()
        case .customSources: CustomSourcesSettingsPage()
        case .plugins: PluginsView()
        case .pluginDetail(let id): PluginDetailView(pluginID: id, flow: PluginInstallFlow.shared)
        case .pluginIndexes: PluginIndexesView(flow: PluginInstallFlow.shared)
        case .storage: StorageSettingsPage()
        case .sync: SyncSettingsPage()
        case .runLog: RunLogView()
        case .sponsor: SponsorSupportView()
        case .about: AboutSettingsPage()
        case .licenses: OpenSourceLicensesView()
        }
    }
}

// MARK: - Root rows

/// A root row that opens a settings page, with an optional state on the trailing side.
struct SettingsPageLink<Status: View>: View {
    let page: SettingsPage
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder var status: Status
    #if os(macOS)
    @Environment(\.openDestination) private var openDestination
    #endif

    var body: some View {
        #if os(macOS)
        Button {
            openDestination(.settings(page))
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                status.font(Theme.Typography.caption).foregroundStyle(.secondary)
            }
        }
        .pageFormNavigationRow()
        #else
        NavigationLink(value: Destination.settings(page)) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                status.font(Theme.Typography.caption).foregroundStyle(.secondary)
            }
        }
        .pageFormNavigationRow()
        #endif
    }
}

extension SettingsPageLink where Status == EmptyView {
    init(page: SettingsPage, title: LocalizedStringKey, systemImage: String) {
        self.init(page: page, title: title, systemImage: systemImage) { EmptyView() }
    }
}

private struct AutoMixSettingsLink: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsPageLink(
            page: .autoMix,
            title: settings.enhancedFeaturesEnabled ? "歌曲过渡（无间隙 / AutoMix）" : "AutoMix",
            systemImage: "point.topleft.down.to.point.bottomright.curvepath"
        ) {
            if settings.gaplessPlaybackEnabled {
                Text("无间隙 0ms")
            } else if settings.automixEnabled {
                Text("AutoMix")
            } else {
                Text("已关闭")
            }
        }
    }
}

/// Flags a sync problem, or plugins waiting for approval, that only the page itself can resolve.
private struct SyncSettingsLink: View {
    @ObservedObject private var sync = SyncService.shared
    @ObservedObject private var plugins = PluginManager.shared

    var body: some View {
        SettingsPageLink(page: .sync, title: "iCloud 同步", systemImage: "icloud") {
            if sync.errorMessage != nil || (sync.connected && !plugins.pluginsAwaitingApproval.isEmpty) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("需要处理")
            }
            Text(sync.enabled ? "已开启" : "已关闭")
        }
    }
}

// MARK: - Pages

/// The grouped form shared by the settings root and its pages.
struct SettingsPageForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            Group { content }
                .pageFormRows()
        }
        .pageFormStyle()
        .nativeTabBarScrolling()
    }
}

/// Names a page above its first section on Mac, where the window hides the
/// navigation title; iOS already shows it in the navigation bar.
struct SettingsPageHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        #if os(macOS)
        Text(title)
        #endif
    }
}

extension View {
    func settingsPageTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}

private func settingsToggleRow(
    _ title: LocalizedStringKey,
    detail: LocalizedStringKey,
    isOn: Binding<Bool>
) -> some View {
    Toggle(isOn: isOn) {
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            Text(title)
            Text(detail)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
    }
    .tint(Theme.accent)
    .accessibilityLabel(title)
    .accessibilityHint(detail)
}

private struct GeneralSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsPageForm {
            Section("外观主题") {
                Picker("主题", selection: $settings.appearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                #if os(macOS)
                Toggle("桌面歌词", isOn: $settings.showDesktopLyrics)
                if settings.showDesktopLyrics {
                    Toggle("桌面歌词水平居中", isOn: $settings.desktopLyricsCentered)
                }
                #endif
            }

            if settings.enhancedFeaturesEnabled {
                #if os(iOS)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    Section {
                        Picker("底部导航栏样式", selection: $settings.iosBottomBarStyle) {
                            ForEach(IOSBottomBarStyle.allCases) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        Text(settings.iosBottomBarStyle.summary)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)

                        if settings.iosBottomBarStyle != .native {
                            settingsToggleRow(
                                "底栏随页面滚动自动收缩",
                                detail: "向下浏览页面时自动收窄为单行紧凑形态，向上轻滑或点按即展开恢复",
                                isOn: $settings.safariBarScrollCollapseEnabled
                            )
                        }
                    } header: {
                        Text("底部栏与手势")
                    } footer: {
                        Text("任意界面双指长按，或点设置页左上角图标，可随时打开快捷插件面板。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                #endif

                Section("界面显示与列表排版") {
                    settingsToggleRow(
                        "音乐库显示「最近播放」歌单/专辑栏",
                        detail: "默认关闭，保持音乐库页面干爽；开启后在歌单上方展示最近听过的歌单与专辑卡片",
                        isOn: $settings.showRecentCollectionsSection
                    )
                    settingsToggleRow(
                        "专属精选推荐小方块模式",
                        detail: "将首页推荐大卡片改为紧凑小方块网格一目了然；开启或关闭状态下均支持长按卡片拖动排序",
                        isOn: $settings.compactFeaturedCards
                    )
                    if !settings.featuredCardOrder.isEmpty {
                        Button("恢复专属精选推荐默认排序") {
                            settings.resetFeaturedCardOrder()
                            ToastCenter.shared.show("已恢复专属精选推荐默认排序")
                        }
                    }
                    settingsToggleRow(
                        "长歌名与歌手平滑跑马灯",
                        detail: "播放页歌名或歌手超出宽度时停顿后同步平滑滚动，完整看清歌名；关闭后使用静止省略号",
                        isOn: $settings.titleMarqueeEnabled
                    )
                    #if os(iOS)
                    settingsToggleRow(
                        "歌词页点小封面切回大封面",
                        detail: "在播放页查看歌词时点击左上角小封面直接切回大封面视图；在大封面页点击大封面依然跳转专辑详情页",
                        isOn: $settings.lyricsTapMiniCoverReturnsToCover
                    )
                    settingsToggleRow(
                        "iPhone 歌单列表精简副标题",
                        detail: "竖屏窄屏下歌曲副标题仅显示歌手名，界面更干爽；关闭后同时显示「歌手 · 专辑」",
                        isOn: $settings.compactIPhoneTrackSubtitle
                    )
                    #endif
                    settingsToggleRow(
                        "点喜欢默认收藏到歌曲所属平台",
                        detail: "点击红心直接收藏或取消收藏到该歌曲所属平台的「我喜欢的音乐」（网易云→网易云、QQ→QQ），长按仍可选择任意歌单",
                        isOn: $settings.directLikeToTrackPlatform
                    )
                }
            }

            #if os(iOS)
            Section {
                if settings.enhancedFeaturesEnabled {
                    Picker("歌词播放页自动全屏时间", selection: $settings.lyricsAutoFullscreenSeconds) {
                        ForEach(SettingsManager.lyricsAutoFullscreenOptions, id: \.self) { sec in
                            Text(SettingsManager.lyricsAutoFullscreenLabel(sec)).tag(sec)
                        }
                    }
                }
                settingsToggleRow("播放页常亮", detail: "停留在播放页时屏幕不会自动锁定", isOn: $settings.keepNowPlayingAwake)
                settingsToggleRow("允许与其他应用智能切换播放", detail: "兼容锁屏与灵动岛，播放其他应用声音后自动让出并恢复", isOn: $settings.mixWithOtherApps)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    settingsToggleRow("摇一摇切换横竖屏", detail: "开启系统竖排方向锁定时也可快速切到横屏封面流", isOn: $settings.shakeToRotate)
                }
            } header: {
                Text("播放页与设备行为")
            } footer: {
                if settings.enhancedFeaturesEnabled {
                    Text("在播放页查看歌词且无操作超过设定秒数后，底部播控栏自动收起进入全屏歌词；选择「永不自动全屏」则始终保留播控栏。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            #endif

            Section {
                settingsToggleRow(
                    "动态封面（Apple Music 多区匹配）",
                    detail: "自动跨区匹配 Apple Music（中/港/美）官方动态视频封面并在播放页循环展示，省电模式自动暂停",
                    isOn: $settings.motionCoverEnabled
                )
                if settings.enhancedFeaturesEnabled && settings.motionCoverEnabled {
                    settingsToggleRow(
                        "无官方视频时轻呼吸动效兜底",
                        detail: "对于 Apple Music 未制作官方动态视频的老歌或冷门专辑，自动启用柔和呼吸缩放微动效，每首歌都能灵动展示",
                        isOn: $settings.motionCoverFallbackBreathingEnabled
                    )
                    #if os(iOS)
                    settingsToggleRow(
                        "专辑与歌手详情页动态头图",
                        detail: "在专辑页与歌手页顶部全幅封面自动播放动态视频封面，滚出屏幕或切入播放页时自动暂停",
                        isOn: $settings.detailMotionCoversEnabled
                    )
                    #endif
                }
            } header: {
                Text("动态封面")
            }
        }
        .settingsPageTitle(settings.enhancedFeaturesEnabled ? "通用、底栏与显示" : "通用")
    }
}

/// Dedicated page for Lyrics Styling, Duet Alignment, Folia 19-Mode Stage, Custom Font & Share Cards.
private struct LyricsAndStageSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsPageForm {
            Section("歌词排版与同步效果") {
                settingsToggleRow(
                    "对唱 / 副歌自动右对齐（Apple Music 风格）",
                    detail: "解析到男女对唱或多声部标注时，自动将第二演唱者歌词靠右排列，层次更分明",
                    isOn: $settings.duetLyricsRightAligned
                )
                Toggle("默认显示歌词翻译", isOn: $settings.showLyricsTranslation)
                    .tint(Theme.accent)
            }

            Section {
                settingsToggleRow(
                    "Folia 沉浸式动态歌词舞台（原版 19 套 + 6 套背景）",
                    detail: "离线内置开源 Folia 视觉引擎，全屏无黑框融合播放；关闭后彻底释放 WebGL 上下文，零后台耗电与发热",
                    isOn: $settings.foliaKineticLyricsEnabled
                )
                if settings.foliaKineticLyricsEnabled {
                    Picker("默认动态歌词舞台", selection: $settings.foliaStageModeRaw) {
                        ForEach(FoliaStageMode.allCases) { mode in
                            Text("\(mode.badgeNumber) · \(mode.displayName)").tag(mode.rawValue)
                        }
                    }
                    Picker("默认舞台背景", selection: $settings.foliaBackgroundModeRaw) {
                        ForEach(FoliaBackgroundMode.allCases) { bg in
                            Text(bg.displayName).tag(bg.rawValue)
                        }
                    }
                    Picker("全屏沉浸自动隐藏", selection: $settings.foliaImmersiveAutoHideSeconds) {
                        ForEach(SettingsManager.foliaImmersiveAutoHideOptions, id: \.self) { sec in
                            Text(sec == 15 ? "\(sec) 秒（默认）" : "\(sec) 秒").tag(sec)
                        }
                    }
                }
            } header: {
                Text("Folia 沉浸式动态歌词舞台")
            }

            LyricFontSettings()

            Section("歌词分享卡片（长按歌词生成）") {
                TextField("自定义署名（默认 \(AppAboutInfo.customAccountHandle)，留空则隐藏）", text: $settings.lyricShareCustomSignature)
                LabeledContent("作者固定标识") {
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.callout.weight(.semibold).monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .settingsPageTitle("歌词舞台、字体与分享")
    }
}

private struct AutoMixSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsPageForm { AutoMixSettingsSection() }
            .settingsPageTitle(settings.enhancedFeaturesEnabled ? "歌曲过渡（无间隙 / AutoMix）" : "AutoMix")
    }
}

private struct MergedCollectionAndChorusSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var localAudio = LocalAudioLibraryStore.shared
    @ObservedObject private var localPlaylists = LocalPlaylistStore.shared
    @ObservedObject private var roaming = AggregateRoamingService.shared
    @State private var showLocalAudioManager = false
    @State private var showLocalManager = false
    @State private var showRoamingConfig = false

    var body: some View {
        SettingsPageForm {
            Section {
                settingsToggleRow(
                    "显示本地音乐（扫描本机音频文件）",
                    detail: "默认关闭；开启后自动识别本机 MP3 / FLAC / M4A / WAV / AAC 音频文件并读取内嵌封面与同名 .lrc 歌词，关闭后双端音乐库均完全隐藏",
                    isOn: $settings.localAudioLibraryEnabled
                )
                if settings.localAudioLibraryEnabled {
                    Button {
                        showLocalAudioManager = true
                    } label: {
                        HStack {
                            Label("管理本地音乐与扫描目录", systemImage: "music.note.house.fill")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(localAudio.items.count) 首")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                settingsToggleRow(
                    "显示离线自建云端歌单（可选）",
                    detail: "不依赖平台账号把各平台在线/已下载歌曲自由拼成自建歌单；关闭后音乐库保持清爽隐藏",
                    isOn: $settings.localPlaylistsEnabled
                )
                if settings.localPlaylistsEnabled {
                    Button {
                        showLocalManager = true
                    } label: {
                        HStack {
                            Label("管理离线自建歌单", systemImage: "folder.badge.plus")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(localPlaylists.playlists.count) 个")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("本地音乐与本地歌单")
            }

            Section {
                settingsToggleRow(
                    "启用跨平台聚合漫游电台",
                    detail: "把已启用平台的私人 FM、日推与猜你喜欢自动去重混合，在首页一键开启跨平台无限随机漫游",
                    isOn: $settings.aggregateRoamingEnabled
                )
                if settings.aggregateRoamingEnabled {
                    Button {
                        showRoamingConfig = true
                    } label: {
                        HStack {
                            Label("配置漫游平台与模式", systemImage: "dot.radiowaves.left.and.right")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(roaming.activeSourcesSummary)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("跨平台聚合漫游")
            }

            MergedCollectionSettingsSections(includeChorusSection: true)
        }
        .sheet(isPresented: $showLocalAudioManager) {
            LocalAudioLibraryManagerSheet().environmentObject(player)
        }
        .sheet(isPresented: $showLocalManager) {
            LocalPlaylistsManagerSheet().environmentObject(player)
        }
        .sheet(isPresented: $showRoamingConfig) {
            AggregateRoamingConfigSheet().environmentObject(player)
        }
        .settingsPageTitle("本地音乐、融合与聚合漫游")
    }
}

private struct AudioStudioSettingsPage: View {
    @StateObject private var presentation = StudioSettingsPresentation()

    var body: some View {
        SettingsPageForm {
            AudioStudioSettingsSection(presentation: presentation)
        }
        .modifier(StudioSettingsPresenter(presentation: presentation))
        .settingsPageTitle("专业音效、AI 分轨与 K 歌")
    }
}

private struct PlaybackConvenienceSettingsPage: View {
    @StateObject private var presentation = StudioSettingsPresentation()

    var body: some View {
        SettingsPageForm {
            PlaybackConvenienceSettingsSection(presentation: presentation)
        }
        .modifier(StudioSettingsPresenter(presentation: presentation))
        .settingsPageTitle("蓝牙分级、CarPlay 与锁屏")
    }
}

private struct PowerDiagnosticsSettingsPage: View {
    @StateObject private var presentation = StudioSettingsPresentation()

    var body: some View {
        SettingsPageForm {
            PerformancePowerSettingsSection(presentation: presentation)
        }
        .modifier(StudioSettingsPresenter(presentation: presentation))
        .settingsPageTitle("性能省电与纯净原版")
    }
}

private struct CustomSourcesSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager
    @StateObject private var presentation = CustomSourcesPresentation()
    @StateObject private var fileImporter = FilePicker()

    var body: some View {
        // Alerts hang off the container, not the Form, so they survive List updates.
        VStack(spacing: 0) {
            SettingsPageForm {
                if settings.enhancedFeaturesEnabled {
                    Section("音源解析策略") {
                        settingsToggleRow(
                            "优先使用歌曲所属原平台音源",
                            detail: "开启后先请求歌曲原属平台的官方高清流，满足期望音质则直接秒播、不额外消耗自定义源额度；不满足时再并发竞速其他平台与自定义源",
                            isOn: $settings.preferOriginPlatformSource
                        )
                    }
                }
                CustomSourcesSection(presentation: presentation)
                SourceRepositorySection()
            }
                .filePickerHost(fileImporter)
        }
        .modifier(CustomSourcesPresenter(presentation: presentation))
        .settingsPageTitle("自定义源管理")
    }
}

private struct StorageSettingsPage: View {
    @StateObject private var model = StorageSpaceModel()
    @State private var pendingDeletion: StorageItem?
    @State private var automaticLimitMB: Int?
    @Environment(\.openDestination) private var openDestination

    var body: some View {
        SettingsPageForm {
            // On iPhone the sheet's openDestination closes settings first.
            StorageSpaceSections(model: model, pendingDeletion: $pendingDeletion,
                                 automaticLimitMB: automaticLimitMB) {
                openDestination(.downloaded)
            }
        }
        .storageSpaceHost(model: model, pendingDeletion: $pendingDeletion, automaticLimitMB: $automaticLimitMB)
        .settingsPageTitle("存储、下载与预缓存")
    }
}

private struct SyncSettingsPage: View {
    @StateObject private var fileImporter = FilePicker()

    var body: some View {
        SettingsPageForm { SyncSettingsSection() }
            .filePickerHost(fileImporter)
            .settingsPageTitle("iCloud 同步")
    }
}

private struct AboutSettingsPage: View {
    @State private var showsDisclaimer = false

    var body: some View {
        SettingsPageForm { AboutSections(showsDisclaimer: $showsDisclaimer) }
            .sheet(isPresented: $showsDisclaimer) { DisclaimerView() }
            .settingsPageTitle("关于")
    }
}
