import SwiftUI

/// Local bookmark store for external playlists and albums on platforms that do not support
/// cloud subscription (e.g. Apple Music / guest / unsupported plugins), ensuring the [☆] button
/// on every playlist and album detail page always works (#26).
@MainActor
final class LocalFavoritesStore: ObservableObject {
    static let shared = LocalFavoritesStore()

    enum Kind: String, Codable, Hashable, Sendable {
        case playlist
        case album
    }

    struct Item: Codable, Identifiable, Hashable, Sendable {
        var id: String { "\(kind.rawValue):\(itemID)" }
        let kind: Kind
        let itemID: Int
        let providerRaw: String
        var title: String
        var subtitle: String
        var coverURL: String?
        var trackCount: Int
        var savedAt: Date

        var provider: MusicProvider? { MusicProvider(rawValue: providerRaw) }
    }

    @Published private(set) var items: [Item] = []

    private let fileURL: URL

    var playlists: [Item] { items.filter { $0.kind == .playlist } }
    var albums: [Item] { items.filter { $0.kind == .album } }

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? CodaDirectories.applicationSupport("local_favorites.json")
        load()
    }

    func isSaved(kind: Kind, id: Int) -> Bool {
        items.contains { $0.kind == kind && $0.itemID == id }
    }

    @discardableResult
    func toggle(
        kind: Kind,
        id: Int,
        provider: MusicProvider,
        title: String,
        subtitle: String,
        coverURL: String?,
        trackCount: Int
    ) -> Bool {
        if let idx = items.firstIndex(where: { $0.kind == kind && $0.itemID == id }) {
            items.remove(at: idx)
            save()
            return false
        }
        let item = Item(
            kind: kind,
            itemID: id,
            providerRaw: provider.rawValue,
            title: title,
            subtitle: subtitle,
            coverURL: coverURL,
            trackCount: trackCount,
            savedAt: Date()
        )
        items.insert(item, at: 0)
        save()
        return true
    }

    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Item].self, from: data) else {
            items = []
            return
        }
        items = decoded.sorted { $0.savedAt > $1.savedAt }
    }

    private func save() {
        let parent = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}

/// Renders locally bookmarked playlists & albums inside LibraryView whenever the user
/// has saved collections from platforms without native cloud subscribe (#26).
struct LocalFavoritesLibrarySection: View {
    @ObservedObject private var store = LocalFavoritesStore.shared
    @Environment(\.openDestination) private var openDestination

    var body: some View {
        if !store.items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                HStack {
                    Label("本地收藏的歌单与专辑", systemImage: "star.fill")
                        .font(Theme.Typography.sectionTitle)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(store.items.count) 项")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Theme.Spacing.control) {
                        ForEach(store.items) { item in
                            Button {
                                switch item.kind {
                                case .playlist: openDestination(.playlist(item.itemID))
                                case .album: openDestination(.album(item.itemID))
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack(alignment: .bottomLeading) {
                                        CachedAsyncImage(url: item.coverURL?.resizedImageURL(320), animated: false) {
                                            ZStack {
                                                Color.primary.opacity(0.08)
                                                Image(systemName: item.kind == .album ? "opticaldisc" : "music.note.list")
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(width: 120, height: 120)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        Text(item.kind == .album ? "专辑" : "歌单")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.black.opacity(0.62), in: Capsule())
                                            .padding(6)
                                    }
                                    Text(item.title)
                                        .font(Theme.Typography.secondary.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .frame(width: 120, alignment: .leading)
                                    Text(item.subtitle.isEmpty ? (item.provider?.name ?? "本地收藏") : item.subtitle)
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .frame(width: 120, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("取消本地收藏", role: .destructive) {
                                    store.remove(item)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}
