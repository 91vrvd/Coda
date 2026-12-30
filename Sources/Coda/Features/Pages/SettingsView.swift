import SwiftUI

/// A second-level settings page. Pushed as `Destination.settings(_:)` on every
/// platform: the main column's stack on Mac and iPad, the sheet's own on iPhone.
enum SettingsPage: Hashable {
    /// Theme, bottom bar, display & general interaction.
    case general
    case customBackground
    #if os(iOS)
    case widget
    #endif
    /// Lyrics appearance, Folia 19-mode stage, duet layout, custom font & share card.
    case lyricsAndStage
    case playerActionBar
    case mergedAndChorus
    case listenTogether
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
    case featureControls
    case featureGuide
    case about
    case licenses
}

#if os(macOS)
private let deviceSettingsTitle: LocalizedStringKey = "蓝牙、耳机与车载"
#else
private let deviceSettingsTitle: LocalizedStringKey = "蓝牙、车载与锁屏"
#endif

/// Both modes share the original account presenters and navigation stack.
struct SettingsView: View {
    @State private var query = ""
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
    /// Presents the Quick Hub directly inside the Settings sheet so tapping the top-left
    /// puzzle button works reliably on iOS 16–27 without colliding with parent sheet state (#27).
    @State private var showQuickHubSheet = false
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
                        showQuickHubSheet = true
                    } label: {
                        Image(systemName: "puzzlepiece.extension.fill")
                    }
                    .accessibilityLabel("快捷插件面板")
                    .accessibilityIdentifier("settingsQuickHubButton")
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
        #if os(iOS)
        .sheet(isPresented: $showQuickHubSheet) {
            StudioQuickHubSheet()
                .environmentObject(PlayerService.shared)
                .environmentObject(settings)
                .environmentObject(AccountStore.shared)
        }
        #endif
    }

    private var settingsForm: some View {
        SettingsPageForm {
            if settings.enhancedFeaturesEnabled {
                enhancedRootSections
            } else {
                Section { featureControlsLink }
                vanillaRootSections
            }
        }
        .onChange(of: settings.enhancedFeaturesEnabled) { _ in query = "" }
        #if os(iOS)
        .environment(\.editMode, $editMode)
        .scrollDismissesKeyboard(.interactively)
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

    // MARK: - Enhanced settings

    private var featureControlsLink: some View {
        SettingsPageLink(page: .featureControls, title: "功能开关", systemImage: "switch.2") {
            FeatureControlsSummaryBadge()
        }
        .accessibilityIdentifier("settingsFeatureControls")
    }

    @ViewBuilder
    private var enhancedRootSections: some View {
        let search = SettingsSearch(query)
        let showAccounts = search.showsAccounts
        let showControls = search.showsControlPage
        let groups = SettingsTopic.groups(matching: search)

        Section { SettingsSearchField(placeholder: "搜索设置或开关", query: $query) }

        if !search.isEmpty {
            FeatureSwitchSections(search: search)
        }

        if showControls || showAccounts || settings.settingsAccountSectionExpanded {
            Section {
                if showControls { featureControlsLink }
                if showAccounts || settings.settingsAccountSectionExpanded { accountDisclosure }
            }
            .labelStyle(SettingsIconStyle(Theme.accent))
        }
        // Don't tear down a live login or reorder session when the search changes.
        if settings.settingsAccountSectionExpanded {
            MusicAccountsSection(presentation: accountsPresentation)
        }

        ForEach(groups, id: \.title) { group in
            Section {
                ForEach(group.items, id: \.self) { item in
                    topicRow(item)
                }
            } header: {
                Text(group.title)
            }
            .labelStyle(SettingsIconStyle(group.tint))
        }

        if !showControls && !showAccounts && groups.isEmpty && !FeatureControl.hasMatch(search) {
            Section { SettingsNoResults() }
        }
    }

    private var accountDisclosure: some View {
        Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                settings.settingsAccountSectionExpanded.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                Label("音乐账号", systemImage: "person.2.fill")
                Spacer(minLength: 4)
                AccountSummary()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(settings.settingsAccountSectionExpanded ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(settings.settingsAccountSectionExpanded ? "已展开" : "已收起")
    }

    @ViewBuilder
    private func topicRow(_ item: SettingsTopic) -> some View {
        switch item {
        case .general:
            #if os(macOS)
            SettingsPageLink(page: .general, title: "外观与通用", systemImage: "paintbrush.fill") {
                Text(settings.appearance.displayName)
            }
            #else
            SettingsPageLink(page: .general, title: "通用、底栏与显示", systemImage: "paintbrush.fill") {
                Text(settings.appearance.displayName)
            }
            #endif
        case .lyrics:
            SettingsPageLink(page: .lyricsAndStage, title: "歌词与舞台", systemImage: "quote.bubble.fill") {
                Text(settings.foliaKineticLyricsEnabled ? "Folia" : "经典歌词")
            }
        case .actionBar:
            SettingsPageLink(page: .playerActionBar, title: "播放页功能栏", systemImage: "square.grid.2x2.fill") {
                Text("已选 \(settings.playerActionBarItems.count) 项")
            }
        case .customBackground:
            SettingsPageLink(page: .customBackground, title: "自定义背景", systemImage: "photo.on.rectangle.angled") {
                Text(CustomBackgroundStore.shared.isActive ? "已开启" : "已关闭")
            }
        #if os(iOS)
        case .widget:
            SettingsPageLink(page: .widget, title: "桌面小组件", systemImage: "square.grid.2x2.fill") {
                Text(WidgetSyncBridge.shared.backgroundMode.title)
            }
        #endif
        case .mv:
            Toggle(isOn: $settings.mvFeatureEnabled) {
                Label("多平台 MV", systemImage: "play.rectangle.fill")
            }
            .tint(Theme.accent)
            .accessibilityHint("关闭后隐藏 MV 入口并释放播放器")
        #if os(macOS)
        case .shortcuts:
            SettingsPageLink(page: .shortcuts, title: "快捷键", systemImage: "keyboard")
        case .quickHub:
            Button {
                StudioQuickHubController.shared.open()
            } label: {
                Label("快捷插件面板", systemImage: "square.grid.3x3.fill")
            }
            .pageFormNavigationRow()
        #endif
        case .transition:
            AutoMixSettingsLink()
        case .studio:
            SettingsPageLink(page: .audioStudio, title: "音效、分轨与 K 歌", systemImage: "slider.vertical.3") {
                Text(settings.lowPowerMode ? "省电暂停" : (studio.fxEnabled ? "已开启" : (stemModels.aiStemsEnabled ? "AI 分轨就绪" : "原声")))
            }
        case .library:
            SettingsPageLink(page: .mergedAndChorus, title: "本地歌单与漫游", systemImage: "music.note.list") {
                Text(playlistAndChorusSummary)
            }
        case .listenTogether:
            Button {
                ListenTogetherService.shared.isSheetPresented = true
            } label: {
                HStack {
                    Label("一起听", systemImage: "person.2.wave.2.fill")
                    Spacer()
                    Text(ListenTogetherService.shared.isActive ? "房间中" : "局域网/远程")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .pageFormNavigationRow()
        case .devices:
            SettingsPageLink(page: .playbackConvenience, title: deviceSettingsTitle, systemImage: "headphones") {
                Text(settings.lowPowerMode ? "省电模式" : settings.bluetoothDrivingTriggerMode.shortTitle)
            }
        case .sources:
            SettingsPageLink(page: .customSources, title: "自定义音源", systemImage: "waveform") {
                if settings.preferOriginPlatformSource { Text("原平台优先") }
            }
        case .plugins:
            PluginsSettingsLink()
        case .storage:
            SettingsPageLink(page: .storage, title: "存储空间", systemImage: "internaldrive.fill") {
                Text("下载与缓存")
            }
            .accessibilityIdentifier("存储空间")
        case .sync:
            SyncSettingsLink()
        case .power:
            SettingsPageLink(page: .powerDiagnostics, title: "省电与运行模式", systemImage: "leaf.fill") {
                Text(settings.lowPowerMode ? "轻量省电" : "增强版")
            }
        case .log:
            SettingsPageLink(page: .runLog, title: "运行日志", systemImage: "list.bullet.rectangle")
        case .guide:
            SettingsPageLink(page: .featureGuide, title: "使用说明与功能百科", systemImage: "book.fill")
        case .sponsor:
            SettingsPageLink(page: .sponsor, title: "赞助与定制", systemImage: "heart.fill") {
                Text("爱发电")
            }
        case .about:
            SettingsPageLink(page: .about, title: "关于", systemImage: "info.circle")
        }
    }

    private var playlistAndChorusSummary: String {
        if settings.chorusPreviewModeEnabled {
            return "高潮连播 \(settings.chorusPreviewDurationSeconds)s"
        }
        if settings.localPlaylistsEnabled, !localPlaylists.playlists.isEmpty {
            return "本地 \(localPlaylists.playlists.count) 个"
        }
        if settings.mergedCollectionEnabled && !mergedStore.tracks.isEmpty {
            return "融合 \(mergedStore.tracks.count) 首"
        }
        return ""
    }
}

private struct AccountSummary: View {
    @ObservedObject private var accounts = MusicAccountManager.shared
    @ObservedObject private var aggregate = AggregateMode.shared

    var body: some View {
        Text("\(accounts.accounts.count) 个账号 · \(aggregate.browsingProviders.count) 个平台")
            .font(Theme.Typography.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
    }
}

/// The page behind `Destination.settings(_:)`.
struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .general: GeneralSettingsPage()
        case .customBackground: CustomBackgroundSettingsPage()
        #if os(iOS)
        case .widget: WidgetSettingsPage()
        #endif
        case .lyricsAndStage: LyricsAndStageSettingsPage()
        case .playerActionBar: PlayerActionBarSettingsPage()
        case .mergedAndChorus: MergedCollectionAndChorusSettingsPage()
        case .listenTogether: ListenTogetherSheet()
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
        case .featureControls: FeatureControlsPage()
        case .featureGuide: FeatureGuidePage()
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
                    .multilineTextAlignment(.trailing)
            }
        }
        .pageFormNavigationRow()
        #else
        NavigationLink(value: Destination.settings(page)) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                status.font(Theme.Typography.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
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
            title: settings.enhancedFeaturesEnabled ? "歌曲过渡" : "AutoMix",
            systemImage: CodaSymbols.songTransition
        ) {
            if settings.gaplessPlaybackEnabled {
                Text("无间隙")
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
        SettingsPageLink(page: .sync, title: "本地同步", systemImage: "externaldrive.badge.timemachine") {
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

#if os(iOS)
private enum AutoPlayModeOption: Int, CaseIterable, Identifiable {
    case off = 0
    case firstLaunch = 1
    case everyOpen = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: return "关闭"
        case .firstLaunch: return "首次进入自动播放"
        case .everyOpen: return "每次打开自动播放"
        }
    }

    var summary: String {
        switch self {
        case .off: return "打开应用后等待手动播放。"
        case .firstLaunch: return "仅杀掉重开那一次自动继续播放，切后台回来不触发。"
        case .everyOpen: return "杀掉重开或从后台回到前台时都会自动继续播放（通话或麦克风占用时跳过）。"
        }
    }
}

private struct AutoPlayModePickerRow: View {
    @ObservedObject var settings: SettingsManager
    @AppStorage(HostFeature.resumeOnReturn.key) private var resumeOnReturn = false

    private var selection: Binding<AutoPlayModeOption> {
        Binding {
            if !settings.autoPlayOnLaunchEnabled { return .off }
            return resumeOnReturn ? .everyOpen : .firstLaunch
        } set: { mode in
            switch mode {
            case .off:
                settings.autoPlayOnLaunchEnabled = false
                resumeOnReturn = false
            case .firstLaunch:
                settings.autoPlayOnLaunchEnabled = true
                resumeOnReturn = false
            case .everyOpen:
                settings.autoPlayOnLaunchEnabled = true
                resumeOnReturn = true
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("自动播放", selection: selection) {
                ForEach(AutoPlayModeOption.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            Text(selection.wrappedValue.summary)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
    }
}
#endif

private struct GeneralSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager
    @State private var showLibraryVisibility = false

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
                Section("启动与续播") {
                    #if os(iOS)
                    AutoPlayModePickerRow(settings: settings)
                    #else
                    settingsToggleRow(
                        "打开应用自动继续播放",
                        detail: "从上次听到的位置继续。通话或使用麦克风时暂停。",
                        isOn: $settings.autoPlayOnLaunchEnabled
                    )
                    #endif
                }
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

                        if settings.iosBottomBarStyle == .appleMusicCollapsible || settings.iosBottomBarStyle == .safariCompact {
                            settingsToggleRow(
                                "底栏随页面滚动自动收缩",
                                detail: settings.iosBottomBarStyle == .safariCompact
                                    ? "下滑时胶囊收窄贴底，上滑或轻点可展开。"
                                    : "下滑时底栏收成一行，上滑或轻点可展开。",
                                isOn: $settings.safariBarScrollCollapseEnabled
                            )
                            if settings.iosBottomBarStyle == .appleMusicCollapsible {
                                if #available(iOS 26.0, *) {
                                    settingsToggleRow(
                                        "收缩时保持对称三段式（左/中/右）",
                                        detail: "播放条居中，两侧保留主按钮和音乐库。关闭后使用系统两段式布局。",
                                        isOn: $settings.appleMusicBarSymmetricCollapse
                                    )
                                }
                                let usesCustomCollapsible: Bool = {
                                    if #available(iOS 26.0, *) {
                                        return settings.appleMusicBarSymmetricCollapse
                                    }
                                    return true
                                }()
                                if usesCustomCollapsible {
                                    settingsToggleRow(
                                        "底栏显示独立「搜索」标签",
                                        detail: "关闭时底栏只显示「推荐」和「探索」。",
                                        isOn: $settings.appleMusicBarShowSearchTab
                                    )
                                }
                            }
                        }

                        settingsToggleRow(
                            "底栏播控实时显示同步歌词",
                            detail: "在迷你播放条中显示当前这一句歌词。",
                            isOn: $settings.appleMusicBarLiveLyricsEnabled
                        )

                        if settings.appleMusicBarLiveLyricsEnabled {
                            BottomBarLyricColorPickerRow(settings: settings)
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

                Section("首页与音乐库") {
                    settingsToggleRow(
                        "隐藏首页推荐歌单与电台",
                        detail: "保留歌曲推荐和专属卡片。",
                        isOn: $settings.hideHomePlaylistsAndRadios
                    )
                    settingsToggleRow(
                        "音乐库显示「最近播放」歌单/专辑栏",
                        detail: "在歌单上方显示最近听过的歌单和专辑。",
                        isOn: $settings.showRecentCollectionsSection
                    )
                    settingsToggleRow(
                        "专属精选推荐小方块模式",
                        detail: "用小方块排列推荐卡片，长按仍可调整顺序。",
                        isOn: $settings.compactFeaturedCards
                    )
                    if !settings.featuredCardOrder.isEmpty {
                        Button("恢复专属精选推荐默认排序") {
                            settings.resetFeaturedCardOrder()
                            ToastCenter.shared.show("已恢复专属精选推荐默认排序")
                        }
                    }
                }

                Section("歌名与列表") {
                    settingsToggleRow(
                        "长歌名与歌手平滑跑马灯",
                        detail: "播放页和底栏会滚动显示过长的文字。长按歌名可复制。",
                        isOn: $settings.titleMarqueeEnabled
                    )
                    #if os(iOS)
                    settingsToggleRow(
                        "歌词页点小封面切回大封面",
                        detail: "轻点左上角的小封面返回，点大封面仍可查看专辑。",
                        isOn: $settings.lyricsTapMiniCoverReturnsToCover
                    )
                    settingsToggleRow(
                        "大封面页点封面切换至歌词页",
                        detail: "开启后点击大封面直接进入歌词页（与歌词页点小封面返回对称）；关闭则点封面打开专辑详情。",
                        isOn: $settings.tapArtworkToToggleLyrics
                    )
                    #endif
                    Button {
                        showLibraryVisibility = true
                    } label: {
                        HStack {
                            Label("管理歌单与分区显示", systemImage: "eye")
                            Spacer()
                            let count = settings.hiddenLibraryPlaylistIDs.count + settings.hiddenLibraryPodcastIDs.count
                            if count > 0 {
                                Text("已隐藏 \(count) 项")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    if !settings.hiddenLibraryPlaylistIDs.isEmpty || !settings.hiddenLibraryPodcastIDs.isEmpty {
                        let count = settings.hiddenLibraryPlaylistIDs.count + settings.hiddenLibraryPodcastIDs.count
                        Button {
                            settings.restoreAllHiddenLibraryItems()
                            ToastCenter.shared.show("已恢复全部 \(count) 项被隐藏的音乐库歌单与播客")
                        } label: {
                            HStack {
                                Label("恢复被隐藏的音乐库歌单与播客", systemImage: "arrow.uturn.backward")
                                Spacer()
                                Text("\(count) 项")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    #if os(iOS)
                    settingsToggleRow(
                        "iPhone 歌单列表精简副标题",
                        detail: "竖屏窄屏时只显示歌手，关闭后同时显示专辑。",
                        isOn: $settings.compactIPhoneTrackSubtitle
                    )
                    #endif
                }

                Section("喜欢与收藏") {
                    settingsToggleRow(
                        "点喜欢默认收藏到歌曲所属平台",
                        detail: "未登录时改用其他已登录平台。长按红心可选歌单。",
                        isOn: $settings.directLikeToTrackPlatform
                    )
                    settingsToggleRow(
                        "点喜欢同步收藏到所有已登录平台",
                        detail: "点红心后，也会尝试在其他已登录平台收藏这首歌。",
                        isOn: $settings.syncLikeToAllSignedInPlatforms
                    )
                }

                Section("封面与进度条") {
                    #if os(iOS)
                    Picker("切歌封面过渡", selection: $settings.coverTransitionStyle) {
                        ForEach(CoverTransitionStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    if settings.coverTransitionStyle == .ripple {
                        Text("切歌时，新封面随水波纹展开。省电模式下跳过动画。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    } else if settings.coverTransitionStyle == .ripple2 {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("波纹强度：\(Int(settings.ripple2Strength))")
                                .font(Theme.Typography.caption)
                            Slider(value: $settings.ripple2Strength, in: 5...60, step: 1)
                            Text("波纹密度：\(Int(settings.ripple2Density))")
                                .font(Theme.Typography.caption)
                            Slider(value: $settings.ripple2Density, in: 5...45, step: 1)
                            Text("扩散时长：\(String(format: "%.1fs", settings.ripple2Duration))")
                                .font(Theme.Typography.caption)
                            Slider(value: $settings.ripple2Duration, in: 0.6...4.0, step: 0.1)
                            Text("边缘柔化：\(Int(settings.ripple2Softness))")
                                .font(Theme.Typography.caption)
                            Slider(value: $settings.ripple2Softness, in: 20...240, step: 5)
                            Button("恢复水波纹默认参数") {
                                settings.ripple2Strength = 25
                                settings.ripple2Density = 20
                                settings.ripple2Duration = 2.0
                                settings.ripple2Softness = 100
                            }
                            .font(Theme.Typography.caption)
                        }
                    }
                    settingsToggleRow(
                        "锁屏全屏封面",
                        detail: "iOS 26 及以上可全屏显示封面，并提前准备下一首的封面。",
                        isOn: $settings.lockScreenFullScreenArtworkEnabled
                    )
                    if settings.lockScreenFullScreenArtworkEnabled {
                        settingsToggleRow(
                            "Vision 人脸/主体智能构图",
                            detail: "裁成竖版时优先保留人脸和主体。",
                            isOn: $settings.lockScreenFaceFramingEnabled
                        )
                    }
                    #endif
                    Picker("高潮区间进度条样式", selection: $settings.chorusHighlightStyle) {
                        ForEach(ChorusHighlightStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                }
            }

            #if os(iOS)
            Section {
                if settings.enhancedFeaturesEnabled {
                    settingsToggleRow(
                        "锁定歌词页底部播控栏（上滑不隐藏）",
                        detail: "滚动歌词或停止操作时，进度条和播放按钮仍然可见。",
                        isOn: $settings.lockPortraitLyricsControls
                    )
                    if !settings.lockPortraitLyricsControls {
                        Picker("歌词播放页自动全屏时间", selection: $settings.lyricsAutoFullscreenSeconds) {
                            ForEach(SettingsManager.lyricsAutoFullscreenOptions, id: \.self) { sec in
                                Text(SettingsManager.lyricsAutoFullscreenLabel(sec)).tag(sec)
                            }
                        }
                    }
                }
                settingsToggleRow(
                    "新版播放模式与快捷歌单按钮",
                    detail: "开启：左快捷切歌单、右 5 态统一播放模式（纯图标点按直切，长按弹菜单）。关闭：恢复经典「随机 / 循环」双按钮。",
                    isOn: $settings.unifiedPlaybackControlsEnabled
                )
                settingsToggleRow(
                    "锁屏额外底部实时活动卡片",
                    detail: "默认关闭，保持灵动岛为系统默认（封面 + 声波）且不在锁屏出现底部黑条。播放模式切换已直接接入上方原生透明播控栏。",
                    isOn: $settings.lockScreenLiveActivityControlsEnabled
                )
                settingsToggleRow("播放页常亮", detail: "停留在播放页时屏幕不会自动锁定", isOn: $settings.keepNowPlayingAwake)
                settingsToggleRow("允许与其他应用智能切换播放", detail: "录制语音时让出麦克风，结束后恢复音乐。", isOn: $settings.mixWithOtherApps)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    settingsToggleRow("摇一摇切换横竖屏", detail: "开启系统竖排方向锁定时也可快速切到横屏封面流", isOn: $settings.shakeToRotate)
                }
            } header: {
                Text("播放页与设备行为")
            } footer: {
                if settings.enhancedFeaturesEnabled {
                    Text("可在系统「快捷指令」中设置 Siri 口令，控制播放、切歌或打开指定歌单。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            #endif

            Section {
                settingsToggleRow(
                    "动态封面（Apple Music 多区匹配）",
                    detail: "在播放页和支持的锁屏上循环播放 Apple Music 动态封面。省电时暂停。",
                    isOn: $settings.motionCoverEnabled
                )
                if settings.enhancedFeaturesEnabled && settings.motionCoverEnabled {
                    settingsToggleRow(
                        "无官方视频时轻呼吸动效兜底",
                        detail: "没有官方动态封面时，让静态封面缓慢缩放。",
                        isOn: $settings.motionCoverFallbackBreathingEnabled
                    )
                    #if os(iOS)
                    settingsToggleRow(
                        "专辑与歌手详情页动态头图",
                        detail: "头图离开屏幕或进入播放页时自动暂停。",
                        isOn: $settings.detailMotionCoversEnabled
                    )
                    #endif
                }
            } header: {
                Text("动态封面")
            }

            if settings.enhancedFeaturesEnabled {
                Section {
                    settingsToggleRow(
                        "多平台原生 MV 播放引擎",
                        detail: "在播放页显示 MV 入口。播放视频更耗电，关闭后释放播放器。",
                        isOn: $settings.mvFeatureEnabled
                    )
                    if settings.mvFeatureEnabled {
                        Picker("点按「MV」默认方式", selection: $settings.mvPresentationStyle) {
                            ForEach(MVPresentationStyle.allCases) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        settingsToggleRow(
                            "MV 实时同步进度条与歌词",
                            detail: "拖动进度条、跳到高潮或暂停时，MV 会跟着调整。",
                            isOn: $settings.mvSyncWithLyricsAndProgress
                        )
                        settingsToggleRow(
                            "切歌时自动跟随播放下一首 MV",
                            detail: "关闭后，切歌时退出 MV 并释放视频内存。",
                            isOn: $settings.mvAutoFollowNextTrack
                        )
                        Picker("MV 声音来源", selection: $settings.mvAudioSourceMode) {
                            ForEach(MVAudioSourceMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        Picker("MV 默认清晰度", selection: $settings.mvPreferredQuality) {
                            ForEach(MVPreferredQuality.allCases) { q in
                                Text(q.displayName).tag(q)
                            }
                        }
                        settingsToggleRow(
                            "将 MV 自动作为播放页动态背景",
                            detail: "竖屏下用 MV 做背景。嵌入播放、开启省电、切到后台或使用 Folia 时暂停。",
                            isOn: $settings.mvAsDynamicBackgroundEnabled
                        )
                        SettingsPageLink(
                            page: .playerActionBar,
                            title: "自定义播放页底栏「MV」按钮位置",
                            systemImage: "slider.horizontal.below.rectangle"
                        ) {
                            Text(settings.playerActionBarItems.contains(.mv) ? "已加入底栏" : "未显示")
                        }
                    }
                } header: {
                    Text("MV 视频与动态背景")
                } footer: {
                    Text("长按底栏「MV」可切换背景或原声音轨。横屏或在 Mac 上还可选「嵌入播放页」。")
                }
            }
        }
        #if os(macOS)
        .settingsPageTitle("外观与通用")
        #else
        .settingsPageTitle(settings.enhancedFeaturesEnabled ? "通用、底栏与显示" : "通用")
        #endif
        .sheet(isPresented: $showLibraryVisibility) {
            LibraryVisibilitySheet()
                .environmentObject(AccountStore.shared)
        }
    }
}

/// Dedicated page for Lyrics Styling, Duet Alignment, Folia 19-Mode Stage, Custom Font & Share Cards.
private struct LyricsAndStageSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager
    @StateObject private var fileImporter = FilePicker()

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
                    "开启 Folia 舞台",
                    detail: "内置 19 套舞台和 6 套背景。关闭后释放图形资源。",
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
                TextField("自定义署名（默认 7obu，留空则隐藏）", text: $settings.lyricShareCustomSignature)
                LabeledContent("作者固定标识") {
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.callout.weight(.semibold).monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .filePickerHost(fileImporter)
        .settingsPageTitle("歌词与舞台")
    }
}

private struct AutoMixSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        SettingsPageForm { AutoMixSettingsSection() }
            .settingsPageTitle(settings.enhancedFeaturesEnabled ? "歌曲过渡" : "AutoMix")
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
                    detail: "读取本机音乐、内嵌封面和同名 .lrc 歌词。关闭后隐藏本地入口。",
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
                    detail: "无需平台账号，可把在线和已下载的歌曲放到同一张歌单。",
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
                    detail: "合并已启用平台的私人 FM、日推和猜你喜欢，去重后随机播放。",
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
        .settingsPageTitle("本地歌单与漫游")
    }
}

private struct AudioStudioSettingsPage: View {
    @StateObject private var presentation = StudioSettingsPresentation()

    var body: some View {
        SettingsPageForm {
            AudioStudioSettingsSection(presentation: presentation)
        }
        .modifier(StudioSettingsPresenter(presentation: presentation))
        .settingsPageTitle("音效、分轨与 K 歌")
    }
}

private struct PlaybackConvenienceSettingsPage: View {
    @StateObject private var presentation = StudioSettingsPresentation()

    var body: some View {
        SettingsPageForm {
            PlaybackConvenienceSettingsSection(presentation: presentation)
        }
        .modifier(StudioSettingsPresenter(presentation: presentation))
        .settingsPageTitle(deviceSettingsTitle)
    }
}

private struct PowerDiagnosticsSettingsPage: View {
    @StateObject private var presentation = StudioSettingsPresentation()

    var body: some View {
        SettingsPageForm {
            PerformancePowerSettingsSection(presentation: presentation)
        }
        .modifier(StudioSettingsPresenter(presentation: presentation))
        .settingsPageTitle("省电与运行模式")
    }
}

private struct CustomSourcesSettingsPage: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var trackSourcePrefs = TrackSourcePreferenceStore.shared
    @StateObject private var presentation = CustomSourcesPresentation()
    @StateObject private var fileImporter = FilePicker()

    var body: some View {
        // Alerts hang off the container, not the Form, so they survive List updates.
        VStack(spacing: 0) {
            SettingsPageForm {
                if settings.enhancedFeaturesEnabled {
                    Section("音源解析策略") {
                        settingsToggleRow(
                            "最高音质优先（多源比对择优 + 单曲记忆）",
                            detail: "请求高音质时等待自定义源返回结果，并记住你手动选过的高音质音源。",
                            isOn: $settings.preferHighestQualityOverSpeed
                        )
                        settingsToggleRow(
                            "优先使用歌曲所属原平台音源",
                            detail: "先试原平台。音质达标时不消耗自定义源额度，否则再尝试其他音源。",
                            isOn: $settings.preferOriginPlatformSource
                        )
                        if trackSourcePrefs.count > 0 {
                            Button(role: .destructive) {
                                trackSourcePrefs.clearAll()
                                ToastCenter.shared.show("已清除所有单曲音源记忆")
                            } label: {
                                Label("清除单曲音源记忆（\(trackSourcePrefs.count) 首）", systemImage: "arrow.counterclockwise")
                            }
                        }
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
            StorageBudgetSection(model: model)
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
            .settingsPageTitle("本地同步")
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

private struct FeatureControlsSummaryBadge: View {
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var budget = StorageBudgetController.shared
    @State private var defaultsRevision = 0

    var body: some View {
        let _ = (defaultsRevision, settings.showMainWindowAmbientBackground, studio.simpleEqualizer, budget.policy.enabled, budget.policy.automatic)
        let count = FeatureControlsPage.countEnabledOptIn()
        Text(count == 0 ? "默认清爽" : "已开 \(count) 项扩展")
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
                defaultsRevision &+= 1
            }
    }
}

#if os(iOS)
private struct BottomBarLyricColorPickerRow: View {
    @ObservedObject var settings: SettingsManager
    @Environment(\.colorScheme) private var colorScheme

    private var customColorBinding: Binding<Color> {
        Binding(
            get: {
                if let rgb = BottomBarLyricColorPreset.parseHexRGB(settings.bottomBarLiveLyricCustomHex) {
                    return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
                }
                return Theme.accent
            },
            set: { newColor in
                let ui = UIColor(newColor)
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
                    settings.bottomBarLiveLyricCustomHex = BottomBarLyricColorPreset.formatHexRGB(
                        red: Double(r),
                        green: Double(g),
                        blue: Double(b)
                    )
                    settings.bottomBarLiveLyricColorPreset = .custom
                }
            }
        )
    }

    private var previewColor: Color {
        settings.bottomBarLiveLyricColorPreset.resolvedColor(
            customHex: settings.bottomBarLiveLyricCustomHex,
            fallbackPrimary: .primary
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("底栏歌词颜色")
                    .font(Theme.Typography.body)
                Spacer()
                Text(settings.bottomBarLiveLyricColorPreset == .custom
                     ? "自定义 \(settings.bottomBarLiveLyricCustomHex)"
                     : settings.bottomBarLiveLyricColorPreset.title)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
                ForEach(BottomBarLyricColorPreset.selectableSwatches) { preset in
                    let isSelected = settings.bottomBarLiveLyricColorPreset == preset
                    let fill = preset.swatchColor(
                        customHex: settings.bottomBarLiveLyricCustomHex,
                        colorScheme: colorScheme
                    )
                    let checkColor: Color = (preset == .white || (preset == .auto && colorScheme == .dark)) ? .black : .white
                    Button {
                        settings.bottomBarLiveLyricColorPreset = preset
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                Circle()
                                    .fill(fill)
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.22), lineWidth: 1)
                                    )
                                if isSelected {
                                    Circle()
                                        .strokeBorder(Theme.accent, lineWidth: 2)
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(checkColor)
                                }
                            }
                            .frame(width: 34, height: 34)
                            Text(preset.title)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("底栏歌词颜色：\(preset.title)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            ColorPicker("自定义颜色", selection: customColorBinding, supportsOpacity: false)
                .font(Theme.Typography.secondary)

            HStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("预览：这是一句底栏实时同步歌词")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(previewColor)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                in: Capsule()
            )
        }
        .padding(.vertical, 4)
    }
}
#endif
