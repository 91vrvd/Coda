import SwiftUI

/// Displays tracks similar to a seed track with in-place audition playback (does not dismiss),
/// batch "Add All to Up Next", and instant switching between last queried seed & current track.
struct SimilarSongsSheet: View {
    let seedTrack: Track
    var restoreLastSessionIfAvailable: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var service = SimilarSongsService.shared

    @State private var activeSeedTrack: Track
    @State private var tracks: [Track] = []
    @State private var sourceLabel: String = "相似推荐"
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var addedAllToQueue = false

    init(seedTrack: Track, restoreLastSessionIfAvailable: Bool = false) {
        self.seedTrack = seedTrack
        self.restoreLastSessionIfAvailable = restoreLastSessionIfAvailable
        if restoreLastSessionIfAvailable, let session = SimilarSongsService.shared.lastSession {
            _activeSeedTrack = State(initialValue: session.seedTrack)
            _tracks = State(initialValue: session.tracks)
            _sourceLabel = State(initialValue: session.sourceLabel)
            _isLoading = State(initialValue: false)
        } else {
            _activeSeedTrack = State(initialValue: seedTrack)
        }
    }

    private var sheetSurface: Color {
        colorScheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.13) : Color(red: 0.96, green: 0.96, blue: 0.98)
    }

    private var cardSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.075) : Color.white
    }

    private var cardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                seedHeader
                contextSwitchBanner
                Divider()
                contentBody
                if let current = player.currentTrack, tracks.contains(where: { $0.id == current.id }) {
                    Divider()
                    auditionMiniBar(track: current)
                }
            }
            .background(sheetSurface.ignoresSafeArea())
            .navigationTitle("相似音乐")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await load(for: activeSeedTrack, forceRefresh: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 540, idealHeight: 640)
        #endif
        .task(id: activeSeedTrack.id) {
            await load(for: activeSeedTrack, forceRefresh: false)
        }
    }

    private var seedHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CachedAsyncImage(url: activeSeedTrack.album.picUrl?.resizedImageURL(160))
                    .frame(width: 50, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text("基于《\(activeSeedTrack.name)》")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(activeSeedTrack.artistNames.isEmpty ? "未知歌手" : activeSeedTrack.artistNames) · \(sourceLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            if !tracks.isEmpty {
                HStack(spacing: 8) {
                    Button {
                        player.play(tracks: tracks, source: .none, startAt: tracks[0])
                        ToastCenter.shared.show("正在播放 \(tracks.count) 首相似音乐")
                    } label: {
                        Label("播放全部（\(tracks.count)）", systemImage: "play.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.small)

                    Button {
                        let count = player.addTracksToPlayNext(tracks)
                        if count > 0 {
                            addedAllToQueue = true
                        } else {
                            ToastCenter.shared.show("这些歌曲已在待播放列表中")
                        }
                    } label: {
                        Label(addedAllToQueue ? "已加入待播" : "一键加入待播",
                              systemImage: addedAllToQueue ? "checkmark.circle.fill" : "text.badge.plus")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(addedAllToQueue ? .green : Theme.accent)
                    .controlSize(.small)
                }

                Text("点击单曲可直接连续试听不退出；下滑回到歌词页后仍可一键返回本列表")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(cardSurface)
    }

    @ViewBuilder
    private var contextSwitchBanner: some View {
        if let current = player.currentTrack, current.id != activeSeedTrack.id {
            HStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("正在试听《\(current.name)》")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Button("改查它的相似") {
                    addedAllToQueue = false
                    activeSeedTrack = current
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.accent.opacity(0.12), in: Capsule())
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.035))
        } else if let session = service.lastSession, session.seedTrack.id != activeSeedTrack.id {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("上次查询：《\(session.seedTrack.name)》")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Button("切回上次列表") {
                    addedAllToQueue = false
                    activeSeedTrack = session.seedTrack
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.accent.opacity(0.12), in: Capsule())
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.035))
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在为你寻找风格相近的歌曲…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(32)
        } else if let errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await load(for: activeSeedTrack, forceRefresh: true) }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(32)
        } else if tracks.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "music.note.list")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("暂未找到更多相似歌曲")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(32)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(tracks) { track in
                        trackRow(track)
                    }
                }
                .padding(14)
            }
        }
    }

    private func trackRow(_ track: Track) -> some View {
        let isCurrent = player.currentTrack?.id == track.id
        return HStack(spacing: 12) {
            ZStack {
                CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(120))
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                if isCurrent {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.black.opacity(0.45))
                        .frame(width: 46, height: 46)
                    Image(systemName: player.isPlaying ? "waveform" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.name)
                        .font(.subheadline.weight(isCurrent ? .bold : .medium))
                        .foregroundStyle(isCurrent ? Theme.accent : .primary)
                        .lineLimit(1)
                    if isCurrent {
                        Text(player.isPlaying ? "试听中" : "已暂停")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Theme.accent, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                HStack(spacing: 6) {
                    Text(track.provider.name)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Theme.accent.opacity(0.12), in: Capsule())
                        .foregroundStyle(Theme.accent)
                    Text(track.artistNames.isEmpty ? "未知歌手" : track.artistNames)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                if isCurrent {
                    player.togglePlayPause()
                } else {
                    player.play(tracks: tracks, source: .none, startAt: track)
                }
            }

            Button {
                player.addToPlayNext(track)
            } label: {
                Image(systemName: "text.badge.plus")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(Color.primary.opacity(0.05), in: Circle())
            }
            .buttonStyle(.plain)
            .help("下一首播放")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isCurrent ? Theme.accent.opacity(0.09) : cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isCurrent ? Theme.accent.opacity(0.45) : cardBorder, lineWidth: isCurrent ? 1 : 0.75))
    }

    private func auditionMiniBar(track: Track) -> some View {
        HStack(spacing: 12) {
            CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(96))
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(track.artistNames.isEmpty ? "正在试听" : track.artistNames)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(.plain)

            Button {
                playNextAuditionTrack(after: track)
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("试听下一首相似歌曲")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(cardSurface)
    }

    private func playNextAuditionTrack(after current: Track) {
        guard !tracks.isEmpty else { return }
        if let idx = tracks.firstIndex(where: { $0.id == current.id }) {
            let nextTrack = tracks[(idx + 1) % tracks.count]
            player.play(tracks: tracks, source: .none, startAt: nextTrack)
        } else {
            player.play(tracks: tracks, source: .none, startAt: tracks[0])
        }
    }

    private func load(for seed: Track, forceRefresh: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            let result = try await SimilarSongsService.shared.fetchSimilarSongs(for: seed, forceRefresh: forceRefresh)
            tracks = result.tracks
            sourceLabel = result.sourceLabel
            isLoading = false
        } catch {
            errorMessage = "获取相似音乐失败：\(error.localizedDescription)"
            isLoading = false
        }
    }
}
