#if os(iOS)
import Foundation
import OSLog

/// One pending Lock Screen artwork video preparation (ported 1:1 from 5suodiaowei/Heartbeat).
///
/// The system asks for the video only when it actually shows the fullscreen
/// artwork, so the encode work in ``LockScreenArtworkStore`` runs
/// lazily through ``fileURL()`` and is shared by repeated requests for the
/// same song. Cancelling (track change, stop, toggle off) drops the work
/// without touching the cached file.
@MainActor
final class LockScreenArtworkRequest {
    let id: UUID
    private let data: Data
    private let useFaceFraming: Bool
    private var task: Task<URL?, Never>?
    private var isCancelled = false
    private static let logger = Logger(
        subsystem: "wow.caicai.coda",
        category: "LockScreenArtwork"
    )

    init(id: UUID, data: Data, useFaceFraming: Bool) {
        self.id = id
        self.data = data
        self.useFaceFraming = useFaceFraming
    }

    @available(iOS 26.0, *)
    func fileURL() async -> URL? {
        guard !isCancelled else { return nil }
        if task == nil {
            let requestID = id
            let faceFraming = useFaceFraming
            task = Task { [data] in
                do {
                    let url = try await withThrowingTaskGroup(of: URL.self) { group in
                        group.addTask {
                            try await LockScreenArtworkStore.shared.prepare(
                                data: data,
                                useFaceFraming: faceFraming,
                                requestID: requestID,
                                onScreen: true
                            )
                        }
                        group.addTask {
                            try await Task.sleep(for: .seconds(25))
                            throw URLError(.timedOut)
                        }
                        defer { group.cancelAll() }
                        guard let url = try await group.next() else {
                            throw URLError(.cannotCreateFile)
                        }
                        return url
                    }
                    try Task.checkCancellation()
                    return url
                } catch {
                    if !Task.isCancelled {
                        Self.logger.error("Failed to prepare Lock Screen artwork video: \(error.localizedDescription, privacy: .public)")
                    }
                    return nil
                }
            }
        }
        let url = await task?.value
        return isCancelled ? nil : url
    }

    @available(iOS 26.0, *)
    func cancel() {
        isCancelled = true
        task?.cancel()
        task = nil
        let requestID = id
        Task { await LockScreenArtworkStore.shared.deactivate(requestID: requestID) }
    }
}
#endif
