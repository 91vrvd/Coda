import Combine
import Foundation

/// Uses every enabled account at once, in the user's platform order. The first
/// enabled account backs the app's default request context; every page shows
/// all platforms, so no account is singled out to the user.
@MainActor
final class AggregateMode: ObservableObject {
    static let shared = AggregateMode()

    struct Library {
        let userID: String
        var playlists: [PlaylistSummary] = []
        var likedIDs: Set<Int> = []
        var error: String?
    }

    /// Platforms whose accounts are signed in but switched off.
    @Published private(set) var disabledProviders: Set<MusicProvider>
    /// Platforms switched on without an account: browsed as a guest.
    @Published private(set) var guestProviders: Set<MusicProvider>
    /// Libraries of the platforms other than the active one, which `AccountStore` owns.
    @Published private(set) var libraries: [MusicProvider: Library] = [:]
    @Published private(set) var loadingProviders: Set<MusicProvider> = []
    /// Every platform, in the order chosen in account management. It ranks the
    /// platforms for playback, home shelves, the library and search results.
    @Published private(set) var order: [MusicProvider]
    private var gates: [MusicProvider: PanelRefreshGate] = [:]
    private var pendingLikes: Set<Int> = []
    private var account: AccountStore { .shared }
    private var manager: MusicAccountManager { .shared }

    private static let disabledKey = "music.aggregate.disabledProviders"
    private static let orderKey = "music.aggregate.providerOrder"
    private static let guestKey = "music.aggregate.guestProviders"
    private let defaults = UserDefaults.standard

