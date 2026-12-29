import SwiftUI

// MARK: - Library Embedded Shelf (NetEase Platform)

/// Compact NetEase personal podcast shelf embedded directly inside the NetEase library area.
struct NeteasePodcastLibraryShelf: View {
    @AppStorage(HostFeature.podcastLibrary.key) private var podcastsEnabled = true
    @ObservedObject private var store = NeteasePodcastStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.openDestination) private var openDestination
    var inset: CGFloat = Theme.Layout.contentInset

    var body: some View {
        if podcastsEnabled && settings.showLibraryPodcastsSection && store.isSignedIn {
            let sourceItems = store.allPersonalRadios.isEmpty ? store.recommendedRadios : store.allPersonalRadios
            let items = sourceItems.filter { !settings.isLibraryPodcastHidden(id: $0.id) }
            let visiblePersonalCount = store.allPersonalRadios.filter { !settings.isLibraryPodcastHidden(id: $0.id) }.count
            VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                HStack(spacing: Theme.Spacing.small) {
                    Button {
                        openDestination(.neteasePodcasts)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(MusicProvider.netease.palette[0])
                            Text("网易云播客")
                                .font(Theme.Typography.sectionTitle)
                                .foregroundStyle(.primary)
                            if visiblePersonalCount > 0 {
                                Text("\(visiblePersonalCount)")
                                    .font(Theme.Typography.secondary.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button {
                        Task {
                            await store.refresh(force: true)
                            if let err = store.errorMessage {
                                ToastCenter.shared.show("播客刷新失败：\(err)")
                            } else {
                                ToastCenter.shared.show("网易云播客已刷新（共 \(store.allPersonalRadios.count) 个个人播客）")
                            }
                        }
                    } label: {
                        Group {
                            if store.isLoading {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.06), in: Circle())
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isLoading)
                    .help("刷新网易云个人播客")
                }
                .padding(.horizontal, inset)
                .aboveHorizontalScroller()

                if store.isLoading && items.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 110)
                } else if let error = store.errorMessage, items.isEmpty {
                    HStack(spacing: Theme.Spacing.small) {
                        Text(error)
                            .font(Theme.Typography.secondary)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Button("重试") { Task { await store.refresh(force: true) } }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, inset)
                } else if items.isEmpty {
                    Button {
                        openDestination(.neteasePodcasts)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "mic.badge.plus")
                                .foregroundStyle(Theme.accent)
                            Text("暂未订阅播客 · 点击浏览或搜索网易云播客")
                                .font(Theme.Typography.secondary)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, inset)
                    }
                    .buttonStyle(.plain)
                } else {
                    HomeCoverShelf(items: items, cardWidth: Theme.Layout.cardSize, rows: 1) { radio in
                        Button {
                            openDestination(.neteasePodcast(radio))
                        } label: {
                            NeteasePodcastCoverCard(radio: radio)
                        }
                        .buttonStyle(.interactiveCard)
                        .contextMenu {
                            Button {
                                SettingsManager.shared.setLibraryPodcastHidden(true, id: radio.id)
                                ToastCenter.shared.show("已在音乐库中隐藏「\(radio.name)」")
                            } label: {
                                Label("在音乐库中隐藏", systemImage: "eye.slash")
                            }
                        }
                    }
                }
            }
            .task {
                await store.refresh(force: false)
            }
        }
    }
}

struct NeteasePodcastCoverCard: View {
    let radio: NeteasePodcastRadio
    var size: CGFloat = Theme.Layout.cardSize

    var body: some View {
        CoverCardBody(
            coverURL: radio.picURL?.resizedImageURL(384),
            title: radio.name,
            subtitle: radio.djName.isEmpty ? radio.category : radio.djName,
            size: size,
            cornerRadius: Theme.Radius.cover,
            reservesTitleSpace: true,
            badge: .netease,
            badgeLabel: "\(radio.programCount) 期"
        )
    }
}

// MARK: - Full NetEase Podcasts Hub Page

