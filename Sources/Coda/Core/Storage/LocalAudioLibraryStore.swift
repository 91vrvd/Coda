import AVFoundation
import Combine
import CryptoKit
import Foundation

/// A single local audio file discovered on this Mac or iPhone/iPad.
struct LocalAudioItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: Int
    let filePath: String
    let fileName: String
    let folderName: String
    let formatExtension: String
    let fileSize: Int64
    let modifiedAt: Date
    let title: String
    let artist: String
    let album: String
    let durationMS: Int
    let artworkPath: String?
    let isManagedCopy: Bool

    var fileURL: URL { URL(fileURLWithPath: filePath) }
    var artworkURL: URL? { artworkPath.map { URL(fileURLWithPath: $0) } }
    var formatBadge: String { formatExtension.uppercased() }

    var track: Track {
        Track.localAudioFile(
            id: id,
            name: title,
            artist: artist,
            album: album,
            durationMS: durationMS,
            artworkFileURL: artworkURL
        )
    }
}

/// Persisted security-scoped folder bookmark added by the user for local scanning.
struct LocalAudioFolderBookmark: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let displayName: String
    let pathHint: String
    let bookmarkData: Data
    let addedAt: Date
}

/// Grouped local audio folder acting as an automatic local playlist.
struct LocalAudioFolderGroup: Identifiable, Equatable {
    let id: String
    let name: String
    let items: [LocalAudioItem]

    var tracks: [Track] { items.map(\.track) }
    var collageArtworkURLs: [String] {
        var seen: Set<String> = []
        var out: [String] = []
        for item in items {
            if let path = item.artworkURL?.absoluteString, seen.insert(path).inserted {
                out.append(path)
                if out.count == 4 { break }
            }
        }
        return out
    }
}

/// Pure helpers for local audio file discovery, filename parsing, and deterministic ID generation.
enum LocalAudioFileMatcher {
    static let supportedExtensions: Set<String> = [
        "mp3", "flac", "m4a", "wav", "aac", "alac", "aiff", "aif", "caf", "ogg", "opus", "mp4"
    ]

    static func isSupportedAudioFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, supportedExtensions.contains(ext) else { return false }
        let name = url.lastPathComponent
        guard !name.hasPrefix("."), !name.hasPrefix("._") else { return false }
        return true
    }

    /// Generates a stable negative Track.id in a dedicated `-8_900_000_000_000` namespace
    /// so local files never collide with cloud platform song IDs.
    static func deterministicTrackID(for standardizedPath: String) -> Int {
        let digest = SHA256.hash(data: Data(standardizedPath.utf8))
        var raw: UInt64 = 0
        for byte in digest.prefix(6) {
            raw = (raw << 8) | UInt64(byte)
        }
        let offset = Int(raw % 900_000_000_000)
        return -8_000_000_000_000 - offset
    }

    /// Parses common `"Artist - Title"` or `"01 - Artist - Title"` filenames as metadata fallback.
    static func parseFilenameFallback(_ fileName: String) -> (title: String, artist: String) {
        let base = (fileName as NSString).deletingPathExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return ("未知歌曲", "本地音乐") }
        let parts = base.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if parts.count >= 2 {
            // Skip leading numeric track number like "01 - Artist - Title"
            if parts.count >= 3, parts[0].allSatisfy(\.isNumber) {
                return (parts[2...].joined(separator: " - "), parts[1])
            }
            if parts[0].allSatisfy(\.isNumber) {
                return (parts[1], "本地音乐")
            }
            return (parts[1...].joined(separator: " - "), parts[0])
        }
        return (base, "本地音乐")
    }
}

/// Scans and indexes device-local audio files (MP3 / FLAC / M4A / WAV / AAC / ALAC)
/// from Coda's managed local music folder (visible in iOS Files app) plus user-linked folders.
@MainActor
final class LocalAudioLibraryStore: ObservableObject {
    static let shared = LocalAudioLibraryStore()

