import SwiftUI

/// Renders an automatic 2×2 album-art collage for a Local Playlist (or single art / gradient glyph).
struct LocalPlaylistCoverGrid: View {
    let urls: [String]
    var size: CGFloat = 56
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if urls.count >= 4 {
                let half = size / 2
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        tile(urls[0], side: half)
                        tile(urls[1], side: half)
                    }
                    HStack(spacing: 0) {
                        tile(urls[2], side: half)
                        tile(urls[3], side: half)
                    }
                }
            } else if let first = urls.first {
                CachedAsyncImage(url: first.resizedImageURL(240), animated: false)
                    .frame(width: size, height: size)
            } else {
                LinearGradient(
                    colors: [Theme.accent.opacity(0.85), Color.indigo.opacity(0.75)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(
                    Image(systemName: "music.note.list")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                )
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private func tile(_ url: String, side: CGFloat) -> some View {
        CachedAsyncImage(url: url.resizedImageURL(160), animated: false)
            .frame(width: side, height: side)
            .clipped()
    }
}

/// Library-embedded card section for Device-Local Playlists ("本地歌单").
struct LocalPlaylistsLibrarySection: View {
    @ObservedObject private var store = LocalPlaylistStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @EnvironmentObject private var player: PlayerService

    @State private var showCreateAlert = false
    @State private var newName = ""
    @State private var newNote = ""
    @State private var selectedPlaylistID: UUID?

    var body: some View {
        if settings.enhancedFeaturesEnabled && settings.localPlaylistsEnabled {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Text("本地歌单")
                        .font(.headline)
                    Text("不依赖平台账号")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        newName = ""
                        newNote = ""
                        showCreateAlert = true
                    } label: {
                        Label("新建", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.14), in: Capsule())
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }

                LocalPlaylistImportButton()
                    .font(.subheadline)

                if store.playlists.isEmpty {
                    Button {
                        newName = ""
                        newNote = ""
                        showCreateAlert = true
                    } label: {
                        HStack(spacing: 12) {
                            LocalPlaylistCoverGrid(urls: [], size: 48, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("创建你的第一个本地歌单")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("自由收录网易云、QQ、酷狗、汽水与离线下载曲目，离线也能随时打开")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.accent)
                        }
                        .padding(12)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(store.playlists) { playlist in
                            Button {
                                selectedPlaylistID = playlist.id
                            } label: {
                                HStack(spacing: 12) {
                                    LocalPlaylistCoverGrid(urls: playlist.collageArtworkURLs, size: 52, cornerRadius: 10)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(playlist.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(playlist.note.isEmpty
                                             ? "\(playlist.tracks.count) 首歌曲 · 仅保存在本机"
                                             : "\(playlist.tracks.count) 首 · \(playlist.note)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if !playlist.tracks.isEmpty {
                                        Button {
                                            player.play(tracks: playlist.tracks, source: .none)
                                        } label: {
                                            Image(systemName: "play.circle.fill")
                                                .font(.title2)
                                                .foregroundStyle(Theme.accent)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(10)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .alert("新建本地歌单", isPresented: $showCreateAlert) {
                TextField("歌单名称（例如：深夜开车、跑步歌单）", text: $newName)
                TextField("备注说明（可选）", text: $newNote)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    let created = store.createPlaylist(name: newName, note: newNote)
                    selectedPlaylistID = created.id
                }
            } message: {
                Text("本地歌单保存在当前设备，可混合收录任意平台及离线下载歌曲。")
            }
            .sheet(item: Binding(
                get: { selectedPlaylistID.map(LocalPlaylistSheetID.init) },
                set: { selectedPlaylistID = $0?.id }
            )) { item in
                NavigationStack {
                    LocalPlaylistDetailView(playlistID: item.id)
                        .environmentObject(player)
                }
                #if os(macOS)
                .frame(minWidth: 520, minHeight: 540)
                #endif
            }
        }
    }
}

private struct LocalPlaylistSheetID: Identifiable {
    let id: UUID
}

/// Standalone sheet for managing all Local Playlists (accessible from Quick Hub / Settings / Library).
struct LocalPlaylistsManagerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var store = LocalPlaylistStore.shared

    @State private var showCreateAlert = false
    @State private var newName = ""
    @State private var newNote = ""

    var body: some View {
        NavigationStack {
            List {
                LocalPlaylistImportButton()
                if store.playlists.isEmpty {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)
                            Text("还没有本地歌单")
                                .font(.headline)
                            Text("点右上角「+」新建歌单，或在任意歌曲的「收藏到歌单」里一键加入。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                } else {
                    Section("共 \(store.playlists.count) 个本地歌单") {
                        ForEach(store.playlists) { playlist in
                            NavigationLink {
                                LocalPlaylistDetailView(playlistID: playlist.id)
                                    .environmentObject(player)
                            } label: {
                                HStack(spacing: 12) {
                                    LocalPlaylistCoverGrid(urls: playlist.collageArtworkURLs, size: 48, cornerRadius: 9)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(playlist.name)
                                            .font(.body.weight(.semibold))
                                            .lineLimit(1)
                                        Text("\(playlist.tracks.count) 首歌曲" + (playlist.note.isEmpty ? "" : " · \(playlist.note)"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets where store.playlists.indices.contains(idx) {
                                store.deletePlaylist(id: store.playlists[idx].id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("本地歌单")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        newName = ""
                        newNote = ""
                        showCreateAlert = true
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                }
            }
            .alert("新建本地歌单", isPresented: $showCreateAlert) {
                TextField("歌单名称", text: $newName)
                TextField("备注（可选）", text: $newNote)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    store.createPlaylist(name: newName, note: newNote)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 480)
        #endif
    }
}

/// Full Local Playlist Detail page: Play All, Shuffle All, in-page search, drag reorder,
/// rename, import downloaded songs, and remove tracks.
struct LocalPlaylistDetailView: View {
    let playlistID: UUID

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var store = LocalPlaylistStore.shared
    @ObservedObject private var downloads = DownloadManager.shared
    @ObservedObject private var settings = SettingsManager.shared

    @State private var searchText = ""
    @State private var showRenameAlert = false
    @State private var editName = ""
    @State private var editNote = ""
    @State private var showDeleteConfirm = false
    @State private var showImportDownloads = false

    private var playlist: LocalPlaylist? {
        store.playlist(id: playlistID)
    }

    private var filteredTracks: [Track] {
        guard let playlist else { return [] }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return playlist.tracks }
        return playlist.tracks.filter {
            $0.name.lowercased().contains(q)
                || $0.artistNames.lowercased().contains(q)
                || $0.album.name.lowercased().contains(q)
        }
    }

    var body: some View {
        Group {
            if let playlist {
                ScrollViewReader { scrollProxy in
                List {
                    Section {
                        VStack(spacing: 14) {
                            HStack(spacing: 14) {
                                LocalPlaylistCoverGrid(urls: playlist.collageArtworkURLs, size: 78, cornerRadius: 14)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(playlist.name)
                                        .font(.title3.weight(.bold))
                                        .lineLimit(2)
                                    Text("\(playlist.tracks.count) 首歌曲 · 本机离线保存")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if !playlist.note.isEmpty {
                                        Text(playlist.note)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 0)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    guard !filteredTracks.isEmpty else { return }
                                    player.play(tracks: filteredTracks, source: .none)
                                } label: {
                                    Label("播放全部", systemImage: "play.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)
                                .disabled(filteredTracks.isEmpty)

                                Button {
                                    guard !filteredTracks.isEmpty else { return }
                                    player.playShuffled(tracks: filteredTracks, source: .none)
                                } label: {
                                    Label("随机播放", systemImage: "shuffle")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(.primary)
                                }
                                .buttonStyle(.plain)
                                .disabled(filteredTracks.isEmpty)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if !playlist.tracks.isEmpty {
                        LocalPlaylistExportMenu(playlist: playlist)
                        Section {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                                TextField("搜索歌单内歌曲、歌手或专辑", text: $searchText)
                                    .textFieldStyle(.plain)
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
                        }
                    }

                    Section(filteredTracks.isEmpty ? "暂无歌曲" : "歌曲列表（支持长按拖动排序）") {
                        if filteredTracks.isEmpty {
                            VStack(spacing: 8) {
                                Text(playlist.tracks.isEmpty
                                     ? "歌单还是空的，可以从「已下载」一键导入，或在任意歌曲菜单中点「收藏到歌单」。"
                                     : "没有匹配「\(searchText)」的歌曲")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if playlist.tracks.isEmpty && !downloads.offlineTracks.isEmpty {
                                    Button("从已下载导入歌曲") {
                                        showImportDownloads = true
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Theme.accent)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        } else {
                            ForEach(filteredTracks) { track in
                                Button {
                                    player.play(tracks: filteredTracks, source: .none, startAt: track)
                                } label: {
                                    HStack(spacing: 10) {
                                        CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(100), animated: false)
                                            .frame(width: 42, height: 42)
                                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.name)
                                                .font(.subheadline.weight(player.currentTrack?.id == track.id ? .bold : .medium))
                                                .foregroundStyle(player.currentTrack?.id == track.id ? Theme.accent : .primary)
                                                .lineLimit(1)
                                            Text("\(track.artistNames) · \(track.provider.name)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if player.currentTrack?.id == track.id {
                                            Image(systemName: "waveform")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(Theme.accent)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(track.id)
                                .overlay { TrackLocateHighlightOverlay(trackID: track.id) }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        store.removeTrack(trackID: track.id, from: playlistID)
                                    } label: {
                                        Label("移除", systemImage: "trash")
                                    }
                                }
                            }
                            .onMove { offsets, dest in
                                guard searchText.isEmpty else { return }
                                store.moveTracks(in: playlistID, fromOffsets: offsets, toOffset: dest)
                            }
                        }
                    }
                }
                .navigationTitle(playlist.name)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            if let current = player.currentTrack {
                                Button {
                                    let added = store.addTracks([current], to: playlistID)
                                    ToastCenter.shared.show(added > 0 ? "已收入当前正在播放的歌曲" : "这首歌已在本歌单中")
                                } label: {
                                    Label("收入当前播放歌曲", systemImage: "plus.circle")
                                }
                            }
                            if !downloads.offlineTracks.isEmpty {
                                Button {
                                    showImportDownloads = true
                                } label: {
                                    Label("从已下载导入歌曲", systemImage: "arrow.down.circle")
                                }
                            }
                            Button {
                                editName = playlist.name
                                editNote = playlist.note
                                showRenameAlert = true
                            } label: {
                                Label("编辑歌单名称与备注", systemImage: "pencil")
                            }
                            Divider()
                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Label("删除此本地歌单", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .alert("编辑本地歌单", isPresented: $showRenameAlert) {
                    TextField("歌单名称", text: $editName)
                    TextField("备注（可选）", text: $editNote)
                    Button("取消", role: .cancel) {}
                    Button("保存") {
                        store.renamePlaylist(id: playlistID, name: editName, note: editNote)
                    }
                }
                .confirmationDialog("确定删除本地歌单「\(playlist.name)」？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                    Button("删除歌单", role: .destructive) {
                        store.deletePlaylist(id: playlistID)
                        dismiss()
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("仅删除歌单列表，不会删除已下载的音频文件。")
                }
                .sheet(isPresented: $showImportDownloads) {
                    ImportDownloadsToLocalPlaylistSheet(playlistID: playlistID)
                }
                .overlay(alignment: .trailing) {
                    if settings.alphabetIndexBarEnabled,
                       let indexData = AlphabetIndexData.fromTracks(filteredTracks, filter: searchText) {
                        AlphabetIndexBar(letters: indexData.letters) { letter in
                            if let rawID = indexData.scrollTarget(for: letter), let targetID = Int(rawID) {
                                scrollProxy.scrollTo(targetID, anchor: .top)
                            }
                        }
                        .padding(.trailing, 4)
                        .padding(.vertical, 24)
                        .zIndex(2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let playingID = player.currentTrack?.id,
                       filteredTracks.contains(where: { $0.id == playingID }) {
                        let hasAlphaIndex = settings.alphabetIndexBarEnabled && AlphabetIndexData.fromTracks(filteredTracks, filter: searchText) != nil
                        LocatePlayingTrackButton {
                            withAnimation(.easeInOut(duration: 0.35)) {
                                scrollProxy.scrollTo(playingID, anchor: .center)
                            }
                            TrackLocateCoordinator.shared.pulse(trackID: playingID)
                        }
                        .padding(.trailing, hasAlphaIndex ? 44 : 18)
                        .padding(.bottom, 22)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                }
            } else {
                Text("歌单已删除")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ImportDownloadsToLocalPlaylistSheet: View {
    let playlistID: UUID
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var downloads = DownloadManager.shared
    @ObservedObject private var store = LocalPlaylistStore.shared
    @State private var selectedIDs: Set<Int> = []

    var body: some View {
        NavigationStack {
            List(downloads.offlineTracks, id: \.id) { item in
                let track = item.track
                let alreadyIn = store.contains(trackID: track.id, in: playlistID)
                let picked = selectedIDs.contains(track.id)
                Button {
                    guard !alreadyIn else { return }
                    if picked { selectedIDs.remove(track.id) } else { selectedIDs.insert(track.id) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: alreadyIn ? "checkmark.circle.fill" : (picked ? "checkmark.circle.fill" : "circle"))
                            .foregroundStyle(alreadyIn ? .secondary : (picked ? Theme.accent : .secondary))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(alreadyIn ? "\(track.artistNames) · 已在歌单中" : track.artistNames)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("从已下载导入")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("导入(\(selectedIDs.count))") {
                        let chosen = downloads.offlineTracks.map(\.track).filter { selectedIDs.contains($0.id) }
                        let count = store.addTracks(chosen, to: playlistID)
                        ToastCenter.shared.show("已导入 \(count) 首歌曲到本地歌单")
                        dismiss()
                    }
                    .disabled(selectedIDs.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        #endif
    }
}

/// Drop-in section for `AddToPlaylistSheet` / `NowPlayingAddToPlaylistColumn` so any track
/// from any platform can be added to a Local Playlist in one tap.
struct AddToLocalPlaylistSection: View {
    let tracks: [Track]
    var onAdded: (() -> Void)? = nil

    @ObservedObject private var store = LocalPlaylistStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @State private var showCreateAlert = false
    @State private var newName = ""

    var body: some View {
        if settings.enhancedFeaturesEnabled && settings.localPlaylistsEnabled {
            Section("本地歌单（跨平台离线）") {
                Button {
                    newName = ""
                    showCreateAlert = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.badge.plus")
                            .foregroundStyle(Theme.accent)
                        Text("新建本地歌单并收入")
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)

                ForEach(store.playlists) { playlist in
                    let alreadyContainsAll = !tracks.isEmpty && tracks.allSatisfy { store.contains(trackID: $0.id, in: playlist.id) }
                    Button {
                        let added = store.addTracks(tracks, to: playlist.id)
                        if added > 0 {
                            ToastCenter.shared.show("已加入本地歌单「\(playlist.name)」")
                        } else {
                            ToastCenter.shared.show("歌曲已在本地歌单「\(playlist.name)」中")
                        }
                        onAdded?()
                    } label: {
                        HStack(spacing: 10) {
                            LocalPlaylistCoverGrid(urls: playlist.collageArtworkURLs, size: 36, cornerRadius: 7)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(playlist.tracks.count) 首歌曲")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if alreadyContainsAll {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .alert("新建本地歌单", isPresented: $showCreateAlert) {
                TextField("歌单名称", text: $newName)
                Button("取消", role: .cancel) {}
                Button("创建并收入") {
                    let created = store.createPlaylist(name: newName, initialTracks: tracks)
                    ToastCenter.shared.show("已创建「\(created.name)」并收入 \(tracks.count) 首")
                    onAdded?()
                }
            }
        }
    }
}
