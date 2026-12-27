import Combine
import Foundation

/// A device-local playlist independent of any cloud music account.
/// Can hold songs from any music platform, downloaded tracks, or local files.
struct LocalPlaylist: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var note: String
    var tracks: [Track]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        note: String = "",
        tracks: [Track] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.note = note
        self.tracks = tracks
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Up to 4 distinct artwork URLs for automatic 2×2 cover collage rendering.
    var collageArtworkURLs: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for track in tracks {
            if let url = track.album.picUrl, !url.isEmpty, seen.insert(url).inserted {
                result.append(url)
                if result.count == 4 { break }
            }
        }
        return result
    }
}

/// Manages persistent offline Local Playlists stored under `Application Support/LocalPlaylists/`.
/// Independent of platform logins so users can curate cross-platform & offline playlists freely.
@MainActor
final class LocalPlaylistStore: ObservableObject {
    static let shared = LocalPlaylistStore()

    @Published private(set) var playlists: [LocalPlaylist] = []

    private let fileURL: URL
    private let isDefaultStore: Bool
    private var revision: UInt64 = 0
    private static let persistenceQueue = DispatchQueue(label: "wow.caicai.coda.local-playlists.io", qos: .utility)

    init(fileURL: URL = CodaDirectories.applicationSupport("LocalPlaylists").appendingPathComponent("local-playlists.json")) {
        self.fileURL = fileURL
        self.isDefaultStore = (fileURL == CodaDirectories.applicationSupport("LocalPlaylists").appendingPathComponent("local-playlists.json"))
        load()
    }

    @discardableResult
    func createPlaylist(name: String, note: String = "", initialTracks: [Track] = []) -> LocalPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "我的本地歌单 \(playlists.count + 1)" : String(trimmed.prefix(48))
        let deduped = Self.deduplicated(initialTracks)
        let now = Date()
        let playlist = LocalPlaylist(
            name: finalName,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            tracks: deduped,
            createdAt: now,
            updatedAt: now
        )
        playlists.insert(playlist, at: 0)
        persist()
        RunLog.info(.library, "已创建本地歌单「\(finalName)」（\(deduped.count) 首）")
        return playlist
    }

    func renamePlaylist(id: UUID, name: String, note: String? = nil) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        playlists[idx].name = String(trimmed.prefix(48))
        if let note {
            playlists[idx].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        playlists[idx].updatedAt = Date()
        persist()
    }

    func deletePlaylist(id: UUID) {
        playlists.removeAll { $0.id == id }
        persist()
    }

    @discardableResult
    func addTracks(_ incoming: [Track], to playlistID: UUID) -> Int {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return 0 }
        var existingIDs = Set(playlists[idx].tracks.map(\.id))
        var added = 0
        for track in incoming where existingIDs.insert(track.id).inserted {
            playlists[idx].tracks.append(track)
            added += 1
        }
        if added > 0 {
            playlists[idx].updatedAt = Date()
            persist()
        }
        return added
    }

    func removeTrack(trackID: Int, from playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        let before = playlists[idx].tracks.count
        playlists[idx].tracks.removeAll { $0.id == trackID }
        if playlists[idx].tracks.count != before {
            playlists[idx].updatedAt = Date()
            persist()
        }
    }

    func moveTracks(in playlistID: UUID, fromOffsets: IndexSet, toOffset: Int) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[idx].tracks.move(fromOffsets: fromOffsets, toOffset: toOffset)
        playlists[idx].updatedAt = Date()
        persist()
    }

    func contains(trackID: Int, in playlistID: UUID) -> Bool {
        guard let playlist = playlists.first(where: { $0.id == playlistID }) else { return false }
        return playlist.tracks.contains { $0.id == trackID }
    }

    func playlist(id: UUID) -> LocalPlaylist? {
        playlists.first { $0.id == id }
    }

    private func load() {
        guard isDefaultStore else {
            // Keep isolated test stores deterministic & synchronous.
            guard let data = try? Data(contentsOf: fileURL),
                  let decoded = try? JSONDecoder().decode([LocalPlaylist].self, from: data) else {
                playlists = []
                return
            }
            playlists = decoded
            return
        }
        let targetURL = fileURL
        let expectedRevision = revision
        Self.persistenceQueue.async { [weak self] in
            guard let data = try? Data(contentsOf: targetURL),
                  let decoded = try? JSONDecoder().decode([LocalPlaylist].self, from: data) else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self, self.revision == expectedRevision else { return }
                self.playlists = decoded
            }
        }
    }

    private func persist() {
        revision &+= 1
        let snapshot = playlists
        let targetURL = fileURL
        if !isDefaultStore {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: targetURL, options: .atomic)
            }
            return
        }
        Self.persistenceQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    nonisolated static func deduplicated(_ tracks: [Track]) -> [Track] {
        var seen: Set<Int> = []
        return tracks.filter { seen.insert($0.id).inserted }
    }
}