    @Published private(set) var items: [LocalAudioItem] = []
    @Published private(set) var folders: [LocalAudioFolderBookmark] = []
    @Published private(set) var isScanning = false
    @Published private(set) var lastScanDate: Date?

    private let managedMusicDirectory: URL
    private let artworkCacheDirectory: URL
    private let indexFileURL: URL
    private let bookmarksFileURL: URL
    private var activeSecurityScopedURLs: [UUID: URL] = [:]
    private var itemsByID: [Int: LocalAudioItem] = [:]
    private var hasBootstrapped = false
    private var indexRevision: UInt64 = 0
    private static let persistenceQueue = DispatchQueue(label: "wow.caicai.coda.local-audio.io", qos: .utility)

    /// Lightweight filesystem-only check so online playback never wakes the full local JSON index.
    nonisolated static var hasSavedIndexFile: Bool {
        let url = CodaDirectories.applicationSupport("LocalAudioLibrary").appendingPathComponent("local-audio-index.json")
        return FileManager.default.fileExists(atPath: url.path)
    }

    var tracks: [Track] { items.map(\.track) }

    var folderGroups: [LocalAudioFolderGroup] {
        var grouped: [String: [LocalAudioItem]] = [:]
        var order: [String] = []
        for item in items {
            if grouped[item.folderName] == nil { order.append(item.folderName) }
            grouped[item.folderName, default: []].append(item)
        }
        return order.map { name in
            LocalAudioFolderGroup(id: name, name: name, items: grouped[name] ?? [])
        }
    }

    /// Folder path shown to users so they know where to drop MP3/FLAC files in Files app / Finder.
    var managedFolderDisplayPath: String {
        #if os(iOS)
        return "文件 App ▸ 我的 iPhone ▸ Coda ▸ 本地音乐"
        #else
        return managedMusicDirectory.path
        #endif
    }

    var managedFolderURL: URL { managedMusicDirectory }

    init(
        managedMusicDirectory: URL? = nil,
        supportDirectory: URL = CodaDirectories.applicationSupport("LocalAudioLibrary")
    ) {
        if let managedMusicDirectory {
            self.managedMusicDirectory = managedMusicDirectory
        } else {
            #if os(iOS)
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? supportDirectory
            self.managedMusicDirectory = docs.appendingPathComponent("本地音乐", isDirectory: true)
            #else
            self.managedMusicDirectory = supportDirectory.appendingPathComponent("LocalMusic", isDirectory: true)
            #endif
        }
        self.artworkCacheDirectory = supportDirectory.appendingPathComponent("Artwork", isDirectory: true)
        self.indexFileURL = supportDirectory.appendingPathComponent("local-audio-index.json")
        self.bookmarksFileURL = supportDirectory.appendingPathComponent("local-audio-folders.json")

        loadPersistedState()
    }