struct NeteasePodcastsPageView: View {
    @ObservedObject private var store = NeteasePodcastStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.openDestination) private var openDestination
    @State private var searchQuery = ""
    @State private var searchResults: [NeteasePodcastRadio] = []
    @State private var isSearching = false
    @State private var searchError: String?

    var body: some View {
        let visibleSubscribed = store.subscribedRadios.filter { !settings.isLibraryPodcastHidden(id: $0.id) }
        let visibleCreated = store.createdRadios.filter { !settings.isLibraryPodcastHidden(id: $0.id) }
        let visibleRecommended = store.recommendedRadios.filter { !settings.isLibraryPodcastHidden(id: $0.id) }
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                if !store.isSignedIn {
                    EmptyStateView(
                        icon: "dot.radiowaves.left.and.right",
                        title: "请先登录网易云音乐",
                        subtitle: "登录网易云个人账号后，即可同步展示你订阅和创建的播客并直接收听"
                    )
                    .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    searchBar
                        .padding(.horizontal, Theme.Layout.contentInset)

                    if !settings.hiddenLibraryPodcastIDs.isEmpty {
                        HStack {
                            Text("已隐藏 \(settings.hiddenLibraryPodcastIDs.count) 个播客")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("全部显示") {
                                settings.hiddenLibraryPodcastIDs.removeAll()
                                ToastCenter.shared.show("已恢复显示全部播客")
                            }
                            .font(Theme.Typography.caption.weight(.semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.accent)
                        }
                        .padding(.horizontal, Theme.Layout.contentInset)
                    }

                    if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        searchResultSection
                    } else {
                        if store.isLoading && store.allPersonalRadios.isEmpty && store.recommendedRadios.isEmpty {
                            ProgressView("正在同步网易云个人播客…")
                                .frame(maxWidth: .infinity, minHeight: 220)
                        } else if let error = store.errorMessage, store.allPersonalRadios.isEmpty {
                            ErrorStateView(message: error) {
                                Task { await store.refresh(force: true) }
                            }
                            .frame(maxWidth: .infinity, minHeight: 220)
                        } else {
                            if !visibleSubscribed.isEmpty {
                                podcastGridSection(title: "我订阅的播客", subtitle: "\(visibleSubscribed.count) 个订阅", radios: visibleSubscribed)
                            }
                            if !visibleCreated.isEmpty {
                                podcastGridSection(title: "我创建的播客", subtitle: "\(visibleCreated.count) 个播客", radios: visibleCreated)
                            }
                            if visibleSubscribed.isEmpty && visibleCreated.isEmpty {
                                VStack(spacing: 8) {
                                    Text(store.subscribedRadios.isEmpty && store.createdRadios.isEmpty
                                         ? "当前网易云账号还没有订阅播客"
                                         : "订阅和创建的播客已全部隐藏")
                                        .font(.headline)
                                    Text("你可以在上方搜索播客，或浏览下方为你推荐的热门播客")
                                        .font(Theme.Typography.secondary)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .padding(.horizontal, Theme.Layout.contentInset)
                            }
                            if !visibleRecommended.isEmpty {
                                podcastGridSection(title: "为你推荐的网易云播客", subtitle: "个性化精选", radios: visibleRecommended)
                            }
                        }
                    }
                }
                PlayerClearanceSpacer()
            }
            .padding(.top, Theme.Spacing.component)
        }
        .navigationTitle("网易云播客")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.refresh(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(store.isLoading)
            }
        }
        .task {
            await store.refresh(force: false)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索网易云播客 / 主播…", text: $searchQuery)
                .textFieldStyle(.plain)
                .onSubmit { runSearch() }
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                    searchResults = []
                    searchError = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Button("搜索") { runSearch() }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.small)
                .disabled(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var searchResultSection: some View {
        if isSearching {
            ProgressView("正在搜索网易云播客…")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else if let searchError {
            Text(searchError)
                .font(Theme.Typography.secondary)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Layout.contentInset)
        } else if searchResults.isEmpty {
            EmptyStateView(icon: "magnifyingglass", title: "没有找到相关播客", subtitle: "换个关键词试试")
                .frame(maxWidth: .infinity, minHeight: 200)
        } else {
            podcastGridSection(title: "搜索结果", subtitle: "\(searchResults.count) 个播客", radios: searchResults)
        }
    }

    private func podcastGridSection(title: String, subtitle: String, radios: [NeteasePodcastRadio]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(Theme.Typography.sectionTitle)
                Text(subtitle)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, Theme.Layout.contentInset)

            CardGrid {
                ForEach(radios) { radio in
                    let isHidden = settings.isLibraryPodcastHidden(id: radio.id)
                    Button {
                        openDestination(.neteasePodcast(radio))
                    } label: {
                        NeteasePodcastCoverCard(radio: radio)
                    }
                    .buttonStyle(.interactiveCard)
                    .contextMenu {
                        Button {
                            settings.setLibraryPodcastHidden(!isHidden, id: radio.id)
                            ToastCenter.shared.show(
                                isHidden
                                    ? "已在音乐库中恢复显示「\(radio.name)」"
                                    : "已在音乐库中隐藏「\(radio.name)」"
                            )
                        } label: {
                            Label(
                                isHidden ? "在音乐库中显示" : "在音乐库中隐藏",
                                systemImage: isHidden ? "eye" : "eye.slash"
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private func runSearch() {
        let keyword = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        guard let session = NeteasePodcastClient.currentSession() else {
            searchError = NeteasePodcastAPIError.notSignedIn.localizedDescription
            return
        }
        isSearching = true
        searchError = nil
        Task {
            defer { isSearching = false }
            do {
                let subIDs = Set(store.subscribedRadios.map(\.id))
                let hits = try await NeteasePodcastClient.searchPodcasts(keyword: keyword, session: session)
                searchResults = hits.map { item in
                    var copy = item
                    copy.isSubscribed = subIDs.contains(item.id)
                    return copy
                }
            } catch {
                searchError = error.localizedDescription
            }
        }
    }
}

// MARK: - Podcast Episode Detail Page

struct NeteasePodcastDetailView: View {
    @AppStorage(HostFeature.podcastQueue.key) private var podcastQueue = false
    let radio: NeteasePodcastRadio

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var store = NeteasePodcastStore.shared
    @State private var episodes: [NeteasePodcastEpisode] = []
    @State private var totalCount: Int = 0
    @State private var hasMore = false
    @State private var ascending = false
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var isSubscribed: Bool

    init(radio: NeteasePodcastRadio) {
        self.radio = radio
        _isSubscribed = State(initialValue: radio.isSubscribed)
        _totalCount = State(initialValue: radio.programCount)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                heroHeader
                controlsRow
                episodesSection
                PlayerClearanceSpacer()
            }
            .padding(.horizontal, Theme.Layout.contentInset)
            .padding(.top, Theme.Spacing.component)
        }
        .navigationTitle(radio.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: ascending) {
            await loadInitial()
        }
    }

    private var heroHeader: some View {
        HStack(alignment: .top, spacing: 16) {
            CachedAsyncImage(url: radio.picURL?.resizedImageURL(420))
                .frame(width: 118, height: 118)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("网易云播客")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(MusicProvider.netease.palette[0], in: Capsule())
                    Text(radio.category)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(radio.name)
                    .font(.title3.weight(.bold))
                    .lineLimit(2)

                if !radio.djName.isEmpty {
                    Label(radio.djName, systemImage: "person.wave.2.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if !radio.desc.isEmpty {
                    Text(radio.desc)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 10) {
            Button {
                playEpisodes(startingAt: episodes.first)
            } label: {
                Label("播放全部", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Theme.accent, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.pressable)
            .disabled(episodes.isEmpty)

            Button {
                Task {
                    var current = radio
                    current.isSubscribed = isSubscribed
                    isSubscribed = await store.toggleSubscribe(current)
                }
            } label: {
                Label(isSubscribed ? "已订阅" : "订阅播客", systemImage: isSubscribed ? "checkmark.circle.fill" : "plus.circle")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .foregroundStyle(isSubscribed ? Theme.accent : .primary)
            }
            .buttonStyle(.pressable)

            Spacer()

            Button {
                ascending.toggle()
            } label: {
                Label(ascending ? "最早优先" : "最新优先", systemImage: "arrow.up.arrow.down")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("声音节目（\(max(totalCount, episodes.count))）")
                .font(Theme.Typography.sectionTitle)

            if isLoading && episodes.isEmpty {
                ProgressView("正在加载播客节目…")
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let errorMessage, episodes.isEmpty {
                ErrorStateView(message: errorMessage) {
                    Task { await loadInitial() }
                }
            } else if episodes.isEmpty {
                EmptyStateView(icon: "waveform", title: "暂无可播节目")
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(episodes.enumerated()), id: \.element.id) { idx, ep in
                        episodeRow(ep, number: idx + 1)
                        if idx < episodes.count - 1 {
                            Divider().padding(.leading, 68)
                        }
                    }
                    if hasMore {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack(spacing: 8) {
                                if isLoadingMore { ProgressView().controlSize(.small) }
                                Text(isLoadingMore ? "加载中…" : "加载更多节目")
                                    .font(.subheadline.weight(.medium))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
                        .disabled(isLoadingMore)
                    }
                }
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func episodeRow(_ episode: NeteasePodcastEpisode, number: Int) -> some View {
        let isPlayingThis = player.currentTrack?.id == episode.mainSongID
        return Button {
            playEpisodes(startingAt: episode)
        } label: {
            HStack(spacing: 12) {
                CachedAsyncImage(url: (episode.coverURL ?? radio.picURL)?.resizedImageURL(140))
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        if isPlayingThis {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.black.opacity(0.45))
                            PlayingIndicator(animating: player.isPlaying, color: .white)
                        }
                    }

                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.name)
                        .font(.subheadline.weight(isPlayingThis ? .bold : .medium))
                        .foregroundStyle(isPlayingThis ? Theme.accent : .primary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        if episode.serialNum > 0 {
                            Text("#\(episode.serialNum)")
                        }
                        if let date = episode.createdDate {
                            Text(date.formatted(.dateTime.year().month().day()))
                        }
                        if episode.listenerCount > 0 {
                            Text("\(formatPlayCount(episode.listenerCount)) 次收听")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text(formatDuration(episode.durationSeconds))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if podcastQueue {
                Button {
                    player.addToPlayNext(episode.makeTrack(radioCoverURL: radio.picURL))
                } label: {
                    Label("下一首播放", systemImage: "text.insert")
                }
            }
        }
    }

    private func playEpisodes(startingAt chosen: NeteasePodcastEpisode?) {
        guard !episodes.isEmpty else { return }
        let tracks = episodes.map { $0.makeTrack(radioCoverURL: radio.picURL) }
        let startTrack = chosen.flatMap { ep in tracks.first(where: { $0.id == ep.mainSongID }) }
        player.play(tracks: tracks, source: .none, startAt: startTrack)
    }

    private func loadInitial() async {
        guard let session = NeteasePodcastClient.currentSession() else {
            errorMessage = NeteasePodcastAPIError.notSignedIn.localizedDescription
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await NeteasePodcastClient.fetchEpisodes(
                radioID: radio.id,
                session: session,
                limit: 80,
                offset: 0,
                asc: ascending
            )
            episodes = result.episodes
            totalCount = result.total
            hasMore = result.hasMore
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore, let session = NeteasePodcastClient.currentSession() else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await NeteasePodcastClient.fetchEpisodes(
                radioID: radio.id,
                session: session,
                limit: 80,
                offset: episodes.count,
                asc: ascending
            )
            let existingIDs = Set(episodes.map(\.id))
            episodes.append(contentsOf: result.episodes.filter { !existingIDs.contains($0.id) })
            hasMore = result.hasMore
        } catch {
            ToastCenter.shared.show(error.localizedDescription)
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    private func formatPlayCount(_ count: Int) -> String {
        if count >= 100_000_000 { return String(format: "%.1f亿", Double(count) / 100_000_000) }
        if count >= 10_000 { return String(format: "%.1f万", Double(count) / 10_000) }
        return "\(count)"
    }
}
