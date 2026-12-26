import SwiftUI

/// The iPad queue shares the player's backdrop and replaces its lyric column.
/// There is no navigation container, sheet chrome, or separate background.
struct IOSInlinePlaybackQueueView: View {
    private enum QueueTab: String, CaseIterable {
        case upcoming = "待播清单"
        case history = "播放历史"
    }

    @EnvironmentObject private var player: PlayerService
    @Environment(\.nowPlayingFlushPanelEdges) private var flushPanelEdges
    @ObservedObject private var history = LocalPlaybackHistory.shared
    @AppStorage(HostFeature.queueEditing.key) private var queueEditing = true
    @State private var selectedTab: QueueTab = .upcoming
    @State private var rows: [InlineQueueItem] = []

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: Theme.Spacing.component) {
                HStack(alignment: .center, spacing: Theme.Spacing.small) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text(selectedTab.rawValue)
                            .font(Theme.Typography.sectionTitle.weight(.bold))
                        Text(selectedTab == .upcoming ? "\(player.upcomingTracks.count) 首歌曲" : "\(history.records.count) 首历史")
                            .font(Theme.Typography.secondary.weight(.medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer(minLength: 8)
                    if player.currentTrack != nil {
                        Button {
                            selectedTab = .upcoming
                            Task { @MainActor in
                                await Task.yield()
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    if let firstID = rows.first?.id {
                                        proxy.scrollTo(firstID, anchor: .top)
                                    } else {
                                        proxy.scrollTo("ios-queue-top", anchor: .top)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "scope")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 28, height: 28)
                                .background(Theme.accent.opacity(0.18), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("定位到当前播放列表顶部")
                    }
                    Picker("", selection: $selectedTab) {
                        ForEach(QueueTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 168)
                    if selectedTab == .history && !history.records.isEmpty {
                        Button {
                            history.clear()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.72))
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空播放历史")
                    }
                }
                .padding(.horizontal, flushPanelEdges ? 0 : Theme.Spacing.small)

                if selectedTab == .upcoming {
                    upcomingList
                } else {
                    historyList
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, flushPanelEdges ? 0 : Theme.Layout.trackListInset)
        .padding(.top, flushPanelEdges ? 0 : Theme.Spacing.component)
        .accessibilityIdentifier("inlinePlaybackQueue")
        .task {
            if !history.isLoaded { await history.load() }
        }
        .onAppear { reconcile(player.upcomingTracks) }
        .onChange(of: player.upcomingTracks) { reconcile($0) }
    }

    private var upcomingList: some View {
        List {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                inlineRow(item.track, upcomingIndex: index)
                    .id(item.id)
                    .moveDisabled(!queueEditing)
                    .listRowInsets(EdgeInsets(top: 7, leading: flushPanelEdges ? 0 : 8, bottom: 7, trailing: flushPanelEdges ? 0 : 8))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            .onMove { offsets, destination in
                guard queueEditing else { return }
                if player.moveUpcoming(from: offsets, to: destination, matching: rows.map { $0.track.id }) {
                    rows.move(fromOffsets: offsets, toOffset: destination)
                } else {
                    reconcile(player.upcomingTracks)
                }
            }
            if rows.isEmpty {
                Text(player.currentTrack == nil ? "播放队列是空的" : "没有待播歌曲")
                    .id("ios-queue-top")
                    .font(Theme.Typography.body)
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, minHeight: 140)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            PlaybackHandoffList()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(iOS)
        .environment(\.editMode, .constant(queueEditing ? .active : .inactive))
        #endif
        .mask {
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.025),
                .init(color: .black, location: 0.91),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
    }

    private var historyList: some View {
        List {
            if history.records.isEmpty {
                Text("暂无播放历史记录")
                    .font(Theme.Typography.body)
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, minHeight: 140)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(Array(history.records.prefix(120).enumerated()), id: \.offset) { _, record in
                    historyRow(record)
                        .listRowInsets(EdgeInsets(top: 7, leading: flushPanelEdges ? 0 : 8, bottom: 7, trailing: flushPanelEdges ? 0 : 8))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .mask {
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.025),
                .init(color: .black, location: 0.91),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
    }

    private func historyRow(_ record: RecentSongPlayRecord) -> some View {
        let track = record.song
        return Button {
            player.playTrack(track)
        } label: {
            HStack(spacing: Theme.Spacing.control) {
                CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(144), animated: false)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    Text(track.name)
                        .font(Theme.Typography.body.weight(.medium))
                        .foregroundStyle(player.currentTrack?.id == track.id ? Theme.accent : .white.opacity(0.95))
                    Text("\(track.artistNames) · \(Self.historyTimeText(record.playedAt))")
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                player.addToPlayNext(track)
            } label: {
                Label("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
        }
    }

    private static let timeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    private static func historyTimeText(_ date: Date) -> String {
        timeFormatter.localizedString(for: date, relativeTo: .now)
    }

    /// Keep a distinct identity per occurrence, including duplicate songs,
    /// so native drag reordering moves the same row throughout the gesture.
    private func reconcile(_ tracks: [Track]) {
        var available = Dictionary(grouping: rows, by: { $0.track.id })
        rows = tracks.map { track in
            if var matches = available[track.id], !matches.isEmpty {
                var item = matches.removeFirst()
                available[track.id] = matches
                item.track = track
                return item
            }
            return InlineQueueItem(track: track)
        }
    }

    private func inlineRow(_ track: Track, upcomingIndex: Int) -> some View {
        Button {
            player.jumpToUpcoming(at: upcomingIndex, matching: track.id)
        } label: {
            HStack(spacing: Theme.Spacing.control) {
                CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(144), animated: false)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    Text(track.name)
                        .font(Theme.Typography.body.weight(.medium))
                        .foregroundStyle(.white.opacity(0.95))
                    Text(track.artistNames)
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                player.removeUpcoming(at: upcomingIndex, matching: track.id)
            } label: {
                Label("从待播清单移除", systemImage: "minus.circle")
            }
        }
        .accessibilityAction(named: Text("上移")) {
            if upcomingIndex > 0 {
                moveRow(at: upcomingIndex, to: upcomingIndex - 1)
            }
        }
        .accessibilityAction(named: Text("下移")) {
            if upcomingIndex + 1 < rows.count {
                moveRow(at: upcomingIndex, to: upcomingIndex + 2)
            }
        }
    }

    private func moveRow(at index: Int, to destination: Int) {
        guard queueEditing else { return }
        let offsets = IndexSet(integer: index)
        if player.moveUpcoming(from: offsets, to: destination, matching: rows.map { $0.track.id }) {
            withAnimation(.easeInOut(duration: 0.2)) {
                rows.move(fromOffsets: offsets, toOffset: destination)
            }
        }
    }
}

private struct InlineQueueItem: Identifiable {
    let id = UUID()
    var track: Track
}
