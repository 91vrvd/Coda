import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// Library banner & inline entry for device-local audio files (MP3/FLAC/M4A/WAV/AAC).
/// Completely hidden on BOTH macOS and iOS when `settings.localAudioLibraryEnabled == false`
/// or in Pure Vanilla Mode (`!settings.enhancedFeaturesEnabled`).
struct LocalAudioLibrarySection: View {
    @ObservedObject private var store = LocalAudioLibraryStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @EnvironmentObject private var player: PlayerService

    @State private var showManager = false
    @State private var showFileImporter = false
    @State private var showFolderImporter = false

    private static let supportedAudioTypes: [UTType] = {
        var types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        if let flac = UTType(filenameExtension: "flac") { types.append(flac) }
        if let ogg = UTType(filenameExtension: "ogg") { types.append(ogg) }
        if let opus = UTType(filenameExtension: "opus") { types.append(opus) }
        return types
    }()

    var body: some View {
        if settings.enhancedFeaturesEnabled && settings.localAudioLibraryEnabled {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Label("本地音乐", systemImage: "music.note.house.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("MP3 · FLAC · M4A · WAV")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await store.rescan() }
                    } label: {
                        if store.isScanning {
                            ProgressView().controlSize(.mini)
                        } else {
                            Label("扫描", systemImage: "arrow.clockwise")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isScanning)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("导入音频", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showManager = true
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [Color.orange.opacity(0.85), Theme.accent],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 48, height: 48)
                            Image(systemName: "waveform.and.magnifyingglass")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.items.isEmpty ? "扫描本机音频文件" : "本机本地音乐 · \(store.items.count) 首")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(store.items.isEmpty
                                 ? "放入 \(store.managedFolderDisplayPath) 或点右上角导入本地文件/文件夹"
                                 : "\(store.folderGroups.count) 个目录 · 完全离线原生播放，支持内嵌封面与 .lrc 歌词")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        if !store.items.isEmpty {
                            Button {
                                player.play(tracks: store.tracks, source: .none)
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 28))
                                    .foregroundStyle(Theme.accent)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .onAppear {
                store.bootstrapIfNeeded()
            }
            .sheet(isPresented: $showManager) {
                LocalAudioLibraryManagerSheet()
                    .environmentObject(player)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: Self.supportedAudioTypes,
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    Task { await store.importAudioFiles(urls) }
                }
            }
            .fileImporter(
                isPresented: $showFolderImporter,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    Task { await store.addFolder(first) }
                }
            }
        }
    }
}

/// Full local audio file browser & manager (imported files + linked folders + offline playback).
struct LocalAudioLibraryManagerSheet: View {
    @ObservedObject private var store = LocalAudioLibraryStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @EnvironmentObject private var player: PlayerService
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var selectedFolderName: String? = nil
    @State private var showFileImporter = false
    @State private var showFolderImporter = false

    private static let supportedAudioTypes: [UTType] = {
        var types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        if let flac = UTType(filenameExtension: "flac") { types.append(flac) }
        if let ogg = UTType(filenameExtension: "ogg") { types.append(ogg) }
        if let opus = UTType(filenameExtension: "opus") { types.append(opus) }
        return types
    }()

