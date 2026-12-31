import SwiftUI

@MainActor
final class SocialUserSearchModel: ObservableObject {
    @Published var selectedPlatform: SocialPlatform?
    @Published private(set) var users: [SocialUser] = []
    @Published private(set) var notices: [SocialPlatformNotice] = []
    @Published private(set) var detectedLink: SocialLinkTarget?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var lastQuery = ""

    private var offset = 0
    private var requestToken = UUID()

    func updateQuery(_ rawQuery: String) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        detectedLink = SocialLinkParser.parse(trimmed, preferredPlatform: selectedPlatform)
    }

    func search(_ rawQuery: String, reset: Bool = true) async {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        detectedLink = SocialLinkParser.parse(trimmed, preferredPlatform: selectedPlatform)
        guard !trimmed.isEmpty else {
            users = []
            notices = []
            hasMore = false
            return
        }
        if reset {
            offset = 0
            isLoading = true
            lastQuery = trimmed
        } else {
            guard hasMore, !isLoadingMore else { return }
            isLoadingMore = true
        }
        let token = UUID()
        requestToken = token
        defer {
            if requestToken == token {
                isLoading = false
                isLoadingMore = false
            }
        }

        let targetPlatforms = selectedPlatform.map { [$0] } ?? SocialPlatform.allCases
        let res = await SocialAdapterRegistry.shared.searchUsers(
            keyword: trimmed,
            platforms: targetPlatforms,
            limitPerPlatform: 10,
            offset: offset
        )
        guard requestToken == token else { return }
        if reset {
            users = res.users
        } else {
            var seen = Set(users.map(\.id))
            users.append(contentsOf: res.users.filter { seen.insert($0.id).inserted })
        }
        notices = res.notices
        hasMore = res.hasMore
        offset = res.nextOffset
    }
}

struct SocialUserSearchSection: View {
    let query: String
    var compactPreview: Bool = false
    @StateObject private var model = SocialUserSearchModel()
    @Environment(\.openDestination) private var openDestination
    @State private var resolvingLink = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !compactPreview {
                platformFilterRow
            }

            if let link = model.detectedLink {
                detectedLinkCard(link)
            }

            if !compactPreview && !model.notices.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.notices.prefix(4)) { notice in
                        HStack(spacing: 6) {
                            Image(systemName: notice.isError ? "exclamationmark.triangle" : "info.circle")
                                .font(.caption2)
                            Text("\(notice.platform.shortName)：\(notice.message)")
                                .font(.caption2)
                                .lineLimit(2)
                        }
                        .foregroundStyle(notice.isError ? .orange : .secondary)
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)
            }

            if model.isLoading && model.users.isEmpty {
                ProgressView("正在跨平台搜索用户…")
                    .frame(maxWidth: .infinity, minHeight: compactPreview ? 80 : 180)
            } else if model.users.isEmpty && !compactPreview {
                EmptyStateView(icon: "person.crop.circle.badge.questionmark", title: "未找到匹配的公开用户")
                    .frame(minHeight: 160)
            } else {
                let displayed = compactPreview ? Array(model.users.prefix(5)) : model.users
                LazyVStack(spacing: 8) {
                    ForEach(displayed) { user in
                        SocialUserRowView(user: user) {
                            openDestination(.socialUser(user))
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.contentInset)

                if !compactPreview && model.hasMore {
                    Button(model.isLoadingMore ? "加载中…" : "加载更多用户") {
                        Task { await model.search(query, reset: false) }
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .disabled(model.isLoadingMore)
                }
            }
        }
        .task(id: "\(query)|\(model.selectedPlatform?.rawValue ?? "all")") {
            model.updateQuery(query)
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await model.search(query, reset: true)
        }
    }

    private var platformFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("全部平台", active: model.selectedPlatform == nil) { model.selectedPlatform = nil }
                ForEach(SocialPlatform.allCases) { p in
                    chip(p.shortName, active: model.selectedPlatform == p) { model.selectedPlatform = p }
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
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

    private func detectedLinkCard(_ link: SocialLinkTarget) -> some View {
        Button {
            Task { await openDetectedLink(link) }
        } label: {
            HStack(spacing: 12) {
                SocialPlatformBadge(platform: link.platform, compact: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.displayHint)
                        .font(Theme.Typography.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(resolvingLink ? "正在解析链接跳转…" : "点击直接打开 Coda 内部页面")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if resolvingLink {
                    ProgressView().scaleEffect(0.8)
                } else {
                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundStyle(Theme.accent)
                        .font(.title3)
                }
            }
            .padding(12)
            .background(Theme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(resolvingLink)
        .padding(.horizontal, Theme.Layout.contentInset)
    }

    private func openDetectedLink(_ raw: SocialLinkTarget) async {
        resolvingLink = true
        defer { resolvingLink = false }
        do {
            let resolved = raw.isShortLink ? try await SocialLinkParser.resolveShortLink(raw) : raw
            if resolved.isPlaylistLink, let plID = resolved.playlistID {
                openDestination(.socialPlaylist(SocialPlaylistSummary(
                    platform: resolved.platform, playlistID: plID, name: "\(resolved.platform.shortName)公开歌单",
                    description: "", trackCount: 0, isLikedList: false
                )))
                return
            }
            if let uid = resolved.uid, !uid.isEmpty {
                openDestination(.socialUser(SocialUser(
                    platform: resolved.platform, uid: uid, nickname: "\(resolved.platform.shortName)用户",
                    entityKind: resolved.entityKind
                )))
            } else {
                ToastCenter.shared.show("未能从该链接识别用户 ID：\(resolved.platform.capabilities.note)")
            }
        } catch {
            ToastCenter.shared.show(error.localizedDescription)
        }
    }
}
