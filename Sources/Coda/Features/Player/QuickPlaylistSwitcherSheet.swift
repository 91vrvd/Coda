import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Quick playlist & collection switcher replacing the legacy left shuffle button.
/// Supports searching, track counts, active-playing badges, and non-disruptive
/// "switch immediately" vs "switch after current song" timing.
struct QuickPlaylistSwitcherSheet: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var merged = MergedCollectionStore.shared
    @ObservedObject private var localPlaylists = LocalPlaylistStore.shared
    @ObservedObject private var localHistory = LocalPlaybackHistory.shared
    @ObservedObject private var localLibrary = LocalAudioLibraryStore.shared
    @ObservedObject private var roaming = MusicRoamingEngine.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText = ""
    @State private var timing: PlaylistSwitchTiming = .immediate
    @State private var loadingEntryID: String?
    @State private var allLibraryCount = 0
    @State private var cachedAllLibraryTracks: [Track]?
    @State private var cachedFavoritesCount = 0

    private struct Entry: Identifiable {
        let id: String
        let descriptor: ActivePlaylistDescriptor
        let subtitle: String
        let icon: String
        let coverURL: String?
        let count: Int
        let group: GroupKind
        let action: () async -> Void
    }

    private enum GroupKind: String, CaseIterable {
        case shortcuts = "常用入口"
        case local = "本地歌单"
        case cloud = "自建与收藏歌单"
    }

    private var filteredEntries: [Entry] {
        let all = buildEntries()
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.descriptor.title.lowercased().contains(q)
                || $0.subtitle.lowercased().contains(q)
                || $0.group.rawValue.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let pending = player.pendingPlaylistSwitch {
                pendingBanner(pending)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            searchBar
            if player.hasCurrentTrack {
                timingPicker
            }
            Divider().opacity(0.4)
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 16) {
                    let entries = filteredEntries
                    if entries.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text("没有找到匹配的歌单")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else {
                        ForEach(GroupKind.allCases, id: \.self) { group in
                            let groupItems = entries.filter { $0.group == group }
                            if !groupItems.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 18)
                                    VStack(spacing: 4) {
                                        ForEach(groupItems) { entry in
                                            entryRow(entry)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 14)
            }
        }
        .task {
            await localHistory.load()
            let all = await roaming.collectAllUniqueLibraryTracks(including: player.queue)
            cachedAllLibraryTracks = all
            allLibraryCount = all.count
            cachedFavoritesCount = max(
                merged.tracks.count,
                account.likedSongsPlaylist?.trackCount ?? account.likedTrackIDs.count
            )
        }
        #if os(macOS)
        .frame(width: 400, height: 540)
        #else
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("切换歌单")
                    .font(.headline.weight(.semibold))
                if let active = player.activePlaylist {
                    Text("当前：\(active.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button("完成") { dismiss() }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private func pendingBanner(_ pending: PendingPlaylistSwitch) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            Text("当前歌曲播完后切换到「\(pending.descriptor.title)」")
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer()
            Button("取消") {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    player.cancelPendingPlaylistSwitch()
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.subheadline)
            TextField("搜索歌单名称或来源…", text: $searchText)
                .textFieldStyle(.plain)
                .font(.subheadline)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var timingPicker: some View {
        HStack(spacing: 6) {
            ForEach(PlaylistSwitchTiming.allCases) { option in
                let active = timing == option
                Button {
                    if reduceMotion {
                        timing = option
                    } else {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                            timing = option
                        }
                    }
                    #if os(iOS)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    #endif
                } label: {
                    Text(option.title)
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            active ? Theme.accent.opacity(0.18) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .foregroundStyle(active ? Theme.accent : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func entryRow(_ entry: Entry) -> some View {
        let isActive = isCurrentlyActive(entry.descriptor)
        let isPending = player.pendingPlaylistSwitch?.descriptor.id == entry.descriptor.id
        let isLoading = loadingEntryID == entry.id

        return Button {
            guard loadingEntryID == nil else { return }
            loadingEntryID = entry.id
            Task { @MainActor in
                await entry.action()
                loadingEntryID = nil
            }
        } label: {
            HStack(spacing: 12) {
                entryArtwork(entry, isActive: isActive)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.descriptor.title)
                            .font(.subheadline.weight(isActive ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if isActive {
                            Image(systemName: "waveform")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.accent)
                                .accessibilityLabel("正在播放")
                        } else if isPending {
                            Text("待切换")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Theme.accent.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(entry.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(entry.count > 0 ? "\(entry.count) 首" : "")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: isActive ? "checkmark.circle.fill" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isActive ? Theme.accent : .secondary.opacity(0.6))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isActive ? Theme.accent.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func entryArtwork(_ entry: Entry, isActive: Bool) -> some View {
        if let coverURL = entry.coverURL, !coverURL.isEmpty {
            CachedAsyncImage(url: coverURL.resizedImageURL(128))
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(isActive ? Theme.accent.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
                )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isActive ? Theme.accent.opacity(0.22) : Color.primary.opacity(0.07))
                    .frame(width: 42, height: 42)
                Image(systemName: entry.icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isActive ? Theme.accent : .primary)
            }
        }
    }

    private func isCurrentlyActive(_ desc: ActivePlaylistDescriptor) -> Bool {
        if desc.kind == .roaming { return player.playbackMode == .roaming }
        if desc.kind == .currentQueue { return player.activePlaylist?.kind == .currentQueue || player.activePlaylist == nil }
        return player.activePlaylist?.id == desc.id
    }

    private func buildEntries() -> [Entry] {
        var list: [Entry] = []

        // 1. My Favorites
        let favCount = max(cachedFavoritesCount, merged.tracks.count)
        let favDesc = ActivePlaylistDescriptor.favorites(count: favCount)
        list.append(Entry(
            id: favDesc.id,
            descriptor: favDesc,
            subtitle: "红心与跨平台聚合收藏",
            icon: "heart.fill",
            coverURL: account.likedSongsPlaylist?.coverURL ?? merged.tracks.first?.album.picUrl,
            count: favCount,
            group: .shortcuts
        ) {
            await switchToFavorites(descriptor: favDesc)
        })

        // 2. Music Roaming
        let roamDesc = ActivePlaylistDescriptor.roaming
        list.append(Entry(
            id: roamDesc.id,
            descriptor: roamDesc,
            subtitle: roaming.lastEnrichSourceLabel.isEmpty ? "根据口味、收藏与跳过记录智能续播" : roaming.lastEnrichSourceLabel,
            icon: "dot.radiowaves.left.and.right",
            coverURL: nil,
            count: 0,
            group: .shortcuts
        ) {
            player.switchPlaylist(
                descriptor: roamDesc,
                tracks: [],
                source: .daily,
                context: .fm,
                timing: timing,
                isRoamingTarget: true
            )
            dismiss()
        })

        // 3. Current Queue
        let curQueueDesc = ActivePlaylistDescriptor.currentQueue(count: player.activeQueue.count)
        list.append(Entry(
            id: curQueueDesc.id,
            descriptor: curQueueDesc,
            subtitle: "查看与调整当前待播放歌曲",
            icon: "list.bullet",
            coverURL: player.currentTrack?.album.picUrl,
            count: player.activeQueue.count,
            group: .shortcuts
        ) {
            player.activePanel = .queue
            dismiss()
        })

        // 4. Recently Played
        let recentTracks = localHistory.tracks
        let recentDesc = ActivePlaylistDescriptor.recent(count: recentTracks.count)
        list.append(Entry(
            id: recentDesc.id,
            descriptor: recentDesc,
            subtitle: "本机跨平台最近播放记录",
            icon: "clock.fill",
            coverURL: recentTracks.first?.album.picUrl,
            count: recentTracks.count,
            group: .shortcuts
        ) {
            player.switchPlaylist(
                descriptor: recentDesc,
                tracks: recentTracks,
                source: .none,
                context: .recents,
                timing: timing
            )
            dismiss()
        })

        // 5. All Songs (deduplicated local + cached library)
        let allDesc = ActivePlaylistDescriptor.allSongs(count: allLibraryCount)
        list.append(Entry(
            id: allDesc.id,
            descriptor: allDesc,
            subtitle: "汇总本地曲库、收藏、歌单缓存与历史",
            icon: "music.note.house.fill",
            coverURL: localLibrary.items.first?.track.album.picUrl,
            count: allLibraryCount,
            group: .shortcuts
        ) {
            let tracks: [Track]
            if let cachedAllLibraryTracks {
                tracks = cachedAllLibraryTracks
            } else {
                tracks = await roaming.collectAllUniqueLibraryTracks(including: player.queue)
            }
            player.switchPlaylist(
                descriptor: ActivePlaylistDescriptor.allSongs(count: tracks.count),
                tracks: tracks,
                source: .none,
                timing: timing
            )
            dismiss()
        })

        // 6. Local Playlists (honor Settings toggle)
        if SettingsManager.shared.localPlaylistsEnabled {
            for lp in localPlaylists.playlists {
                let desc = ActivePlaylistDescriptor(
                    id: "local:\(lp.id.uuidString)",
                    kind: .localPlaylist,
                    title: lp.name,
                    trackCount: lp.tracks.count,
                    localPlaylistUUID: lp.id
                )
                list.append(Entry(
                    id: desc.id,
                    descriptor: desc,
                    subtitle: lp.note.isEmpty ? "本机自建歌单" : lp.note,
                    icon: "folder.fill",
                    coverURL: lp.collageArtworkURLs.first,
                    count: lp.tracks.count,
                    group: .local
                ) {
                    player.switchPlaylist(
                        descriptor: desc,
                        tracks: lp.tracks,
                        source: .none,
                        timing: timing
                    )
                    dismiss()
                })
            }
        }

        // 7. Cloud User Playlists
        for pl in account.userPlaylists {
            if account.likedSongsPlaylist?.id == pl.id { continue }
            let desc = ActivePlaylistDescriptor(
                id: "playlist:\(pl.id)",
                kind: .userPlaylist,
                title: pl.name,
                trackCount: pl.trackCount,
                playlistNumericID: pl.id
            )
            let owner = pl.creator?.nickname ?? "云端歌单"
            list.append(Entry(
                id: desc.id,
                descriptor: desc,
                subtitle: owner,
                icon: "music.note.list",
                coverURL: pl.coverURL,
                count: pl.trackCount,
                group: .cloud
            ) {
                await switchToCloudPlaylist(summary: pl, descriptor: desc)
            })
        }

        return list
    }

    private func switchToFavorites(descriptor: ActivePlaylistDescriptor) async {
        if !merged.tracks.isEmpty {
            player.switchPlaylist(
                descriptor: ActivePlaylistDescriptor.mergedFavorites(count: merged.tracks.count),
                tracks: merged.tracks,
                source: .none,
                context: .mergedFavorites,
                timing: timing
            )
            dismiss()
            return
        }
        if let liked = account.likedSongsPlaylist {
            await switchToCloudPlaylist(summary: liked, descriptor: descriptor)
            return
        }
        let localFavs = localHistory.tracks.filter { account.likedTrackIDs.contains($0.id) }
        player.switchPlaylist(
            descriptor: ActivePlaylistDescriptor.favorites(count: localFavs.count),
            tracks: localFavs,
            source: .none,
            timing: timing
        )
        dismiss()
    }

    private func switchToCloudPlaylist(summary: PlaylistSummary, descriptor: ActivePlaylistDescriptor) async {
        let context = PlayContext.playlist(id: summary.id, name: summary.name)
        let offline = !DownloadManager.shared.network.connected
        do {
            if let resolved = try await OfflineContextResolver.resolve(context, offline: offline, online: {
                let response = try await MusicLibrary.playlistDetail(id: summary.id)
                return (response.playlist.tracks, .playlist(summary.id))
            }), !resolved.tracks.isEmpty {
                player.switchPlaylist(
                    descriptor: descriptor,
                    tracks: resolved.tracks,
                    source: resolved.source,
                    context: context,
                    timing: timing
                )
                dismiss()
            } else {
                ToastCenter.shared.show("「\(summary.name)」暂无可播放歌曲")
            }
        } catch {
            ToastCenter.shared.show("加载歌单失败：\(error.localizedDescription)")
        }
    }
}
