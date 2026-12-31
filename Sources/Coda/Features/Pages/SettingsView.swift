import SwiftUI

/// A second-level settings page. Pushed as `Destination.settings(_:)` on every
/// platform: the main column's stack on Mac and iPad, the sheet's own on iPhone.
enum SettingsPage: Hashable {
    /// Theme, bottom bar, display & general interaction.
    case accounts
    case general
    case customBackground
    #if os(iOS)
    case widget
    case widgetSpin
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
    case audioSourcePreferences
    case lyricsSourcePreferences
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
    case subpage(SettingsSubpage, focusID: String? = nil)

    var paneTitle: String {
        switch self {
        case .accounts: return "音乐账号"
        case .general: return "通用"
        case .customBackground: return "自定义背景"
        #if os(iOS)
        case .widget: return "桌面小组件"
        case .widgetSpin: return "播放转动"
        #endif
        case .lyricsAndStage: return "歌词与舞台"
        case .playerActionBar: return "播放页功能栏"
        case .mergedAndChorus: return "融合收藏与高潮速听"
        case .listenTogether: return "一起听"
        case .audioStudio: return "音效与调音"
        case .playbackConvenience: return "设备与车载"
        case .powerDiagnostics: return "省电与运行模式"
        #if os(macOS)
        case .shortcuts: return "快捷键"
        #endif
        case .autoMix: return "歌曲过渡"
        case .audioSourcePreferences: return "音源优选顺序"
        case .lyricsSourcePreferences: return "歌词优选顺序"
        case .customSources: return "自定义音源管理"
        case .plugins: return "插件管理"
        case .pluginDetail: return "插件详情"
        case .pluginIndexes: return "插件源"
        case .storage: return "存储空间"
        case .sync: return "本地同步"
        case .runLog: return "运行日志"
        case .sponsor: return "赞助与定制"
        case .featureControls: return "功能开关"
        case .featureGuide: return "使用说明与功能百科"
        case .about: return "关于 Coda"
        case .licenses: return "开源许可与致谢"
        case .subpage(let sub, _): return sub.title
        }
    }
}

private struct OpenSettingsPageKey: EnvironmentKey {
    static let defaultValue: ((SettingsPage) -> Void)? = nil
}

extension EnvironmentValues {
    /// When set inside `wideSplitSettingsLayout`, pushes Settings subpages inside the right
    /// detail pane so the left category rail stays visible on Mac and wide iPad.
    var openSettingsPage: ((SettingsPage) -> Void)? {
        get { self[OpenSettingsPageKey.self] }
        set { self[OpenSettingsPageKey.self] = newValue }
    }
}

#if os(macOS)
private let deviceSettingsTitle: LocalizedStringKey = "蓝牙、耳机与车载"
#else
private let deviceSettingsTitle: LocalizedStringKey = "蓝牙、车载与锁屏"
#endif

/// Left-rail selection on Mac / wide iPad: either the unified "全部" view or one category.
enum SettingsRailSelection: Hashable {
    case all
    case category(SettingsCategory)

    var title: String {
        switch self {
        case .all: return "全部"
        case .category(let cat): return cat.title
        }
    }
}

