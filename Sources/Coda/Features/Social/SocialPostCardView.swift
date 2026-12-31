import SwiftUI

struct SocialPostCardView: View {
    let post: SocialPost
    var onOpenUser: (SocialUser) -> Void
    var onOpenPlaylist: (SocialPlaylistSummary) -> Void
    var onOpenComments: (SocialPost) -> Void
    var onLikeToggled: ((SocialPost, Bool) -> Void)?

    @State private var localLiked: Bool
    @State private var localLikeCount: Int
    @State private var previewImageURL: URL?

    init(
        post: SocialPost,
        onOpenUser: @escaping (SocialUser) -> Void,
        onOpenPlaylist: @escaping (SocialPlaylistSummary) -> Void,
        onOpenComments: @escaping (SocialPost) -> Void,
        onLikeToggled: ((SocialPost, Bool) -> Void)? = nil
    ) {
        self.post = post
        self.onOpenUser = onOpenUser
        self.onOpenPlaylist = onOpenPlaylist
        self.onOpenComments = onOpenComments
        self.onLikeToggled = onLikeToggled
        _localLiked = State(initialValue: post.isLiked)
        _localLikeCount = State(initialValue: post.likeCount)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            authorHeader

            if !post.text.isEmpty {
                Text(post.text)
                    .font(Theme.Typography.body)
                    .foregroundStyle(.primary)
                    .lineSpacing(3)
                    .textSelection(.enabled)
            }

            if !post.images.isEmpty {
                imageGrid(post.images)
            }

            if let track = post.track {
                trackCard(track)
            }
            if let playlist = post.playlist {
                playlistCard(playlist)
            }
            if let album = post.album {
                albumCard(album)
            }
            if let video = post.video {
                videoCard(video)
            }
            if let reposted = post.reposted {
                repostBox(reposted)
            }

            actionBar
        }
        .padding(14)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 0.7)
        )
        .sheet(isPresented: Binding(get: { previewImageURL != nil }, set: { if !$0 { previewImageURL = nil } })) {
            if let url = previewImageURL {
                ZStack(alignment: .topTrailing) {
                    Color.black.ignoresSafeArea()
                    CachedAsyncImage(url: url)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Button {
                        previewImageURL = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.85))
                            .padding()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var authorHeader: some View {
        HStack(spacing: 10) {
            Button { onOpenUser(post.author) } label: {
                HStack(spacing: 10) {
                    SocialAvatarView(urlString: post.author.avatarURL, name: post.author.nickname, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(post.author.nickname)
                                .font(Theme.Typography.body.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            SocialPlatformBadge(platform: post.platform, compact: true)
                        }
                        HStack(spacing: 6) {
                            Text(SocialFormatting.relativeTime(fromMS: post.publishedAtMS))
                            Text("·")
                            Text(post.kind.label)
                        }
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            SocialFollowButton(user: post.author, compact: true)
        }
    }

    private func imageGrid(_ urls: [String]) -> some View {
        let shown = Array(urls.prefix(9))
        let cols = shown.count == 1 ? 1 : (shown.count == 4 ? 2 : 3)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: cols)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(shown, id: \.self) { urlStr in
                if let url = URL(string: urlStr) {
                    Button {
                        previewImageURL = url
                    } label: {
                        CachedAsyncImage(url: url)
                            .frame(height: shown.count == 1 ? 200 : 104)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func trackCard(_ item: SocialTrackItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if let cover = item.coverURL, let url = URL(string: cover) {
                    CachedAsyncImage(url: url)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Theme.accent.opacity(0.15))
                        .overlay(Image(systemName: "music.note").foregroundStyle(Theme.accent))
                }
            }
            .frame(width: 50, height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(Theme.Typography.body.weight(.semibold))
                    .lineLimit(1)
                Text([item.artists, item.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                SocialPlaybackBridge.addToQueue(item: item)
            } label: {
                Image(systemName: "text.badge.plus")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            Button {
                Task { await SocialPlaybackBridge.play(item: item) }
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func playlistCard(_ pl: SocialPlaylistSummary) -> some View {
        Button { onOpenPlaylist(pl) } label: {
            HStack(spacing: 12) {
                Group {
                    if let cover = pl.coverURL, let url = URL(string: cover) {
                        CachedAsyncImage(url: url)
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primary.opacity(0.08))
                            .overlay(Image(systemName: "music.note.list").foregroundStyle(.secondary))
                    }
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(pl.name)
                        .font(Theme.Typography.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(pl.description.isEmpty ? "歌单 · \(pl.trackCount) 首" : pl.description)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func albumCard(_ album: SocialAlbumItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if let cover = album.coverURL, let url = URL(string: cover) {
                    CachedAsyncImage(url: url)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.08))
                        .overlay(Image(systemName: "square.stack").foregroundStyle(.secondary))
                }
            }
            .frame(width: 50, height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(album.name)
                    .font(Theme.Typography.body.weight(.semibold))
                    .lineLimit(1)
                Text("专辑 · \(album.artist)")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(10)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func videoCard(_ video: SocialVideoItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if let cover = video.coverURL, let url = URL(string: cover) {
                    CachedAsyncImage(url: url)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.08))
                        .overlay(Image(systemName: "play.rectangle.fill").foregroundStyle(.secondary))
                }
            }
            .frame(width: 96, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                Image(systemName: "play.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.9))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(video.title)
                    .font(Theme.Typography.body.weight(.medium))
                    .lineLimit(2)
                Text(video.isMV ? "MV" : "视频")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(8)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func repostBox(_ r: SocialRepostPayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { onOpenUser(r.author) } label: {
                Text("@\(r.author.nickname)")
                    .font(Theme.Typography.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            if !r.text.isEmpty {
                Text(r.text)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            if let t = r.track { trackCard(t) }
            if let p = r.playlist { playlistCard(p) }
            if let a = r.album { albumCard(a) }
            if let v = r.video { videoCard(v) }
        }
        .padding(10)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var actionBar: some View {
        HStack(spacing: 22) {
            Button {
                let target = !localLiked
                Task {
                    do {
                        try await SocialAdapterRegistry.shared.adapter(for: post.platform).toggleLike(post: post, like: target)
                        localLiked = target
                        localLikeCount = max(0, localLikeCount + (target ? 1 : -1))
                        onLikeToggled?(post, target)
                    } catch {
                        ToastCenter.shared.show(error.localizedDescription)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: localLiked ? "heart.fill" : "heart")
                        .foregroundStyle(localLiked ? Theme.accent : .secondary)
                    Text(localLikeCount > 0 ? SocialFormatting.count(localLikeCount) : "赞")
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(post.canLike ? 1 : 0.65)

            if post.canViewComments {
                Button { onOpenComments(post) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bubble.right")
                        Text(post.commentCount > 0 ? SocialFormatting.count(post.commentCount) : "评论")
                    }
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if post.shareCount > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "arrowshape.turn.up.right")
                    Text(SocialFormatting.count(post.shareCount))
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.top, 2)
    }
}
