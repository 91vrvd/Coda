import SwiftUI

struct SocialUserProfileView: View {
    let initialUser: SocialUser

    @State private var profile: SocialUserProfile?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selectedTab: SocialProfileTab = .dynamics
    @State private var posts: [SocialPost] = []
    @State private var postsCursor: String?
    @State private var postsHasMore = false
    @State private var postsLoading = false
    @State private var postsError: String?
    @State private var follows: [SocialUser] = []
    @State private var followsLoaded = false
    @State private var followsError: String?
    @State private var fans: [SocialUser] = []
    @State private var fansLoaded = false
    @State private var fansError: String?
    @State private var rankingWeek = false
    @State private var commentingPost: SocialPost?

    @ObservedObject private var followStore = SocialFollowStore.shared
    @Environment(\.openDestination) private var openDestination

    private var user: SocialUser { profile?.user ?? initialUser }

    var body: some View {
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroHeader
                if isLoading {
                    ProgressView("正在读取主页资料…")
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else if let errorMessage, profile == nil {
                    ErrorStateView(message: errorMessage) {
                        Task { await loadProfile(force: true) }
                    }
                    .frame(minHeight: 200)
                } else {
                    if let tabs = profile?.supportedTabs, !tabs.isEmpty {
                        tabPicker(tabs)
                        tabContent
                    } else {
                        Text(user.platform.capabilities.note)
                            .font(Theme.Typography.secondary)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Theme.Layout.contentInset)
                    }
                }
                PlayerClearanceSpacer()
            }
        }
        .navigationTitle(user.nickname)
        .sheet(item: $commentingPost) { post in
            SocialCommentsSheet(post: post) { nextUser in
                openDestination(.socialUser(nextUser))
            }
        }
        .task(id: initialUser.id) {
            followStore.markUserRead(id: initialUser.id)
            await loadProfile(force: false)
        }
    }

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                if let bg = user.backgroundURL, let url = URL(string: bg) {
                    CachedAsyncImage(url: url)
                        .frame(height: 150)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .overlay(
                            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                        )
                } else {
                    LinearGradient(
                        colors: [Color(socialHex: user.platform.accentHex).opacity(0.35), Color.primary.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 112)
                }
                HStack(alignment: .bottom, spacing: 14) {
                    SocialAvatarView(urlString: user.avatarURL, name: user.nickname, size: 74)
                        .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 2))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(user.nickname)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(user.backgroundURL != nil ? .white : .primary)
                                .lineLimit(1)
                            SocialPlatformBadge(platform: user.platform)
                        }
                        if let verified = user.verifiedTitle, !verified.isEmpty {
                            Text(verified)
                                .font(Theme.Typography.caption.weight(.medium))
                                .foregroundStyle(user.backgroundURL != nil ? .white.opacity(0.88) : .secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, Theme.Layout.contentInset)
                .padding(.bottom, 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, Theme.Layout.contentInset)

            VStack(alignment: .leading, spacing: 10) {
                if !user.bio.isEmpty {
                    Text(user.bio)
                        .font(Theme.Typography.body)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                HStack(spacing: 16) {
                    if let f = user.followingCount { statBadge("关注", SocialFormatting.count(f)) }
                    if let fans = user.followerCount { statBadge("粉丝", SocialFormatting.count(fans)) }
                    if let p = user.playlistCount { statBadge("歌单", "\(p)") }
                    if let l = user.listenSongsCount { statBadge("听歌", SocialFormatting.count(l)) }
                    if let lv = user.level { statBadge("等级", "Lv.\(lv)") }
                }

                HStack(spacing: 10) {
                    SocialFollowButton(user: user)
                    if user.platform.capabilities.authorizedFollowSync {
                        Menu {
                            Button("同步关注到\(user.platform.shortName)账号") {
                                Task {
                                    do {
                                        try await followStore.syncFollowToPlatform(user, follow: true)
                                        ToastCenter.shared.show("已同步关注到\(user.platform.shortName)")
                                    } catch {
                                        ToastCenter.shared.show(error.localizedDescription)
                                    }
                                }
                            }
                            Button("从\(user.platform.shortName)账号取消关注") {
                                Task {
                                    do {
                                        try await followStore.syncFollowToPlatform(user, follow: false)
                                        ToastCenter.shared.show("已在\(user.platform.shortName)取消关注")
                                    } catch {
                                        ToastCenter.shared.show(error.localizedDescription)
                                    }
                                }
                            }
                        } label: {
                            Label("平台同步", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.primary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button {
                        Task { await loadProfile(force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
        .padding(.top, 8)
    }

    private func statBadge(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func tabPicker(_ tabs: [SocialProfileTab]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tabs) { tab in
                    let active = selectedTab == tab
                    Button {
                        selectedTab = tab
                        Task { await ensureTabLoaded(tab) }
                    } label: {
                        Text(tab.rawValue)
                            .font(.subheadline.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? Color.white : Color.primary.opacity(0.8))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(active ? Theme.accent : Color.primary.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .dynamics:
            dynamicsSection
        case .playlists:
            playlistsSection
        case .listening:
            listeningSection
        case .works:
            worksSection
        case .follows:
            relationSection(users: follows, loaded: followsLoaded, error: followsError, emptyTitle: "暂无公开关注列表")
        case .fans:
            relationSection(users: fans, loaded: fansLoaded, error: fansError, emptyTitle: "暂无公开粉丝列表")
        }
    }

    private var dynamicsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if postsLoading && posts.isEmpty {
                ProgressView("正在加载动态…")
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else if let postsError, posts.isEmpty {
                ErrorStateView(message: postsError) {
                    Task { await loadPosts(reset: true) }
                }
            } else if posts.isEmpty {
                EmptyStateView(icon: "sparkles.rectangle.stack", title: "暂无公开动态")
                    .frame(minHeight: 140)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(posts) { post in
                        SocialPostCardView(
                            post: post,
                            onOpenUser: { next in
                                if next.id != user.id { openDestination(.socialUser(next)) }
                            },
                            onOpenPlaylist: { pl in openDestination(.socialPlaylist(pl)) },
                            onOpenComments: { commentingPost = $0 }
                        )
                    }
                    if postsHasMore {
                        Button(postsLoading ? "加载中…" : "加载更多动态") {
                            Task { await loadPosts(reset: false) }
                        }
                        .buttonStyle(.bordered)
                        .disabled(postsLoading)
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            }
        }
    }

    private var playlistsSection: some View {
        let p = profile
        return VStack(alignment: .leading, spacing: 16) {
            if let liked = p?.likedPlaylist {
                VStack(alignment: .leading, spacing: 8) {
                    Text("公开喜欢的音乐")
                        .font(.headline)
                        .padding(.horizontal, Theme.Layout.contentInset)
                    playlistRow(liked)
                        .padding(.horizontal, Theme.Layout.contentInset)
                }
            }
            if let created = p?.createdPlaylists, !created.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("创建的歌单（\(created.count)）")
                        .font(.headline)
                        .padding(.horizontal, Theme.Layout.contentInset)
                    LazyVStack(spacing: 8) {
                        ForEach(created) { pl in playlistRow(pl) }
                    }
                    .padding(.horizontal, Theme.Layout.contentInset)
                }
            }
            if let collected = p?.collectedPlaylists, !collected.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("收藏的歌单（\(collected.count)）")
                        .font(.headline)
                        .padding(.horizontal, Theme.Layout.contentInset)
                    LazyVStack(spacing: 8) {
                        ForEach(collected) { pl in playlistRow(pl) }
                    }
                    .padding(.horizontal, Theme.Layout.contentInset)
                }
            }
            if p?.likedPlaylist == nil && (p?.createdPlaylists.isEmpty ?? true) && (p?.collectedPlaylists.isEmpty ?? true) {
                EmptyStateView(icon: "music.note.list", title: "暂无公开歌单")
                    .frame(minHeight: 160)
            }
        }
    }

    private func playlistRow(_ pl: SocialPlaylistSummary) -> some View {
        Button {
            openDestination(.socialPlaylist(pl))
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let cover = pl.coverURL, let url = URL(string: cover) {
                        CachedAsyncImage(url: url)
                    } else {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.primary.opacity(0.08))
                            .overlay(Image(systemName: pl.isLikedList ? "heart.fill" : "music.note.list").foregroundStyle(pl.isLikedList ? Theme.accent : .secondary))
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(pl.name)
                        .font(Theme.Typography.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(pl.trackCount) 首" + (pl.playCount.map { " · 播放 \(SocialFormatting.count($0))" } ?? ""))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var listeningSection: some View {
        let p = profile
        let ranks = rankingWeek ? (p?.playRankingWeek ?? []) : (p?.playRankingAll ?? [])
        return VStack(alignment: .leading, spacing: 14) {
            if let summary = p?.listeningSummaryText {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .foregroundStyle(Theme.accent)
                    Text(summary)
                        .font(Theme.Typography.body.weight(.medium))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, Theme.Layout.contentInset)
            }

            if !(p?.playRankingAll.isEmpty ?? true) || !(p?.playRankingWeek.isEmpty ?? true) {
                HStack {
                    Text("听歌排行")
                        .font(.headline)
                    Spacer()
                    Picker("", selection: $rankingWeek) {
                        Text("总榜").tag(false)
                        Text("近一周").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                .padding(.horizontal, Theme.Layout.contentInset)

                LazyVStack(spacing: 6) {
                    ForEach(ranks.prefix(40)) { item in
                        trackRow(rank: item.rank, item: item.track, trailing: item.score.map { "\($0)%" }, queue: ranks.map(\.track))
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            } else if let notice = p?.playRankingNotice {
                Text(notice)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Theme.Layout.contentInset)
            }

            if let liked = p?.likedSongs, !liked.isEmpty {
                Text("公开喜欢的音乐（\(liked.count) 首预览）")
                    .font(.headline)
                    .padding(.horizontal, Theme.Layout.contentInset)
                LazyVStack(spacing: 6) {
                    ForEach(Array(liked.enumerated()), id: \.element.id) { idx, item in
                        trackRow(rank: idx + 1, item: item, trailing: nil, queue: liked)
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            } else if let notice = p?.likedSongsPrivacyNotice {
                Text(notice)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Theme.Layout.contentInset)
            }
        }
    }

    private var worksSection: some View {
        let p = profile
        return VStack(alignment: .leading, spacing: 16) {
            if let tracks = p?.sharedTracks, !tracks.isEmpty {
                Text("单曲与作品")
                    .font(.headline)
                    .padding(.horizontal, Theme.Layout.contentInset)
                LazyVStack(spacing: 6) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, item in
                        trackRow(rank: idx + 1, item: item, trailing: nil, queue: tracks)
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            }
            if let albums = p?.sharedAlbums, !albums.isEmpty {
                Text("专辑")
                    .font(.headline)
                    .padding(.horizontal, Theme.Layout.contentInset)
                LazyVStack(spacing: 8) {
                    ForEach(albums) { al in
                        HStack(spacing: 12) {
                            Group {
                                if let cover = al.coverURL, let url = URL(string: cover) {
                                    CachedAsyncImage(url: url)
                                } else {
                                    RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08))
                                }
                            }
                            .frame(width: 50, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(al.name).font(Theme.Typography.body.weight(.semibold)).lineLimit(1)
                                Text([al.publishDate, al.trackCount.map { "\($0) 首" }].compactMap { $0 }.joined(separator: " · "))
                                    .font(Theme.Typography.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            }
            if let videos = p?.sharedVideos, !videos.isEmpty {
                Text("视频与 MV")
                    .font(.headline)
                    .padding(.horizontal, Theme.Layout.contentInset)
                LazyVStack(spacing: 8) {
                    ForEach(videos) { v in
                        HStack(spacing: 12) {
                            Group {
                                if let cover = v.coverURL, let url = URL(string: cover) {
                                    CachedAsyncImage(url: url)
                                } else {
                                    RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08))
                                }
                            }
                            .frame(width: 88, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(v.title).font(Theme.Typography.body.weight(.medium)).lineLimit(2)
                                Text([v.isMV ? "MV" : "视频", v.playCount.map { "播放 \(SocialFormatting.count($0))" }].compactMap { $0 }.joined(separator: " · "))
                                    .font(Theme.Typography.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            }
            if (p?.sharedTracks.isEmpty ?? true) && (p?.sharedAlbums.isEmpty ?? true) && (p?.sharedVideos.isEmpty ?? true) {
                EmptyStateView(icon: "music.mic", title: "暂无公开作品")
                    .frame(minHeight: 160)
            }
        }
    }

    private func relationSection(users: [SocialUser], loaded: Bool, error: String?, emptyTitle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !loaded && error == nil {
                ProgressView("正在加载列表…")
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else if let error, users.isEmpty {
                Text(error)
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Theme.Layout.contentInset)
            } else if users.isEmpty {
                EmptyStateView(icon: "person.2", title: LocalizedStringKey(emptyTitle))
                    .frame(minHeight: 140)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(users) { nextUser in
                        SocialUserRowView(user: nextUser) {
                            openDestination(.socialUser(nextUser))
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            }
        }
    }

    private func trackRow(rank: Int, item: SocialTrackItem, trailing: String?, queue: [SocialTrackItem]) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Theme.Typography.body.weight(.medium))
                    .lineLimit(1)
                Text([item.artists, item.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Button {
                Task { await SocialPlaybackBridge.play(item: item, queue: queue) }
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            Task { await SocialPlaybackBridge.play(item: item, queue: queue) }
        }
    }

    // MARK: - Data Loading

    private func loadProfile(force: Bool) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let loaded = try await SocialAdapterRegistry.shared.fetchUserProfile(initialUser, forceRefresh: force)
            profile = loaded
            if let firstTab = loaded.supportedTabs.first, !loaded.supportedTabs.contains(selectedTab) {
                selectedTab = firstTab
            }
            if selectedTab == .dynamics {
                await loadPosts(reset: true)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func ensureTabLoaded(_ tab: SocialProfileTab) async {
        switch tab {
        case .dynamics:
            if posts.isEmpty && !postsLoading { await loadPosts(reset: true) }
        case .follows:
            if !followsLoaded {
                do {
                    let res = try await SocialAdapterRegistry.shared.adapter(for: user.platform).fetchFollows(uid: user.uid, limit: 30, offset: 0)
                    follows = res.users
                    followsLoaded = true
                } catch {
                    followsError = error.localizedDescription
                    followsLoaded = true
                }
            }
        case .fans:
            if !fansLoaded {
                do {
                    let res = try await SocialAdapterRegistry.shared.adapter(for: user.platform).fetchFans(uid: user.uid, limit: 30, offset: 0)
                    fans = res.users
                    fansLoaded = true
                } catch {
                    fansError = error.localizedDescription
                    fansLoaded = true
                }
            }
        default:
            break
        }
    }

    private func loadPosts(reset: Bool) async {
        postsLoading = true
        if reset { postsError = nil }
        defer { postsLoading = false }
        do {
            let res = try await SocialAdapterRegistry.shared.adapter(for: user.platform).fetchUserPosts(
                uid: user.uid, cursor: reset ? nil : postsCursor, limit: 15
            )
            if reset {
                posts = res.posts
            } else {
                var seen = Set(posts.map(\.id))
                posts.append(contentsOf: res.posts.filter { seen.insert($0.id).inserted })
            }
            postsCursor = res.nextCursor
            postsHasMore = res.hasMore
            if let newest = posts.map(\.publishedAtMS).max(), newest > 0 {
                followStore.updateLatestEventTimestamp(userID: user.id, latestTimeMS: newest)
                followStore.markUserRead(id: user.id)
            }
        } catch {
            if reset { postsError = error.localizedDescription }
            else { ToastCenter.shared.show(error.localizedDescription) }
        }
    }
}
