import SwiftUI

struct PlaylistSearchActionKey: LayoutValueKey {
    static let defaultValue = false
}

/// Fill one horizontal bar. Text controls share the available width while
/// icon-only actions retain a compact hit target; search participates in the row.
struct PlaylistActionLayout: Layout {
    var spacing: CGFloat

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        guard !subviews.isEmpty else { return [] }
        let gap = min(spacing, width / CGFloat(max(1, subviews.count * 4)))
        let icons = subviews.map { !$0[PlaylistSearchActionKey.self] && $0.sizeThatFits(.unspecified).width <= 44 }
        let iconCount = icons.filter { $0 }.count
        let flexibleCount = subviews.count - iconCount
        let usable = max(0, width - gap * CGFloat(subviews.count - 1))
        let iconWidth = min(44, usable / CGFloat(subviews.count))
        let flexibleWidth = flexibleCount > 0
            ? max(0, usable - CGFloat(iconCount) * iconWidth) / CGFloat(flexibleCount) : iconWidth
        var x: CGFloat = 0
        return icons.map { icon in
            let itemWidth = icon ? iconWidth : flexibleWidth
            defer { x += itemWidth + gap }
            return CGRect(x: x, y: 0, width: itemWidth, height: 44)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealWidth = subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width }
            + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: max(1, proposal.width ?? idealWidth), height: subviews.isEmpty ? 0 : 44)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY),
                       anchor: .center, proposal: ProposedViewSize(frame.size))
        }
    }
}


struct PlaylistDetailView: View {
    let playlistID: Int
    var isLikedList = false
    var recommendationContext: RecommendationContext?
    var onDeleted: (() -> Void)?

    @State private var refreshGate = PanelRefreshGate()
    @StateObject private var model: PlaylistContent
    @ObservedObject private var downloadNetwork = DownloadNetworkChromeState.shared
    // This page only sends playback commands; individual rows observe playback.
    private let player = PlayerService.shared
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var localFavorites = LocalFavoritesStore.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @State private var showFullDescription = false
    @State private var isSubscribing = false
    @State private var isDeleting = false
    @State private var confirmDelete = false
    @State private var showRename = false
    @State private var isRenaming = false
    @State private var playlistName = ""
    @State private var isSelectingTracks = false
    @State private var selectedTrackIDs: Set<Int> = []
    @State private var confirmBatchRemove = false
    @State private var isBatchRemoving = false
    @State private var showBatchAddToPlaylist = false
    @Environment(\.dismiss) private var dismiss
    @State private var searchFocused = false
    #if os(iOS)
    @State private var showSearch = false
    #endif

    init(playlistID: Int, isLikedList: Bool = false, recommendationContext: RecommendationContext? = nil, onDeleted: (() -> Void)? = nil) {
        self.playlistID = playlistID
        self.isLikedList = isLikedList
        self.recommendationContext = recommendationContext
        self.onDeleted = onDeleted
        _model = StateObject(wrappedValue: PlaylistContent(playlistID: playlistID))
    }

    /// Account metadata is already available when the sidebar opens liked songs.
    /// Keep its real header mounted while the async snapshot/network load fills
    /// in the tracks, rather than swapping a skeleton for a different hierarchy.
    private var displayedDetail: PlaylistDetail? {
        if model.loadedScope == account.offlineScope, var detail = model.detail {
            // A renamed playlist shows its new name before the detail reloads.
            if let summary = account.createdPlaylists(on: provider).first(where: { $0.id == playlistID }) {
                detail.name = summary.name
            }
            return detail
        }
        guard account.authenticatedAccountID != nil,
              let summary = account.userPlaylists.first(where: { $0.id == playlistID }),
              isLikedList || summary.isLikedSongsList else { return nil }
        return PlaylistDetail(summary: summary)
    }

    private var isOwnPlaylist: Bool {
        guard provider == account.provider else {
            return AggregateMode.shared.owns(creatorID: displayedDetail?.creator?.userId, on: provider)
        }
        guard let userID = account.profile?.userId else { return false }
        return displayedDetail?.creator?.userId == userID
    }