    func bootstrapIfNeeded() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        try? FileManager.default.createDirectory(at: managedMusicDirectory, withIntermediateDirectories: true)
        Task { await rescan() }
    }

    func isLocalAudioTrack(_ trackID: Int) -> Bool {
        itemsByID[trackID] != nil
    }

    /// Returns a readable local file URL for `PlayerService` (zero network).
    func playableFileURL(for trackID: Int) -> URL? {
        guard let item = itemsByID[trackID] else { return nil }
        let url = item.fileURL
        if FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        // Re-resolve bookmarked folders in case a security-scoped URL was released.
        resolveBookmarkedFolders()
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The file exchange tools never open a path provided by a playlist.
    /// Resolve active folder grants again and omit stale or indirect entries.
    func fileExchangeItems() async -> [LocalAudioItem] {
        resolveBookmarkedFolders()
        let roots = [managedMusicDirectory] + Array(activeSecurityScopedURLs.values)
        let snapshot = items
        return await Task.detached(priority: .utility) {
            let localRoots = roots.filter {
                (try? $0.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true
            }.map { $0.standardizedFileURL.resolvingSymlinksInPath() }
            return snapshot.filter { LocalPlaylistFiles.isAuthorized($0, roots: localRoots) }
        }.value
    }

    /// Auto-loads a sibling `.lrc` file beside the local audio file if present.
    func sidecarLyrics(for trackID: Int) -> String? {
        guard let audioURL = playableFileURL(for: trackID) else { return nil }
        let lrcURL = audioURL.deletingPathExtension().appendingPathExtension("lrc")
        guard FileManager.default.fileExists(atPath: lrcURL.path),
              let data = try? Data(contentsOf: lrcURL) else { return nil }
        if let utf8 = String(data: data, encoding: .utf8), !utf8.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return utf8
        }
        // Fallback for GBK / GB18030 encoded Chinese .lrc files.
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let gbk = String(data: data, encoding: String.Encoding(rawValue: gb18030)),
           !gbk.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return gbk
        }
        return nil
    }

    /// Imports individual audio files into the managed local music folder and rescans.
    @discardableResult
    func importAudioFiles(_ urls: [URL]) async -> Int {
        try? FileManager.default.createDirectory(at: managedMusicDirectory, withIntermediateDirectories: true)
        var imported = 0
        for source in urls {
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            guard LocalAudioFileMatcher.isSupportedAudioFile(source) else { continue }
            let dest = uniqueDestinationURL(for: source.lastPathComponent, in: managedMusicDirectory)
            do {
                try FileManager.default.copyItem(at: source, to: dest)
                imported += 1
                // Also bring along matching sibling .lrc if accessible.
                let siblingLRC = source.deletingPathExtension().appendingPathExtension("lrc")
                if FileManager.default.fileExists(atPath: siblingLRC.path) {
                    let destLRC = dest.deletingPathExtension().appendingPathExtension("lrc")
                    try? FileManager.default.copyItem(at: siblingLRC, to: destLRC)
                }
            } catch {
                RunLog.warning(.library, "导入本地音频失败（\(source.lastPathComponent)）：\(error.localizedDescription)")
            }
        }
        if imported > 0 {
            await rescan()
            ToastCenter.shared.show("已导入 \(imported) 首本地音频")
        }
        return imported
    }

    /// Links an external local folder (e.g. `~/Music` or an iOS Files directory) via security-scoped bookmark.
    @discardableResult
    func addFolder(_ folderURL: URL) async -> Bool {
        let scoped = folderURL.startAccessingSecurityScopedResource()
        defer { if scoped { folderURL.stopAccessingSecurityScopedResource() } }

        let standardized = folderURL.standardizedFileURL
        if folders.contains(where: { $0.pathHint == standardized.path }) {
            await rescan()
            ToastCenter.shared.show("该目录已在扫描列表中，已重新扫描")
            return true
        }

        let bookmark: Data
        do {
            #if os(macOS)
            bookmark = try standardized.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            #else
            bookmark = try standardized.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            #endif
        } catch {
            RunLog.warning(.library, "保存本地文件夹书签失败：\(error.localizedDescription)")
            ToastCenter.shared.show("无法授权该文件夹，请重试或直接导入音频文件")
            return false
        }

        let entry = LocalAudioFolderBookmark(
            id: UUID(),
            displayName: standardized.lastPathComponent.isEmpty ? standardized.path : standardized.lastPathComponent,
            pathHint: standardized.path,
            bookmarkData: bookmark,
            addedAt: Date()
        )
        folders.append(entry)
        saveBookmarks()
        await rescan()
        ToastCenter.shared.show("已添加本地音乐目录「\(entry.displayName)」")
        return true
    }

    func removeFolder(_ folder: LocalAudioFolderBookmark) async {
        if let active = activeSecurityScopedURLs.removeValue(forKey: folder.id) {
            active.stopAccessingSecurityScopedResource()
        }
        folders.removeAll { $0.id == folder.id }
        saveBookmarks()
        await rescan()
    }

    func removeItem(_ item: LocalAudioItem, deleteManagedFile: Bool = true) {
        if deleteManagedFile && item.isManagedCopy {
            try? FileManager.default.removeItem(at: item.fileURL)
        }
        items.removeAll { $0.id == item.id }
        rebuildLookup()
        saveIndex()
    }

    /// Recursively scans Coda's managed local music directory + all user-linked folders off the main thread.
    func rescan() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }

        try? FileManager.default.createDirectory(at: managedMusicDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: artworkCacheDirectory, withIntermediateDirectories: true)

        resolveBookmarkedFolders()

        let managedRoot = managedMusicDirectory
        let artworkRoot = artworkCacheDirectory
        let linkedRoots: [(url: URL, name: String)] = folders.compactMap { folder in
            if let resolved = activeSecurityScopedURLs[folder.id] {
                return (resolved, folder.displayName)
            }
            let fallback = URL(fileURLWithPath: folder.pathHint)
            if FileManager.default.fileExists(atPath: fallback.path) {
                return (fallback, folder.displayName)
            }
            return nil
        }
        let existingByPath = Dictionary(uniqueKeysWithValues: items.map { ($0.filePath, $0) })

        let scanned: [LocalAudioItem] = await Task.detached(priority: .utility) {
            var discovered: [LocalAudioItem] = []
            var seenPaths: Set<String> = []

            let roots: [(url: URL, folderLabel: String, managed: Bool)] =
                [(managedRoot, "本地音乐", true)]
                + linkedRoots.map { ($0.url, $0.name, false) }

            for root in roots {
                let files = Self.enumerateAudioFiles(under: root.url)
                for fileURL in files {
                    let stdPath = fileURL.standardizedFileURL.path
                    guard seenPaths.insert(stdPath).inserted else { continue }
                    let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                    let size = Int64(values?.fileSize ?? 0)
                    let modified = values?.contentModificationDate ?? .distantPast

                    // Reuse already-indexed metadata when file size & mtime haven't changed.
                    if let cached = existingByPath[stdPath],
                       cached.fileSize == size,
                       abs(cached.modifiedAt.timeIntervalSince(modified)) < 1.0 {
                        discovered.append(cached)
                        continue
                    }

                    let relativeFolder: String = {
                        let parent = fileURL.deletingLastPathComponent().lastPathComponent
                        if fileURL.deletingLastPathComponent().standardizedFileURL == root.url.standardizedFileURL {
                            return root.folderLabel
                        }
                        return parent.isEmpty ? root.folderLabel : parent
                    }()

                    let item = await Self.buildItem(
                        for: fileURL,
                        folderName: relativeFolder,
                        fileSize: size,
                        modifiedAt: modified,
                        isManagedCopy: root.managed,
                        artworkDir: artworkRoot
                    )
                    discovered.append(item)
                }
            }

            discovered.sort { lhs, rhs in
                if lhs.folderName != rhs.folderName { return lhs.folderName.localizedCompare(rhs.folderName) == .orderedAscending }
                return lhs.title.localizedCompare(rhs.title) == .orderedAscending
            }
            return discovered
        }.value

        items = scanned
        lastScanDate = Date()
        rebuildLookup()
        saveIndex()
        RunLog.info(.library, "本地音频扫描完成：共发现 \(scanned.count) 首本地歌曲")
    }

    // MARK: - Private scanning & persistence

    private func resolveBookmarkedFolders() {
        for folder in folders {
            if activeSecurityScopedURLs[folder.id] != nil { continue }
            var stale = false
            #if os(macOS)
            let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
            #else
            let options: URL.BookmarkResolutionOptions = []
            #endif
            if let resolved = try? URL(resolvingBookmarkData: folder.bookmarkData, options: options, relativeTo: nil, bookmarkDataIsStale: &stale) {
                _ = resolved.startAccessingSecurityScopedResource()
                activeSecurityScopedURLs[folder.id] = resolved
            }
        }
    }

    private func uniqueDestinationURL(for fileName: String, in folder: URL) -> URL {
        let ext = (fileName as NSString).pathExtension
        let stem = (fileName as NSString).deletingPathExtension
        var candidate = folder.appendingPathComponent(fileName)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let nextName = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            candidate = folder.appendingPathComponent(nextName)
            counter += 1
        }
        return candidate
    }

    private nonisolated static func enumerateAudioFiles(under root: URL) -> [URL] {
        guard FileManager.default.fileExists(atPath: root.path),
              let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
              ) else {
            return []
        }
        var results: [URL] = []
        while let next = enumerator.nextObject() as? URL {
            let isFile = (try? next.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            if isFile && LocalAudioFileMatcher.isSupportedAudioFile(next) {
                results.append(next)
            }
        }
        return results
    }

    private nonisolated static func buildItem(
        for url: URL,
        folderName: String,
        fileSize: Int64,
        modifiedAt: Date,
        isManagedCopy: Bool,
        artworkDir: URL
    ) async -> LocalAudioItem {
        let stdPath = url.standardizedFileURL.path
        let id = LocalAudioFileMatcher.deterministicTrackID(for: stdPath)
        let fallback = LocalAudioFileMatcher.parseFilenameFallback(url.lastPathComponent)

        var title = fallback.title
        var artist = fallback.artist
        var album = folderName
        var durationMS = 0
        var artworkPath: String?

        let asset = AVURLAsset(url: url)
        if let duration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(duration)
            if secs.isFinite && secs > 0 {
                durationMS = Int((secs * 1000).rounded())
            }
        }
        if let metadata = try? await asset.load(.commonMetadata) {
            for item in metadata {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let str = try? await item.load(.stringValue),
                       !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        title = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtist:
                    if let str = try? await item.load(.stringValue),
                       !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        artist = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyAlbumName:
                    if let str = try? await item.load(.stringValue),
                       !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        album = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtwork:
                    if artworkPath == nil,
                       let data = try? await item.load(.dataValue),
                       !data.isEmpty {
                        let artURL = artworkDir.appendingPathComponent("\(abs(id)).jpg")
                        if !FileManager.default.fileExists(atPath: artURL.path) {
                            try? data.write(to: artURL, options: .atomic)
                        }
                        if FileManager.default.fileExists(atPath: artURL.path) {
                            artworkPath = artURL.path
                        }
                    }
                default:
                    break
                }
            }
        }

        return LocalAudioItem(
            id: id,
            filePath: stdPath,
            fileName: url.lastPathComponent,
            folderName: folderName,
            formatExtension: url.pathExtension.lowercased(),
            fileSize: fileSize,
            modifiedAt: modifiedAt,
            title: title,
            artist: artist,
            album: album,
            durationMS: durationMS,
            artworkPath: artworkPath,
            isManagedCopy: isManagedCopy
        )
    }

    private func rebuildLookup() {
        itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    }

    private func loadPersistedState() {
        let bookmarksURL = bookmarksFileURL
        let indexURL = indexFileURL
        let expectedRevision = indexRevision
        Self.persistenceQueue.async { [weak self] in
            let loadedFolders = (try? Data(contentsOf: bookmarksURL)).flatMap {
                try? JSONDecoder().decode([LocalAudioFolderBookmark].self, from: $0)
            }
            let loadedItems = (try? Data(contentsOf: indexURL)).flatMap {
                try? JSONDecoder().decode([LocalAudioItem].self, from: $0)
            }
            guard loadedFolders != nil || loadedItems != nil else { return }
            let lookup = loadedItems.map { Dictionary(uniqueKeysWithValues: $0.map { ($0.id, $0) }) }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let loadedFolders, self.folders.isEmpty {
                    self.folders = loadedFolders
                }
                if let loadedItems, let lookup, self.indexRevision == expectedRevision, self.items.isEmpty {
                    self.items = loadedItems
                    self.itemsByID = lookup
                }
            }
        }
    }

    private func saveIndex() {
        indexRevision &+= 1
        let snapshot = items
        let targetURL = indexFileURL
        Self.persistenceQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    private func saveBookmarks() {
        let snapshot = folders
        let targetURL = bookmarksFileURL
        Self.persistenceQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }
}
