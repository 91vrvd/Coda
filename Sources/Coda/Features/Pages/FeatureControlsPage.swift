import SwiftUI

struct FeatureControlsPage: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var budget = StorageBudgetController.shared
    @State private var query = ""
    @State private var confirmReset = false
    @State private var defaultsRevision = 0

    static func countEnabledOptIn(defaults: UserDefaults = .standard) -> Int {
        var count = HostFeature.optInExtensions.filter { $0.enabled(in: defaults) }.count
        if defaults.bool(forKey: PlaybackEnhancements.quickQuality) { count += 1 }
        if defaults.bool(forKey: PlaybackEnhancements.sizeLabels) { count += 1 }
        if defaults.bool(forKey: PlaybackEnhancements.automaticQueries) { count += 1 }
        if defaults.bool(forKey: PlaybackEnhancements.recovery) { count += 1 }
        if defaults.bool(forKey: PlaybackEnhancements.downloadLyrics) { count += 1 }
        if StorageBudget.load(from: defaults).enabled { count += 1 }
        if StorageBudget.load(from: defaults).automatic { count += 1 }
        if AudioStudioManager.shared.simpleEqualizer { count += 1 }
        if SettingsManager.shared.showMainWindowAmbientBackground { count += 1 }
        return count
    }

    private var enabledOptInCount: Int {
        _ = defaultsRevision
        return Self.countEnabledOptIn()
    }

    @MainActor
    static func resetAllOptInExtensions(defaults: UserDefaults = .standard) {
        HostFeature.resetOptInExtensions(in: defaults)
        defaults.set(false, forKey: PlaybackEnhancements.quickQuality)
        defaults.set(false, forKey: PlaybackEnhancements.sizeLabels)
        defaults.set(false, forKey: PlaybackEnhancements.automaticQueries)
        defaults.set(false, forKey: PlaybackEnhancements.recovery)
        defaults.set(false, forKey: PlaybackEnhancements.downloadLyrics)
        StorageBudgetController.shared.policy.enabled = false
        StorageBudgetController.shared.policy.automatic = false
        AudioStudioManager.shared.simpleEqualizer = false
        SettingsManager.shared.showMainWindowAmbientBackground = false
        ToastCenter.shared.show("已关闭全部新增扩展，恢复清爽默认")
    }

    private func resetAllOptInExtensions() {
        Self.resetAllOptInExtensions()
        defaultsRevision &+= 1
    }

    var body: some View {
        let search = SettingsSearch(query)
        let showReset = search.matches("新增扩展 恢复清爽默认 重置 关闭全部")
        let links = Self.links.filter { search.matches($0.terms) }
        SettingsPageForm {
            if settings.enhancedFeaturesEnabled {
                Section {
                    Text("所有功能开关已按唯一归属整理到「设置」8 大分类中；在设置顶部点「全部展开」或左栏「全部」即可一页查看和修改。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                resetSection
            } else {
                Section { SettingsSearchField(placeholder: "搜索开关，如音质、字号", query: $query) }
                FeatureSwitchSections(search: search)

                if !links.isEmpty {
                    Section("更多设置") {
                        ForEach(links, id: \.page) { link in
                            SettingsPageLink(page: link.page, title: link.title, systemImage: link.symbol)
                        }
                    }
                }
                if showReset {
                    resetSection
                } else if links.isEmpty && !FeatureControl.hasMatch(search) {
                    Section { SettingsNoResults() }
                }
            }
        }
        .settingsPageTitle("功能开关")
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            defaultsRevision &+= 1
        }
        .confirmationDialog("恢复清爽默认？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("关闭全部新增扩展", role: .destructive) { resetAllOptInExtensions() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只会关闭所有新增扩展开关，不会删你的账号、插件、歌单、下载或核心偏好。")
        }
    }

    private struct Link {
        let page: SettingsPage
        let title: LocalizedStringKey
        let symbol: String
        let terms: String
    }

    private static let links = [
        Link(page: .plugins, title: "插件与权限", symbol: "puzzlepiece.extension", terms: "插件与权限 来源 登录"),
        Link(page: .customSources, title: "自定义音源与优先级", symbol: "waveform", terms: "自定义音源与优先级 自定义源"),
        Link(page: .storage, title: "存储空间", symbol: "internaldrive", terms: "下载与存储 存储空间 缓存 上限 自动清理"),
        Link(page: .sync, title: "iCloud 同步", symbol: "icloud", terms: "跨设备同步与接续播放 iCloud")
    ]

    private var resetSection: some View {
        Section {
            LabeledContent("已开启的新增扩展", value: "\(enabledOptInCount) 项")
                .monospacedDigit()
            Button(role: .destructive) {
                confirmReset = true
            } label: {
                Label("关闭全部新增扩展", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .disabled(enabledOptInCount == 0)
            .accessibilityIdentifier("resetOptInExtensions")
        } header: {
            Text("恢复默认")
        } footer: {
            Text("仅关闭新增扩展，保留账号、插件、歌单和下载。")
        }
    }
}

/// Search bypasses the disclosures without changing their state. The same live
/// bindings and dependency callbacks serve both search surfaces.
struct FeatureSwitchSections: View {
    let search: SettingsSearch
    var excluding: Set<FeatureControl> = []
    @State private var expanded = Set<String>()
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var studio = AudioStudioManager.shared
    @AppStorage(HostFeature.playlistFiles.key) private var playlistFiles = false
    @AppStorage(HostFeature.cueImport.key) private var cueImport = false
    @AppStorage(HostFeature.podcastLibrary.key) private var podcasts = true
    @AppStorage(HostFeature.returnToTrack.key) private var recenters = false
    @AppStorage(HostFeature.playOnSettle.key) private var playOnSettle = false
    @AppStorage(DownloadControlKeys.collectionDownload) private var collectionDownload = true
    @AppStorage(DownloadControlKeys.batchManagement) private var batchManagement = true

    @AppStorage(PlaybackEnhancements.quickQuality) private var quickQuality = false
    @AppStorage(PlaybackEnhancements.sizeLabels) private var sizeLabels = false
    @AppStorage(PlaybackEnhancements.automaticQueries) private var automaticQueries = false
    @AppStorage(PlaybackEnhancements.recovery) private var recovery = false
    @AppStorage(PlaybackEnhancements.customFallbackOfficial) private var customFallbackOfficial = true
    @AppStorage(PlaybackEnhancements.downloadLyrics) private var downloadLyrics = false

    var body: some View {
        let modes = FeatureControl.modes.filter { !excluding.contains($0) && search.matches($0.rawValue) }
        if !modes.isEmpty {
            Section("运行模式") {
                ForEach(modes, id: \.self) { item in control(item) }
            }
        }
        ForEach(FeatureControl.groups, id: \.title) { group in
            let matches = group.items.filter { !excluding.contains($0) && search.matches($0.rawValue) }
            if !matches.isEmpty {
                Section {
                    if search.isEmpty { disclosure(group) }
                    if !search.isEmpty || expanded.contains(group.title) {
                        ForEach(matches, id: \.self) { item in control(item) }
                    }
                } header: {
                    if !search.isEmpty { Text(group.title) }
                }
            }
        }
    }

    private func disclosure(_ group: FeatureControl.Group) -> some View {
        let isOpen = expanded.contains(group.title)
        return Button {
            if isOpen {
                expanded.remove(group.title)
            } else {
                expanded.insert(group.title)
            }
        } label: {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.title).fontWeight(.medium)
                        Text(group.summary).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: group.symbol)
                }
                .labelStyle(SettingsIconStyle(Theme.accent))
                Spacer(minLength: 6)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen ? "已展开" : "已收起")
    }

    @ViewBuilder
    private func control(_ item: FeatureControl) -> some View {
        switch item {
        case .enhanced:
            Toggle(isOn: $settings.enhancedFeaturesEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("增强版功能总开关")
                    Text("关闭后隐藏增强功能，切回纯净版。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        case .power:
            Toggle(isOn: $settings.lowPowerMode) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("轻量省电模式")
                    Text("临时停用重动效和高负载音效。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        case .quickQuality:
            Toggle(isOn: $quickQuality) {
                switchLabel("音质快捷浮层", "点播放页的音质标记，直接选音质。")
            }
        case .fileSize:
            Toggle(isOn: $sizeLabels) {
                switchLabel("显示音质文件大小", "在音源优选里标注每档音质的实测或估算 MB。")
            }
        case .autoQuery:
            Toggle(isOn: $automaticQueries) {
                switchLabel("打开音源优选自动查询自定义源", "省去手动点查询，可能消耗自定义源额度。")
            }
        case .recovery:
            Toggle(isOn: $recovery) {
                switchLabel("连续卡顿时自动换源或降级", "30 秒内反复缓冲在线歌时自动换源，跳过本地/缓存。")
            }
        case .downloadLyrics:
            Toggle(isOn: $downloadLyrics) {
                switchLabel("下载歌曲时同步保存 .lrc 歌词", "自动优先逐字/带翻译歌词，存在歌曲同目录。")
            }
        case .ambient:
            Toggle(isOn: $settings.showMainWindowAmbientBackground) {
                switchLabel("主界面跟随封面染色", "正在播放歌曲时生效，给背景染上封面氛围色。")
            }
            if settings.showMainWindowAmbientBackground {
                Slider(value: $settings.mainWindowAmbientBackgroundIntensity,
                       in: SettingsManager.mainWindowAmbientBackgroundIntensityRange, step: 0.05) {
                    Text("染色强度")
                }
            }
        case .recenter:
            Toggle(isOn: Binding(
                get: { recenters },
                set: { SettingsFeatureActions.setCoverFlowReturnToTrack($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("封面流停留 5 秒回到当前歌")
                    Text("滑动浏览后松手 5 秒自动归位；与「停稳自动切歌」互斥。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
            Toggle(isOn: Binding(
                get: { playOnSettle },
                set: { SettingsFeatureActions.setCoverFlowPlayOnSettle($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("封面墙滑动停稳自动切歌")
                    Text("关闭后滑动浏览封面墙时不会打断当前播放；与「停留 5 秒归位」互斥。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
        #if os(iOS)
        case .resume:
            HostSwitch(.resumeOnReturn, "从后台回来也自动续播", "需开启增强版和「打开应用自动继续播放」。")
                .disabled(!settings.autoPlayOnLaunchEnabled || !settings.enhancedFeaturesEnabled)
        case .focus:
            HostSwitch(.exploreFocus, "再点探索自动聚焦搜索框", "适用于 iPhone 自定义底栏。")
        #endif
        case .playlistFiles:
            HostSwitch(.playlistFiles, "M3U / M3U8 本地歌单导入导出", "同时开启增强版、本地音乐库和本地歌单。")
                .onChange(of: playlistFiles) { isOn in
                    if isOn {
                        SettingsFeatureActions.setM3UPlaylistFiles(true, settings: settings)
                    }
                }
        case .cue:
            HostSwitch(.cueImport, "CUE 单文件无损分轨导入", "同时开启增强版和本地音乐库，保留原文件。")
                .onChange(of: cueImport) { isOn in
                    if isOn {
                        SettingsFeatureActions.setCueImport(true, settings: settings)
                    }
                }
        case .podcast:
            HostSwitch(.podcastQueue, "长按网易云播客节目加入待播", "在播客详情页长按单期节目即可插队下一首。")
                .disabled(!podcasts)
        case .fallback:
            Toggle(isOn: $customFallbackOfficial) {
                switchLabel("自定义源未命中时回退原平台", "选自定义高音质时，B站 / YouTube 歌也能正常播。")
            }
        case .network:
            Toggle(isOn: $settings.splitPlaybackQuality) {
                switchLabel("Wi-Fi 与蜂窝分档音质", "关闭后所有网络统一用常规音质。")
            }
        case .effects:
            Toggle(isOn: $studio.fxEnabled) {
                switchLabel("专业音效与均衡器 (EQ)", "控制均衡器和音效预设。")
            }
        case .simpleEQ:
            Toggle(isOn: $studio.simpleEqualizer) {
                switchLabel("简化 3 段均衡器视图", "同时开启音效，保留原来的 10 段曲线。")
            }
            .onChange(of: studio.simpleEqualizer) { isOn in
                if isOn && !studio.fxEnabled { studio.fxEnabled = true }
            }
        case .gapless:
            Toggle(isOn: $settings.gaplessPlaybackEnabled) {
                if settings.automixEnabled {
                    switchLabel("无间隙播放", "开启后会关闭 AutoMix。")
                } else {
                    Text("无间隙播放")
                }
            }
        case .autoMix:
            Toggle(isOn: $settings.automixEnabled) {
                if settings.gaplessPlaybackEnabled {
                    switchLabel("AutoMix 自动过渡", "开启后会关闭无间隙播放。")
                } else {
                    Text("AutoMix 自动过渡")
                }
            }
        case .verbatim:
            Toggle("经典歌词逐字高亮", isOn: $settings.verbatimLyrics)
        case .folia:
            Toggle("Folia 动态歌词", isOn: $settings.foliaKineticLyricsEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .bluetoothLyrics:
            Toggle("蓝牙设备显示歌词", isOn: $settings.bluetoothDeviceLyricsEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .mv:
            Toggle("多平台 MV", isOn: $settings.mvFeatureEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .chorus:
            Toggle("高潮速听连播", isOn: $settings.chorusPreviewModeEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .stems:
            Toggle("AI 本地分轨", isOn: $settings.aiStemsEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .localMusic:
            Toggle("本地音乐库", isOn: $settings.localAudioLibraryEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .playlists:
            Toggle("本地歌单", isOn: $settings.localPlaylistsEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .merge:
            Toggle("跨平台融合收藏", isOn: $settings.mergedCollectionEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .roaming:
            Toggle("聚合漫游", isOn: $settings.aggregateRoamingEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .collectionDownload:
            Toggle("歌单与专辑批量/多选下载", isOn: $collectionDownload)
        case .batch:
            Toggle("下载任务批量管理", isOn: $batchManagement)
        #if os(macOS)
        case .desktop:
            Toggle("桌面歌词", isOn: $settings.showDesktopLyrics)
        #else
        case .artwork:
            Toggle("锁屏全屏动态封面", isOn: $settings.lockScreenFullScreenArtworkEnabled)
        case .lockLyrics:
            Toggle("锁屏文字歌词", isOn: $settings.lockScreenLyricsEnabled)
                .disabled(!settings.enhancedFeaturesEnabled)
        case .siri:
            HostSwitch(.shortcuts, "允许 Siri 和快捷指令控制播放")
        #endif
        case .navigation, .reading:
            NavigationControls(item: item)
        #if os(macOS)
        case .scale:
            NavigationControls(item: item)
        #endif
        }
    }

    private func switchLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct HostSwitch: View {
    private let feature: HostFeature
    private let title: String
    private let detail: String?
    @AppStorage private var enabled: Bool

    init(_ feature: HostFeature, _ title: String, _ detail: String? = nil) {
        self.feature = feature
        self.title = title
        self.detail = detail
        _enabled = AppStorage(wrappedValue: feature.initial, feature.key)
    }

    var body: some View {
        Toggle(isOn: $enabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityIdentifier(feature.key)
    }
}
