import SwiftUI

struct SocialPlaylistView: View {
    let playlist: SocialPlaylistSummary
    @State private var tracks: [SocialTrackItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @Environment(\.openDestination) private var openDestination

    var body: some View {
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if isLoading {
                    ProgressView("正在加载歌单曲目…")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else if let errorMessage {
                    ErrorStateView(message: errorMessage) {
                        Task { await loadTracks() }
                    }
                    .frame(minHeight: 180)
                } else if tracks.isEmpty {
                    EmptyStateView(icon: "music.note.list", title: "暂无可公开读取的曲目")
                        .frame(minHeight: 180)
                } else {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(tracks.enumerated()), id: \.offset) { idx, item in
                            trackRow(index: idx + 1, item: item)
                        }
                    }
                    .padding(.horizontal, Theme.Layout.contentInset)
                }
                PlayerClearanceSpacer()
            }
            .padding(.top, Theme.Layout.contentInset)
        }
        .navigationTitle(playlist.name)
        .task(id: playlist.id) {
            await loadTracks()
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            Group {
                if let cover = playlist.coverURL, let url = URL(string: cover) {
                    CachedAsyncImage(url: url)
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .overlay(Image(systemName: "music.note.list").font(.title).foregroundStyle(.secondary))
                }
            }
            .frame(width: 112, height: 112)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    SocialPlatformBadge(platform: playlist.platform, compact: true)
                    if playlist.isLikedList {
                        Text("喜欢的音乐")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
                Text(playlist.name)
                    .font(.title3.weight(.bold))
                    .lineLimit(2)
                if let creatorName = playlist.creatorName, !creatorName.isEmpty {
                    Button {
                        if let creatorUID = playlist.creatorUID, !creatorUID.isEmpty {
                            openDestination(.socialUser(SocialUser(platform: playlist.platform, uid: creatorUID, nickname: creatorName)))
                        }
                    } label: {
                        Text("创建者：\(creatorName)")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }
                if !playlist.description.isEmpty {
                    Text(playlist.description)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack(spacing: 10) {
                    Button {
                        guard let first = tracks.first else { return }
                        Task { await SocialPlaybackBridge.play(item: first, queue: tracks) }
                    } label: {
                        Label("全部播放", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(tracks.isEmpty)

                    Text(trackCountLabel)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Layout.contentInset)
    }

    private func trackRow(index: Int, item: SocialTrackItem) -> some View {
        HStack(spacing: 12) {
            Text("\(index)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Theme.Typography.body.weight(.medium))
                    .foregroundStyle(.primary)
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
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            Button {
                Task { await SocialPlaybackBridge.play(item: item, queue: tracks) }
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
            Task { await SocialPlaybackBridge.play(item: item, queue: tracks) }
        }
    }

    private var trackCountLabel: String {
        if !tracks.isEmpty && playlist.trackCount > tracks.count {
            return "已加载 \(tracks.count) / \(playlist.trackCount) 首"
        }
        return "\(tracks.isEmpty ? playlist.trackCount : tracks.count) 首"
    }

    private func loadTracks() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            tracks = try await SocialAdapterRegistry.shared.adapter(for: playlist.platform).fetchPlaylistTracks(playlist: playlist)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
