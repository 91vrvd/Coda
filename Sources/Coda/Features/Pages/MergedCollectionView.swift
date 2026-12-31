import SwiftUI

// MARK: - 2×2 Platform Cover Collage

/// Apple Music-inspired 2×2 cover mosaic for the unified cross-platform playlist.
struct MergedCollectionCoverCollage: View {
    let coverURLs: [String]
    let size: CGFloat
    var cornerRadius: CGFloat = Theme.Radius.cover

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.accent.opacity(0.92), Color.pink.opacity(0.75), Color.indigo.opacity(0.85)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if coverURLs.count >= 4 {
                let half = size / 2
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        tile(coverURLs[0], width: half, height: half)
                        tile(coverURLs[1], width: half, height: half)
                    }
                    HStack(spacing: 0) {
                        tile(coverURLs[2], width: half, height: half)
                        tile(coverURLs[3], width: half, height: half)
                    }
                }
            } else if let first = coverURLs.first {
                tile(first, width: size, height: size)
            } else {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }

            // Subtle heart emblem in bottom-right corner so the merged favorites identity is instant.
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: "heart.fill")
                        .font(.system(size: max(10, size * 0.14), weight: .bold))
                        .foregroundStyle(.white)
                        .padding(max(4, size * 0.06))
                        .background(Theme.accent.opacity(0.92), in: Circle())
                        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                        .padding(max(4, size * 0.06))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
    }

    @ViewBuilder
    private func tile(_ rawURL: String, width: CGFloat, height: CGFloat) -> some View {
        let resized = rawURL.resizedImageURL(width > 120 ? 384 : 180)
        CachedAsyncImage(url: resized)
            .frame(width: width, height: height)
            .clipped()
    }
}

// MARK: - Pinned Library Entry Card (macOS + iOS)

