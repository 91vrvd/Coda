import Foundation

@MainActor
final class StorageBudgetController: ObservableObject {
    static let shared = StorageBudgetController()

    @Published var policy: StorageBudget {
        didSet {
            guard policy != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(policy), forKey: StorageBudget.preferencesKey)
            // A policy change supersedes a queued scan or an in-progress pass.
            check?.cancel()
            check = nil
            checking = false
            latest = nil
            requestCheck(force: true)
        }
    }
    @Published private(set) var latest: StorageUsageSnapshot?
    @Published private(set) var checking = false
    private let defaults: UserDefaults
    private var check: Task<Void, Never>?
    private var lastCheck = Date.distantPast

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        policy = StorageBudget.load(from: defaults)
    }

    /// Only wake on launch, a cache/download write, or a settings change.
    /// Bursts of artwork writes share a single deferred check.
    func requestCheck(force: Bool = false) {
        guard policy.canClean, !CodaIdentity.isRunningUnderUnitTests, !CodaPaths.isOfflineUITest,
              check == nil else { return }
        let delay = force ? 1 : min(120, max(3, 120 - Date().timeIntervalSince(lastCheck)))
        check = Task(priority: .utility) {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled else { return }
            checking = true
            defer {
                if !Task.isCancelled {
                    checking = false
                    lastCheck = Date()
                    check = nil
                }
            }
            let usage = StorageSpaceModel()
            await usage.reload()
            guard !Task.isCancelled, let initial = usage.snapshot else { return }
            let result = await policy.enforce(snapshot: initial, trim: trim, measure: {
                await usage.reload()
                return usage.snapshot
            })
            guard !Task.isCancelled else { return }
            latest = result ?? usage.snapshot
        }
    }

    private func trim(_ category: StorageBudgetCategory, bytes: Int64) async -> Bool {
        guard !Task.isCancelled, policy.canClean, policy.included.contains(category), category.canEvict else { return false }
        switch category {
        case .networkCache:
            return await StorageBudgetMaintenance.shared.clearNetwork()
        case .temporary:
            #if os(iOS)
            return await StorageBudgetMaintenance.shared.trimTemporary(bytes: bytes)
            #else
            return false // macOS's temp folder is shared across unrelated apps.
            #endif
        case .diagnostics:
            return await RunLog.trimForBudget()
        case .library:
            let freed = await PlaylistSnapshotStore.shared.trimForBudget(bytes: bytes)
            if freed >= bytes || Task.isCancelled { return freed > 0 }
            let more = await LibraryPlaylistsCache.shared.trimForBudget(bytes: bytes - freed)
            return freed > 0 || more
        case .imageCache, .musicCache:
            let downloads = DownloadManager.shared
            guard downloads.isReady, downloads.errorMessage == nil else { return false }
            let player = PlayerService.shared
            var tracks = PlaybackQueuePlan.next(queue: player.activeQueue, currentIndex: player.currentIndex,
                                                inserted: player.playNextList, fm: player.fmUpcoming,
                                                isFM: player.isFMMode, repeatAll: true,
                                                limit: PrefetchLimits().tracks).map(\.track)
            if let current = player.currentTrack { tracks.append(current) }
            tracks.append(contentsOf: downloads.pendingJobs.map(\.track))
            if category == .imageCache {
                tracks.append(contentsOf: downloads.downloadedSongs())
                let covers = Set(tracks.compactMap { $0.album.picUrl.flatMap(URL.init(string:)) })
                return await ImageCache.shared.trimForBudget(bytes: bytes, sparing: covers)
            }
            let changed = await AudioCache.shared.trimForBudget(bytes: bytes, sparing: Set(tracks.map(\.id)))
            if changed { await downloads.refreshCachedTracks() }
            return changed
        case .downloads, .offlineIndex, .account, .application, .other:
            return false
        }
    }
}

private actor StorageBudgetMaintenance {
    static let shared = StorageBudgetMaintenance()

    func clearNetwork() -> Bool {
        guard !Task.isCancelled, URLCache.shared.currentDiskUsage > 0 else { return false }
        // Never unlink the live cache's database, journal or WAL.
        URLCache.shared.removeAllCachedResponses()
        return true
    }

    #if os(iOS)
    func trimTemporary(bytes: Int64) -> Bool {
        guard let directory = StorageBudgetDirectory(FileManager.default.temporaryDirectory) else { return false }
        // Only an old copy left by a cached import. Never a session download,
        // the playing file, a user export, or a whole temporary subfolder.
        return !directory.trim(bytes: bytes, before: Date().addingTimeInterval(-86_400)) { name in
            guard name.hasPrefix("cached-import-") else { return false }
            let path = name as NSString
            let id = path.deletingPathExtension.dropFirst("cached-import-".count)
            return UUID(uuidString: String(id)) != nil && OfflineAudioFormat(rawValue: path.pathExtension) != nil
        }.isEmpty
    }
    #endif
}
