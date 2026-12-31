import SwiftUI

// MARK: - Color Hex Helper

extension Color {
    init(socialHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        } else {
            r = 0.9; g = 0.2; b = 0.25
        }
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Platform Badge

struct SocialPlatformBadge: View {
    let platform: SocialPlatform
    var compact: Bool = false

    var body: some View {
        let color = Color(socialHex: platform.accentHex)
        Text(compact ? platform.shortName : platform.displayName)
            .font(.system(size: compact ? 10 : 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, compact ? 2 : 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}

// MARK: - Follow Button

struct SocialFollowButton: View {
    let user: SocialUser
    @ObservedObject private var store = SocialFollowStore.shared
    var compact: Bool = false

    var body: some View {
        let followed = store.isFollowed(user)
        Button {
            let nowFollowed = store.toggleFollow(user)
            ToastCenter.shared.show(nowFollowed ? "已关注 \(user.nickname)（\(user.platform.shortName)）" : "已取消关注 \(user.nickname)")
        } label: {
            HStack(spacing: 4) {
                if !followed {
                    Image(systemName: "plus")
                        .font(.system(size: compact ? 10 : 11, weight: .bold))
                }
                Text(followed ? "已关注" : "关注")
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
            }
            .foregroundStyle(followed ? Color.primary.opacity(0.75) : Color.white)
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 5 : 7)
            .background(
                followed ? Color.primary.opacity(0.09) : Theme.accent,
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(followed ? "取消关注 \(user.nickname)" : "关注 \(user.nickname)")
    }
}

// MARK: - Avatar View

struct SocialAvatarView: View {
    let urlString: String?
    let name: String
    var size: CGFloat = 44
    var showUnreadDot: Bool = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let urlString, let url = URL(string: urlString) {
                CachedAsyncImage(url: url)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(Theme.accent.opacity(0.16))
                    .frame(width: size, height: size)
                    .overlay {
                        Text(String(name.prefix(1)).uppercased())
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundStyle(Theme.accent)
                    }
            }
            if showUnreadDot {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: max(8, size * 0.22), height: max(8, size * 0.22))
                    .overlay(Circle().stroke(Color.primary.opacity(0.1), lineWidth: 1))
                    .offset(x: 1, y: -1)
            }
        }
    }
}

// MARK: - User Row

struct SocialUserRowView: View {
    let user: SocialUser
    var showBio: Bool = true
    var onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    SocialAvatarView(urlString: user.avatarURL, name: user.nickname, size: 46)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(user.nickname)
                                .font(Theme.Typography.body.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            SocialPlatformBadge(platform: user.platform, compact: true)
                            if user.entityKind != .user {
                                Text(user.entityKind.badgeText)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                        if showBio {
                            let subtitle = [
                                user.verifiedTitle,
                                user.bio.isEmpty ? nil : user.bio,
                                user.followerCount.map { "粉丝 \(SocialFormatting.count($0))" },
                            ].compactMap { $0 }.joined(separator: " · ")
                            if !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            SocialFollowButton(user: user, compact: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Playback Bridge (connects social content to Coda's existing player)

@MainActor
enum SocialPlaybackBridge {
    /// Plays a social track using Coda's native PlayerService, falling back to AggregateSearch if needed.
    static func play(item: SocialTrackItem, queue: [SocialTrackItem] = []) async {
        let provider = item.platform.musicProvider
        let isEnabled = provider.map { AggregateMode.shared.providers.contains($0) || MusicProviderContext.shared.current == $0 } ?? false

        if isEnabled {
            let track = item.makeCodaTrack()
            let fullQueue = queue.isEmpty ? [track] : queue.map { $0.makeCodaTrack() }
            PlayerService.shared.play(tracks: fullQueue, source: .none, startAt: track)
            return
        }

        // Cross-platform fallback: match by title + artist on any enabled playback source
        let query = "\(item.title) \(item.artists)".trimmingCharacters(in: .whitespacesAndNewlines)
        ToastCenter.shared.show("正在匹配「\(item.title)」的可播放音源…")
        let agg = AggregateSearch()
        if let page = try? await agg.search(query, .songs, 5, 0),
           let matched = page.songs?.first {
            PlayerService.shared.play(tracks: page.songs ?? [matched], source: .none, startAt: matched)
            return
        }
        // Final direct attempt
        let track = item.makeCodaTrack()
        PlayerService.shared.play(tracks: [track], source: .none, startAt: track)
    }

    static func addToQueue(item: SocialTrackItem) {
        let track = item.makeCodaTrack()
        PlayerService.shared.addToPlayNext(track)
        ToastCenter.shared.show("已将「\(item.title)」加入下一首播放")
    }
}

// MARK: - Feed Banner Entry Card (for Explore / Home)

struct SocialFeedEntryBanner: View {
    @ObservedObject private var followStore = SocialFollowStore.shared
    @Environment(\.openDestination) private var openDestination

    var body: some View {
        Button {
            openDestination(.socialFeed)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.accent.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("跨平台动态广场")
                            .font(Theme.Typography.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        if followStore.totalUnreadCount > 0 {
                            Text("\(followStore.totalUnreadCount) 新动态")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.accent, in: Capsule())
                        }
                    }
                    Text(followStore.follows.isEmpty
                         ? "搜索并关注网易云 / QQ音乐 / 酷狗等平台用户，聚合查看公开动态"
                         : "已关注 \(followStore.follows.count) 位跨平台用户 · 点击查看关注与推荐动态")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Layout.contentInset)
    }
}