    /// The platform this playlist belongs to.
    private var provider: MusicProvider { account.provider(for: playlistID) }

    private var isLikedPlaylist: Bool {
        isLikedList || (displayedDetail?.specialType == 5 && isOwnPlaylist)
    }

    private var isCompact: Bool { phoneLayout.isEnabled }
    private var isOffline: Bool { downloadNetwork.network.isKnown && !downloadNetwork.network.connected }

    var phoneLayout = PhonePageLayout()
    private var usesPhoneHeader: Bool { phoneLayout.isEnabled }

    private var supportsPlaylistSearch: Bool {
        #if os(iOS)
        return true
        #else
        return false
        #endif
    }

    private var isSearchActive: Bool {
        #if os(iOS)
        return supportsPlaylistSearch && showSearch
        #else
        return false
        #endif
    }

    var body: some View {
        ScrollViewReader { proxy in
            onlineContent
                .panelRefresh(key: "playlist:\(playlistID):\(account.libraryRevision):\(downloadNetwork.network.isKnown):\(downloadNetwork.network.connected)") {
                    await loadPlaylist(force: $0)
                }

        }
        .phoneCoverFlow(title: displayedDetail?.name ?? "", tracks: model.loadedScope == account.offlineScope ? playable : [],
                        isLoading: model.isLoading, cover: displayedDetail?.coverURL, source: displayedDetail?.playSource ?? .playlist(playlistID),
                        context: displayedDetail.map { .playlist(id: playlistID, name: $0.name) })
        .onAppear {
            RecentCollectionHistory.shared.rememberCover(kind: .playlist, id: playlistID, coverURL: displayedDetail?.coverURL)
        }
        .onChange(of: displayedDetail?.coverURL) { cover in
            RecentCollectionHistory.shared.rememberCover(kind: .playlist, id: playlistID, coverURL: cover)
        }
        .confirmationDialog("删除歌单？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除歌单", role: .destructive) { deletePlaylist() }
            Button("取消", role: .cancel) {}
        } message: { Text("歌单将从当前音乐账户中删除。") }
        .alert("重命名歌单", isPresented: $showRename) {
            TextField("歌单名称", text: $playlistName)
            Button("保存") { renamePlaylist() }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(
            "从歌单中移除已选的 \(selectedTrackIDs.count) 首歌曲？",
            isPresented: $confirmBatchRemove,
            titleVisibility: .visible
        ) {
            Button("移除 \(selectedTrackIDs.count) 首歌曲", role: .destructive) {
                batchRemoveSelectedTracks()
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showBatchAddToPlaylist) {
            BatchAddToPlaylistSheet(
                tracks: selectedOrderedTracks,
                provider: provider,
                excludingPlaylistID: playlistID
            ) {
                exitSelectionMode()
            }
            .environmentObject(account)
            .modifier(FollowsAppAppearance())
        }
        .safeAreaInset(edge: .bottom) {
            if isSelectingTracks, let detail = displayedDetail {
                playlistSelectionToolbar(detail: detail)
            }
        }
    }

    private func renamePlaylist() {
        guard !isRenaming, !isDeleting, isOwnPlaylist, !isLikedPlaylist else { return }
        let name = playlistName
        isRenaming = true
        Task {
            defer { isRenaming = false }
            do {
                let verified = try await MusicProviderContext.scope(provider) {
                    try await PlatformCatalogStore.shared.renamePlaylist(id: playlistID, name: name)
                }
                model.detail?.name = verified
                ToastCenter.shared.show("歌单已重命名")
            } catch { ToastCenter.shared.show(error.localizedDescription) }
        }
    }

    private func deletePlaylist() {
        guard !isDeleting, isOwnPlaylist, !isLikedPlaylist else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await MusicLibrary.deletePlaylist(id: playlistID)
                await account.refreshLibrary()
                ToastCenter.shared.show("歌单已删除")
                if let onDeleted { onDeleted() } else { dismiss() }
            } catch { ToastCenter.shared.show("删除失败：\(error.localizedDescription)") }
        }
    }

    private func loadPlaylist(force: Bool = true) async {
        if force { refreshGate.invalidate() }
        let key = "\(playlistID):\(account.offlineScope ?? "pending"):\(account.libraryRevision):\(isOffline)"
        guard let ticket = refreshGate.begin(key: key, lifetime: 300, force: force) else { return }
        let allowNetwork = force || !isOffline
        await model.load(allowNetwork: allowNetwork,
                         summary: account.userPlaylists.first { $0.id == playlistID })
        refreshGate.finish(ticket, success: allowNetwork && model.errorMessage == nil && model.detail != nil)
    }

    @ViewBuilder
    private var onlineContent: some View {
        Group {
            if let detail = displayedDetail {
                let filteredTracks = model.loadedScope == account.offlineScope ? model.filteredTracks : []
                let hasSearchQuery = !model.filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let alphaIndex = model.loadedScope == account.offlineScope ? model.alphabetIndex : nil
                SongCollectionSplitPage(alphabetIndex: alphaIndex, onRequestAlphabetSort: { model.applyTemporarySortOrder(.songName) }) {
                    collectionHeader(detail)
                } content: {
                    #if os(iOS)
                    if isSearchActive && !usesPhoneHeader {
                        HStack(spacing: Theme.Spacing.tight) {
                            PlaylistSearchField(text: $model.filter, isFocused: $searchFocused)
                            Button("取消") {
                                model.filter = ""
                                searchFocused = false
                                withAnimation(AppAnimation.standard) { showSearch = false }
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, Theme.Spacing.small)
                        }
                        .frame(height: 52)
                        .padding(.horizontal, isCompact ? 8 : Theme.Layout.contentInset - 8)
                        .padding(.top, Theme.Spacing.small)
                        .transition(.opacity)
                    }

                    if supportsPlaylistSearch && hasSearchQuery {
                        HStack {
                            Text("找到 \(filteredTracks.count) 首匹配歌曲")
                            if !isSearchActive {
                                Spacer()
                                Button("清空搜索") { model.filter = "" }
                            }
                        }
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Theme.Layout.contentInset)
                        .padding(.top, isCompact ? 0 : Theme.Spacing.component)
                    }
                    #endif

                    if hasSearchQuery && filteredTracks.isEmpty && !model.isLoading && !model.isLoadingMore && model.errorMessage == nil {
                        EmptyStateView(icon: "magnifyingglass", title: "没有匹配的歌曲",
                                       subtitle: "试试其他歌名、歌手或专辑")
                            .frame(minHeight: 180)
                    }

                    if !filteredTracks.isEmpty {
                        MusicTrackPanel(
                            tracks: filteredTracks,
                            source: detail.playSource,
                            context: .playlist(id: playlistID, name: detail.name),
                            playbackQueue: playable,
                            showsLikeButton: true,
                            showsMoreMenu: !isSelectingTracks,
                            removableFromPlaylistID: isOwnPlaylist ? playlistID : nil,
                            onRemoved: { track in Task { await model.remove(track) } },
                            recommendationContext: recommendationContext,
                            onRecommendationReduced: { model.replaceRecommendation($0, with: $1) },
                            selection: isSelectingTracks ? $selectedTrackIDs : nil
                        )
                    }

                    playlistStatus(detail)
                }
            } else if model.isLoading {
                SongCollectionSplitPage {
                    loadingHeader
                } content: {
                    MusicLibraryLoadingView()
                }
            } else {
                ScenePreservingScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                        if isOffline {
                            EmptyStateView(icon: "music.note.list", title: "联网后载入歌曲")
                                .frame(minHeight: 400)
                        } else {
                            ErrorStateView(message: model.errorMessage ?? String(localized: "无法加载歌单，请重试")) {
                                Task { await loadPlaylist() }
                            }
                            .frame(minHeight: 400)
                        }
                        PlayerClearanceSpacer()
                    }
                }
            }
        }
        #if os(iOS)
        .environment(\.hidesTopScrollEdgeGlass, usesPhoneHeader)
        .ignoresSafeArea(edges: usesPhoneHeader ? .top : [])
        #endif
        .id("playlistTop")
        .loadingCrossfade(model.isLoading)
        .modifier(DetailArtworkBackground(artworkURL: displayedDetail?.coverURL))
        .musicLibraryNavigationTitle(displayedDetail?.name ?? String(localized: "歌单"), enabled: true)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .modifier(DetailSearchOverlayModifier(enabled: usesPhoneHeader, isPresented: $showSearch, text: $model.filter, prompt: String(localized: "在歌单中搜索")))
        .toolbar {
            if usesPhoneHeader, let detail = displayedDetail {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                                showSearch = true
                            }
                        } label: {
                            Label("在歌单中搜索", systemImage: "magnifyingglass")
                        }
                        playlistMoreMenuItems(detail)
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .tint(.primary)
                    .accessibilityLabel("更多操作")
                    .accessibilityIdentifier("playlistMoreActions")
                }
            }
        }
        #endif
        .sheet(isPresented: $showFullDescription) {
            ScenePreservingScrollView {
                Text(displayedDetail?.description ?? "")
                    .padding(Theme.Spacing.page)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            #endif
        }
    }

    @ViewBuilder
    private func playlistStatus(_ detail: PlaylistDetail) -> some View {
        if model.isLoading || model.isLoadingMore {
            MusicLibraryLoadingView(rowsPerColumn: model.tracks.isEmpty ? 6 : 2)
        } else if model.tracks.isEmpty {
            if let message = model.errorMessage {
                ErrorStateView(message: message) { Task { await loadPlaylist() } }
            } else if detail.trackCount > 0, !isOffline {
                ErrorStateView(message: String(localized: "歌单数据不完整，请重试")) { Task { await loadPlaylist() } }
            } else {
                Text(detail.trackCount == 0 ? String(localized: "歌单暂无歌曲") : String(localized: "联网后载入歌曲"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.largeSection)
            }
        } else if model.tracks.count < detail.trackCount {
            Text("已载入 \(model.tracks.count)/\(detail.trackCount) 首")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Layout.contentInset)
        }

        if !model.tracks.isEmpty {
            PanelRefreshFailure(message: model.errorMessage) { Task { await loadPlaylist() } }
                .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private func collectionHeader(_ detail: PlaylistDetail) -> some View {
        PlaylistHeader(
            artworkURL: detail.coverURL,
            title: detail.name,
            subtitle: detail.creator?.nickname ?? provider.name,
            avatarURL: detail.creator?.avatarUrl,
            metadataText: detail.playCount > 0
                ? String(localized: "\(detail.trackCount) 首歌曲 · \(Formatters.playCount(detail.playCount)) 次播放")
                : String(localized: "\(detail.trackCount) 首歌曲"),
            filter: $model.filter, searchFocused: $searchFocused,
            fullBleedArtwork: usesPhoneHeader,
            showsInlineSearch: !usesPhoneHeader
        ) {
            detailActions(detail)
        }
    }

    private func detailActions(_ detail: PlaylistDetail, horizontalPadding: CGFloat? = nil) -> some View {
        let canCloud = canSubscribe(detail)
        let savedLocally = localFavorites.isSaved(kind: .playlist, id: detail.id)
        let isSaved = detail.subscribed || isOwnPlaylist || savedLocally
        return PlaylistPrimaryActions(
            isSaved: isSaved,
            canSave: canCloud || !isOwnPlaylist,
            canPlay: !playable.isEmpty,
            isSaving: isSubscribing,
            onToggleSaved: { toggleSubscribe(detail) },
            onPlayAll: {
                player.play(tracks: playable, source: detail.playSource,
                            context: .playlist(id: playlistID, name: detail.name),
                            isRecommendation: recommendationContext != nil ? true : nil)
                RecentCollectionHistory.shared.updateCover(kind: .playlist, id: playlistID, coverURL: detail.coverURL)
            },
            onShufflePlay: {
                player.playShuffled(tracks: playable, source: detail.playSource,
                                    context: .playlist(id: playlistID, name: detail.name))
                RecentCollectionHistory.shared.updateCover(kind: .playlist, id: playlistID, coverURL: detail.coverURL)
            },
            showsSaveInTrailingSlot: true,
            horizontalPadding: horizontalPadding
        ) {
            playlistMoreMenu(detail)
        }
    }

    private func playlistMoreMenu(_ detail: PlaylistDetail) -> some View {
        Menu {
            #if os(iOS)
            if usesPhoneHeader {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        showSearch = true
                    }
                } label: {
                    Label("在歌单中搜索", systemImage: "magnifyingglass")
                }
            }
            #endif
            playlistMoreMenuItems(detail)
        } label: {
            PlaylistMoreLabel()
        }
        .tint(.primary)
        .accessibilityLabel("更多操作")
        .accessibilityIdentifier("playlistMoreActions")
    }

    @ViewBuilder
    private func playlistMoreMenuItems(_ detail: PlaylistDetail) -> some View {
        if !model.tracks.isEmpty {
            Button {
                if isSelectingTracks {
                    exitSelectionMode()
                } else {
                    enterSelectionMode()
                }
            } label: {
                Label(isSelectingTracks ? "退出多选" : "多选歌曲", systemImage: isSelectingTracks ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .accessibilityIdentifier("playlistMultiSelectToggle")
            if SettingsManager.shared.cacheToLocalEnabled {
                let cachedCount = DownloadManager.shared.cachedUnsavedCount(in: model.tracks)
                Button {
                    Task { await DownloadManager.shared.saveCachedTracksToDownloads(model.tracks) }
                } label: {
                    Label(
                        cachedCount > 0 ? String(localized: "缓存转本地（\(cachedCount)）") : String(localized: "缓存转本地"),
                        systemImage: "arrow.down.to.line.compact"
                    )
                }
                .disabled(cachedCount == 0)
            }
        }
        if let description = detail.description, !description.isEmpty {
            Button { showFullDescription = true } label: {
                Label("歌单简介", systemImage: "text.alignleft")
            }
        }
        if isLikedPlaylist, provider.supports(.intelligenceList) {
            Button(action: startHeartbeat) { Label("心动", systemImage: "waveform.path.ecg") }
                .disabled(playable.isEmpty)
        }
        if isOwnPlaylist, !isLikedPlaylist, provider.supportsPlaylistRename {
            Button("重命名歌单") {
                playlistName = detail.name
                showRename = true
            }
            .disabled(isRenaming || isDeleting)
        }
        if isOwnPlaylist, !isLikedPlaylist, provider.supports(.playlistDeletion) {
            Button("删除歌单", role: .destructive) { confirmDelete = true }
                .disabled(isDeleting)
        }
        Menu {
            Picker("排序方式", selection: $model.sortOrder) {
                ForEach(PlaylistTrackSort.allCases, id: \.self) { order in
                    Text(LocalizedStringKey(order.rawValue)).tag(order)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if SettingsManager.shared.alphabetIndexBarEnabled {
                Section("点击右侧 A-Z 索引可快速定位（默认顺序下自动按歌曲名排序）") {}
            }
        } label: { Label("排序方式", systemImage: "arrow.up.arrow.down") }
        DownloadCollectionButton(tracks: model.tracks, owner: "playlist:\(playlistID)", name: detail.name,
                                 enabled: model.canDownloadAll, menuPresentation: true)
    }

    /// Gray tracks resolve from other sources, so every track is playable.
    private var playable: [Track] { model.orderedTracks }

    private func startHeartbeat() {
        Task {
            guard let seed = playable.randomElement() else { return }
            do {
                let tracks = try await MusicLibrary.intelligenceList(songID: seed.id, playlistID: playlistID)
                guard !tracks.isEmpty else {
                    ToastCenter.shared.show(String(localized: "心动模式暂时不可用"))
                    return
                }
                player.play(tracks: tracks, source: .playlist(playlistID), context: .heartbeat)
                ToastCenter.shared.show(String(localized: "已开启心动模式"))
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    private func canSubscribe(_ detail: PlaylistDetail) -> Bool {
        provider.supports(.playlistSubscriptions) && account.isLoggedIn(on: provider) && !isOwnPlaylist &&
            (provider.platform as? any PlatformPlaylistSubscriptions)?.canSubscribe(to: detail) != false
    }

    private func toggleSubscribe(_ detail: PlaylistDetail) {
        guard !isSubscribing else { return }
        if !canSubscribe(detail) {
            guard !isOwnPlaylist else { return }
            let nowSaved = localFavorites.toggle(
                kind: .playlist,
                id: detail.id,
                provider: provider,
                title: detail.name,
                subtitle: detail.creator?.nickname ?? provider.name,
                coverURL: detail.coverURL,
                trackCount: detail.trackCount
            )
            ToastCenter.shared.show(nowSaved ? String(localized: "已本地收藏歌单（可在音乐库查看）") : String(localized: "已取消本地收藏"))
            return
        }
        let binding = MusicProviderContext.shared.authenticationKey
        let target = !detail.subscribed
        isSubscribing = true
        model.detail?.subscribed = target
        Task {
            defer { isSubscribing = false }
            do {
                try await MusicLibrary.subscribePlaylist(id: detail.id, subscribe: target)
                guard binding == MusicProviderContext.shared.authenticationKey else { return }
                await account.refreshLibrary()
            } catch {
                guard binding == MusicProviderContext.shared.authenticationKey else { return }
                model.detail?.subscribed = !target
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    private var loadingHeader: some View {
        MusicLibraryHeaderSkeleton()
    }

    // MARK: - Multi-select Mode (Issue #78)

    private var visibleTracksForSelection: [Track] {
        model.loadedScope == account.offlineScope ? model.filteredTracks : []
    }

    private var selectedOrderedTracks: [Track] {
        visibleTracksForSelection.filter { selectedTrackIDs.contains($0.id) }
    }

    private func enterSelectionMode() {
        selectedTrackIDs = []
        withAnimation(AppAnimation.standard) {
            isSelectingTracks = true
        }
    }

    private func exitSelectionMode() {
        withAnimation(AppAnimation.standard) {
            isSelectingTracks = false
            selectedTrackIDs = []
        }
    }

    private func toggleSelectAllTracks() {
        let visibleIDs = Set(visibleTracksForSelection.map(\.id))
        guard !visibleIDs.isEmpty else { return }
        if visibleIDs.isSubset(of: selectedTrackIDs) {
            selectedTrackIDs.subtract(visibleIDs)
        } else {
            selectedTrackIDs.formUnion(visibleIDs)
        }
    }

    private func batchRemoveSelectedTracks() {
        let targets = selectedOrderedTracks
        let ids = targets.map(\.id)
        guard !ids.isEmpty, !isBatchRemoving, isOwnPlaylist else { return }
        isBatchRemoving = true
        Task {
            defer { isBatchRemoving = false }
            do {
                try await MusicLibrary.playlistTracks(op: "del", playlistID: playlistID, trackIDs: ids)
                await model.remove(trackIDs: Set(ids))
                account.bumpLibraryRevision()
                ToastCenter.shared.show(String(localized: "已从歌单移除 \(ids.count) 首歌曲"))
                exitSelectionMode()
            } catch {
                ToastCenter.shared.show("移除失败：\(error.localizedDescription)")
            }
        }
    }

    private func batchDownloadSelectedTracks(detail: PlaylistDetail) {
        let list = selectedOrderedTracks
        guard !list.isEmpty else { return }
        let level = SettingsManager.shared.preferredDownloadQuality.rawValue
        let owner = "playlist:\(playlistID)"
        let name = detail.name
        MeteredDownloadCenter.shared.request(bulk: list.count > 1, count: list.count, network: downloadNetwork.network) { metered in
            Task {
                let ok = await DownloadManager.shared.enqueue(tracks: list, owner: owner, name: name,
                                                              quality: level, allowsMetered: metered)
                if ok {
                    exitSelectionMode()
                }
            }
        }
    }

    private func playlistSelectionToolbar(detail: PlaylistDetail) -> some View {
        let visible = visibleTracksForSelection
        let allSelected = !visible.isEmpty && Set(visible.map(\.id)).isSubset(of: selectedTrackIDs)
        let count = selectedOrderedTracks.count
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button(allSelected ? "全不选" : "全选") {
                    toggleSelectAllTracks()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)

                Text("已选 \(count) / \(visible.count) 首")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()

                Button("完成") {
                    exitSelectionMode()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                if isOwnPlaylist {
                    selectionActionButton(
                        title: "移除",
                        systemImage: "trash",
                        tint: .red,
                        disabled: count == 0 || isBatchRemoving
                    ) {
                        confirmBatchRemove = true
                    }
                }
                selectionActionButton(
                    title: "收藏到歌单",
                    systemImage: "text.badge.plus",
                    tint: .primary,
                    disabled: count == 0 || isBatchRemoving
                ) {
                    showBatchAddToPlaylist = true
                }
                selectionActionButton(
                    title: "待播",
                    systemImage: "text.insert",
                    tint: .primary,
                    disabled: count == 0
                ) {
                    player.addTracksToPlayNext(selectedOrderedTracks)
                    exitSelectionMode()
                }
                selectionActionButton(
                    title: "下载",
                    systemImage: "arrow.down.circle",
                    tint: Theme.accent,
                    disabled: count == 0
                ) {
                    batchDownloadSelectedTracks(detail: detail)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(.primary.opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        .padding(.horizontal, 14)
        #if os(iOS)
        .padding(.bottom, 68)
        #else
        .padding(.bottom, 12)
        #endif
    }

    private func selectionActionButton(
        title: String,
        systemImage: String,
        tint: Color,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(disabled ? Color.secondary.opacity(0.5) : tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(.primary.opacity(disabled ? 0.03 : 0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

/// Modal picker for adding multiple selected tracks to one of the user's playlists on the same platform (Issue #78).
private struct BatchAddToPlaylistSheet: View {
    let tracks: [Track]
    let provider: MusicProvider
    let excludingPlaylistID: Int
    let onComplete: () -> Void

    @EnvironmentObject private var account: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false

    private var candidatePlaylists: [PlaylistSummary] {
        account.createdPlaylists(on: provider).filter { $0.id != excludingPlaylistID }
    }

    var body: some View {
        NavigationStack {
            List {
                if candidatePlaylists.isEmpty {
                    Text("当前平台暂无其他可添加的自建歌单")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidatePlaylists) { playlist in
                        Button {
                            add(to: playlist)
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(url: playlist.coverURL?.resizedImageURL(120), animated: false)
                                    .frame(width: 42, height: 42)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(playlist.trackCount) 首歌曲")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isSaving {
                                    ProgressView().controlSize(.small)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                    }
                }
            }
            .navigationTitle("收藏 \(tracks.count) 首歌曲到歌单")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    private func add(to playlist: PlaylistSummary) {
        let ids = tracks.map(\.id)
        guard !ids.isEmpty, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await MusicLibrary.playlistTracks(op: "add", playlistID: playlist.id, trackIDs: ids)
                account.bumpLibraryRevision()
                ToastCenter.shared.show(String(localized: "已将 \(ids.count) 首歌曲添加到「\(playlist.name)」"))
                dismiss()
                onComplete()
            } catch {
                ToastCenter.shared.show("添加失败：\(error.localizedDescription)")
            }
        }
    }
}
