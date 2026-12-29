import SwiftUI

/// Centralized visibility manager for Library sections, playlists, and NetEase podcasts.
struct LibraryVisibilitySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var mode = AggregateMode.shared
    @ObservedObject private var podcasts = NeteasePodcastStore.shared
    @EnvironmentObject private var account: AccountStore

    private var allPodcasts: [NeteasePodcastRadio] {
        var seen = Set<Int>()
        let combined = podcasts.subscribedRadios + podcasts.createdRadios + podcasts.recommendedRadios
        return combined.filter { seen.insert($0.id).inserted }
    }

    private var hiddenPlaylistCount: Int {
        settings.hiddenLibraryPlaylistIDs.count
    }

    private var hiddenPodcastCount: Int {
        settings.hiddenLibraryPodcastIDs.count
    }

    var body: some View {
        NavigationStack {
            List {
                sectionsGroup
                playlistsGroup
                if account.isLoggedIn(on: .netease) && !allPodcasts.isEmpty {
                    podcastsGroup
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("管理歌单与分区显示")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 540, idealHeight: 620)
        #endif
    }

    private var sectionsGroup: some View {
        Section {
            Toggle("歌单分区", isOn: $settings.showLibraryPlaylistsSection)
            Toggle("网易云播客电台分区", isOn: $settings.showLibraryPodcastsSection)
            Toggle("收藏专辑", isOn: $settings.showLibraryAlbumsSection)
            Toggle("最近播放", isOn: $settings.showRecentCollectionsSection)
        } header: {
            Text("分区显示")
        } footer: {
            Text("隐藏后仅在音乐库首页收起，不会删除任何账号歌单、播客或收藏。")
        }
    }

    @ViewBuilder
    private var playlistsGroup: some View {
        if mode.providers.isEmpty {
            Section("歌单显示") {
                Text("登录后可管理各平台歌单显示")
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(mode.providers) { provider in
                let likedID = provider == account.provider ? account.likedSongsPlaylist?.id : nil
                let playlists = mode.orderedPlaylists(of: provider, likedID: likedID)
                if !playlists.isEmpty {
                    let providerHiddenCount = playlists.filter {
                        settings.isLibraryPlaylistHidden(provider: provider, id: $0.id)
                    }.count
                    Section {
                        if providerHiddenCount > 0 {
                            Button {
                                for playlist in playlists {
                                    settings.setLibraryPlaylistHidden(false, provider: provider, id: playlist.id)
                                }
                            } label: {
                                Label("全部显示（恢复 \(providerHiddenCount) 个）", systemImage: "eye")
                            }
                        }
                        ForEach(playlists) { playlist in
                            Toggle(isOn: Binding(
                                get: { !settings.isLibraryPlaylistHidden(provider: provider, id: playlist.id) },
                                set: { isVisible in
                                    settings.setLibraryPlaylistHidden(!isVisible, provider: provider, id: playlist.id)
                                }
                            )) {
                                HStack(spacing: 10) {
                                    CachedAsyncImage(url: playlist.coverURL?.resizedImageURL(96))
                                        .frame(width: 34, height: 34)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(playlist.name)
                                            .lineLimit(1)
                                        Text("\(playlist.trackCount) 首歌曲")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: {
                        HStack(spacing: 6) {
                            PlatformMark(provider: provider, size: 14)
                            Text("\(provider.name)歌单")
                            if providerHiddenCount > 0 {
                                Text("已隐藏 \(providerHiddenCount)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if hiddenPlaylistCount > 0 {
                Section {
                    Button {
                        settings.hiddenLibraryPlaylistIDs.removeAll()
                        ToastCenter.shared.show("已恢复显示全部歌单")
                    } label: {
                        Label("全部显示所有平台歌单（\(hiddenPlaylistCount)）", systemImage: "eye")
                    }
                }
            }
        }
    }

    private var podcastsGroup: some View {
        Section {
            if hiddenPodcastCount > 0 {
                Button {
                    settings.hiddenLibraryPodcastIDs.removeAll()
                    ToastCenter.shared.show("已恢复显示全部播客/电台")
                } label: {
                    Label("全部显示（恢复 \(hiddenPodcastCount) 个）", systemImage: "eye")
                }
            }
            ForEach(allPodcasts) { radio in
                Toggle(isOn: Binding(
                    get: { !settings.isLibraryPodcastHidden(id: radio.id) },
                    set: { isVisible in
                        settings.setLibraryPodcastHidden(!isVisible, id: radio.id)
                    }
                )) {
                    HStack(spacing: 10) {
                        CachedAsyncImage(url: radio.picURL?.resizedImageURL(96))
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(radio.name)
                                .lineLimit(1)
                            Text("\(radio.programCount) 期")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            HStack(spacing: 6) {
                Text("播客 / 电台显示")
                if hiddenPodcastCount > 0 {
                    Text("已隐藏 \(hiddenPodcastCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
