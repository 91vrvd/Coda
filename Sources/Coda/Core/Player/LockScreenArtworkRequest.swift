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
    enum Payload: Sendable {
        case still(data: Data, useFaceFraming: Bool)
        case motion(videoURL: URL)
        case squareMotion(videoURL: URL)
    }

    let id: UUID
    private let payload: Payload
    private var task: Task<URL?, Never>?
    private var isCancelled = false
    private static let logger = Logger(
        subsystem: "wow.caicai.coda",
        category: "LockScreenArtwork"
    )

    init(id: UUID, data: Data, useFaceFraming: Bool) {
        self.id = id
        self.payload = .still(data: data, useFaceFraming: useFaceFraming)
    }

    init(id: UUID, motionVideoURL: URL) {
        self.id = id
        self.payload = .motion(videoURL: motionVideoURL)
    }

    init(id: UUID, squareMotionVideoURL: URL) {
        self.id = id
        self.payload = .squareMotion(videoURL: squareMotionVideoURL)
    }

    @available(iOS 26.0, *)
    func fileURL() async -> URL? {
        guard !isCancelled else { return nil }
        if task == nil {
            let requestID = id
            let payload = self.payload
            task = Task {
                do {
                    let url = try await withThrowingTaskGroup(of: URL.self) { group in
                        group.addTask {
                            switch payload {
                            case .still(let data, let faceFraming):
                                return try await LockScreenArtworkStore.shared.prepare(
                                    data: data,
                                    useFaceFraming: faceFraming,
                                    requestID: requestID,
                                    onScreen: true
                                )
                            case .motion(let videoURL):
                                return try await LockScreenArtworkStore.shared.prepareMotion(
                                    videoURL: videoURL,
                                    requestID: requestID,
                                    onScreen: true
                                )
                            case .squareMotion(let videoURL):
                                return try await LockScreenArtworkStore.shared.prepareSquareMotion(
                                    videoURL: videoURL,
                                    requestID: requestID,
                                    onScreen: true
                                )
                            }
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
