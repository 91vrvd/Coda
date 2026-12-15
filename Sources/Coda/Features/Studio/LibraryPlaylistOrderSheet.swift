import SwiftUI

/// Interactive sheet for reordering or pinning playlists per music platform.
struct StudioSidebarPlaylistOrderSheet: View {
    let provider: MusicProvider
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var mode = AggregateMode.shared
    @ObservedObject private var orderStore = PlaylistOrderStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var items: [PlaylistSummary] = []

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note.list")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("当前平台暂无可排序的歌单")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Section {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, playlist in
                                HStack(spacing: 12) {
                                    CachedAsyncImage(url: playlist.coverURL?.resizedImageURL(96))
                                        .frame(width: 40, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.name)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        Text("\(playlist.trackCount) 首歌曲")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    if index > 0 {
                                        Button {
                                            moveToTop(index)
                                        } label: {
                                            Image(systemName: "arrow.up.to.line")
                                                .font(.caption.weight(.semibold))
                                                .frame(width: 28, height: 28)
                                                .background(Color.primary.opacity(0.06), in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .help("置顶")
                                    }
                                    #if os(macOS)
                                    HStack(spacing: 4) {
                                        Button {
                                            move(index: index, by: -1)
                                        } label: {
                                            Image(systemName: "chevron.up")
                                                .font(.caption.weight(.semibold))
                                                .frame(width: 26, height: 26)
                                                .background(Color.primary.opacity(0.06), in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(index == 0)

                                        Button {
                                            move(index: index, by: 1)
                                        } label: {
                                            Image(systemName: "chevron.down")
                                                .font(.caption.weight(.semibold))
                                                .frame(width: 26, height: 26)
                                                .background(Color.primary.opacity(0.06), in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(index == items.count - 1)
                                    }
                                    #endif
                                }
                                .padding(.vertical, 2)
                            }
                            .onMove { source, destination in
                                items.move(fromOffsets: source, toOffset: destination)
                                persist()
                            }
                        } header: {
                            Text("拖动行或点击按钮调整「\(provider.name)」侧边栏与音乐库歌单顺序")
                        }
                    }
                    #if os(iOS)
                    .environment(\.editMode, .constant(.active))
                    #endif
                }
            }
            .navigationTitle("整理歌单顺序")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if orderStore.hasCustomOrder(for: provider) {
                        Button("恢复默认", role: .destructive) {
                            orderStore.resetOrder(for: provider)
                            reload()
                            ToastCenter.shared.show("已恢复「\(provider.name)」默认歌单顺序")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 500)
        #endif
        .onAppear { reload() }
    }

    private func reload() {
        let likedID = provider == account.provider ? account.likedSongsPlaylist?.id : nil
        items = mode.orderedPlaylists(of: provider, likedID: likedID)
    }

    private func moveToTop(_ index: Int) {
        guard items.indices.contains(index), index > 0 else { return }
        let element = items.remove(at: index)
        items.insert(element, at: 0)
        persist()
    }

    private func move(index: Int, by offset: Int) {
        let target = index + offset
        guard items.indices.contains(index), items.indices.contains(target) else { return }
        items.swapAt(index, target)
        persist()
    }

    private func persist() {
        orderStore.saveOrder(items.map(\.id), for: provider)
    }
}
