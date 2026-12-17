import Foundation

/// Lightweight local disk snapshot cache for Home page discovery modules (daily songs,
/// playlists, song shelves, radars, new albums, top artists). Stores only non-sensitive
/// public catalog items under `Caches/HomeSnapshots/` so cold launch / reopen renders
/// immediately at 0ms while live data refreshes silently in the background.
enum HomeSnapshotCache {
    struct CachedAlbum: Codable {
        let id: Int
        let name: String
        let picUrl: String?
        let artistName: String
        let publishTime: Int
        let size: Int
        let subType: String?
        let alias: [String]

        init(_ album: AlbumSummary) {
            id = album.id; name = album.name; picUrl = album.picUrl; artistName = album.artistName
            publishTime = album.publishTime; size = album.size; subType = album.subType; alias = album.alias
        }

        var model: AlbumSummary {
            AlbumSummary(id: id, name: name, picUrl: picUrl, artistName: artistName,
                         publishTime: publishTime, size: size, subType: subType, alias: alias)
        }
    }

    struct CachedArtist: Codable {
        let id: Int
        let name: String
        let picUrl: String?
        let albumSize: Int
        let musicSize: Int
        let briefDesc: String?
        let alias: [String]
        let followed: Bool

        init(_ artist: ArtistSummary) {
            id = artist.id; name = artist.name; picUrl = artist.picUrl
            albumSize = artist.albumSize; musicSize = artist.musicSize
            briefDesc = artist.briefDesc; alias = artist.alias; followed = artist.followed
        }

        var model: ArtistSummary {
            ArtistSummary(id: id, name: name, picUrl: picUrl, albumSize: albumSize,
                          musicSize: musicSize, briefDesc: briefDesc, alias: alias, followed: followed)
        }
    }

    struct Snapshot: Codable {
        var daily: [Track]
        var radars: [RadarPlaylist]
        var albums: [CachedAlbum]
        var artists: [CachedArtist]
        var discoveryPlaylists: [String: [PlaylistSummary]]
        var discoverySongs: [String: [Track]]
        var savedAt: Date
    }

    private static let maxAge: TimeInterval = 7 * 24 * 3600

    private static func fileURL(for key: String) -> URL {
        let dir = CodaDirectories.caches("HomeSnapshots")
        let safe = key.replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent("\(safe).json")
    }

    static func load(key: String) -> Snapshot? {
        let url = fileURL(for: key)
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return nil
        }
        guard Date().timeIntervalSince(snapshot.savedAt) <= maxAge else { return nil }
        return snapshot
    }

    static func save(_ snapshot: Snapshot, key: String) {
        let url = fileURL(for: key)
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    static func clearAll() {
        let dir = CodaDirectories.caches("HomeSnapshots")
        try? FileManager.default.removeItem(at: dir)
    }
}
