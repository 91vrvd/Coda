import SwiftUI

struct SocialCommentsSheet: View {
    let post: SocialPost
    var onOpenUser: (SocialUser) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var comments: [SocialComment] = []
    @State private var total = 0
    @State private var hasMore = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var draftText = ""
    @State private var isSending = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isLoading && comments.isEmpty {
                    ProgressView("正在加载评论…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, comments.isEmpty {
                    ErrorStateView(message: errorMessage) {
                        Task { await load(reset: true) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if comments.isEmpty {
                    EmptyStateView(icon: "bubble.left.and.bubble.right", title: "暂无评论")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(comments) { cmt in
                                HStack(alignment: .top, spacing: 10) {
                                    Button {
                                        dismiss()
                                        onOpenUser(cmt.author)
                                    } label: {
                                        SocialAvatarView(urlString: cmt.author.avatarURL, name: cmt.author.nickname, size: 34)
                                    }
                                    .buttonStyle(.plain)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(cmt.author.nickname)
                                                .font(Theme.Typography.caption.weight(.semibold))
                                            Text(SocialFormatting.relativeTime(fromMS: cmt.publishedAtMS))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            if cmt.likeCount > 0 {
                                                Text("赞 \(SocialFormatting.count(cmt.likeCount))")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Text(cmt.content)
                                            .font(Theme.Typography.body)
                                            .foregroundStyle(.primary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .padding(10)
                                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            if hasMore {
                                Button("加载更多评论") {
                                    Task { await load(reset: false) }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                            }
                        }
                        .padding(16)
                    }
                }

                Divider()
                composerBar
            }
            .navigationTitle("评论（\(total)）")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .task(id: post.id) {
            await load(reset: true)
        }
    }

    private var composerBar: some View {
        HStack(spacing: 10) {
            if post.canComment {
                TextField("写评论（需已登录\(post.platform.shortName)账号）…", text: $draftText)
                    .textFieldStyle(.roundedBorder)
                Button(isSending ? "发送中" : "发送") {
                    Task { await send() }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
            } else {
                Text("\(post.platform.shortName)当前仅支持浏览公开评论，暂未开放免授权发表评论")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
    }

    private func load(reset: Bool) async {
        if reset {
            isLoading = true
            errorMessage = nil
        }
        defer { isLoading = false }
        let offset = reset ? 0 : comments.count
        do {
            let page = try await SocialAdapterRegistry.shared.adapter(for: post.platform).fetchComments(post: post, limit: 25, offset: offset)
            if reset {
                comments = page.comments
            } else {
                var seen = Set(comments.map(\.id))
                comments.append(contentsOf: page.comments.filter { seen.insert($0.id).inserted })
            }
            total = page.total
            hasMore = page.hasMore
        } catch {
            if reset { errorMessage = error.localizedDescription }
            else { ToastCenter.shared.show(error.localizedDescription) }
        }
    }

    private func send() async {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        do {
            if let created = try await SocialAdapterRegistry.shared.adapter(for: post.platform).sendComment(post: post, content: text) {
                comments.insert(created, at: 0)
                total += 1
            } else {
                await load(reset: true)
            }
            draftText = ""
            ToastCenter.shared.show("评论已发布")
        } catch {
            ToastCenter.shared.show(error.localizedDescription)
        }
    }
}