/// Both modes share the original account presenters and navigation stack.
/// Enhanced mode uses:
/// - iPhone & narrow iPad (compact): 8 independent Apple-style collapsible cards + "全部展开 / 全部收起"
/// - macOS & wide iPad (regular): left rail ("全部" + 8 categories) + unified right pane
struct SettingsView: View {
    @State private var query = ""
    @State private var expandedCategories: Set<SettingsCategory> = [.accountsLibrary]
    @State private var selectedRail: SettingsRailSelection = .accountsLibraryRail
    @State private var splitRightPages: [SettingsPage] = []
    @State private var splitDestinationRouter = DestinationRouter()
    @State private var preSearchExpandedCategories: Set<SettingsCategory> = [.accountsLibrary]
    @State private var preSearchSelectedRail: SettingsRailSelection = .accountsLibraryRail
    @State private var wasSearching = false
    @StateObject private var accountsPresentation = MusicAccountsPresentation()
    @StateObject private var studioPresentation = StudioSettingsPresentation()
    @StateObject private var fileImporter = FilePicker()
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.openDestination) private var openDestination
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Edit mode for the Form, read by the account cards.
    @State private var editMode: EditMode = .inactive
    /// Presents the Quick Hub directly inside the Settings sheet so tapping the top-left
    /// puzzle button works reliably on iOS 16–27 without colliding with parent sheet state (#27).
    @State private var showQuickHubSheet = false
    private var isWideLayout: Bool { horizontalSizeClass == .regular }
    #else
    private var isWideLayout: Bool { true }
    #endif

    private var allCategoriesExpanded: Bool {
        expandedCategories.count == SettingsCategory.allCases.count
    }

    var body: some View {
        // The login sheet hangs off this plain container, not the Form: a sheet on
        // the Form is rebuilt when iOS snapshots the app on the way to the
        // background, which reset a QR login the user was scanning elsewhere.
        VStack(spacing: 0) {
            if settings.enhancedFeaturesEnabled {
                if isWideLayout {
                    wideSplitSettingsLayout
                } else {
                    compactAccordionSettingsLayout
                }
            } else {
                settingsForm
                    .accessibilityIdentifier("settingsForm")
            }
        }
        .toolbar {
            if settings.enhancedFeaturesEnabled {
                #if os(iOS)
                if !isWideLayout {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showQuickHubSheet = true
                        } label: {
                            Image(systemName: "puzzlepiece.extension.fill")
                        }
                        .accessibilityLabel("快捷插件面板")
                        .accessibilityIdentifier("settingsQuickHubButton")
                    }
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
        .onChange(of: query) { newValue in
            let isNowSearching = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !wasSearching && isNowSearching {
                preSearchExpandedCategories = expandedCategories
                preSearchSelectedRail = selectedRail
                wasSearching = true
            } else if wasSearching && !isNowSearching {
                expandedCategories = preSearchExpandedCategories
                selectedRail = preSearchSelectedRail
                wasSearching = false
            }
        }
        .onChange(of: settings.enhancedFeaturesEnabled) { _ in
            query = ""
            splitRightPages.removeAll()
        }
        .filePickerHost(fileImporter)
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
        // Leaving settings ends any reordering.
        .onDisappear { SettingsReordering.shared.target = nil }
    }

    private var settingsForm: some View {
        SettingsPageForm {
            Section { featureControlsLink }
            vanillaRootSections
        }
        #if os(iOS)
        .environment(\.editMode, $editMode)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    // MARK: - iPhone / Narrow iPad (8 Independent Collapsible Cards + "全部展开 / 全部收起")

    private var compactAccordionSettingsLayout: some View {
        let search = SettingsSearch(query)
        return ScrollViewReader { proxy in
            SettingsPageForm {
                Section {
                    SettingsSearchField(placeholder: "搜索设置、拼音或首字母", query: $query)
                } footer: {
                    if search.isEmpty {
                        HStack {
                            Spacer()
                            Button(allCategoriesExpanded ? "全部收起" : "全部展开") {
                                withAnimation(.easeInOut(duration: 0.24)) {
                                    if allCategoriesExpanded {
                                        expandedCategories.removeAll()
                                    } else {
                                        expandedCategories = Set(SettingsCategory.allCases)
                                    }
                                    preSearchExpandedCategories = expandedCategories
                                }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settingsExpandCollapseAll")
                        }
                        .padding(.top, 2)
                    }
                }

                if !search.isEmpty {
                    liveSearchResultsSections(search: search, isSplit: false, scrollProxy: proxy)
                } else {
                    ForEach(SettingsCategory.groups, id: \.title) { group in
                        ForEach(Array(group.categories.enumerated()), id: \.element.id) { index, category in
                            let isOpen = expandedCategories.contains(category)
                            Section {
                                accordionCategoryHeader(category, isOpen: isOpen)
                                if isOpen {
                                    SettingsCategoryRows(
                                        category: category,
                                        isSplitLayout: false,
                                        studioPresentation: studioPresentation
                                    )
                                }
                            } header: {
                                if index == 0 {
                                    Text(group.title)
                                }
                            }
                            .id(category.id)
                        }
                    }
                }
            }
            .accessibilityIdentifier("settingsForm")
            #if os(iOS)
            .environment(\.editMode, $editMode)
            .scrollDismissesKeyboard(.interactively)
            #endif
        }
    }

    private func accordionCategoryHeader(_ category: SettingsCategory, isOpen: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) {
                if isOpen {
                    expandedCategories.remove(category)
                } else {
                    expandedCategories.insert(category)
                }
                preSearchExpandedCategories = expandedCategories
            }
        } label: {
            HStack(spacing: 12) {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(category.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text(category.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                } icon: {
                    Image(systemName: category.icon)
                }
                .labelStyle(SettingsIconStyle(category.tint))

                Spacer(minLength: 8)

                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen ? "已展开" : "已收起")
    }

    // MARK: - macOS / Wide iPad (Left Rail with "全部" + 8 Categories, Shared Right Detail Pane)

    private var wideSplitSettingsLayout: some View {
        let search = SettingsSearch(query)
        return GeometryReader { geo in
            if geo.size.width < 620 {
                // Narrow window fallback: stacked selector including "全部" so every category stays reachable.
                VStack(spacing: 0) {
                    VStack(spacing: 8) {
                        SettingsSearchField(placeholder: "搜索设置、拼音或首字母", query: $query)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                narrowPillButton(selection: .all, title: "全部", icon: "square.grid.2x2.fill", isSearching: !search.isEmpty)
                                ForEach(SettingsCategory.allCases) { cat in
                                    narrowPillButton(selection: .category(cat), title: cat.title, icon: cat.icon, isSearching: !search.isEmpty)
                                }
                            }
                        }
                    }
                    .padding(12)
                    Divider()
                    wideSplitRightPane(search: search)
                }
            } else {
                HStack(spacing: 0) {
                    // Left Category Rail
                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            SettingsSearchField(placeholder: "搜索设置 / 拼音 / 首字母", query: $query)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            #if os(iOS)
                            Button {
                                showQuickHubSheet = true
                            } label: {
                                Image(systemName: "puzzlepiece.extension.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 34, height: 34)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("快捷插件面板")
                            .accessibilityIdentifier("settingsQuickHubButton")
                            #endif
                        }
                        .padding(12)

                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 14) {
                                railButton(
                                    selection: .all,
                                    title: "全部",
                                    icon: "square.grid.2x2.fill",
                                    tint: Theme.accent,
                                    isSelected: search.isEmpty && selectedRail == .all
                                ) {
                                    Text("一页浏览全部 8 类设置")
                                }

                                ForEach(SettingsCategory.groups, id: \.title) { group in
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(group.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 10)
                                            .padding(.bottom, 2)
                                        ForEach(group.categories) { cat in
                                            railButton(
                                                selection: .category(cat),
                                                title: cat.title,
                                                icon: cat.icon,
                                                tint: cat.tint,
                                                isSelected: search.isEmpty && selectedRail == .category(cat)
                                            ) {
                                                SettingsCategorySummaryText(category: cat)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 16)
                        }
                    }
                    .frame(width: 248)
                    .background(Color.primary.opacity(0.02))

                    Divider()

                    // Right Detail Pane (keeps left rail visible while pushing secondary pages)
                    wideSplitRightPane(search: search)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private func wideSplitRightPane(search: SettingsSearch) -> some View {
        let rootContent = Group {
            if !search.isEmpty {
                SettingsPageForm {
                    liveSearchResultsSections(search: search, isSplit: true, scrollProxy: nil)
                }
            } else {
                detailPane(for: selectedRail)
            }
        }

        // Never nest a `NavigationStack` inside `MainWindow`'s outer `NavigationStack`:
        // on iPadOS (especially iOS 18–26), pushing a view that owns a nested
        // `NavigationStack` fails to present / blanks the screen and desyncs the outer path.
        // Keep root mounted so returning restores category, scroll position, and search state.
        ZStack {
            rootContent
                .accessibilityIdentifier("settingsForm")
                .opacity(splitRightPages.isEmpty ? 1 : 0)
                .allowsHitTesting(splitRightPages.isEmpty)
                .accessibilityHidden(!splitRightPages.isEmpty)

            if let topPage = splitRightPages.last {
                VStack(spacing: 0) {
                    splitSubpageBar(for: topPage)
                    Divider()
                    SettingsPageView(page: topPage)
                        .id(topPage)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                #if os(macOS)
                .background(.background)
                #endif
            }
        }
        .environment(\.openSettingsPage, { page in
            withAnimation(.easeInOut(duration: 0.16)) {
                splitRightPages.append(page)
            }
        })
        .environment(\.openDestination, splitDestinationRouter.action { destination in
            if case .settings(let page) = destination {
                withAnimation(.easeInOut(duration: 0.16)) {
                    splitRightPages.append(page)
                }
            } else {
                openDestination(destination)
            }
        })
    }

    private func splitSubpageBar(for page: SettingsPage) -> some View {
        let backLabel: String = {
            if splitRightPages.count > 1 {
                return splitRightPages[splitRightPages.count - 2].paneTitle
            }
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "搜索结果"
            }
            return selectedRail.title
        }()

        return HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    _ = splitRightPages.popLast()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                    Text(backLabel)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.accent.opacity(0.10), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .keyboardShortcut("[", modifiers: .command)
            #endif
            .accessibilityLabel("返回 \(backLabel)")
            .accessibilityIdentifier("settingsSplitSubpageBack")

            Text(page.paneTitle)
                .font(.headline)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.02))
    }

    private func narrowPillButton(selection: SettingsRailSelection, title: String, icon: String, isSearching: Bool) -> some View {
        let active = !isSearching && selectedRail == selection
        return Button {
            selectedRail = selection
            preSearchSelectedRail = selection
            splitRightPages.removeAll()
            query = ""
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(active ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? Theme.accent.opacity(0.16) : Color.primary.opacity(0.05), in: Capsule())
                .foregroundStyle(active ? Theme.accent : .primary)
        }
        .buttonStyle(.plain)
    }

    private func railButton<Subtitle: View>(
        selection: SettingsRailSelection,
        title: String,
        icon: String,
        tint: Color,
        isSelected: Bool,
        @ViewBuilder subtitle: () -> Subtitle
    ) -> some View {
        Button {
            selectedRail = selection
            preSearchSelectedRail = selection
            splitRightPages.removeAll()
            query = ""
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(isSelected ? .white : tint)
                    .frame(width: 24, height: 24)
                    .background(
                        isSelected ? tint : tint.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                    subtitle()
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                isSelected ? Theme.accent.opacity(0.12) : Color.clear,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Unified Deduplicated Live Search Results (Chinese + Full Pinyin + Initials + Fuzzy)

    @ViewBuilder
    private func liveSearchResultsSections(search: SettingsSearch, isSplit: Bool, scrollProxy: ScrollViewProxy?) -> some View {
        let matchedItems = SettingsSearchItem.catalog(settings: settings).filter { item in
            search.matches(item.title) || search.matches(item.keywords) || search.matches(item.subtitle)
        }
        let matchedCategories = SettingsCategory.allCases.filter {
            search.matches($0.title) || search.matches($0.subtitle) || search.matches($0.searchTerms)
        }

        if !matchedItems.isEmpty {
            Section("匹配设置项") {
                ForEach(matchedItems) { item in
                    searchResultRow(item, isSplit: isSplit, scrollProxy: scrollProxy)
                }
            }
        }

        if !matchedCategories.isEmpty {
            Section("匹配分类") {
                ForEach(matchedCategories) { cat in
                    Button {
                        jumpToCategory(cat, isSplit: isSplit, scrollProxy: scrollProxy)
                    } label: {
                        HStack {
                            Label(cat.title, systemImage: cat.icon)
                                .foregroundStyle(.primary)
                            Spacer()
                            SettingsCategorySummaryText(category: cat)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if matchedItems.isEmpty && matchedCategories.isEmpty {
            Section { SettingsNoResults() }
        }
    }

    @ViewBuilder
    private func searchResultRow(_ item: SettingsSearchItem, isSplit: Bool, scrollProxy: ScrollViewProxy?) -> some View {
        switch item.kind {
        case .toggle(let keyPath):
            Toggle(isOn: Binding(
                get: { settings[keyPath: keyPath] },
                set: { settings[keyPath: keyPath] = $0 }
            )) {
                searchItemLabel(item)
            }
            .tint(Theme.accent)
        case .customToggle(let getter, let setter):
            Toggle(isOn: Binding(get: getter, set: setter)) {
                searchItemLabel(item)
            }
            .tint(Theme.accent)
        case .appStorageToggle(let key, let defaultValue):
            Toggle(isOn: Binding(
                get: { UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue },
                set: { UserDefaults.standard.set($0, forKey: key) }
            )) {
                searchItemLabel(item)
            }
            .tint(Theme.accent)
        case .downloadQualityPicker:
            Picker(selection: $settings.downloadQuality) {
                ForEach(DownloadQuality.allCases) { q in Text(q.displayName).tag(q) }
            } label: {
                searchItemLabel(item)
            }
        case .songTransitionPicker:
            let binding = Binding<SongTransitionMode>(
                get: { SongTransitionMode.current(from: settings) },
                set: { $0.apply(to: settings) }
            )
            Picker(selection: binding) {
                ForEach(SongTransitionMode.allCases) { mode in Text(mode.title).tag(mode) }
            } label: {
                searchItemLabel(item)
            }
        case .autoPlayPicker:
            #if os(iOS)
            VStack(alignment: .leading, spacing: 2) {
                AutoPlayModePickerRow(settings: settings)
                Text(item.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            #else
            Toggle(isOn: $settings.autoPlayOnLaunchEnabled) {
                searchItemLabel(item)
            }
            .tint(Theme.accent)
            #endif
        case .sheet(let sheet):
            Button {
                studioPresentation.activeSheet = sheet
            } label: {
                HStack {
                    searchItemLabel(item)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        case .page(let page):
            SettingsPageLink(page: page, title: LocalizedStringKey(item.title), systemImage: item.icon) {
                Text(item.subtitle)
            }
        case .customAction(let handler):
            Button(action: handler) {
                HStack {
                    searchItemLabel(item)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func searchItemLabel(_ item: SettingsSearchItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(item.title, systemImage: item.icon)
                .foregroundStyle(.primary)
            Text(item.subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func jumpToCategory(_ cat: SettingsCategory, isSplit: Bool, scrollProxy: ScrollViewProxy?) {
        query = ""
        if isSplit {
            selectedRail = .category(cat)
            preSearchSelectedRail = .category(cat)
        } else {
            expandedCategories.insert(cat)
            preSearchExpandedCategories = expandedCategories
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                withAnimation(.easeOut(duration: 0.22)) {
                    scrollProxy?.scrollTo(cat.id, anchor: .top)
                }
            }
        }
    }

    // MARK: - Shared Right Detail Pane (Mac / Wide iPad)

    @ViewBuilder
    private func detailPane(for selection: SettingsRailSelection) -> some View {
        SettingsPageForm {
            switch selection {
            case .all:
                ForEach(SettingsCategory.allCases) { cat in
                    if cat == .accountsLibrary {
                        MusicAccountsSection(presentation: accountsPresentation)
                    }
                    Section(cat.title) {
                        SettingsCategoryRows(
                            category: cat,
                            isSplitLayout: true,
                            studioPresentation: studioPresentation
                        )
                    }
                }
            case .category(let cat):
                if cat == .accountsLibrary {
                    MusicAccountsSection(presentation: accountsPresentation)
                }
                Section(cat.title) {
                    SettingsCategoryRows(
                        category: cat,
                        isSplitLayout: true,
                        studioPresentation: studioPresentation
                    )
                }
            }
        }
        #if os(macOS)
        .navigationTitle(selection.title)
        #endif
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

    private var featureControlsLink: some View {
        SettingsPageLink(page: .featureControls, title: "功能开关", systemImage: "switch.2") {
            FeatureControlsSummaryBadge()
        }
        .accessibilityIdentifier("settingsFeatureControls")
    }
}

private extension SettingsRailSelection {
    static let accountsLibraryRail: SettingsRailSelection = .category(.accountsLibrary)
}

/// Scoped leaf views for left-rail / search category summaries so `SettingsView`
/// itself never observes unrelated audio/account stores.
private struct SettingsCategorySummaryText: View {
    let category: SettingsCategory
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        switch category {
        case .playbackQuality:
            Text(settings.wifiPlaybackQuality.title)
        case .audioStudio:
            AudioStudioSummaryText(lowPowerMode: settings.lowPowerMode)
        case .lyricsStage:
            Text(settings.foliaKineticLyricsEnabled ? "Folia" : "经典歌词")
        case .devicesCar:
            #if os(iOS)
            Text(settings.bluetoothDeviceLyricsEnabled ? "蓝牙歌词开" : "仅歌名")
            #else
            Text(settings.bluetoothDrivingTriggerMode.shortTitle)
            #endif
        case .appearanceLayout:
            Text(settings.appearance.displayName)
        case .accountsLibrary:
            AccountsCompactSummaryText()
        case .sourcesPlugins:
            Text(settings.preferOriginPlatformSource ? "原平台优先" : "自定义源")
        case .storageSystem:
            Text(settings.lowPowerMode ? "轻量省电" : "增强版")
        }
    }
}

private struct AudioStudioSummaryText: View {
    let lowPowerMode: Bool
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var stemModels = StemModelManager.shared

    var body: some View {
        Text(lowPowerMode ? "省电暂停" : (studio.fxEnabled ? "音效已开" : (stemModels.aiStemsEnabled ? "分轨就绪" : "原声")))
    }
}

private struct AccountsCompactSummaryText: View {
    @ObservedObject private var accounts = MusicAccountManager.shared
    @ObservedObject private var aggregate = AggregateMode.shared

    var body: some View {
        Text("\(accounts.accounts.count) 账号 · \(aggregate.browsingProviders.count) 平台")
    }
}

struct AccountSummary: View {
    @ObservedObject private var accounts = MusicAccountManager.shared
    @ObservedObject private var aggregate = AggregateMode.shared

    var body: some View {
        Text("\(accounts.accounts.count) 个账号 · \(aggregate.browsingProviders.count) 个平台")
            .font(Theme.Typography.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
    }
}

/// Dedicated page for managing, signing in, switching, and reordering music platform accounts.
/// Keeps `MusicAccountsPresenter` outside the `Form` so QR logins survive background snapshots.
private struct MusicAccountsSettingsPage: View {
    @StateObject private var presentation = MusicAccountsPresentation()
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif

    var body: some View {
        VStack(spacing: 0) {
            SettingsPageForm {
                MusicAccountsSection(presentation: presentation)
            }
            #if os(iOS)
            .environment(\.editMode, $editMode)
            #endif
        }
        .modifier(MusicAccountsPresenter(presentation: presentation))
        .settingsPageTitle("音乐账号")
    }
}

/// The page behind `Destination.settings(_:)`.
struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .accounts: MusicAccountsSettingsPage()
        case .general: GeneralSettingsPage()
        case .customBackground: CustomBackgroundSettingsPage()
        #if os(iOS)
        case .widget: WidgetSettingsPage()
        case .widgetSpin: WidgetSpinSettingsPage()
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
        case .audioSourcePreferences: AudioSourcePreferencesPage()
        case .lyricsSourcePreferences: LyricsSourcePreferencesPage()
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
        case .subpage(let sub, let focusID): SettingsSubpageView(subpage: sub, focusID: focusID)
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
    @Environment(\.openSettingsPage) private var openSettingsPage
    #if os(macOS)
    @Environment(\.openDestination) private var openDestination
    #endif

    var body: some View {
        #if os(macOS)
        Button {
            if let openSettingsPage {
                openSettingsPage(page)
            } else {
                openDestination(.settings(page))
            }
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
        if let openSettingsPage {
            Button {
                openSettingsPage(page)
            } label: {
                HStack {
                    Label(title, systemImage: systemImage)
                    Spacer()
                    status.font(Theme.Typography.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
        } else {
            NavigationLink(value: Destination.settings(page)) {
                HStack {
                    Label(title, systemImage: systemImage)
                    Spacer()
                    status.font(Theme.Typography.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .pageFormNavigationRow()
        }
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
struct SyncSettingsLink: View {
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
struct AutoPlayModePickerRow: View {
    @ObservedObject var settings: SettingsManager
    @AppStorage(HostFeature.resumeOnReturn.key) private var resumeOnReturn = false

    private var selection: Binding<AutoPlayModeOption> {
        Binding {
            AutoPlayModeOption.current(
                autoPlayOnLaunch: settings.autoPlayOnLaunchEnabled,
                resumeOnReturn: resumeOnReturn
            )
        } set: { mode in
            let flags = mode.resolvedFlags()
            settings.autoPlayOnLaunchEnabled = flags.autoPlayOnLaunch
            resumeOnReturn = flags.resumeOnReturn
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
                            if settings.iosBottomBarStyle == .safariCompact {
                                settingsToggleRow(
                                    "底栏显示独立「搜索」按钮",
                                    detail: "默认关闭以保持极简对称胶囊（仍可上滑胶囊进入探索与搜索）。开启后在音乐库旁显示搜索圆钮。",
                                    isOn: $settings.safariBarShowSearchButton
                                )
                            }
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
                    detail: "合并已启用平台的私人 FM、日推、汽水偏好与猜你喜欢，去重后随机播放。",
                    isOn: $settings.aggregateRoamingEnabled
                )
                if settings.aggregateRoamingEnabled {
                    Button {
                        showRoamingConfig = true
                    } label: {
                        HStack {
                            Label("配置漫游平台与模式（含汽水口味）", systemImage: "dot.radiowaves.left.and.right")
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
                Button {
                    Task {
                        let summary = await PlatformCloudSyncManager.shared.syncAllBidirectional(forcePull: true)
                        ToastCenter.shared.show(summary)
                    }
                } label: {
                    HStack {
                        Label("双向同步汽水及各平台听歌时长与喜好", systemImage: "arrow.triangle.2.circlepath.circle")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("已记 \(QishuiPlayedMediaStore.shared.items.count) 首")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
    @State private var showClearMemoryConfirm = false

    var body: some View {
        // Alerts hang off the container, not the Form, so they survive List updates.
        VStack(spacing: 0) {
            SettingsPageForm {
                CustomSourcesSection(presentation: presentation)
                SourceRepositorySection()
                Section {
                    Button(role: .destructive) {
                        showClearMemoryConfirm = true
                    } label: {
                        HStack {
                            Label("清除单曲音源记忆", systemImage: "arrow.counterclockwise")
                            Spacer()
                            Text("\(trackSourcePrefs.count) 首")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .disabled(trackSourcePrefs.count == 0)
                    .accessibilityIdentifier("clearTrackSourceMemoryButton")
                } header: {
                    Text("单曲音源记忆")
                } footer: {
                    Text("清除后将忘记每首歌记住的首选音源，下次播放按当前音源优先级重新解析，不影响已下载歌曲与自定义音源。")
                }
            }
            .filePickerHost(fileImporter)
        }
        .modifier(CustomSourcesPresenter(presentation: presentation))
        .confirmationDialog("清除全部单曲音源记忆？", isPresented: $showClearMemoryConfirm, titleVisibility: .visible) {
            Button("确认清除（\(trackSourcePrefs.count) 首）", role: .destructive) {
                trackSourcePrefs.clearAll()
                ToastCenter.shared.show("已清除全部单曲音源记忆")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除已记住的 \(trackSourcePrefs.count) 首单曲首选音源记录，下次播放时按当前音源优先级重新解析。不会删除已下载歌曲或自定义音源配置。")
        }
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
struct BottomBarLyricColorPickerRow: View {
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
