import SwiftUI

/// A second-level settings page. Pushed as `Destination.settings(_:)` on every
/// platform: the main column's stack on Mac and iPad, the sheet's own on iPhone.
enum SettingsPage: Hashable {
    /// Theme and device behavior on iOS; theme and desktop lyrics on Mac.
    case general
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
    case about
    case licenses
}

/// The settings root: account management in place, everything else one level down.
struct SettingsView: View {
    @StateObject private var accountsPresentation = MusicAccountsPresentation()
    @StateObject private var studioPresentation = StudioSettingsPresentation()
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var stemModels = StemModelManager.shared
    @ObservedObject private var mergedStore = MergedCollectionStore.shared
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
        .modifier(MusicAccountsPresenter(presentation: accountsPresentation))
        .modifier(StudioSettingsPresenter(presentation: studioPresentation))
    }

    private var settingsForm: some View {
        SettingsPageForm {
            MusicAccountsSection(presentation: accountsPresentation)

            Section {
                #if os(macOS)
                SettingsPageLink(page: .general, title: "外观与交互", systemImage: "paintbrush")
                SettingsPageLink(page: .shortcuts, title: "快捷键", systemImage: "keyboard")
                #else
                SettingsPageLink(page: .general, title: "通用与交互", systemImage: "gearshape")
                #endif
                SettingsPageLink(page: .playerActionBar, title: "播放页功能栏自定义", systemImage: "square.grid.2x2") {
                    Text("已选 \(settings.playerActionBarItems.count) 项")
                }
                SettingsPageLink(page: .mergedAndChorus, title: "全平台歌单与高潮速听", systemImage: "flame.circle.fill") {
                    Text(
                        settings.chorusPreviewModeEnabled
                            ? "高潮连播 \(settings.chorusPreviewDurationSeconds)s"
                            : (settings.mergedCollectionEnabled
                                ? (mergedStore.tracks.isEmpty ? "同步跟随" : "已融合 \(mergedStore.tracks.count) 首")
                                : "已配置")
                    )
                }
                SettingsPageLink(page: .audioStudio, title: "专业音效、AI 分轨与 K 歌", systemImage: "slider.vertical.3") {
                    Text(settings.lowPowerMode ? "省电暂挂" : (studio.fxEnabled ? "已开启" : (stemModels.aiStemsEnabled ? "AI 分轨就绪" : "原声直通")))
                }
                SettingsPageLink(page: .playbackConvenience, title: "车载蓝牙、锁屏歌词与统计", systemImage: "car.fill") {
                    Text(settings.lowPowerMode ? "省电模式" : "已配置")
                }
                AutoMixSettingsLink()
            }

            Section {
                SettingsPageLink(page: .customSources, title: "自定义源管理", systemImage: "waveform.badge.plus")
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
            }

            Section {
                SettingsPageLink(page: .storage, title: "存储空间", systemImage: "internaldrive")
                SettingsPageLink(page: .powerDiagnostics, title: "性能与轻量省电", systemImage: "leaf") {
                    Text(settings.lowPowerMode ? "已开启" : "常规")
                }
                SyncSettingsLink()
            }

            Section {
                SettingsPageLink(page: .runLog, title: "运行日志", systemImage: "list.bullet.rectangle")
                SettingsPageLink(page: .about, title: "关于", systemImage: "info.circle")
            }
        }
        #if os(iOS)
        .environment(\.editMode, $editMode)
        #endif
        // Leaving settings ends any reordering.
        .onDisappear { SettingsReordering.shared.target = nil }
    }
}

