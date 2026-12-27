#if os(iOS)
import CryptoKit
import Foundation
import OSLog

/// Prepares and LRU-caches 1440×1920 videos the iOS 26 Lock Screen shows
/// for fullscreen artwork (ported 1:1 from 5suodiaowei/Heartbeat).
///
/// Static covers only: a short two-frame 1-second still video encoded from the
/// song's cover (with optional Vision face/saliency framing). Completed videos
/// are cached under a key of cover bytes + framing mode + encoder version,
/// capped at 100 MiB with LRU eviction that never removes the video on screen.
@available(iOS 26.0, *)
actor LockScreenArtworkStore {
    static let shared = LockScreenArtworkStore()
    private static let maximumBytes = 100 * 1_024 * 1_024
    private static let maximumVideoBytes = 50 * 1_024 * 1_024
    private static let logger = Logger(subsystem: "wow.caicai.coda", category: "LockScreenArtwork")

    private let encoder = LockScreenArtworkVideoEncoder()
    private var activeOnScreenRequestID: UUID?
    private var activeFileURL: URL?
    /// The video files currently published on the Lock Screen. Trimming and
    /// clearing must never remove them while showing.
    private var onScreenFileURL: URL?
    private var onScreenSquareFileURL: URL?
    private var hasRemovedIncompleteFiles = false
    private var previewCache: [String: Data] = [:]
    private var previewCacheOrder: [String] = []

    private nonisolated static var cacheDirectory: URL {
        CodaDirectories.caches("LockScreenArtworks")
    }

    nonisolated static func identifier(data: Data, useFaceFraming: Bool) -> String {
        var identity = Data((useFaceFraming ? "3x4-1440x1920-h264-v4-face" : "3x4-1440x1920-h264-v4-center").utf8)
        identity.append(data)
        identity.append(Data("static".utf8))
        return SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func motionIdentifier(videoURL: URL) -> String {
        let size = (try? videoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let identity = Data("motion-3x4-v1:\(videoURL.lastPathComponent):\(size)".utf8)
        return "m-" + SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func squareMotionIdentifier(videoURL: URL) -> String {
        let size = (try? videoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let identity = Data("motion-1x1-v1:\(videoURL.lastPathComponent):\(size)".utf8)
        return "m1x1-" + SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
    }

    /// Ensures a background prewarm (`onScreen == false`) never cancels an active
    /// on-screen Lock Screen artwork request.
    nonisolated static func shouldAbortForActiveRequest(
        isOnScreen: Bool,
        activeOnScreenRequestID: UUID?,
        requestID: UUID
    ) -> Bool {
        guard isOnScreen else { return false }
        return activeOnScreenRequestID != requestID
    }

    func motionPreviewData(from videoURL: URL) async throws -> Data {
        let key = Self.motionIdentifier(videoURL: videoURL)
        if let cached = previewCache[key] { return cached }
        let preview = try await encoder.previewData(fromVideoAt: videoURL)
        previewCache[key] = preview
        previewCacheOrder.removeAll { $0 == key }
        previewCacheOrder.append(key)
        while previewCacheOrder.count > 3 {
            previewCache.removeValue(forKey: previewCacheOrder.removeFirst())
        }
        return preview
    }

    func squareMotionPreviewData(from videoURL: URL) async throws -> Data {
        let key = Self.squareMotionIdentifier(videoURL: videoURL)
        if let cached = previewCache[key] { return cached }
        let preview = try await encoder.squarePreviewData(fromVideoAt: videoURL)
        previewCache[key] = preview
        previewCacheOrder.removeAll { $0 == key }
        previewCacheOrder.append(key)
        while previewCacheOrder.count > 3 {
            previewCache.removeValue(forKey: previewCacheOrder.removeFirst())
        }
        return preview
    }

    /// Prepares a real moving 3:4 `.mp4` from an Apple Music motion cover for iOS 26+ Lock Screen (#28).
    func prepareMotion(
        videoURL: URL,
        requestID: UUID,
        onScreen: Bool = false
    ) async throws -> URL {
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: videoURL.path) else {
            throw URLError(.fileDoesNotExist)
        }
        let directory = Self.cacheDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let key = Self.motionIdentifier(videoURL: videoURL)
        let output = directory.appendingPathComponent(key).appendingPathExtension("mp4")
        if onScreen {
            activeOnScreenRequestID = requestID
            activeFileURL = output
            onScreenFileURL = output
        }
        guard !Self.shouldAbortForActiveRequest(
            isOnScreen: onScreen,
            activeOnScreenRequestID: activeOnScreenRequestID,
            requestID: requestID
        ) else { throw CancellationError() }

        if FileManager.default.fileExists(atPath: output.path) {
            try? touch(output)
            try? trim(directory: directory)
            return output
        }

        let partial = directory.appendingPathComponent("\(UUID().uuidString).partial.mp4")
        defer { removeIfPresent(partial) }
        try await encoder.conformMotionVideo(from: videoURL, to: partial)
        try Task.checkCancellation()
        guard !Self.shouldAbortForActiveRequest(
            isOnScreen: onScreen,
            activeOnScreenRequestID: activeOnScreenRequestID,
            requestID: requestID
        ) else { throw CancellationError() }
        let size = try partial.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= Self.maximumVideoBytes else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        if !FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.moveItem(at: partial, to: output)
        }
        try? touch(output)
        try? trim(directory: directory)
        return output
    }

    /// Prepares a real moving 1:1 `.mp4` from an Apple Music motion cover for iOS 26+ Lock Screen / StandBy.
    func prepareSquareMotion(
        videoURL: URL,
        requestID: UUID,
        onScreen: Bool = false
    ) async throws -> URL {
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: videoURL.path) else {
            throw URLError(.fileDoesNotExist)
        }
        let directory = Self.cacheDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let key = Self.squareMotionIdentifier(videoURL: videoURL)
        let output = directory.appendingPathComponent(key).appendingPathExtension("mp4")
        if onScreen {
            activeOnScreenRequestID = requestID
            activeFileURL = output
            onScreenSquareFileURL = output
        }
        guard !Self.shouldAbortForActiveRequest(
            isOnScreen: onScreen,
            activeOnScreenRequestID: activeOnScreenRequestID,
            requestID: requestID
        ) else { throw CancellationError() }

        if FileManager.default.fileExists(atPath: output.path) {
            try? touch(output)
            try? trim(directory: directory)
            return output
        }

        let partial = directory.appendingPathComponent("\(UUID().uuidString).partial.mp4")
        defer { removeIfPresent(partial) }
        try await encoder.conformSquareMotionVideo(from: videoURL, to: partial)
        try Task.checkCancellation()
        guard !Self.shouldAbortForActiveRequest(
            isOnScreen: onScreen,
            activeOnScreenRequestID: activeOnScreenRequestID,
            requestID: requestID
        ) else { throw CancellationError() }
        let size = try partial.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= Self.maximumVideoBytes else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        if !FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.moveItem(at: partial, to: output)
        }
        try? touch(output)
        try? trim(directory: directory)
        return output
    }

    func noteMotionArtworkPublished(videoURL: URL) {
        onScreenFileURL = Self.cacheDirectory
            .appendingPathComponent(Self.motionIdentifier(videoURL: videoURL))
            .appendingPathExtension("mp4")
    }

    func noteSquareMotionArtworkPublished(videoURL: URL) {
        onScreenSquareFileURL = Self.cacheDirectory
            .appendingPathComponent(Self.squareMotionIdentifier(videoURL: videoURL))
            .appendingPathExtension("mp4")
    }

    func previewData(from data: Data, useFaceFraming: Bool) async throws -> Data {
        let key = Self.identifier(data: data, useFaceFraming: useFaceFraming)
        if let cached = previewCache[key] { return cached }
        let preview = try await encoder.previewData(from: data, useFaceFraming: useFaceFraming)
        previewCache[key] = preview
        previewCacheOrder.removeAll { $0 == key }
        previewCacheOrder.append(key)
        while previewCacheOrder.count > 3 {
            previewCache.removeValue(forKey: previewCacheOrder.removeFirst())
        }
        return preview
    }

    /// Prepares the 1440×1920 3:4 H.264 video for the given cover data.
    /// Deliberately does NOT cancel in background so lazy Lock Screen requests
    /// from SpringBoard when the phone is locked succeed every single time.
    func prepare(
        data: Data,
        useFaceFraming: Bool,
        requestID: UUID,
        onScreen: Bool = false
    ) async throws -> URL {
        try Task.checkCancellation()
        if onScreen {
            activeOnScreenRequestID = requestID
        }
        let directory = Self.cacheDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !hasRemovedIncompleteFiles {
            hasRemovedIncompleteFiles = true
            let leftovers = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            for url in leftovers where ["partial", "download"].contains(url.pathExtension)
                || url.lastPathComponent.hasSuffix(".partial.mp4")
                || url.lastPathComponent.hasSuffix(".download.mp4") {
                removeIfPresent(url)
            }
        }
        let preview = try await previewData(from: data, useFaceFraming: useFaceFraming)
        try Task.checkCancellation()
        let key = Self.identifier(data: data, useFaceFraming: useFaceFraming)
        let output = directory.appendingPathComponent(key).appendingPathExtension("mp4")
        guard !Self.shouldAbortForActiveRequest(
            isOnScreen: onScreen,
            activeOnScreenRequestID: activeOnScreenRequestID,
            requestID: requestID
        ) else { throw CancellationError() }
        if onScreen {
            activeFileURL = output
            onScreenFileURL = output
        }

        if FileManager.default.fileExists(atPath: output.path) {
            try? touch(output)
            try? trim(directory: directory)
            return output
        }

        let partial = directory.appendingPathComponent("\(UUID().uuidString).partial.mp4")
        defer { removeIfPresent(partial) }

        try await encoder.encode(previewData: preview, to: partial)
        try Task.checkCancellation()
        guard !Self.shouldAbortForActiveRequest(
            isOnScreen: onScreen,
            activeOnScreenRequestID: activeOnScreenRequestID,
            requestID: requestID
        ) else { throw CancellationError() }
        let size = try partial.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= Self.maximumVideoBytes else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        if !FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.moveItem(at: partial, to: output)
        }
        try? touch(output)
        try? trim(directory: directory)
        return output
    }

    func deactivate(requestID: UUID) {
        guard activeOnScreenRequestID == requestID else { return }
        activeOnScreenRequestID = nil
        activeFileURL = nil
    }

    func noteArtworkPublished(data: Data, useFaceFraming: Bool) {
        onScreenFileURL = Self.cacheDirectory
            .appendingPathComponent(Self.identifier(data: data, useFaceFraming: useFaceFraming))
            .appendingPathExtension("mp4")
    }

    func noteArtworkRemoved() {
        onScreenFileURL = nil
        onScreenSquareFileURL = nil
    }

    func clearCache() -> Int64 {
        let directory = Self.cacheDirectory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        )) ?? []
        var deleted: Int64 = 0
        for url in files where url.pathExtension == "mp4"
            || url.pathExtension == "partial"
            || url.lastPathComponent.hasSuffix(".partial.mp4")
            || url.lastPathComponent.hasSuffix(".download.mp4") {
            guard url != onScreenFileURL, url != onScreenSquareFileURL, url != activeFileURL else { continue }
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey])
            let size = Int64(max(0, values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0))
            if removeIfPresent(url) { deleted += size }
        }
        return deleted
    }

    private func touch(_ url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private func trim(directory: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ).filter {
            $0.pathExtension == "mp4" && !$0.lastPathComponent.hasSuffix(".download.mp4")
        }
        struct CacheEntry { let url: URL; let size: Int; let date: Date }
        let entries = try files.map { url -> CacheEntry in
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return CacheEntry(url: url, size: values.fileSize ?? 0, date: values.contentModificationDate ?? .distantPast)
        }.sorted { $0.date < $1.date }
        var total = entries.reduce(0) { $0 + $1.size }
        for entry in entries where total > Self.maximumBytes
            && entry.url != activeFileURL
            && entry.url != onScreenFileURL
            && entry.url != onScreenSquareFileURL {
            try FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    @discardableResult
    private func removeIfPresent(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            Self.logger.error("Failed to remove lock screen artwork file: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
#endif
