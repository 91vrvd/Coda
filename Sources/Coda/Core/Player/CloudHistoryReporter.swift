import Foundation
import os.log

/// Adds a single cloud history entry once the engine has played audible audio,
/// for the platforms whose own apps show recently played songs
/// (`PlatformRecentPlayLogging`).
@MainActor
final class CloudHistoryReporter {
    private struct Session {
        let track: Track
        let accountUserID: String?
        let entry: PlatformRecentPlay
        let ticket: UUID
        var listening = PlaybackListeningAccumulator()
        var submitted = false
    }

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "cloud-history")
    private var active: Session?
    private var submission: Task<Void, Never>?

    func begin(_ track: Track) {
        let context = MusicProviderContext.shared
        guard active == nil else { return }
        guard SettingsManager.shared.platformCloudSyncEnabled else { return }
        guard let logging = track.provider.platform as? any PlatformRecentPlayLogging,
              let entry = logging.recentPlay(of: track) else { return }
        let uid = PlatformCloudSyncManager.shared.currentAccountUserID(for: track.provider)
        active = Session(track: track, accountUserID: uid, entry: entry, ticket: context.ticket)
    }

    func sample(position: TimeInterval, advancing: Bool) {
        guard var current = active, !current.submitted else { return }
        current.listening.sample(position: position, advancing: advancing, uptime: ProcessInfo.processInfo.systemUptime)
        if current.listening.seconds >= 0.25 {
            current.submitted = true
            submit(current)
        }
        active = current
    }

    func discontinuity() { active?.listening.discontinuity() }
    func finish() { active = nil }

    private func submit(_ current: Session) {
        let previous = submission
        submission = Task {
            await previous?.value
            do {
                try MusicProviderContext.shared.check(current.ticket)
                try await current.entry.send()
                try MusicProviderContext.shared.check(current.ticket)
                PlatformCloudSyncManager.shared.recordUploadSuccess(provider: current.track.provider)
                SidebarResources.playbackChanged()
            } catch is CancellationError {
                return
            } catch {
                let msg = error.localizedDescription
                Self.log.error("Recent play was not acknowledged: \(msg, privacy: .public)")
                PlatformCloudSyncManager.shared.recordUploadFailure(provider: current.track.provider, message: msg)
                if let uid = current.accountUserID, !uid.isEmpty {
                    PlatformCloudSyncManager.shared.enqueueRecentPlay(
                        provider: current.track.provider,
                        accountUserID: uid,
                        trackID: current.track.id,
                        trackName: current.track.name,
                        lastError: msg
                    )
                }
            }
        }
    }
}
