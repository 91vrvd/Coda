import SwiftUI

struct SocialFeedView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case following = "关注"
        case recommended = "推荐"
        var id: String { rawValue }
    }

    @ObservedObject private var followStore = SocialFollowStore.shared
    @Environment(\.openDestination) private var openDestination

    @State private var mode: Mode = .recommended
    @State private var filterPlatform: SocialPlatform?
    @State private var filterUserID: String?
    @State private var posts: [SocialPost] = []
    @State private var notices: [SocialPlatformNotice] = []
    @State private var isLoading = false
    @State private var showManageFollows = false
    @State private var commentingPost: SocialPost?
    @State private var hasPickedInitialMode = false

    var body: some View {
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerControls
                if mode == .following && !followStore.follows.isEmpty {
                    followedAvatarsStrip
                }
                platformFilterBar
                if !notices.isEmpty {
                    noticesView
                }
                feedBody
                PlayerClearanceSpacer()
            }
            .padding(.top, 10)
        }
        .navigationTitle("动态广场")
        .sheet(isPresented: $showManageFollows) {
            SocialFollowingManageSheet { user in
                openDestination(.socialUser(user))
            }
        }
        .sheet(item: $commentingPost) { post in
            SocialCommentsSheet(post: post) { user in
                openDestination(.socialUser(user))
            }
        }
        .task {
            if !hasPickedInitialMode {
                hasPickedInitialMode = true
                mode = followStore.follows.isEmpty ? .recommended : .following
            }
            await loadFeed(forceRefresh: false)
        }
        .onChange(of: mode) { _ in
            filterUserID = nil
            Task { await loadFeed(forceRefresh: false) }
        }
        .onChange(of: filterPlatform) { _ in
            filterUserID = nil
            Task { await loadFeed(forceRefresh: false) }
        }
        .onChange(of: filterUserID) { _ in
            Task { await loadFeed(forceRefresh: false) }
        }
    }

    private var headerControls: some View {
        HStack(spacing: 10) {
            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 180)

            Spacer()

            if mode == .following && followStore.totalUnreadCount > 0 {
                Button("全部已读") {
                    followStore.markAllRead()
                    ToastCenter.shared.show("已清除全部未读动态提醒")
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
            }

            Button {
                showManageFollows = true
            } label: {
                Label("关注(\(followStore.follows.count))", systemImage: "person.2")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)

            Button {
                Task { await loadFeed(forceRefresh: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline)
            }
            .buttonStyle(.bordered)
            .disabled(isLoading)
        }
        .padding(.horizontal, Theme.Layout.contentInset)
    }

    private var followedAvatarsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(followStore.filteredFollows(platform: filterPlatform)) { rec in
                    let selected = filterUserID == rec.id
                    Button {
                        filterUserID = selected ? nil : rec.id
                        followStore.markUserRead(id: rec.id)
                    } label: {
                        VStack(spacing: 5) {
                            SocialAvatarView(
                                urlString: rec.avatarURL,
                                name: rec.nickname,
                                size: 46,
                                showUnreadDot: rec.unreadCount > 0
                            )
                            .overlay(
                                Circle()
                                    .stroke(selected ? Theme.accent : Color.clear, lineWidth: 2.2)
                            )
                            Text(rec.nickname)
                                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Theme.accent : .primary)
                                .lineLimit(1)
                                .frame(width: 58)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private var platformFilterBar: some View {
        let platforms: [SocialPlatform] = mode == .recommended
            ? SocialPlatform.allCases.filter { $0.capabilities.recommendedFeed }
            : SocialPlatform.allCases
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "全部平台", active: filterPlatform == nil) { filterPlatform = nil }
                ForEach(platforms) { p in
                    filterChip(title: p.shortName, active: filterPlatform == p) { filterPlatform = p }
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.8))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Theme.accent : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var noticesView: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(notices.prefix(3)) { n in
                HStack(spacing: 6) {
                    Image(systemName: n.isError ? "exclamationmark.triangle" : "info.circle")
                        .font(.caption)
                    Text("\(n.platform.shortName)：\(n.message)")
                        .font(.caption)
                        .lineLimit(2)
                }
                .foregroundStyle(n.isError ? .orange : .secondary)
            }
        }
        .padding(.horizontal, Theme.Layout.contentInset)
    }

    @ViewBuilder
    private var feedBody: some View {
        if isLoading && posts.isEmpty {
            ProgressView("正在聚合跨平台动态…")
                .frame(maxWidth: .infinity, minHeight: 220)
        } else if posts.isEmpty {
            VStack(spacing: 12) {
                EmptyStateView(
                    icon: "sparkles.rectangle.stack",
                    title: mode == .following ? "还没有可展示的关注动态" : "暂无推荐动态"
                )
                if mode == .following {
                    Button("前往推荐动态") { mode = .recommended }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(posts) { post in
                    SocialPostCardView(
                        post: post,
                        onOpenUser: { openDestination(.socialUser($0)) },
                        onOpenPlaylist: { openDestination(.socialPlaylist($0)) },
                        onOpenComments: { commentingPost = $0 }
                    )
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private func loadFeed(forceRefresh: Bool) async {
        isLoading = true
        defer { isLoading = false }
        let page: SocialFeedPage
        if mode == .following {
            page = await SocialAdapterRegistry.shared.fetchFollowingFeed(
                follows: followStore.follows,
                filterPlatform: filterPlatform,
                filterUserID: filterUserID,
                limitPerUser: 10,
                forceRefresh: forceRefresh
            )
            // Update unread timestamps
            for post in page.posts {
                followStore.updateLatestEventTimestamp(userID: post.author.id, latestTimeMS: post.publishedAtMS)
            }
        } else {
            page = await SocialAdapterRegistry.shared.fetchRecommendedFeed(
                filterPlatform: filterPlatform,
                limit: 24,
                forceRefresh: forceRefresh
            )
        }
        posts = page.posts
        notices = page.notices
    }
}

// MARK: - Following Manager Sheet

struct SocialFollowingManageSheet: View {
    var onOpenUser: (SocialUser) -> Void
    @ObservedObject private var followStore = SocialFollowStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var platformFilter: SocialPlatform?
    @State private var importingPlatform: SocialPlatform?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextField("搜索已关注用户昵称、简介或 UID", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 16)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("全部(\(followStore.follows.count))", active: platformFilter == nil) { platformFilter = nil }
                        ForEach(SocialPlatform.allCases) { p in
                            let cnt = followStore.follows.filter { $0.platform == p }.count
                            if cnt > 0 {
                                chip("\(p.shortName)(\(cnt))", active: platformFilter == p) { platformFilter = p }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // Optional import from signed-in platforms (explicit user action)
                HStack(spacing: 8) {
                    Text("导入已有关注：")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach([SocialPlatform.netease, .qq, .kugou]) { p in
                        Button(importingPlatform == p ? "导入中…" : p.shortName) {
                            Task { await importFrom(p) }
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .disabled(importingPlatform != nil)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                let items = followStore.filteredFollows(platform: platformFilter, query: query)
                if items.isEmpty {
                    EmptyStateView(icon: "person.2.slash", title: "没有匹配的关注用户")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(items) { rec in
                            SocialUserRowView(user: rec.asSocialUser) {
                                dismiss()
                                onOpenUser(rec.asSocialUser)
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    followStore.unfollow(id: rec.id)
                                } label: {
                                    Label("取消关注", systemImage: "person.badge.minus")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .padding(.top, 10)
            .navigationTitle("跨平台关注管理")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.8))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? Theme.accent : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func importFrom(_ platform: SocialPlatform) async {
        importingPlatform = platform
        defer { importingPlatform = nil }
        do {
            let added = try await followStore.importFromSignedInPlatform(platform)
            ToastCenter.shared.show("已从\(platform.shortName)同步关注（新增 \(added) 位）")
        } catch {
            ToastCenter.shared.show(error.localizedDescription)
        }
    }
}