    private init() {
        disabledProviders = Set((defaults.stringArray(forKey: Self.disabledKey) ?? []).compactMap(MusicProvider.init(rawValue:)))
        guestProviders = Set((defaults.stringArray(forKey: Self.guestKey) ?? []).compactMap(MusicProvider.init(rawValue:)))
        order = Self.normalized(defaults.stringArray(forKey: Self.orderKey) ?? [])
        registryObserver = NotificationCenter.default.addObserver(forName: PlatformRegistry.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let shared = AggregateMode.shared
                shared.order = Self.normalized(shared.defaults.stringArray(forKey: Self.orderKey) ?? shared.order.map(\.rawValue))
            }
        }
    }

    private var registryObserver: NSObjectProtocol?

    /// Saved order first; platforms added later go to the end. Platforms no
    /// plugin serves now are left out (their place is kept in the saved order).
    nonisolated static func normalized(_ saved: [String]) -> [MusicProvider] {
        var result: [MusicProvider] = []
        for provider in saved.compactMap(MusicProvider.init(rawValue:)) where !result.contains(provider) && provider.isAvailable {
            result.append(provider)
        }
        return result + MusicProvider.allCases.filter { !result.contains($0) }
    }

    /// Moves platforms in the order, as List's onMove reports it.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var next = order
        let moving = source.sorted().map { next[$0] }
        for index in source.sorted(by: >) { next.remove(at: index) }
        let target = destination - source.filter { $0 < destination }.count
        next.insert(contentsOf: moving, at: min(max(target, 0), next.count))
        setOrder(next)
        Task { await adoptBase() }
    }

    /// Moves `dragged` to `target`'s slot inside `order` without switching active sessions
    /// mid-drag; call `adoptBase()` once the drop finishes.
    @discardableResult
    func moveProvider(dragged: MusicProvider, toTarget target: MusicProvider) -> Bool {
        guard dragged != target else { return false }
        var next = order
        guard let from = next.firstIndex(of: dragged),
              let to = next.firstIndex(of: target) else { return false }
        let moved = next.remove(at: from)
        next.insert(moved, at: to)
        setOrder(next)
        return true
    }

    /// Saves a new order. The default request context follows it on the next
    /// `adoptBase()`, so a drag does not switch sessions at every step.
    func setOrder(_ providers: [MusicProvider]) {
        let next = Self.normalized(providers.map(\.rawValue))
        guard next != order else { return }
        order = next
        // Platforms not served now keep their saved place at the end.
        let absent = (defaults.stringArray(forKey: Self.orderKey) ?? []).filter { raw in !next.contains { $0.rawValue == raw } }
        defaults.set(next.map(\.rawValue) + absent, forKey: Self.orderKey)
        account.objectWillChange.send()
    }

    /// Sorts platforms by the user's order.
    func sorted(_ providers: some Sequence<MusicProvider>) -> [MusicProvider] {
        let set = Set(providers)
        return order.filter(set.contains)
    }

    /// Signed-in and enabled platforms, in the user's order.
    var providers: [MusicProvider] {
        order.filter { isEnabled($0) && userID(of: $0) != nil }
    }

    /// Deterministic signature of currently signed-in, enabled platforms (without exposing user IDs).
    var signedInSignature: String {
        providers.map(\.rawValue).sorted().joined(separator: ",")
    }

    /// Enabled platforms whose recommendations and charts are aggregated:
    /// the signed-in ones plus those switched on as a guest.
    var browsingProviders: [MusicProvider] {
        order.filter { isEnabled($0) && (userID(of: $0) != nil || guestProviders.contains($0)) }
    }

    /// Search uses enabled platforms that can actually serve search requests:
    /// Spotify's Pathfinder search requires an active login, so skip Spotify in
    /// aggregated search while signed out instead of showing a constant failure banner.
    var searchProviders: [MusicProvider] {
        order.filter { provider in
            guard isEnabled(provider) else { return false }
            if provider.rawValue == "spotify", userID(of: provider) == nil {
                return false
            }
            return true
        }
    }

    /// Whether a platform is browsed without signing in.
    func isGuest(_ provider: MusicProvider) -> Bool { userID(of: provider) == nil }

    /// Whether any signed-in, enabled platform has a music cloud drive.
    var hasCloud: Bool { providers.contains { $0.supports(.cloud) } }

    /// The account each platform is used with.
    func account(of provider: MusicProvider) -> MusicAccount? {
        guard let userID = userID(of: provider) else { return nil }
        return manager.accounts.first { $0.provider == provider && $0.userID == userID }
    }

    func userID(of provider: MusicProvider) -> String? {
        if provider == account.provider { return account.isLoggedIn ? account.displayUserID : nil }
        guard let live = manager.liveUserID(of: provider),
              manager.accounts.contains(where: { $0.provider == provider && $0.userID == live }) else { return nil }
        return live
    }

    // MARK: - Enabling

    func isEnabled(_ provider: MusicProvider) -> Bool { !disabledProviders.contains(provider) }

    /// Whether any account is signed in and enabled.
    var hasLibrary: Bool { !providers.isEmpty }

    /// Whether this account's playlists and recommendations are shown.
    func isUsing(_ item: MusicAccount) -> Bool {
        isEnabled(item.provider) && (manager.currentID == item.id || manager.liveUserID(of: item.provider) == item.userID)
    }

    /// A platform uses one account at a time: enabling a second one replaces the first.
    /// Never steals an already signed-in primary account on another platform when toggling a secondary platform.
    func toggle(_ item: MusicAccount) async throws {
        if isUsing(item) {
            setEnabled(false, provider: item.provider)
            if item.provider == account.provider {
                await adoptBase()
            }
        } else {
            if item.provider == account.provider {
                try await manager.makeBase(item)
            } else {
                try manager.useSession(of: item)
            }
            setEnabled(true, provider: item.provider)
            if !account.hasAuthCookie {
                await adoptBase()
            }
            await refresh(force: true)
        }
        account.objectWillChange.send()
    }

    /// Whether a platform without an account is switched on.
    func isUsingGuest(_ provider: MusicProvider) -> Bool { isEnabled(provider) && guestProviders.contains(provider) }

    /// Switches a platform without an account on or off; its content is browsed as a guest.
    func toggleGuest(_ provider: MusicProvider) {
        let enable = !isUsingGuest(provider)
        if enable { guestProviders.insert(provider) } else { guestProviders.remove(provider) }
        defaults.set(guestProviders.map(\.rawValue).sorted(), forKey: Self.guestKey)
        if enable { setEnabled(true, provider: provider) }
        account.objectWillChange.send()
    }

    func setEnabled(_ enabled: Bool, provider: MusicProvider) {
        guard enabled != isEnabled(provider) else { return }
        if enabled { disabledProviders.remove(provider) } else { disabledProviders.insert(provider) }
        defaults.set(disabledProviders.map(\.rawValue).sorted(), forKey: Self.disabledKey)
        gates[provider]?.invalidate()
        if !enabled {
            libraries[provider] = nil
            loadingProviders.remove(provider)
        }
        Task { await LyricsSelectionCache.shared.clear() }
        account.objectWillChange.send()
    }

    // MARK: - Default request context

    /// Keeps the app's default request context on the first enabled account in
    /// the user's order. True when another account was adopted.
    @discardableResult
    func adoptBase() async -> Bool {
        guard !manager.isSwitching else { return false }
        let saved = Set(manager.accounts.map(\.provider))
        let candidates = order.filter {
            isEnabled($0) && (saved.contains($0) || ($0 == account.provider && account.hasAuthCookie))
        }
        guard let target = Self.base(order: order, candidates: candidates) else { return false }
        guard target != account.provider || !account.hasAuthCookie else { return false }
        let owned = manager.accounts.filter { $0.provider == target }
        let live = manager.liveUserID(of: target)
        guard let item = owned.first(where: { $0.userID == live }) ?? owned.last else { return false }
        do { try await manager.makeBase(item) } catch { return false }
        return true
    }

    nonisolated static func base(order: [MusicProvider], candidates: [MusicProvider]) -> MusicProvider? {
        order.first(where: candidates.contains)
    }

    // MARK: - Library

    func invalidate() { gates.values.forEach { $0.invalidate() } }

    /// Hydrates cached playlists for every signed-in non-base platform immediately on launch
    /// so library shelves render without a cold-start blank row while network refreshes run.
    func hydrateCachedLibraries() {
        manager.restoreInactiveSessions()
        let active = providers.filter { $0 != account.provider }
        var didHydrate = false
        for provider in active {
            guard let userID = userID(of: provider) else { continue }
            let existing = libraries[provider]
            if existing?.userID == userID, existing?.playlists.isEmpty == false { continue }
            guard let cached = LibraryPlaylistsCache.shared.load(provider: provider, userID: userID) else { continue }
            let hydratedPlaylists = provider == .netease
                ? cached.playlists
                : cached.playlists.map(PlatformCatalogStore.shared.applyingLikedCover)
            libraries[provider] = Library(
                userID: userID,
                playlists: hydratedPlaylists,
                likedIDs: Set(cached.likedTrackIDs),
                error: nil
            )
            didHydrate = true
        }
        if didHydrate {
            account.objectWillChange.send()
        }
    }

    /// Loads the other platforms side by side; a slow one never holds back the rest.
    func refresh(force: Bool = false) async {
        manager.restoreInactiveSessions()
        hydrateCachedLibraries()
        let active = providers.filter { $0 != account.provider }
        for provider in libraries.keys where !active.contains(provider) { libraries[provider] = nil }
        await withTaskGroup(of: Void.self) { group in
            for provider in active { group.addTask { await self.load(provider, force: force) } }
        }
    }

    private func load(_ provider: MusicProvider, force: Bool) async {
        guard let userID = userID(of: provider) else { return }
        if libraries[provider]?.userID != userID {
            if let cached = LibraryPlaylistsCache.shared.load(provider: provider, userID: userID) {
                let hydrated = provider == .netease
                    ? cached.playlists
                    : cached.playlists.map(PlatformCatalogStore.shared.applyingLikedCover)
                libraries[provider] = Library(
                    userID: userID,
                    playlists: hydrated,
                    likedIDs: Set(cached.likedTrackIDs),
                    error: nil
                )
            } else {
                libraries[provider] = Library(userID: userID)
            }
        }
        let gate = gates[provider] ?? PanelRefreshGate()
        gates[provider] = gate
        guard let ticket = gate.begin(key: "\(userID):\(MusicProviderContext.shared.ticket)", lifetime: 300, force: force) else { return }
        let reqID = String(UUID().uuidString.prefix(8))
        loadingProviders.insert(provider)
        var success = false
        defer {
            if gate.isCurrent(ticket) { loadingProviders.remove(provider) }
            gate.finish(ticket, success: success)
        }
        do {
            guard provider.isAvailable, provider.supports(.userPlaylists) else {
                RunLog.warning(.library, "\(provider.name) 资料库不可用（req=\(reqID)，插件可用=\(provider.isAvailable)，歌单能力=\(provider.supports(.userPlaylists))）")
                throw MusicProviderError.unsupported
            }
            try await withThrowingTaskGroup(of: Void.self) { timeoutGroup in
                timeoutGroup.addTask { @MainActor in
                    try await MusicProviderContext.scope(provider) {
                        let before = provider.platform.sessionCredentials
                        await provider.platform.prepareSession()
                        if provider.platform.sessionCredentials != before {
                            self.manager.syncLiveSession(of: provider)
                        }
                        let uid = Int(userID) ?? 0
                        let playlists = try await MusicLibrary.userPlaylists(uid: uid)
                        guard self.accepts(ticket, gate, provider, userID) else { return }
                        self.libraries[provider]?.playlists = playlists
                        self.account.objectWillChange.send()
                        let liked: [Int]
                        if provider == .netease || provider == .qq {
                            liked = try await MusicLibrary.likedTrackIDs(uid: uid)
                        } else if let list = playlists.first(where: \.isLikedSongsList) {
                            liked = try await MusicLibrary.playlistDetail(id: list.id).playlist.tracks.map(\.id)
                        } else { liked = [] }
                        guard self.accepts(ticket, gate, provider, userID) else { return }
                        if self.pendingLikes.isEmpty { self.libraries[provider]?.likedIDs = Set(liked) }
                        if provider != .netease, let current = self.libraries[provider]?.playlists {
                            let covered = current.map(PlatformCatalogStore.shared.applyingLikedCover)
                            if covered != current { self.libraries[provider]?.playlists = covered }
                        }
                        self.libraries[provider]?.error = nil
                        if let lib = self.libraries[provider] {
                            LibraryPlaylistsCache.shared.save(
                                provider: provider,
                                userID: userID,
                                playlists: lib.playlists,
                                likedTrackIDs: lib.likedIDs
                            )
                        }
                        RunLog.info(.library, "\(provider.name) 资料库已同步（req=\(reqID)，歌单=\(playlists.count)，喜欢=\(liked.count)）")
                        success = true
                    }
                }
                timeoutGroup.addTask {
                    try await Task.sleep(nanoseconds: 10_000_000_000)
                    throw URLError(.timedOut)
                }
                try await timeoutGroup.next()
                timeoutGroup.cancelAll()
            }
        } catch is CancellationError { return }
        catch {
            guard accepts(ticket, gate, provider, userID) else { return }
            RunLog.warning(.library, "\(provider.name) 资料库同步失败（req=\(reqID)，错误类型=\(String(describing: type(of: error)))）：\(RunLog.describe(error))")
            libraries[provider]?.error = error.localizedDescription
        }
        account.objectWillChange.send()
    }

    private func accepts(_ ticket: PanelRefreshGate.Ticket, _ gate: PanelRefreshGate,
                         _ provider: MusicProvider, _ userID: String) -> Bool {
        isEnabled(provider) && gate.accepts(ticket) && libraries[provider]?.userID == userID
    }

    /// A platform's whole library: 「我喜欢」 first, then created, then saved playlists.
    func playlists(of provider: MusicProvider) -> [PlaylistSummary] {
        let all = provider == account.provider ? account.userPlaylists : libraries[provider]?.playlists ?? []
        let liked = provider == account.provider ? account.likedSongsPlaylist?.id : all.first(where: \.isLikedSongsList)?.id
        return all.filter { $0.id == liked }
            + all.filter { $0.id != liked && isCreated($0, on: provider) }
            + all.filter { $0.id != liked && !isCreated($0, on: provider) }
    }

    func isCreated(_ playlist: PlaylistSummary, on provider: MusicProvider) -> Bool {
        if provider == account.provider {
            return playlist.id == account.likedSongsPlaylist?.id || account.createdPlaylists.contains { $0.id == playlist.id }
        }
        if playlist.isLikedSongsList { return true }
        if playlist.subscribed { return false }
        return provider == .qishui || owns(creatorID: playlist.creator?.userId, on: provider)
    }

    /// NetEase reports its own user IDs; the other platforms' lists carry their account in use.
    func owns(creatorID: Int?, on provider: MusicProvider) -> Bool {
        guard let creatorID else { return false }
        if provider == .netease, provider != account.provider { return String(creatorID) == libraries[.netease]?.userID }
        return creatorID == PlatformCatalogStore.account(on: provider)?.userId
    }

    // MARK: - Favorites

    func isLiked(_ trackID: Int) -> Bool { libraries.values.contains { $0.likedIDs.contains(trackID) } }

    func likedIDs(of provider: MusicProvider) -> Set<Int> {
        provider == account.provider ? account.likedTrackIDs : libraries[provider]?.likedIDs ?? []
    }

    func toggleLike(trackID: Int, on provider: MusicProvider) async {
        guard provider.supportsFavoriteChanges else { return }
        guard libraries[provider] != nil else {
            ToastCenter.shared.show(String(localized: "启用\(provider.name)账号后即可收藏歌曲"))
            return
        }
        guard pendingLikes.insert(trackID).inserted else { return }
        defer {
            pendingLikes.remove(trackID)
            gates[provider]?.invalidate()
        }
        gates[provider]?.invalidate()
        let like = !isLiked(trackID)
        let userID = libraries[provider]?.userID
        set(trackID, liked: like, on: provider)
        do {
            try await MusicProviderContext.scope(provider) { try await MusicLibrary.likeTrack(id: trackID, like: like) }
        } catch {
            guard libraries[provider]?.userID == userID else { return }
            set(trackID, liked: !like, on: provider)
            ToastCenter.shared.show(error.localizedDescription)
        }
        let activeTrack = PlayerService.shared.currentTrack?.id == trackID ? PlayerService.shared.currentTrack : nil
        MergedCollectionStore.shared.notifyTrackLikeMutation(
            track: activeTrack,
            trackID: trackID,
            provider: provider,
            liked: isLiked(trackID)
        )
        account.bumpLibraryRevision()
        NowPlayingManager.shared.refreshLikeState()
    }

    private func set(_ trackID: Int, liked: Bool, on provider: MusicProvider) {
        if liked { libraries[provider]?.likedIDs.insert(trackID) } else { libraries[provider]?.likedIDs.remove(trackID) }
        account.objectWillChange.send()
    }

    // MARK: - Playlist edits

    func insert(_ playlist: PlaylistSummary, on provider: MusicProvider) {
        guard libraries[provider] != nil else { return }
        libraries[provider]?.playlists.removeAll { $0.id == playlist.id }
        libraries[provider]?.playlists.insert(playlist, at: 0)
        gates[provider]?.invalidate()
    }

    func rename(playlistID: Int, name: String, on provider: MusicProvider) {
        guard let index = libraries[provider]?.playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        libraries[provider]?.playlists[index].name = name
        gates[provider]?.invalidate()
    }

    func remove(playlistID: Int, on provider: MusicProvider) {
        libraries[provider]?.playlists.removeAll { $0.id == playlistID }
        gates[provider]?.invalidate()
    }
}
