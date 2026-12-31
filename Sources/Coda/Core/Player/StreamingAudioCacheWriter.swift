import Foundation

@MainActor
final class StreamingAudioCacheWriter {
    private final class WeakWriterBox: @unchecked Sendable {
        weak var writer: StreamingAudioCacheWriter?
    }

    private static let backfillSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    private nonisolated let file: StreamingAudioCacheFile
    private let remoteURL: URL
    private nonisolated let isEncrypted: Bool
    private let onFailed: (@MainActor @Sendable () -> Void)?
    private var retainedLeaseID: UUID?
    private var fillTask: Task<Void, Never>?
    private var fillLeadingOnly = false
    private var fillGeneration = 0
    private var fillRetryCount = 0
    private var rangeRequestsUnsupported = false
    private var cancelled = false
    /// Populated once the streaming cache finishes committing to its final local file URL.
    private(set) var completedFileURL: URL?

    private init(file: StreamingAudioCacheFile, remoteURL: URL, isEncrypted: Bool,
                 onFailed: (@MainActor @Sendable () -> Void)?) {
        self.file = file
        self.remoteURL = remoteURL
        self.isEncrypted = isEncrypted
        self.onFailed = onFailed
    }

    static func make(url: URL, track: Track, requestedQuality: String, servedQuality: String?,
                     source: AudioCacheSource, servedBitrate: Int? = nil,
                     origin: AudioCacheOrigin = AudioCacheOrigin(),
                     allowLowerQuality: Bool = false,
                     onProgress: (@MainActor @Sendable (Double) -> Void)? = nil,
                     onCompleted: (@MainActor @Sendable () -> Void)? = nil,
                     onFailed: (@MainActor @Sendable () -> Void)? = nil) async -> StreamingAudioCacheWriter? {
        let cache = AudioCache.shared
        let limit = await SettingsManager.shared.effectiveAudioCacheSizeMB()
        guard SettingsManager.shared.enableAudioCache, limit > 0 else { return nil }
        let decryptionLock: ContentDecryption.FileLock?
        if ContentDecryption.isEncrypted(url) {
            guard let lock = try? ContentDecryption.fileLock(for: url) else { return nil }
            decryptionLock = lock
        } else {
            decryptionLock = nil
        }
        let remoteURL = ContentDecryption.remote(url)
        let isEncrypted = decryptionLock != nil
        do {
            // The response MIME type supplies an extension for opaque CDN URLs.
            let ext = isEncrypted
                ? "audio"
                : (CachingAudioResourceLoader.fileExtension(for: remoteURL, contentType: nil) ?? "audio")
            let session = try await cache.beginWrite(trackID: track.id, requestedQuality: requestedQuality,
                servedQuality: servedQuality, source: source, servedBitrate: servedBitrate,
                origin: origin, recording: AudioCacheRecording(track: track), fileExtension: ext,
                maximumSizeMB: limit, allowLowerQuality: allowLowerQuality)
            let box = WeakWriterBox()
            do {
                let file = try StreamingAudioCacheFile(
                    fileURL: session.partialFileURL,
                    maximumBytes: Int64(limit) * 1_000_000,
                    onProgress: onProgress.map { callback in
                        { fraction in
                            Task { @MainActor in callback(fraction) }
                        }
                    },
                    inactivityTimeout: 2,
                    onStalled: {
                        Task { @MainActor in
                            box.writer?.fillMissingRangesIfNeeded()
                        }
                    }
                ) { result in
                    Task { @MainActor in
                        do {
                            let completed = try result.get()
                            guard SettingsManager.shared.enableAudioCache else {
                                try? await cache.discard(session)
                                return
                            }
                            let commitByteCount: Int64
                            let commitContentType: String?
                            let ext: String
                            if let decryptionLock {
                                let partialURL = session.partialFileURL
                                let decryptedURL = FileManager.default.temporaryDirectory
                                    .appendingPathComponent("coda-decrypt-\(session.id.uuidString).part")
                                let decrypted = try await Task.detached(priority: .userInitiated) {
                                    () throws -> (container: AudioContainer, byteCount: Int64) in
                                    do {
                                        let container = try decryptionLock.decryptFile(partialURL, to: decryptedURL)
                                        let size = Int64((try decryptedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                                        guard size > 0 else { throw AudioCacheError.emptyFile }
                                        try? FileManager.default.removeItem(at: partialURL)
                                        try FileManager.default.moveItem(at: decryptedURL, to: partialURL)
                                        return (container, size)
                                    } catch {
                                        try? FileManager.default.removeItem(at: decryptedURL)
                                        throw error
                                    }
                                }.value
                                guard SettingsManager.shared.enableAudioCache else {
                                    try? await cache.discard(session)
                                    return
                                }
                                commitByteCount = decrypted.byteCount
                                commitContentType = nil
                                ext = decrypted.container.fileExtension
                            } else {
                                commitByteCount = completed.byteCount
                                commitContentType = completed.contentType
                                ext = fileExtension(url: remoteURL, contentType: completed.contentType,
                                                    partialFileURL: session.partialFileURL)
                            }
                            switch try await cache.commitAndRetain(session, byteCount: commitByteCount,
                                contentType: commitContentType, fileExtension: ext) {
                            case .retained(let entry, let lease):
                                if let writer = box.writer, !writer.cancelled {
                                    writer.fillTask?.cancel()
                                    writer.fillTask = nil
                                    writer.retainedLeaseID = lease
                                    writer.completedFileURL = entry.fileURL
                                    if !writer.isEncrypted {
                                        writer.file.attachCommittedFile(url: entry.fileURL, totalLength: commitByteCount)
                                    }
                                } else {
                                    try? await cache.release(lease)
                                }
                                await DownloadManager.shared.refreshCachedTracks()
                                onCompleted?()
                                await QueuePrefetcher.keepPlaybackData(track: track)
                            case .deferredDiscard, .rejectedForCurrentLimit:
                                try? await cache.discard(session)
                                if box.writer?.cancelled != true {
                                    onFailed?()
                                }
                            }
                        } catch {
                            try? await cache.discard(session)
                            if box.writer?.cancelled != true {
                                onFailed?()
                            }
                        }
                    }
                }
                let writer = StreamingAudioCacheWriter(file: file, remoteURL: remoteURL, isEncrypted: isEncrypted, onFailed: onFailed)
                box.writer = writer
                return writer
            } catch {
                try? await cache.discard(session)
                return nil
            }
        } catch {
            return nil
        }
    }

    private static func fileExtension(url: URL, contentType: String?, partialFileURL: URL) -> String {
        if let header = try? WholeFileDownload.audioHeader(of: partialFileURL),
           let sniffed = WholeFileDownload.fileExtension(header: header) {
            return sniffed
        }
        if CachingAudioResourceLoader.resourceContentType(for: url.pathExtension) != nil {
            return url.pathExtension.lowercased()
        }
        if let fromContentType = CachingAudioResourceLoader.fileExtension(
            for: URL(fileURLWithPath: "/audio"), contentType: contentType) {
            return fromContentType
        }
        return "audio"
    }

    nonisolated func receive(_ chunk: HTTPAudioDataChunk) { file.receive(chunk) }
    nonisolated func readCached(from offset: Int64, maxLength: Int) -> CachedAudioSlice? {
        guard !isEncrypted else { return nil }
        return file.readCached(from: offset, maxLength: maxLength)
    }

    /// Immediately backfills byte ranges strictly before the current stream
    /// offset (e.g. the prefix skipped by an initial seek when switching quality
    /// mid-song) without competing with the active playback download.
    func fillLeadingMissingRangesIfNeeded() {
        startFill(leadingOnly: true)
    }

    /// Backfills any missing byte ranges (e.g. when a large lossless/master
    /// stream stalls near the end, pauses, retries into local cache playback, or
    /// has gaps from seeks / MP4 atom skips) so the cache finalizes cleanly.
    func fillMissingRangesIfNeeded() {
        startFill(leadingOnly: false)
    }

    private func startFill(leadingOnly: Bool) {
        guard !cancelled, completedFileURL == nil, !rangeRequestsUnsupported else { return }
        if fillTask != nil {
            if !leadingOnly && fillLeadingOnly {
                // Upgrade the running leading-hole backfill to a full backfill in place
                // without cancelling or re-downloading the in-flight chunk.
                fillLeadingOnly = false
            }
            return
        }
        fillLeadingOnly = leadingOnly
        fillGeneration &+= 1
        let generation = fillGeneration
        let targetURL = remoteURL
        let file = self.file
        let downloadHeaders = EncryptedAudio.downloadHeaders(for: targetURL)
        fillTask = Task.detached(priority: .utility) { [weak self] in
            var shouldRetry = false
            defer {
                let retryFlag = shouldRetry
                Task { @MainActor [weak self] in
                    guard let self, self.fillGeneration == generation else { return }
                    self.fillTask = nil
                    let retryLeadingOnly = self.fillLeadingOnly
                    if retryFlag, !self.cancelled, !self.rangeRequestsUnsupported,
                       self.completedFileURL == nil, self.fillRetryCount < 3 {
                        self.fillRetryCount += 1
                        let attempt = self.fillRetryCount
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: UInt64(attempt * 2) * 1_000_000_000)
                            self?.startFill(leadingOnly: retryLeadingOnly)
                        }
                    }
                }
            }
            let chunkSize: Int64 = 2 * 1024 * 1024
            let maxFullFallbackBytes: Int64 = 8 * 1024 * 1024
            do {
                while true {
                    let state = await MainActor.run { [weak self] () -> (active: Bool, leadingOnly: Bool) in
                        guard let self, !self.cancelled, self.completedFileURL == nil, !self.rangeRequestsUnsupported else {
                            return (false, false)
                        }
                        return (true, self.fillLeadingOnly)
                    }
                    guard state.active else { return }
                    guard let snapshot = await (state.leadingOnly ? file.leadingMissingRangesSnapshotAsync() : file.missingRangesSnapshotAsync()),
                          let missing = snapshot.ranges.first else { break }
                    try Task.checkCancellation()
                    let cursor = missing.lowerBound
                    let end = min(cursor + chunkSize, missing.upperBound)
                    var request = URLRequest(url: targetURL, timeoutInterval: 30)
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    request.setValue("bytes=\(cursor)-\(end - 1)", forHTTPHeaderField: "Range")
                    if let validator = snapshot.validator, !validator.isEmpty {
                        request.setValue(validator, forHTTPHeaderField: "If-Range")
                    }
                    request.setValue("*/*", forHTTPHeaderField: "Accept")
                    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                    request.setValue(CustomAudioSource.lxUserAgent, forHTTPHeaderField: "User-Agent")
                    for (field, value) in downloadHeaders {
                        request.setValue(value, forHTTPHeaderField: field)
                    }

                    let fetchResult = try await Self.fetchBackfillChunk(
                        session: Self.backfillSession,
                        request: request,
                        cursor: cursor,
                        snapshot: snapshot,
                        chunkSize: chunkSize,
                        maxFullFallbackBytes: maxFullFallbackBytes
                    )
                    try Task.checkCancellation()
                    switch fetchResult {
                    case .unsupported:
                        await MainActor.run { [weak self] in
                            self?.rangeRequestsUnsupported = true
                        }
                        return
                    case .partial(let data, let responseValidator):
                        file.receive(HTTPAudioDataChunk(
                            data: data,
                            offset: cursor,
                            totalLength: snapshot.totalLength,
                            contentType: snapshot.contentType,
                            validator: responseValidator
                        ))
                        await MainActor.run { [weak self] in
                            self?.fillRetryCount = 0
                        }
                    case .full(let data, let responseValidator):
                        file.receive(HTTPAudioDataChunk(
                            data: data,
                            offset: 0,
                            totalLength: snapshot.totalLength,
                            contentType: snapshot.contentType,
                            validator: responseValidator
                        ))
                        await MainActor.run { [weak self] in
                            self?.fillRetryCount = 0
                        }
                        return
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                PlaybackDiagnostics.note("cache fill failed \(error.localizedDescription)")
                shouldRetry = true
            }
        }
    }

    private enum BackfillFetchResult: Sendable {
        case partial(Data, validator: String?)
        case full(Data, validator: String?)
        case unsupported
    }

    private final class BoundedBackfillDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private let cursor: Int64
        private let totalLength: Int64
        private let expectedValidator: String?
        private let chunkSize: Int64
        private let maxFullFallbackBytes: Int64

        private var data = Data()
        private var maxAllowedBytes = 0
        private var isFullResponse = false
        private var responseValidator: String?
        private var resolvedResult: Result<BackfillFetchResult, Error>?
        private var continuation: CheckedContinuation<BackfillFetchResult, Error>?

        init(cursor: Int64, totalLength: Int64, expectedValidator: String?,
             chunkSize: Int64, maxFullFallbackBytes: Int64) {
            self.cursor = cursor
            self.totalLength = totalLength
            self.expectedValidator = expectedValidator
            self.chunkSize = chunkSize
            self.maxFullFallbackBytes = maxFullFallbackBytes
        }

        func attach(continuation: CheckedContinuation<BackfillFetchResult, Error>) {
            lock.lock()
            if let resolvedResult {
                lock.unlock()
                continuation.resume(with: resolvedResult)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }

        private func finish(_ result: Result<BackfillFetchResult, Error>) {
            lock.lock()
            guard resolvedResult == nil else {
                lock.unlock()
                return
            }
            resolvedResult = result
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(with: result)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                        didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let http = response as? HTTPURLResponse else {
                finish(.failure(URLError(.badServerResponse)))
                completionHandler(.cancel)
                return
            }
            if [405, 416, 501].contains(http.statusCode) {
                finish(.success(.unsupported))
                completionHandler(.cancel)
                return
            }
            if let encoding = http.value(forHTTPHeaderField: "Content-Encoding")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !encoding.isEmpty, encoding != "identity" {
                finish(.failure(URLError(.cannotDecodeContentData)))
                completionHandler(.cancel)
                return
            }
            let actualValidator = http.value(forHTTPHeaderField: "ETag") ?? http.value(forHTTPHeaderField: "Last-Modified")
            if let expectedValidator, let actualValidator, actualValidator != expectedValidator {
                finish(.failure(URLError(.resourceUnavailable)))
                completionHandler(.cancel)
                return
            }
            let chosenValidator = actualValidator ?? expectedValidator
            if http.statusCode == 206 {
                guard let range = StreamingAudioCacheWriter.parseContentRange(http.value(forHTTPHeaderField: "Content-Range")),
                      range.total == totalLength,
                      range.start == cursor,
                      range.last >= range.start,
                      range.last < totalLength else {
                    finish(.failure(URLError(.badServerResponse)))
                    completionHandler(.cancel)
                    return
                }
                let expectedBytes = Int(range.last - range.start + 1)
                guard expectedBytes > 0, Int64(expectedBytes) <= chunkSize else {
                    finish(.failure(URLError(.badServerResponse)))
                    completionHandler(.cancel)
                    return
                }
                lock.lock()
                isFullResponse = false
                maxAllowedBytes = expectedBytes
                responseValidator = chosenValidator
                data.reserveCapacity(expectedBytes)
                lock.unlock()
                completionHandler(.allow)
            } else if http.statusCode == 200 {
                guard totalLength <= maxFullFallbackBytes else {
                    finish(.success(.unsupported))
                    completionHandler(.cancel)
                    return
                }
                if response.expectedContentLength > 0 && response.expectedContentLength > maxFullFallbackBytes {
                    finish(.success(.unsupported))
                    completionHandler(.cancel)
                    return
                }
                let expectedBytes = Int(totalLength)
                lock.lock()
                isFullResponse = true
                maxAllowedBytes = expectedBytes
                responseValidator = chosenValidator
                data.reserveCapacity(expectedBytes)
                lock.unlock()
                completionHandler(.allow)
            } else {
                finish(.failure(URLError(.badServerResponse)))
                completionHandler(.cancel)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            lock.lock()
            guard resolvedResult == nil else {
                lock.unlock()
                dataTask.cancel()
                return
            }
            if data.count + chunk.count > maxAllowedBytes {
                let full = isFullResponse
                lock.unlock()
                dataTask.cancel()
                if full {
                    finish(.success(.unsupported))
                } else {
                    finish(.failure(URLError(.badServerResponse)))
                }
                return
            }
            data.append(chunk)
            lock.unlock()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                if (error as? URLError)?.code == .cancelled {
                    finish(.failure(CancellationError()))
                } else {
                    finish(.failure(error))
                }
                return
            }
            lock.lock()
            let payload = data
            let expected = maxAllowedBytes
            let full = isFullResponse
            let validator = responseValidator
            lock.unlock()
            guard payload.count == expected else {
                if full {
                    finish(.success(.unsupported))
                } else {
                    finish(.failure(URLError(.badServerResponse)))
                }
                return
            }
            finish(.success(full ? .full(payload, validator: validator) : .partial(payload, validator: validator)))
        }
    }

    private nonisolated static func fetchBackfillChunk(
        session: URLSession,
        request: URLRequest,
        cursor: Int64,
        snapshot: StreamingAudioCacheFile.MissingRangesSnapshot,
        chunkSize: Int64,
        maxFullFallbackBytes: Int64
    ) async throws -> BackfillFetchResult {
        let delegate = BoundedBackfillDelegate(
            cursor: cursor,
            totalLength: snapshot.totalLength,
            expectedValidator: snapshot.validator,
            chunkSize: chunkSize,
            maxFullFallbackBytes: maxFullFallbackBytes
        )
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<BackfillFetchResult, Error>) in
                delegate.attach(continuation: continuation)
                task.delegate = delegate
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private nonisolated static func parseContentRange(_ header: String?) -> (start: Int64, last: Int64, total: Int64)? {
        guard let header, header.lowercased().hasPrefix("bytes ") else { return nil }
        let parts = header.dropFirst(6).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let total = Int64(parts[1]), total > 0 else { return nil }
        let bounds = parts[0].split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2, let start = Int64(bounds[0]), let last = Int64(bounds[1]) else { return nil }
        return (start, last, total)
    }

    func cancel() {
        cancelled = true
        fillTask?.cancel()
        fillTask = nil
        file.cancel()
        if let lease = retainedLeaseID {
            retainedLeaseID = nil
            Task { try? await AudioCache.shared.release(lease) }
        }
    }
    deinit {
        fillTask?.cancel()
        file.cancel()
        if let lease = retainedLeaseID {
            Task { try? await AudioCache.shared.release(lease) }
        }
    }
}