    private var visibleItems: [LocalAudioItem] {
        let base: [LocalAudioItem]
        if let folder = selectedFolderName {
            base = store.items.filter { $0.folderName == folder }
        } else {
            base = store.items
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.lowercased().contains(q)
                || $0.artist.lowercased().contains(q)
                || $0.album.lowercased().contains(q)
                || $0.fileName.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scrollProxy in
            List {
                Section {
                    HStack(spacing: 10) {
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("导入音频文件", systemImage: "doc.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)

                        Button {
                            showFolderImporter = true
                        } label: {
                            Label("添加音乐文件夹", systemImage: "folder.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

                    #if os(macOS)
                    Button {
                        NSWorkspace.shared.open(store.managedFolderURL)
                    } label: {
                        Label("在访达中打开默认本地音乐文件夹", systemImage: "folder")
                    }
                    #else
                    VStack(alignment: .leading, spacing: 4) {
                        Text("自动扫描目录：\(store.managedFolderDisplayPath)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("把 MP3 / FLAC / M4A / WAV 文件拷入该文件夹（可配同名 .lrc 歌词），点右上角刷新即可直接离线播放。")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    #endif
                    LocalCueImportButton()
                } header: {
                    Text("导入与目录扫描")
                }

                if !store.folders.isEmpty {
                    Section("已添加的扫描文件夹（\(store.folders.count)）") {
                        ForEach(store.folders) { folder in
                            HStack {
                                Label(folder.displayName, systemImage: "folder.fill")
                                Spacer()
                                Text(folder.pathHint)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Button(role: .destructive) {
                                    Task { await store.removeFolder(folder) }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.red)
                            }
                        }
                    }
                }

                if store.folderGroups.count > 1 {
                    Section("按文件夹筛选") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip(title: "全部 (\(store.items.count))", isSelected: selectedFolderName == nil) {
                                    selectedFolderName = nil
                                }
                                ForEach(store.folderGroups) { group in
                                    filterChip(title: "\(group.name) (\(group.items.count))", isSelected: selectedFolderName == group.name) {
                                        selectedFolderName = group.name
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    if visibleItems.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 32))
                                .foregroundStyle(.secondary)
                            Text(store.items.isEmpty ? "尚未扫描到本机音频文件" : "没有找到匹配的本地歌曲")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            if store.items.isEmpty {
                                Text("点击上方「导入音频文件」或「添加音乐文件夹」，支持 MP3、FLAC、M4A、WAV、AAC、ALAC。")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        HStack(spacing: 10) {
                            Button {
                                player.play(tracks: visibleItems.map(\.track), source: .none)
                            } label: {
                                Label("播放全部（\(visibleItems.count) 首）", systemImage: "play.fill")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)

                            Button {
                                player.playShuffled(tracks: visibleItems.map(\.track), source: .none)
                            } label: {
                                Label("随机播放", systemImage: "shuffle")
                                    .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)

                        ForEach(visibleItems) { item in
                            Button {
                                let allTracks = visibleItems.map(\.track)
                                player.play(tracks: allTracks, source: .none, startAt: item.track)
                            } label: {
                                HStack(spacing: 12) {
                                    Group {
                                        if let artURL = item.artworkURL {
                                            CachedAsyncImage(url: artURL) {
                                                localPlaceholderIcon
                                            }
                                        } else {
                                            localPlaceholderIcon
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(player.currentTrack?.id == item.id ? Theme.accent : .primary)
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            Text(item.formatBadge)
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(Theme.accent)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Theme.accent.opacity(0.14), in: Capsule())
                                            Text("\(item.artist) · \(item.album)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 6)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        if item.durationMS > 0 {
                                            Text(Self.formatDuration(item.durationMS))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(ByteCountFormatter.string(fromByteCount: item.fileSize, countStyle: .file))
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                            .overlay { TrackLocateHighlightOverlay(trackID: item.id) }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.removeItem(item, deleteManagedFile: item.isManagedCopy)
                                } label: {
                                    Label(item.isManagedCopy ? "删除文件" : "移出列表", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    Text("本地音频列表")
                }
            }
            .searchable(text: $searchText, prompt: "搜索本地歌名、歌手或文件名")
            .navigationTitle("本地音乐")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await store.rescan() }
                    } label: {
                        if store.isScanning {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("重新扫描", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isScanning)
                }
            }
            .onAppear { store.bootstrapIfNeeded() }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: Self.supportedAudioTypes,
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    Task { await store.importAudioFiles(urls) }
                }
            }
            .fileImporter(
                isPresented: $showFolderImporter,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    Task { await store.addFolder(first) }
                }
            }
            .overlay(alignment: .trailing) {
                if settings.alphabetIndexBarEnabled,
                   let indexData = AlphabetIndexData.fromTracks(
                       visibleItems.map(\.track),
                       filter: searchText,
                       rowIDs: visibleItems.map { String($0.id) }
                   ) {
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
                   visibleItems.contains(where: { $0.id == playingID }) {
                    let hasAlphaIndex = settings.alphabetIndexBarEnabled && AlphabetIndexData.fromTracks(
                        visibleItems.map(\.track),
                        filter: searchText,
                        rowIDs: visibleItems.map { String($0.id) }
                    ) != nil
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
        }
        #if os(macOS)
        .frame(minWidth: 540, idealWidth: 620, minHeight: 500, idealHeight: 620)
        #endif
    }

    private var localPlaceholderIcon: some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: "music.note")
                .foregroundStyle(.secondary)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? Theme.accent : Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private static func formatDuration(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