/// Compact pinned entry at the top of Library opening the unified cross-platform favorites playlist.
struct MergedCollectionLibraryBanner: View {
    @ObservedObject private var store = MergedCollectionStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.openDestination) private var openDestination
    @State private var showManageSheet = false

    private var player: PlayerService { .shared }

    var body: some View {
        let providers = store.contributingProviders
        HStack(spacing: 14) {
            Button {
                openDestination(.mergedCollection)
            } label: {
                HStack(spacing: 14) {
                    MergedCollectionCoverCollage(
                        coverURLs: store.collageCoverURLs,
                        size: 62,
                        cornerRadius: 12
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("全平台收藏歌单")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if store.isSyncing {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Text("同步跟随")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent.opacity(0.14), in: Capsule())
                            }
                        }

                        Text(store.summaryLine)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if !providers.isEmpty {
                            HStack(spacing: 5) {
                                ForEach(providers) { provider in
                                    PlatformMark(provider: provider, size: 14)
                                }
                                Text(store.sortMode.title)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                if !store.tracks.isEmpty {
                    Button {
                        player.play(tracks: store.tracks, source: .none, context: .mergedFavorites, isRecommendation: false)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Theme.accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("播放全平台收藏歌单")
                    .accessibilityLabel("播放全平台收藏歌单")
                }

                Button {
                    showManageSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("管理要融合的平台歌单")
                .accessibilityLabel("管理要融合的平台歌单")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.7)
        )
        .sheet(isPresented: $showManageSheet) {
            MergedCollectionManageSheet()
        }
        .task {
            if settings.mergedCollectionEnabled && store.tracks.isEmpty && !store.isSyncing {
                store.scheduleAutoSync(force: false, delayNanoseconds: 450_000_000)
            }
        }
    }
}

// MARK: - Full Unified Playlist Detail Page

struct MergedCollectionDetailView: View {
    @ObservedObject private var store = MergedCollectionStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var aggregate = AggregateMode.shared
    @State private var filterText = ""
    @State private var selectedProvider: MusicProvider?
    @State private var temporaryAlphabetSort = false
    @State private var showManageSheet = false
    @State private var searchFocused = false
    @State private var cachedDisplayedTracks: [Track] = []
    @State private var cachedRowIDs: [String] = []
    @State private var cachedAlphaIndex: AlphabetIndexData?
    @State private var cachedComputeKey = ""

    private let player = PlayerService.shared
    private var phoneLayout = PhonePageLayout()

    private var currentComputeKey: String {
        "\(store.tracks.count)|\(store.tracks.first?.id ?? 0)|\(store.tracks.last?.id ?? 0)|\(selectedProvider?.rawValue ?? "all")|\(filterText)|\(store.sortMode.rawValue)|\(temporaryAlphabetSort)"
    }

    private func computeDisplayed() -> (tracks: [Track], rowIDs: [String], alphaIndex: AlphabetIndexData?) {
        var list = store.tracks
        if let provider = selectedProvider {
            list = list.filter { $0.provider == provider }
        }
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            list = list.filter {
                $0.name.localizedStandardContains(q)
                    || $0.artistNames.localizedStandardContains(q)
                    || $0.album.name.localizedStandardContains(q)
                    || $0.provider.name.localizedStandardContains(q)
            }
        }
        if temporaryAlphabetSort && store.sortMode != .trackTitle {
            list = PlaylistTrackSort.songName.sorted(list)
        }
        let rowIDs = list.map { "\($0.provider.rawValue):\($0.id)" }
        let isAlphabetSorted = store.sortMode == .trackTitle || temporaryAlphabetSort
        let alphaIndex: AlphabetIndexData? = isAlphabetSorted
            ? PlaylistTrackSort.songName.alphabetIndexData(for: list, filter: filterText, rowIDs: rowIDs)
            : AlphabetIndexData.fromTracks(list, filter: filterText, rowIDs: rowIDs, requiresAlphabetSort: true)
        return (list, rowIDs, alphaIndex)
    }

    private func refreshDisplayedCacheIfNeeded() {
        let key = currentComputeKey
        guard key != cachedComputeKey else { return }
        let result = computeDisplayed()
        cachedDisplayedTracks = result.tracks
        cachedRowIDs = result.rowIDs
        cachedAlphaIndex = result.alphaIndex
        cachedComputeKey = key
    }

    var body: some View {
        let key = currentComputeKey
        let hasCache = (key == cachedComputeKey)
        let computed = hasCache
            ? (tracks: cachedDisplayedTracks, rowIDs: cachedRowIDs, alphaIndex: cachedAlphaIndex)
            : computeDisplayed()
        let displayed = computed.tracks
        let rowIDs = computed.rowIDs
        let alphaIndex = computed.alphaIndex
        SongCollectionSplitPage(
            alphabetIndex: alphaIndex,
            onRequestAlphabetSort: { temporaryAlphabetSort = true }
        ) {
            headerView(displayedTracks: displayed)
        } content: {
            VStack(alignment: .leading, spacing: Theme.Spacing.component) {
                platformFilterStrip
                    .padding(.horizontal, Theme.Layout.contentInset)

                if temporaryAlphabetSort && store.sortMode != .trackTitle {
                    HStack(spacing: 8) {
                        Image(systemName: "textformat.abc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text("已按歌名临时排序")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复原排序") {
                            withAnimation(.snappy(duration: 0.2)) {
                                temporaryAlphabetSort = false
                            }
                        }
                        .font(Theme.Typography.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, Theme.Layout.contentInset)
                }

                if let error = store.lastError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer()
                        Button("重试") { Task { await store.syncNow(force: true) } }
                            .font(Theme.Typography.caption.weight(.semibold))
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, Theme.Layout.contentInset)
                }

                if store.isSyncing && store.tracks.isEmpty {
                    MusicLibraryLoadingView(rowsPerColumn: 8)
                } else if displayed.isEmpty {
                    emptyStateView
                } else {
                    MusicTrackPanel(
                        tracks: displayed,
                        rowIDs: rowIDs,
                        source: .none,
                        context: selectedProvider == nil ? .mergedFavorites : nil,
                        playbackQueue: displayed,
                        showsLikeButton: true
                    )
                }
            }
        }
        .modifier(DetailArtworkBackground(artworkURL: store.collageCoverURLs.first))
        .musicLibraryNavigationTitle(String(localized: "全平台收藏歌单"), enabled: true)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .sheet(isPresented: $showManageSheet) {
            MergedCollectionManageSheet()
        }
        .onChange(of: settings.mergedCollectionSortModeRaw) { _ in
            temporaryAlphabetSort = false
            refreshDisplayedCacheIfNeeded()
        }
        .onChange(of: filterText) { _ in refreshDisplayedCacheIfNeeded() }
        .onChange(of: selectedProvider) { _ in refreshDisplayedCacheIfNeeded() }
        .onChange(of: temporaryAlphabetSort) { _ in refreshDisplayedCacheIfNeeded() }
        .onChange(of: store.tracks.count) { _ in refreshDisplayedCacheIfNeeded() }
        .onAppear {
            refreshDisplayedCacheIfNeeded()
        }
        .task {
            await store.syncNow(force: store.tracks.isEmpty)
            refreshDisplayedCacheIfNeeded()
        }
    }

    private func headerView(displayedTracks: [Track]) -> some View {
        VStack(alignment: phoneLayout.isEnabled ? .center : .leading, spacing: 14) {
            PlaylistSearchBar(text: $filterText, isFocused: $searchFocused, placeholder: "在全平台收藏中搜索歌名、歌手或平台")
                .padding(.horizontal, phoneLayout.isEnabled ? phoneLayout.contentInset : 0)

            HStack(alignment: .center, spacing: 18) {
                MergedCollectionCoverCollage(
                    coverURLs: store.collageCoverURLs,
                    size: phoneLayout.isEnabled ? 112 : 168,
                    cornerRadius: 16
                )
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("全平台收藏歌单")
                            .font(phoneLayout.isEnabled ? .title3.bold() : .title2.bold())
                            .lineLimit(2)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text(settings.mergedCollectionIncludeAllLiked ? "默认融合全部喜欢 · 自动同步跟随" : "自定义歌单融合 · 自动同步跟随")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text(store.summaryLine + (store.lastSyncedAt.map { " · 更新于 \(Self.timeFormatter.string(from: $0))" } ?? ""))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)

                    if !store.activeSources.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(store.activeSources.prefix(6)) { src in
                                    HStack(spacing: 4) {
                                        PlatformMark(provider: src.provider, size: 12)
                                        Text(src.name)
                                            .font(.caption2.weight(.medium))
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                                }
                                if store.activeSources.count > 6 {
                                    Text("+\(store.activeSources.count - 6)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, phoneLayout.isEnabled ? phoneLayout.contentInset : 0)

            actionBar(displayedTracks: displayedTracks)
                .padding(.horizontal, phoneLayout.isEnabled ? phoneLayout.contentInset : 0)
        }
        .padding(.vertical, 12)
    }

    private func actionBar(displayedTracks: [Track]) -> some View {
        HStack(spacing: 10) {
            Button {
                guard !displayedTracks.isEmpty else { return }
                player.play(tracks: displayedTracks, source: .none, context: selectedProvider == nil ? .mergedFavorites : nil, isRecommendation: false)
            } label: {
                Label("播放全部", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(displayedTracks.isEmpty)

            Button {
                guard !displayedTracks.isEmpty else { return }
                player.playShuffled(tracks: displayedTracks, source: .none, context: selectedProvider == nil ? .mergedFavorites : nil, isRecommendation: false)
            } label: {
                Label("随机", systemImage: "shuffle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(height: 40)
                    .padding(.horizontal, 14)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(displayedTracks.isEmpty)

            Button {
                showManageSheet = true
            } label: {
                Label("管理歌单", systemImage: "checklist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(height: 40)
                    .padding(.horizontal, 14)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                Task { await store.syncNow(force: true) }
            } label: {
                Group {
                    if store.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(store.isSyncing)
            .help("立即同步全部已选歌单")
        }
    }

    @ViewBuilder
    private var platformFilterStrip: some View {
        let providers = store.contributingProviders
        let counts = store.providerTrackCounts
        if providers.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "全部", count: store.tracks.count, provider: nil)
                    ForEach(providers) { provider in
                        filterChip(title: provider.name, count: counts[provider] ?? 0, provider: provider)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func filterChip(title: String, count: Int, provider: MusicProvider?) -> some View {
        let active = selectedProvider == provider
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                selectedProvider = provider
            }
        } label: {
            HStack(spacing: 5) {
                if let provider {
                    PlatformMark(provider: provider, size: 14)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(active ? .white.opacity(0.85) : .secondary)
            }
            .foregroundStyle(active ? .white : .primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(active ? Theme.accent : Color.primary.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            EmptyStateView(
                icon: filterText.isEmpty ? "heart.text.square" : "magnifyingglass",
                title: filterText.isEmpty ? "暂无可展示的融合歌曲" : "没有找到匹配歌曲",
                subtitle: filterText.isEmpty
                    ? "请先登录至少一个音乐平台，或点击「管理歌单」勾选要融入的歌单"
                    : "试试更换搜索关键词或切换上方平台筛选"
            )
            if filterText.isEmpty {
                HStack(spacing: 12) {
                    Button("管理融合歌单") { showManageSheet = true }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                    Button("立即同步") { Task { await store.syncNow(force: true) } }
                        .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

// MARK: - Manage Sheet (opened from Library / Detail View)

struct MergedCollectionManageSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                MergedCollectionSettingsSections(includeChorusSection: false)
                    .pageFormRows()
            }
            .pageFormStyle()
            .navigationTitle("管理融合歌单")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 540)
        #endif
    }
}

// MARK: - Unified Settings Content (Merged Collection + Chorus Preview Auto-Play)

struct MergedCollectionSettingsSections: View {
    var includeChorusSection = true

    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var store = MergedCollectionStore.shared
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared
    @ObservedObject private var aggregate = AggregateMode.shared

    var body: some View {
        if includeChorusSection {
            chorusPreviewSection
        }
        mergedCollectionCoreSection
        if settings.mergedCollectionEnabled {
            mergedPlaylistPickerSections
        }
    }

    // MARK: - Chorus Preview Auto-Play Section

    private var chorusPreviewSection: some View {
        let scopeBinding = Binding<ChorusPreviewScope>(
            get: { ChorusPreviewScope(rawValue: settings.chorusPreviewScopeRaw) ?? .all },
            set: { settings.chorusPreviewScopeRaw = $0.rawValue }
        )
        let durationDoubleBinding = Binding<Double>(
            get: { Double(settings.chorusPreviewDurationSeconds) },
            set: { settings.chorusPreviewDurationSeconds = Int($0.rounded()) }
        )

        return Section {
            Toggle(isOn: $settings.chorusPreviewModeEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("开启高潮速听连播模式")
                    Text("切歌或听推荐时直接跳到歌曲高潮段落，播满设定时长后自动切到下一首歌的高潮继续播放")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Picker("生效范围", selection: scopeBinding) {
                ForEach(ChorusPreviewScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("自定义高潮播放时长")
                    Spacer()
                    Text("\(settings.chorusPreviewDurationSeconds) 秒")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                }

                HStack(spacing: 8) {
                    ForEach(SettingsManager.chorusPreviewDurationPresets, id: \.self) { sec in
                        let selected = settings.chorusPreviewDurationSeconds == sec
                        Button {
                            settings.chorusPreviewDurationSeconds = sec
                        } label: {
                            Text(sec == 60 ? "1 分钟" : "\(sec) 秒")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(selected ? .white : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? Theme.accent : Color.primary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 12) {
                    Text("10s")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Slider(value: durationDoubleBinding, in: 10...180, step: 5)
                        .tint(Theme.accent)
                    Text("180s")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Stepper(
                    "微调时长（每次 ±5 秒）",
                    value: $settings.chorusPreviewDurationSeconds,
                    in: SettingsManager.chorusPreviewDurationRange,
                    step: 5
                )
                .font(Theme.Typography.caption)
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 6) {
                Label("播放页「🔥 火苗」快捷手势说明", systemImage: "hand.tap.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("• 轻点 🔥 火苗：一键直达当前歌曲高潮段落")
                    Text("• 手机长按 / 电脑右键 🔥 火苗：直接弹出快捷列表，可一键开关「高潮速听连播」、切换「本首听完整版」，或快速切换 15 秒 / 30 秒 / 45 秒 / 1 分钟 / 90 秒连播时长")
                    Text("• 适用页面：普通听歌页、Folia 动态歌词底栏、车载驾驶模式及推荐页顶部「高潮速听」胶囊均支持")
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } header: {
            Label("音乐高潮速听连播", systemImage: "flame.fill")
        } footer: {
            Text("\(scopeBinding.wrappedValue.subtitle)。速听中途如果听中某首歌，把进度条拖离高潮段或长按/右键 🔥 火苗点「本首听完整版」即可安心听完这首，切下一首自动恢复高潮速听。")
        }
    }

    // MARK: - Merged Collection Core Controls

    private var mergedCollectionCoreSection: some View {
        let sortBinding = Binding<MergedCollectionSortMode>(
            get: { store.sortMode },
            set: { settings.mergedCollectionSortModeRaw = $0.rawValue }
        )

        return Section {
            Toggle(isOn: $settings.mergedCollectionEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("启用全平台收藏歌单（同步跟随）")
                    Text("在音乐库顶部生成一张跨平台统一收藏歌单，自动汇聚并同步跟随所选歌单的变化")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if settings.mergedCollectionEnabled {
                Toggle(isOn: $settings.mergedCollectionIncludeAllLiked) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("默认融合全部已登录平台的「我喜欢的音乐」")
                        Text("开启后自动把网易云、QQ、汽水、酷狗、Spotify 等所有已登录平台的喜欢歌单融为一体，并在点红心或新登平台时自动同步跟随")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)

                Toggle(isOn: $settings.mergedCollectionDedupSameSong) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("跨平台同名同歌手智能去重")
                        Text("同一首歌在多个平台都收藏时自动合并去重，优先保留高优先级平台音源")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)

                Picker("歌曲混排方式", selection: sortBinding) {
                    ForEach(MergedCollectionSortMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前已融合")
                            .font(.subheadline)
                        Text(store.summaryLine)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("立即同步") {
                            Task { await store.syncNow(force: true) }
                        }
                    }
                }

                Button("恢复默认（仅融合全部平台「我喜欢的音乐」）") {
                    store.resetToDefaultLikedOnly()
                    ToastCenter.shared.show("已恢复为默认融合全部平台喜欢歌单")
                }
                .foregroundStyle(Theme.accent)
            }
        } header: {
            Label("全平台收藏歌单", systemImage: "heart.text.square.fill")
        }
    }

    // MARK: - Per-Platform Playlist Selector

    @ViewBuilder
    private var mergedPlaylistPickerSections: some View {
        let groups = store.availablePlaylistsByProvider()
        if groups.isEmpty {
            Section("选择要融合的歌单") {
                Text("请先登录至少一个音乐平台账号并等待歌单加载完成。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(groups, id: \.provider) { group in
                Section {
                    ForEach(group.playlists) { ref in
                        let checked = store.isSelected(ref)
                        Button {
                            store.togglePlaylist(ref)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 19))
                                    .foregroundStyle(checked ? Theme.accent : Color.secondary.opacity(0.5))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(ref.name)
                                            .font(.subheadline.weight(checked ? .semibold : .regular))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if ref.isLikedPlaylist {
                                            Text("喜欢 · 默认跟随")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Theme.accent)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(Theme.accent.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    Text("\(ref.trackCount) 首歌曲")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    HStack(spacing: 6) {
                        PlatformMark(provider: group.provider, size: 15)
                        Text("\(group.provider.name) · 勾选要融入的歌单")
                    }
                }
            }
        }
    }
}