/// The page behind `Destination.settings(_:)`.
struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .general: GeneralSettingsPage()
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
                status.foregroundStyle(.secondary)
            }
        }
        .pageFormNavigationRow()
        #else
        NavigationLink(value: Destination.settings(page)) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                status.foregroundStyle(.secondary)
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
        SettingsPageLink(page: .autoMix, title: "AutoMix", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
            Text(settings.automixEnabled ? "已开启" : "已关闭")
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
private struct SettingsPageForm<Content: View>: View {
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

private extension View {
    func settingsPageTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}

private struct GeneralSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        #if os(macOS)
        SettingsPageForm {
            Section("外观与布局") {
                themePicker
                Toggle(isOn: $settings.directLikeToTrackPlatform) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text("点喜欢默认收藏到歌曲所属平台歌单")
                        Text("开启后点击红心/星标直接收藏或取消收藏到该歌曲所属平台的「我喜欢的音乐」（网易云→网易云、QQ→QQ 等）；长按可仍选择任意歌单")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
                Toggle(isOn: $settings.compactFeaturedCards) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text("专属精选推荐小方块模式")
                        Text("开启后改为紧凑小方块网格一目了然；关闭恢复默认大卡片（均支持长按拖动排序）")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
                if !settings.featuredCardOrder.isEmpty {
                    Button("恢复专属精选推荐默认排序") {
                        settings.resetFeaturedCardOrder()
                        ToastCenter.shared.show("已恢复专属精选推荐默认排序")
                    }
                }
            }
            Section {
                Toggle("桌面歌词", isOn: $settings.showDesktopLyrics)
                if settings.showDesktopLyrics {
                    Toggle("桌面歌词水平居中", isOn: $settings.desktopLyricsCentered)
                }
                Toggle(isOn: $settings.foliaKineticLyricsEnabled) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text("Folia 沉浸式动态歌词舞台（原版 19 套特效 + 6 套背景）")
                        Text("完整离线内置开源 Folia 舞台引擎（镜台 3D / 商籁 / 花火 / 雾笺 / 时计 / 莫奈 / 群唱 / 回环 / 调谐等 19 套视觉舞台与 6 套背景），无黑框全屏无缝融合；默认关闭更省电")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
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
            } footer: {
                Text("在屏幕上悬浮显示当前歌词，可拖动调整位置")
            }
            LyricFontSettings()
            Section("歌词分享卡片") {
                TextField("自定义署名（默认 \(AppAboutInfo.customAccountHandle)，留空则隐藏）", text: $settings.lyricShareCustomSignature)
                LabeledContent("作者固定标识") {
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.callout.weight(.semibold).monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle(isOn: $settings.motionCoverEnabled) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text("动态封面（Apple Music 视频封面）")
                        Text("用歌名、歌手与专辑名自动匹配动态视频封面并在播放页循环展示，省电模式自动暂停")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
            } header: {
                Text("实验性功能")
            }
        }
        .settingsPageTitle("外观与交互")
        #else
        SettingsPageForm {
            Section { themePicker }
            Section("极简交互与推荐布局") {
                if UIDevice.current.userInterfaceIdiom == .phone {
                    toggle("Safari 风格极简胶囊底栏", detail: "竖屏底栏收成小胶囊：左推荐、右音乐库，中间上划进探索，左右滑切歌；双指长按任意处打开快捷面板", isOn: $settings.safariCompactBottomBar)
                    toggle("灵动岛长按悬浮播控与歌词", detail: "长按屏幕顶部灵动岛区域，展开悬浮窗支持切歌、进度条与实时歌词", isOn: $settings.dynamicIslandPullDownEnabled)
                }
                toggle("专属精选推荐小方块模式", detail: "将推荐大卡片收成紧凑小方块一目了然，长按卡片可拖动排序", isOn: $settings.compactFeaturedCards)
                if !settings.featuredCardOrder.isEmpty {
                    Button("恢复专属精选推荐默认排序") {
                        settings.resetFeaturedCardOrder()
                        ToastCenter.shared.show("已恢复专属精选推荐默认排序")
                    }
                }
                toggle("点喜欢默认收藏到歌曲所属平台歌单", detail: "点击红心直接收藏或取消收藏到该歌曲所属平台的「我喜欢的音乐」（网易云→网易云、QQ→QQ 等），长按仍可选择任意歌单", isOn: $settings.directLikeToTrackPlatform)
                toggle("Folia 沉浸式动态歌词舞台（原版 19 套特效 + 6 套背景）", detail: "完整离线内置开源 Folia 19 套舞台与 6 套背景，无黑框全屏融合播放，支持常规底栏与全屏沉浸自动淡隐（默认关闭更省电）", isOn: $settings.foliaKineticLyricsEnabled)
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
                toggle("连接 CarPlay 时提醒开启动态歌词", detail: "接入 Apple CarPlay 时在手机端弹出快捷提示，一键开启全屏 Folia 动态歌词（车机屏遵循苹果规范显示标准 CarPlay 界面与同步歌词）", isOn: $settings.carPlayDynamicLyricsPromptEnabled)
            }
            Section {
                Picker("歌词播放页自动全屏时间", selection: $settings.lyricsAutoFullscreenSeconds) {
                    ForEach(SettingsManager.lyricsAutoFullscreenOptions, id: \.self) { sec in
                        Text(SettingsManager.lyricsAutoFullscreenLabel(sec)).tag(sec)
                    }
                }
                toggle("播放页常亮", detail: "停留在播放页时屏幕不会自动锁定", isOn: $settings.keepNowPlayingAwake)
                toggle("允许与其他应用智能切换播放", detail: "兼容锁屏与灵动岛，播放其他应用声音后自动切换并恢复", isOn: $settings.mixWithOtherApps)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    toggle("摇一摇切换横竖屏", detail: "开启系统竖排方向锁定时也可切换", isOn: $settings.shakeToRotate)
                }
            } footer: {
                Text("在播放页查看歌词且无操作超过设定秒数后，底部播控栏自动收起进入全屏歌词；选择「永不自动全屏」则始终保留播控栏（轻点歌词空白处仍可手动切换）。")
            }
            LyricFontSettings()
            Section("歌词分享卡片") {
                TextField("自定义署名（默认 \(AppAboutInfo.customAccountHandle)，留空则隐藏）", text: $settings.lyricShareCustomSignature)
                LabeledContent("作者固定标识") {
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.callout.weight(.semibold).monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            if UIDevice.current.userInterfaceIdiom == .phone {
                Section {
                    toggle("动态封面", detail: "用歌名、歌手与专辑名在 Apple Music 网页匹配动态封面，在播放页大封面中全屏显示（省电模式自动关闭）", isOn: $settings.motionCoverEnabled)
                } header: {
                    Text("实验性功能")
                } footer: {
                    Text("每张专辑的视频约 10 MB，仅下载一次，低数据模式下不下载。匹配不到时显示静态封面。")
                }
            }
        }
        .settingsPageTitle("通用与交互")
        #endif
    }

    private var themePicker: some View {
        Picker("主题", selection: $settings.appearance) {
            ForEach(AppAppearance.allCases) { appearance in
                Text(appearance.displayName).tag(appearance)
            }
        }
    }

    #if os(iOS)
    private func toggle(_ title: LocalizedStringKey, detail: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                Text(title)
                Text(detail)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
    #endif
}

private struct AutoMixSettingsPage: View {
    var body: some View {
        SettingsPageForm { AutoMixSettingsSection() }
            .settingsPageTitle("AutoMix")
    }
}

private struct MergedCollectionAndChorusSettingsPage: View {
    var body: some View {
        SettingsPageForm {
            MergedCollectionSettingsSections(includeChorusSection: true)
        }
        .settingsPageTitle("全平台歌单与高潮速听")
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
        .settingsPageTitle("车载蓝牙、锁屏歌词与统计")
    }
}

private struct PowerDiagnosticsSettingsPage: View {
    @StateObject private var presentation = StudioSettingsPresentation()

    var body: some View {
        SettingsPageForm {
            PerformancePowerSettingsSection(presentation: presentation)
        }
        .modifier(StudioSettingsPresenter(presentation: presentation))
        .settingsPageTitle("性能与轻量省电")
    }
}

private struct CustomSourcesSettingsPage: View {
    @StateObject private var presentation = CustomSourcesPresentation()
    @StateObject private var fileImporter = FilePicker()

    var body: some View {
        // Alerts hang off the container, not the Form, so they survive List updates.
        VStack(spacing: 0) {
            SettingsPageForm {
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
        .settingsPageTitle("存储空间")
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
