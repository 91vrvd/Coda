import Foundation

/// Credential-free disk cache of playlist summaries and liked track IDs per `(provider, userID)`.
/// Eliminates the cold-start blank-row delay for JS plugin platforms (such as NetEase) whose
/// `sessionFingerprint` is nil, rendering cached playlists immediately while fresh data loads
/// silently in the background.
final class LibraryPlaylistsCache: @unchecked Sendable {
    static let shared = LibraryPlaylistsCache()

    struct Entry: Codable, Sendable {
        let providerRaw: String
        let userID: String
        let playlists: [PlaylistSummary]
        let likedTrackIDs: [Int]
        let savedAt: Date
    }

    private let directory: URL
    private let writeQueue = DispatchQueue(label: "wow.caicai.coda.library-playlists-cache", qos: .utility)

    init(directory: URL = CodaDirectories.applicationSupport("LibraryCache")) {
        self.directory = directory
    }

    func load(provider: MusicProvider, userID: String) -> Entry? {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let url = fileURL(provider: provider, userID: trimmed)
        guard let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.providerRaw == provider.rawValue,
              entry.userID == trimmed else {
            return nil
        }
        return entry
    }

    func save(
        provider: MusicProvider,
        userID: String,
        playlists: [PlaylistSummary],
        likedTrackIDs: Set<Int>,
        synchronous: Bool = false
    ) {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let entry = Entry(
            providerRaw: provider.rawValue,
            userID: trimmed,
            playlists: playlists,
            likedTrackIDs: Array(likedTrackIDs),
            savedAt: Date()
        )
        let targetURL = fileURL(provider: provider, userID: trimmed)
        let dir = directory
        let work = {
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(entry)
                try data.write(to: targetURL, options: .atomic)
            } catch {
                // Non-fatal cache write failure; live network refresh remains authoritative.
            }
        }
        if synchronous {
            work()
        } else {
            writeQueue.async(execute: work)
        }
    }

    func clear(provider: MusicProvider, userID: String? = nil) {
        let dir = directory
        let prefix = "\(sanitized(provider.rawValue))_"
        if let userID, !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let url = fileURL(provider: provider, userID: userID.trimmingCharacters(in: .whitespacesAndNewlines))
            writeQueue.async {
                try? FileManager.default.removeItem(at: url)
            }
            return
        }
        writeQueue.async {
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
                return
            }
            for file in files where file.lastPathComponent.hasPrefix(prefix) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    func trimForBudget(bytes: Int64) async -> Bool {
        guard !Task.isCancelled else { return false }
        return await withCheckedContinuation { continuation in
            writeQueue.async { [directory] in
                let removed = StorageBudgetDirectory(directory)?.trim(
                    bytes: bytes, before: Date().addingTimeInterval(-86_400)
                ) { $0.contains("_") && $0.hasSuffix(".json") }
                continuation.resume(returning: removed?.isEmpty == false)
            }
        }
    }

    private func fileURL(provider: MusicProvider, userID: String) -> URL {
        directory.appendingPathComponent("\(sanitized(provider.rawValue))_\(sanitized(userID)).json")
    }

    private func sanitized(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        return String(mapped)
    }
}
