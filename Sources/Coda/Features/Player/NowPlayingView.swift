import SwiftUI

#if os(iOS)
// SPDX-License-Identifier: GPL-3.0-only
// Motion adapted from youshen2/MeloX at 09713edb847a0f0a3515a34f779cc630d4fe5985:
// NowPlayingMotionSpec.swift and the shared overlay in NowPlayingView.swift.
// See ThirdPartyNotices/MeloX.md for iOS 16 and renderer adaptations.
private enum PortraitPageMotion {
    static func artwork(reduced: Bool) -> Animation? {
        guard !reduced else { return nil }
        return smooth(duration: 0.30)
    }

    static func lyricsSpatial(reduced: Bool) -> Animation? {
        guard !reduced else { return nil }
        return .interpolatingSpring(mass: 1, stiffness: 350, damping: 40, initialVelocity: 0)
    }

    static func opacity(reduced: Bool) -> Animation? {
        reduced ? nil : .timingCurve(0.42, 0, 0.58, 1, duration: 0.18)
    }

    static func header(presented: Bool, reduced: Bool) -> Animation? {
        guard !reduced else { return nil }
        return smooth(duration: presented ? 0.40 : 0.24).delay(presented ? 0.08 : 0)
    }

    static func smooth(duration: Double) -> Animation {
        if #available(iOS 17, *) { return .smooth(duration: duration) }
        // No-bounce spring fallback for the physical iPad on iPadOS 16.
        return .spring(response: duration, dampingFraction: 1)
    }
}
#endif

/// Immersive full-window now-playing page: artwork-driven flowing backdrop,
/// large artwork on the left, big synced lyrics on the right.
struct NowPlayingView: View {
    let onOpenDestination: (Destination) -> Void
    let backgroundColorScheme: ColorScheme

    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared
    @ObservedObject private var similarSongsService = SimilarSongsService.shared
    @ObservedObject private var audioStudio = AudioStudioManager.shared
    @ObservedObject private var downloads = DownloadManager.shared
    @ObservedObject private var sleepTimer = PlayerService.shared.sleepTimer
    #if os(macOS)
    @EnvironmentObject private var artworkStore: NowPlayingArtworkStore
    @Environment(\.isDesktopFullScreenPlayer) private var isDesktopFullScreenPlayer
    #endif
    #if os(iOS)
    @Environment(\.dismissNowPlayingAction) private var dismissNowPlayingAction
    @Environment(\.dismissNowPlayingThenAction) private var dismissNowPlayingThenAction
    #endif

    @Environment(\.accessibilityReduceMotion) private var reducePlayerMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var motionCover = MotionCoverModel()
    @ObservedObject private var mvController = NowPlayingMVController.shared
    @State private var fullScreenMVTrack: Track?
    @State private var fullScreenMVStartImmersive = false
    @State private var showMVCandidatePicker = false
    #if os(macOS)
    @ObservedObject private var windowVisibility = MainWindowVisibility.shared
    #endif
    @ScaledMetric(relativeTo: .title3) private var iPadMetadataHeight: CGFloat = 56
    #if os(iOS)
    // Restore the last explicit lyric/artwork choice across presentations and launches.
    @AppStorage("player.singleColumnLyricsVisible") private var showsSingleColumnLyrics = true
    @State private var loadedArtwork = CachedImageState()
    @State private var loadedArtworkColors: ArtworkColors = .fallback
    @State private var portraitLyricsEntrancePresented = true
    @State private var portraitLyricsEntranceStartedAt: ContinuousClock.Instant?
    @State private var portraitLyricsExitStartedAt: ContinuousClock.Instant?
    @State private var portraitPreparedLyricsTrackID: Int?
    @State private var portraitArtworkPageFrame: CGRect = .zero
    @State private var portraitControlsCollapsed = false
    @State private var portraitControlsHeight: CGFloat = 320
    @State private var portraitControlsActivityGeneration = 0
    @State private var portraitControlsInteractionActive = false
    @State private var portraitMoreMenuOpen = false
    /// In portrait pure-MV mode (lyrics hidden), defaults to full-bleed vertical fill and lets the user
    /// switch between `铺满` and `原比例` (uncropped 16:9 on pure black) right on the main screen.
    @State private var portraitMVFillScreen = true
    /// The page kept behind the large artwork. Closing a panel to the artwork
    /// keeps that panel until its exit finishes; only then do the lyrics load
    /// behind the artwork, so no switch ever passes through them.
    @State private var portraitPageBehindArtwork: NowPlayingContentPage = .lyrics
    /// The artwork state before the current update; onChange refreshes it
    /// after the render, so a switch away from the artwork still reads true.
    @State private var portraitArtworkWasShown = false
    @Environment(\.accessibilityVoiceOverEnabled) private var playerVoiceOverEnabled
    #endif
    @State private var showLyricsOnMobile = false
    private enum IPadPanel: String { case lyrics, queue, comments }
    @State private var iPadPanel: IPadPanel = IPadPanel(rawValue: SettingsManager.shared.iPadLastSidePanelRaw) ?? .lyrics
    @State private var iPadComments: SongCommentsStore?
    @State private var playlistTrack: Track?
    private enum ActionBarSheet: Identifiable {
        case lastSimilar
        case audioStudio
        case accompaniment
        case karaoke(Track)
        case sleepTimer
        case similarSongs(Track)
        case lyricShare(LyricExcerpt)
        case musicVideo(Track)

        var id: String {
            switch self {
            case .lastSimilar: return "lastSimilar"
            case .audioStudio: return "audioStudio"
            case .accompaniment: return "accompaniment"
            case .karaoke(let t): return "karaoke-\(t.id)"
            case .sleepTimer: return "sleepTimer"
            case .similarSongs(let t): return "similar-\(t.id)"
            case .lyricShare(let e): return "lyricShare-\(e.id)"
            case .musicVideo(let t): return "mv-\(t.id)"
            }
        }
    }

    @State private var manualDrivingMode = false
    @State private var showExternalPlaylistSwitcher = false
    @State private var showExternalModePicker = false
    @State private var dismissedDrivingSessionKey: String? = nil
    @State private var activeActionSheet: ActionBarSheet?
    @State private var displayedArtworkImage: PlatformImage?
    @State private var displayedArtworkSourceKey: String?
    @State private var displayedArtworkTrackID: Int?
    @State private var activeRippleTransition: RippleCoverTransition?
    @State private var ripplePendingCover: RipplePendingCover?
    @State private var artworkTransitionTask: Task<Void, Never>?
    @State private var aiStemsPillOffset: CGSize = .zero
    @State private var aiStemsPillDragDelta: CGSize = .zero
    @ObservedObject private var fullScreenStage = FoliaStageFullScreenController.shared
    @ObservedObject private var autoMixStatus = PlayerService.shared.autoMixStatus

    private var isDrivingModeActive: Bool {
        guard settings.enhancedFeaturesEnabled else { return false }
        return manualDrivingMode || bluetooth.shouldAutoTriggerDrivingMode(dismissedSessionKey: dismissedDrivingSessionKey)
    }

    private func exitDrivingModeForCurrentSession() {
        withAnimation(.easeInOut(duration: 0.25)) {
            manualDrivingMode = false
            dismissedDrivingSessionKey = bluetooth.currentConnectionSessionID ?? "manual"
        }
    }

    private func toggleDrivingMode() {
        guard settings.enhancedFeaturesEnabled else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            if isDrivingModeActive {
                manualDrivingMode = false
                dismissedDrivingSessionKey = bluetooth.currentConnectionSessionID ?? "manual"
            } else {
                dismissedDrivingSessionKey = nil
                manualDrivingMode = true
            }
        }
    }

    private func toggleFoliaDynamicLyrics() {
        guard settings.enhancedFeaturesEnabled else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            if !settings.foliaKineticLyricsEnabled {
                if isDrivingModeActive {
                    manualDrivingMode = false
                    dismissedDrivingSessionKey = bluetooth.currentConnectionSessionID ?? "manual"
                }
                settings.foliaKineticLyricsEnabled = true
            } else {
                settings.foliaKineticLyricsEnabled = false
                playlistTrack = nil
                iPadPanel = .lyrics
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                #if os(iOS)
                NowPlayingTouchShield()
                    .ignoresSafeArea()
                #endif
                backdrop(size: geo.size)

                let landscapeCinemaActive = !usesPortraitLayout(size: geo.size) && isInlineMVEnabled
                if isDrivingModeActive {
                    DrivingModePlayerView(
                        availableWidth: geo.size.width,
                        onExitDrivingMode: exitDrivingModeForCurrentSession,
                        onCloseNowPlaying: close
                    )
                    .transition(.opacity)
                } else if isFoliaStageEffectivelyActive && player.showNowPlaying {
                    FoliaSeamlessStageView(
                        palette: colors,
                        artworkImage: artworkImage,
                        onCloseNowPlaying: close,
                        onToggleDrivingMode: toggleDrivingMode
                    )
                    .transition(.opacity)
                } else if landscapeCinemaActive {
                    NowPlayingLandscapeCinemaMVView(
                        palette: colors,
                        artworkImage: artworkImage,
                        onExpandFullScreen: {
                            if let track = player.currentTrack {
                                openFullScreenMV(for: track, startImmersive: true)
                            }
                        },
                        onExitMV: {
                            withAnimation(.easeInOut(duration: 0.24)) {
                                mvController.setInlineMV(false, track: player.currentTrack, player: player)
                            }
                        },
                        onCloseNowPlaying: close,
                        onOpenDestination: openTrackDestination
                    )
                    .transition(.opacity)
                } else {
                    #if os(iOS)
                    if usesPortraitLayout(size: geo.size) {
                        portraitLayout(size: geo.size)
                    } else {
                        regularLayout(size: geo.size)
                    }
                    #else
                    if geo.size.width < WindowLayout.singleColumnPlayerWidth {
                        compactLayout(size: geo.size)
                    } else {
                        regularLayout(size: geo.size)
                    }
                    #endif
                }

                // Draggable floating AI Stems accompaniment pill (ported from Linwf2004/Coda, gated by Settings).
                if settings.enhancedFeaturesEnabled && settings.aiStemsEnabled && settings.aiStemsFloatingButtonEnabled
                    && !isDrivingModeActive && !landscapeCinemaActive {
                    aiStemsFloatingPill
                }
            }
            // Pin to screen width only (NOT height!) so full-screen backdrop extends cleanly
            // edge-to-edge into top/bottom safe areas with zero tab bar bleed-through.
            .frame(width: geo.size.width)
            .environment(\.playlistPanelSelected, playlistTrack != nil)
            .environment(\.nowPlayingToggleDrivingMode, toggleDrivingMode)
            .onChange(of: player.playlistSwitcherPresentationToken) { _ in
                showExternalPlaylistSwitcher = true
            }
            .onChange(of: player.playbackModeSheetPresentationToken) { _ in
                showExternalModePicker = true
            }
            .sheet(isPresented: $showExternalPlaylistSwitcher) {
                QuickPlaylistSwitcherSheet()
                    .environmentObject(player)
                    .environmentObject(account)
            }
            .sheet(isPresented: $showExternalModePicker) {
                PlaybackModePickerSheet()
                    .environmentObject(player)
            }
            #if os(iOS)
            .environment(\.nowPlayingMoreMenuPresentedChanged) { isOpen in
                portraitMoreMenuOpen = isOpen
                if isOpen {
                    portraitControlsActivityGeneration &+= 1
                } else {
                    restartPortraitControlsIdleTimer()
                }
            }
            #endif
            .onChange(of: bluetooth.currentConnectionSessionID) { sessionID in
                // Only clear the dismissal lock once Bluetooth truly disconnects;
                // route jitter within the same connection will never yank the user back.
                if sessionID == nil {
                    dismissedDrivingSessionKey = nil
                }
            }
            .onChange(of: iPadPanel) { panel in
                settings.iPadLastSidePanelRaw = panel.rawValue
            }
            #if os(macOS)
            .overlay(alignment: .top) {
                if !isFoliaStageEffectivelyActive
                    && !( !usesPortraitLayout(size: geo.size) && isInlineMVEnabled ) {
                    VStack(spacing: 8) {
                        DesktopPlayerHandle(close: close)
                            .padding(.top, NowPlayingSplitGeometry.verticalInset(height: geo.size.height))
                        nowPlayingTopStatusPills
                        if let session = similarSongsService.lastSession, !isDrivingModeActive {
                            returnToLastSimilarPill(session: session)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                }
            }
            #else
            .overlay(alignment: .top) {
                if !isDrivingModeActive && !isFoliaStageEffectivelyActive
                    && !( !usesPortraitLayout(size: geo.size) && isInlineMVEnabled ) {
                    VStack(spacing: 6) {
                        nowPlayingTopStatusPills
                        if let session = similarSongsService.lastSession {
                            returnToLastSimilarPill(session: session)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.top, UIDevice.current.userInterfaceIdiom == .pad ? 18 : 6)
                }
            }
            #endif
            #if os(macOS)
            .overlay(alignment: .topTrailing) {
                if settings.macIndependentFullScreenPlayerEnabled {
                    Button {
                        if isDesktopFullScreenPlayer {
                            DesktopFullScreenPlayerWindowController.shared.exit()
                        } else {
                            DesktopFullScreenPlayerWindowController.shared.openFromMainWindow?()
                        }
                    } label: {
                        Image(systemName: isDesktopFullScreenPlayer ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(isDesktopFullScreenPlayer ? "退出独立全屏播放空间 (Esc)" : "在独立桌面空间全屏播放")
                    .padding(.top, 16)
                    .padding(.trailing, 18)
                }
            }
            #endif
            .sheet(item: $activeActionSheet) { sheet in
                switch sheet {
                case .lastSimilar:
                    if let session = similarSongsService.lastSession {
                        SimilarSongsSheet(seedTrack: session.seedTrack, restoreLastSessionIfAvailable: true)
                            .environmentObject(player)
                    }
                case .audioStudio:
                    AudioStudioSheet(initialTab: .effects)
                        .environmentObject(player)
                        .preferredColorScheme(.dark)
                case .accompaniment:
                    AudioStudioSheet(initialTab: .accompaniment)
                        .environmentObject(player)
                        .preferredColorScheme(.dark)
                case .karaoke(let track):
                    KaraokeStudioView(track: track)
                        .environmentObject(player)
                        .preferredColorScheme(.dark)
                case .sleepTimer:
                    CustomSleepTimerSheet(player: player)
                case .similarSongs(let track):
                    SimilarSongsSheet(seedTrack: track)
                        .environmentObject(player)
                case .lyricShare(let excerpt):
                    LyricShareStudio(excerpt: excerpt)
                case .musicVideo(let track):
                    MusicVideoPlayerSheet(track: track)
                        .environmentObject(player)
                }
            }
            #if os(iOS)
            .fullScreenCover(item: $fullScreenMVTrack) { track in
                MusicVideoPlayerSheet(track: track, startInFullScreen: fullScreenMVStartImmersive)
                    .environmentObject(player)
            }
            #endif
            .sheet(isPresented: $showMVCandidatePicker) {
                if let track = player.currentTrack {
                    MVCandidatePickerSheet(
                        track: track,
                        candidates: mvController.candidates,
                        activeCandidateID: mvController.activeCandidateID
                    ) { candidate in
                        mvController.selectCandidate(candidate, player: player)
                    }
                }
            }
        }
        #if os(iOS)
        // The iPad player is an overlay. A preferredColorScheme would escape
        // to the app window, then flip the browsing page when this view exits.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(UIDevice.current.userInterfaceIdiom == .pad ? nil : .dark)
        #else
        .environment(\.colorScheme, .dark)
        #endif
        #if os(iOS)
        .modifier(OfflinePlaybackAlert(player: player, onDownloads: { openTrackDestination(.downloaded) },
            enabled: player.showNowPlaying))
        .modifier(MeteredDownloadAlert(enabled: player.showNowPlaying))
        #endif
        #if os(iOS)
        .task(id: ArtworkLoadKey(trackID: player.currentTrack?.id, url: currentArtworkURL)) {
            await loadArtwork()
        }
        // Pre-warm the Metal ripple pipeline once when enabled so the first song change is zero-hitch.
        .task(id: settings.coverTransitionStyle) {
            guard settings.enhancedFeaturesEnabled, settings.coverTransitionStyle != .normal else { return }
            _ = await RippleCoverTransitionRenderer.prepared()
        }
        // Exact 1:1 Heartbeat ripple transition lifecycle: keep OLD cover underneath while
        // the expanding water-ripple reveals the NEW cover; commit NEW cover at `revealDuration`
        // (0.45s); keep the ripple overlay running for the full `rippleDuration` (2.0s), then
        // clear and play any queued cover from rapid skips.
        .task(id: activeRippleTransition?.id) {
            guard let transition = activeRippleTransition else { return }
            try? await Task.sleep(nanoseconds: UInt64(transition.tuning.revealDuration * 1_000_000_000))
            guard !Task.isCancelled, activeRippleTransition?.id == transition.id else { return }
            guard player.currentTrack?.id == transition.toTrackID else {
                activeRippleTransition = nil
                ripplePendingCover = nil
                return
            }
            displayedArtworkImage = transition.toImage
            displayedArtworkSourceKey = transition.sourceKey
            displayedArtworkTrackID = transition.toTrackID
            let remaining = transition.tuning.rippleDuration - transition.tuning.revealDuration
            if remaining > 0 {
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                guard !Task.isCancelled, activeRippleTransition?.id == transition.id else { return }
            }
            activeRippleTransition = nil
            if let pending = ripplePendingCover {
                ripplePendingCover = nil
                guard player.currentTrack?.id == pending.trackID,
                      let pendingURL = currentArtworkURL else { return }
                await adoptRippleArtwork(pending.image, for: pendingURL, sourceKey: pending.sourceKey, trackID: pending.trackID)
            }
        }
        .onChange(of: player.currentTrack?.id) { newID in
            artworkTransitionTask?.cancel()
            artworkTransitionTask = nil
            if activeRippleTransition?.toTrackID != newID {
                activeRippleTransition = nil
                ripplePendingCover = nil
            }
        }
        .onDisappear {
            artworkTransitionTask?.cancel()
            artworkTransitionTask = nil
            if let transition = activeRippleTransition,
               player.currentTrack?.id == transition.toTrackID {
                displayedArtworkImage = transition.toImage
                displayedArtworkSourceKey = transition.sourceKey
                displayedArtworkTrackID = transition.toTrackID
            }
            activeRippleTransition = nil
            ripplePendingCover = nil
        }
        #if DEBUG && targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("Coda.simSetShowLyrics"))) { note in
            if let flag = note.object as? Bool {
                showLyricsOnMobile = flag
            }
        }
        #endif
        .task(id: player.currentTrack?.id) {
            await player.loadCurrentLyricsIfNeeded()
        }
        #endif
        .task(id: MotionCoverRequest(trackID: player.currentTrack?.id, enabled: motionCoverEnabled,
                                     presented: player.showNowPlaying)) {
            // Browsing never triggers a lookup, and the cover stays in place
            // while the closing page animates away.
            guard player.showNowPlaying else { return }
            await motionCover.load(motionCoverEnabled ? player.currentTrack : nil)
        }
        .task(id: MVSessionSyncKey(
            trackID: player.currentTrack?.id,
            shouldRun: mvSessionShouldRun,
            surfaceVisible: mvSurfaceVisible,
            inlineActive: mvController.isInlineMVActive,
            bgEnabled: settings.mvAsDynamicBackgroundEnabled,
            audioMode: settings.mvAudioSourceMode
        )) {
            #if os(iOS)
            let preferHQ = UIDevice.current.userInterfaceIdiom == .pad
                || UIScreen.main.bounds.width > UIScreen.main.bounds.height
            #else
            let preferHQ = true
            #endif
            mvController.update(
                track: player.currentTrack,
                player: player,
                shouldRun: mvSessionShouldRun,
                surfaceVisible: mvSurfaceVisible,
                preferHighQuality: preferHQ
            )
        }
        .onChange(of: player.isPlaying) { _ in
            mvController.onPlayerStateChanged(player: player, surfaceVisible: mvSurfaceVisible)
        }
        .onChange(of: audioStudio.tuning.speed) { _ in
            mvController.onPlayerStateChanged(player: player, surfaceVisible: mvSurfaceVisible)
        }
        .onChange(of: settings.mvSyncWithLyricsAndProgress) { enabled in
            if enabled {
                mvController.handlePlayerExplicitSeek(to: player.livePlaybackTime, player: player)
            }
        }
        .onChange(of: player.currentTrack?.id) { _ in
            if playlistTrack != nil { playlistTrack = player.currentTrack }
            iPadComments = iPadPanel == .comments
                ? player.currentTrack.map { SongCommentsStore(track: $0) } : nil
        }
        #if os(macOS)
        .onExitCommand {
            if fullScreenStage.isPresented {
                fullScreenStage.close()
            } else if isInlineMVEnabled {
                mvController.setInlineMV(false, track: player.currentTrack, player: player)
            } else {
                close()
            }
        }
        #endif
    }

    private var hasLyricsColumn: Bool {
        if let lyrics = player.lyrics, !lyrics.isEmpty { return true }
        return player.lyrics == nil // still loading — keep layout stable
    }

    private func returnToLastSimilarPill(session: SimilarSongsService.Session) -> some View {
        HStack(spacing: 6) {
            Button {
                activeActionSheet = .lastSimilar
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.accent)
                    Text("返回「\(session.seedTrack.name)」相似")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: 180, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    similarSongsService.clearLastSession()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 20, height: 20)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭返回相似音乐")
        }
        .padding(.leading, 11)
        .padding(.trailing, 7)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.55), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
    }

    private func close() {
        #if os(iOS)
        if let dismissNowPlayingAction {
            dismissNowPlayingAction()
        } else {
            withAnimation(NowPlayingPresentationMetrics.presentationAnimation) {
                player.showNowPlaying = false
            }
        }
        #else
        if isDesktopFullScreenPlayer {
            DesktopFullScreenPlayerWindowController.shared.exit(restoreWindowedPlayer: false)
        } else {
            player.showNowPlaying = false
        }
        #endif
    }

    private func openTrackDestination(_ destination: Destination) {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad,
           player.showNowPlaying,
           let dismissThen = dismissNowPlayingThenAction {
            dismissThen.perform { onOpenDestination(destination) }
            return
        }
        #endif
        onOpenDestination(destination)
    }

    // MARK: - Backdrop

    private var artworkImage: PlatformImage? {
        #if os(macOS)
        artworkStore.artwork
        #else
        loadedArtwork.image(for: currentArtworkURL)
        #endif
    }

    private var colors: ArtworkColors {
        #if os(macOS)
        artworkStore.colors
        #else
        artworkImage == nil ? .fallback : loadedArtworkColors
        #endif
    }

    private var isFoliaStageEffectivelyActive: Bool {
        settings.enhancedFeaturesEnabled
            && settings.foliaKineticLyricsEnabled
            && !isDrivingModeActive
    }

    @ViewBuilder
    private func backdrop(size: CGSize) -> some View {
        let foliaOpaqueBackground = isFoliaStageEffectivelyActive
            && player.showNowPlaying
            && FoliaBackgroundMode.resolve(settings.foliaBackgroundModeRaw) != .transparent
        ZStack {
            Color.black.ignoresSafeArea()
            if foliaOpaqueBackground {
                // Avoid keeping a second full-screen Metal fluid renderer & video cover mounted underneath
                // opaque Folia WebGL shaders, cutting GPU heat and RAM usage significantly.
                Color(red: 0.04, green: 0.045, blue: 0.07)
                    .ignoresSafeArea()
            } else {
                #if os(iOS)
                let isPortrait = usesPortraitLayout(size: size)
                let portraitVerticalMV = isPortrait && showsPortraitVerticalMV
                let immersive = !portraitVerticalMV && showsMotionCover(size: size)
                #else
                let isPortrait = false
                let portraitVerticalMV = false
                let immersive = false
                #endif
                let pauseFluidForMV = portraitVerticalMV || (!isPortrait && isInlineMVEnabled)
                NowPlayingFluidBackground(artwork: artworkImage, artworkKey: player.currentTrack?.album.picUrl,
                                          colors: colors, playing: player.isPlaying && !immersive && !pauseFluidForMV)
                    .environment(\.colorScheme, backgroundColorScheme)
                    .overlay {
                        if portraitVerticalMV, let vp = mvController.activeVideoPlayer {
                            #if os(iOS)
                            let pureMVNoLyrics = portraitShowsArtwork
                            NowPlayingMVBackgroundLayer(
                                videoPlayer: vp,
                                fillScreen: pureMVNoLyrics ? portraitMVFillScreen : true,
                                lighterScrim: pureMVNoLyrics
                            )
                            .transition(.opacity)
                            #else
                            NowPlayingMVBackgroundLayer(videoPlayer: vp)
                                .transition(.opacity)
                            #endif
                        }
                    }
                    #if os(iOS)
                    .overlay {
                        if !portraitVerticalMV, let cover = motionCover.cover, isPortrait {
                            // Mounted but paused behind the lyrics, so returning to the
                            // artwork shows a frame at once.
                            NowPlayingMotionCover(cover: cover, playing: immersive && player.isPlaying && player.showNowPlaying && scenePhase == .active,
                                                  onReady: { motionCover.markReady(cover) })
                                .opacity(immersive ? 1 : 0)
                                .animation(.easeInOut(duration: 0.45), value: immersive)
                                .id(cover.url)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.45), value: motionCover.cover)
                    #endif
            }
        }
        .ignoresSafeArea()
    }

    private struct MotionCoverRequest: Equatable {
        let trackID: Int?
        let enabled: Bool
        let presented: Bool
    }

    private struct MVSessionSyncKey: Equatable {
        let trackID: Int?
        let shouldRun: Bool
        let surfaceVisible: Bool
        let inlineActive: Bool
        let bgEnabled: Bool
        let audioMode: MVAudioSourceMode
    }

    private var motionCoverEnabled: Bool {
        guard !isFoliaStageEffectivelyActive else { return false }
        #if os(iOS)
        guard scenePhase != .background else { return false }
        #endif
        return settings.motionCoverEnabled && !settings.lowPowerMode && !reducePlayerMotion
    }

    private var isInlineMVEnabled: Bool {
        settings.enhancedFeaturesEnabled
            && settings.mvFeatureEnabled
            && mvController.isInlineMVActive
            && player.currentTrack != nil
            && !isDrivingModeActive
            && !isFoliaStageEffectivelyActive
    }

    private var isSplitRightColumnMVActive: Bool {
        isInlineMVEnabled && iPadPanel == .lyrics && playlistTrack == nil
    }

    private var mvSurfaceVisible: Bool {
        guard player.showNowPlaying, !isDrivingModeActive, !isFoliaStageEffectivelyActive else { return false }
        #if os(iOS)
        return scenePhase == .active
        #else
        return windowVisibility.isVisible
        #endif
    }

    private var portraitMVRequested: Bool {
        guard settings.enhancedFeaturesEnabled,
              settings.mvFeatureEnabled,
              !isFoliaStageEffectivelyActive,
              !isDrivingModeActive else { return false }
        if mvController.isInlineMVActive {
            return true
        }
        return settings.mvAsDynamicBackgroundEnabled && !settings.lowPowerMode && !reducePlayerMotion
    }

    private var mvSessionShouldRun: Bool {
        guard settings.enhancedFeaturesEnabled,
              settings.mvFeatureEnabled,
              player.currentTrack != nil else { return false }
        if mvController.isInlineMVActive {
            return player.showNowPlaying || mvController.isControllingPlayerAudio
        }
        #if os(iOS)
        let bgAllowed = settings.mvAsDynamicBackgroundEnabled
            && !settings.lowPowerMode
            && !reducePlayerMotion
            && scenePhase != .background
        #else
        let bgAllowed = false
        #endif
        return bgAllowed && (player.showNowPlaying || mvController.isControllingPlayerAudio)
    }

    private var showsPortraitVerticalMV: Bool {
        portraitMVRequested && mvController.isReady(for: player.currentTrack)
    }

    private func openFullScreenMV(for track: Track, startImmersive: Bool) {
        #if os(iOS)
        fullScreenMVStartImmersive = startImmersive
        fullScreenMVTrack = track
        #else
        MusicVideoPresentationController.shared.open(for: track, startInFullScreen: startImmersive)
        #endif
    }

    private var showsBreathingFallbackMotion: Bool {
        #if os(iOS)
        let surfaceActive = scenePhase == .active
        #else
        let surfaceActive = windowVisibility.isVisible
        #endif
        return motionCoverEnabled
            && settings.motionCoverFallbackBreathingEnabled
            && !motionCover.isReady(for: player.currentTrack)
            && player.isPlaying
            && player.showNowPlaying
            && surfaceActive
    }

    #if os(iOS)

    /// The artwork page is filled by the motion cover. Until its first frame
    /// is ready the still cover stays.
    private func showsMotionCover(size: CGSize) -> Bool {
        motionCover.isReady(for: player.currentTrack) && portraitShowsArtwork && usesPortraitLayout(size: size)
    }

    private struct ArtworkLoadKey: Equatable {
        let trackID: Int?
        let url: URL?
    }

    private var currentArtworkURL: URL? {
        player.currentTrack?.album.picUrl?.resizedImageURL(1536)
    }

    private func loadArtwork() async {
        artworkTransitionTask?.cancel()
        artworkTransitionTask = nil
        if activeRippleTransition?.toTrackID != player.currentTrack?.id {
            activeRippleTransition = nil
            ripplePendingCover = nil
        }
        loadedArtworkColors = .fallback
        guard let track = player.currentTrack,
              let urlString = track.album.picUrl,
              let url = currentArtworkURL else {
            loadedArtwork = CachedImageState()
            displayedArtworkImage = nil
            displayedArtworkSourceKey = nil
            displayedArtworkTrackID = nil
            activeRippleTransition = nil
            ripplePendingCover = nil
            return
        }
        let trackID = track.id
        loadedArtwork = CachedImageState(url: url)
        let image = await ImageCache.shared.image(for: url) { preview in
            applyArtwork(preview, for: url, cacheKey: urlString, trackID: trackID, triggerRipple: false)
        }
        guard !Task.isCancelled, player.currentTrack?.id == trackID, currentArtworkURL == url else { return }
        if let image {
            applyArtwork(image, for: url, cacheKey: urlString, trackID: trackID, triggerRipple: true)
        } else if let preview = loadedArtwork.image(for: url) {
            displayedArtworkImage = preview
            displayedArtworkSourceKey = urlString
            displayedArtworkTrackID = trackID
            activeRippleTransition = nil
            ripplePendingCover = nil
        } else {
            displayedArtworkImage = nil
            displayedArtworkSourceKey = nil
            displayedArtworkTrackID = nil
            activeRippleTransition = nil
            ripplePendingCover = nil
        }
    }

    private func applyArtwork(
        _ image: PlatformImage,
        for url: URL,
        cacheKey: String,
        trackID: Int,
        triggerRipple: Bool
    ) {
        guard !Task.isCancelled, player.currentTrack?.id == trackID, currentArtworkURL == url else { return }
        loadedArtwork.finish(image, for: url)
        loadedArtworkColors = ArtworkPalette.extract(from: image, cacheKey: cacheKey)
        let rippleEnabled = settings.enhancedFeaturesEnabled
            && settings.coverTransitionStyle != .normal
            && !settings.lowPowerMode
            && !reducePlayerMotion
        if !triggerRipple {
            // Only populate initial placeholder if no cover is on screen yet (or ripples are off);
            // never clobber the outgoing cover before the full image triggers the ripple transition.
            if displayedArtworkImage == nil || !rippleEnabled {
                displayedArtworkImage = image
                displayedArtworkSourceKey = cacheKey
                displayedArtworkTrackID = trackID
                activeRippleTransition = nil
                ripplePendingCover = nil
            }
            return
        }
        artworkTransitionTask?.cancel()
        artworkTransitionTask = Task { @MainActor in
            await adoptRippleArtwork(image, for: url, sourceKey: cacheKey, trackID: trackID)
        }
    }

    private func adoptRippleArtwork(_ image: PlatformImage, for url: URL, sourceKey: String?, trackID: Int) async {
        guard settings.enhancedFeaturesEnabled,
              settings.coverTransitionStyle != .normal,
              !settings.lowPowerMode else {
            guard !Task.isCancelled, player.currentTrack?.id == trackID, currentArtworkURL == url else { return }
            displayedArtworkImage = image
            displayedArtworkSourceKey = sourceKey
            displayedArtworkTrackID = trackID
            activeRippleTransition = nil
            ripplePendingCover = nil
            return
        }
        let rendererAvailable = await RippleCoverTransitionRenderer.prepared().isAvailable
        guard !Task.isCancelled, player.currentTrack?.id == trackID, currentArtworkURL == url else { return }
        guard !reducePlayerMotion,
              let current = displayedArtworkImage,
              current !== image,
              displayedArtworkSourceKey != sourceKey || displayedArtworkTrackID != trackID,
              rendererAvailable else {
            displayedArtworkImage = image
            displayedArtworkSourceKey = sourceKey
            displayedArtworkTrackID = trackID
            return
        }
        if activeRippleTransition != nil {
            ripplePendingCover = RipplePendingCover(image: image, sourceKey: sourceKey, trackID: trackID)
            return
        }
        activeRippleTransition = RippleCoverTransition(
            fromImage: current,
            toImage: image,
            sourceKey: sourceKey,
            toTrackID: trackID,
            tuning: RippleCoverTransitionTuning.fromSettings(settings)
        )
    }
    #endif

    // MARK: - Layouts

    /// Slider dimensions shared across devices; the iPhone also uses this spacing rhythm.
    private struct ControlMetrics {
        let scale: CGFloat
        init(width: CGFloat) { scale = min(1.15, max(0.95, width / 356)) }
        init(scale: CGFloat) { self.scale = scale }
        var progressHeight: CGFloat { 52 * scale }
        var progressGap: CGFloat { 24 * scale }
        var transportHeight: CGFloat { 82 * scale }
        var transportGap: CGFloat { 36 * scale }
        var volumeHeight: CGFloat { 32 * scale }
        var utilityGap: CGFloat { 4 * scale }
        var utilityHeight: CGFloat { 50 * scale }
        var trackHeight: CGFloat { 7 * scale }
        var totalHeight: CGFloat { 280 * scale }
    }

    private func playbackControls<Utility: View>(width: CGFloat, animated: Bool = false,
                                                 metrics: ControlMetrics? = nil,
                                                 @ViewBuilder utility: () -> Utility) -> some View {
        let metrics = metrics ?? ControlMetrics(width: width)
        return VStack(spacing: 0) {
            // Keep all four portrait control rows locked to the same start/end
            // timing (zero stagger): mismatched hideDelay/showDelay caused the
            // bottom utility bar to vanish alone while the scrubber and
            // transport controls stayed frozen during quick scroll reversals.
            controlLayer(animated: animated, offset: 148, showDelay: 0, hideDelay: 0) {
                NowPlayingScrubber(showsRemainingTime: true, rowHeight: metrics.progressHeight,
                                   trackHeight: metrics.trackHeight)
            }
            Color.clear.frame(height: metrics.progressGap)
            controlLayer(animated: animated, offset: 140, showDelay: 0, hideDelay: 0) {
                PlayerTransportControls(width: width, height: metrics.transportHeight)
            }
            Color.clear.frame(height: metrics.transportGap)
            controlLayer(animated: animated, offset: 132, showDelay: 0, hideDelay: 0) {
                volumeControl(rowHeight: metrics.volumeHeight, trackHeight: metrics.trackHeight)
            }
            Color.clear.frame(height: metrics.utilityGap)
            controlLayer(animated: animated, offset: 124, showDelay: 0, hideDelay: 0) {
                utility().frame(height: metrics.utilityHeight)
            }
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func controlLayer<Content: View>(animated: Bool, offset: CGFloat,
                                             showDelay: Double, hideDelay: Double,
                                             @ViewBuilder content: () -> Content) -> some View {
        #if os(iOS)
        if animated {
            portraitControlLayer(offset: offset, showDelay: showDelay, hideDelay: hideDelay, content: content)
        } else {
            content()
        }
        #else
        content()
        #endif
    }

    @ViewBuilder
    private func regularLayout(size: CGSize) -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            phoneRegularLayout(size: size)
        } else {
            iPadRegularLayout(size: size)
        }
        #else
        desktopRegularLayout(size: size)
        #endif
    }

    private func usesPortraitLayout(size: CGSize) -> Bool {
        #if os(iOS)
        return size.width < 600 || size.height > size.width
        #else
        return false
        #endif
    }

    private func singleColumnTrackHeader(width: CGFloat) -> some View {
        HStack(spacing: 12) {
            #if os(iOS)
            portraitArtworkLink(size: 72, expanded: false)
            #else
            artworkView(size: 72, cornerRadius: 12)
            #endif
            NowPlayingTrackInfoRow(
                onOpenDestination: openTrackDestination,
                largeMetadata: true,
                usesPortraitHeaderSizing: true,
                movesMoreToDeviceRow: true,
                showsMoreBesideFavorite: true,
                metadataWidth: max(0, width - 72 - 12 - (player.currentTrack == nil ? 0 : 88 + 2 * Theme.Spacing.small)),
                onAddToPlaylist: togglePlaylistPanel
            )
            .frame(maxWidth: .infinity)
        }
        .frame(width: width)
        .frame(minHeight: max(72, iPadMetadataHeight))
        .fixedSize(horizontal: false, vertical: true)
    }

    #if os(iOS)
    /// Shared vertical composition for iPad portrait and iPhone. The viewport
    /// reuses the landscape panels while the controls keep their own space.
    private func portraitLayout(size: CGSize) -> some View {
        portraitControlsAutoHide(portraitLayoutContent(size: size), showsArtwork: portraitShowsArtwork)
    }

    private var portraitShowsArtwork: Bool {
        !showsSingleColumnLyrics && iPadPanel == .lyrics && playlistTrack == nil
    }

    /// The playback controls float over the lyrics and fade out after 3s of
    /// inactivity while playing. Shared by iPhone portrait and landscape.
    private func portraitControlsAutoHide<Content: View>(_ content: Content, showsArtwork: Bool) -> some View {
        content
            .onPreferenceChange(PortraitControlsHeightKey.self) { height in
                if height > 0 { portraitControlsHeight = height }
            }
            // Rotation swaps the layout subtree; keep the remembered collapse
            // state and only restart the idle timer. Artwork mode always shows them.
            .onAppear {
                if showsArtwork { registerPortraitControlsActivity() } else { restartPortraitControlsIdleTimer() }
            }
            .onChange(of: player.showNowPlaying) { shown in
                if shown { registerPortraitControlsActivity() }
            }
            .onChange(of: iPadPanel) { _ in registerPortraitControlsActivity() }
            .onChange(of: playlistTrack?.id) { _ in registerPortraitControlsActivity() }
            .onChange(of: usesPortraitLyricsInterface) { usesLyrics in
                // A track change clears lyrics while the next ones load; keep
                // collapsed controls hidden then. Reveal only for a song without lyrics.
                if usesLyrics || player.lyrics == nil {
                    restartPortraitControlsIdleTimer()
                } else {
                    registerPortraitControlsActivity()
                }
            }
            .onChange(of: player.currentTrack?.id) { _ in restartPortraitControlsIdleTimer() }
            .onChange(of: player.isPlaying) { _ in registerPortraitControlsActivity() }
            .onChange(of: playerVoiceOverEnabled) { _ in registerPortraitControlsActivity() }
            .onChange(of: settings.lyricsAutoFullscreenSeconds) { _ in registerPortraitControlsActivity() }
            .onChange(of: showsPortraitVerticalMV) { active in
                if !active {
                    registerPortraitControlsActivity()
                }
            }
            .onReceive(QuickQualityPopoverPresenter.shared.$isPresented) { presented in
                if !presented {
                    registerPortraitControlsActivity()
                }
            }
            .onChange(of: portraitControlsCollapsed) { collapsed in
                if collapsed {
                    QuickQualityPopoverPresenter.shared.dismiss()
                }
            }
            .task(id: portraitControlsActivityGeneration) {
                let delaySeconds = settings.lyricsAutoFullscreenSeconds
                guard delaySeconds > 0,
                      !settings.lockPortraitLyricsControls,
                      !showsArtwork, player.isPlaying, usesPortraitLyricsInterface, !portraitControlsCollapsed,
                      !playerVoiceOverEnabled, !portraitControlsInteractionActive, !portraitMoreMenuOpen,
                      !QuickQualityPopoverPresenter.shared.isPresented else { return }
                do { try await Task.sleep(for: .seconds(delaySeconds)) }
                catch { return }
                guard !Task.isCancelled, settings.lyricsAutoFullscreenSeconds > 0,
                      !settings.lockPortraitLyricsControls,
                      usesPortraitLyricsInterface, !portraitMoreMenuOpen,
                      !QuickQualityPopoverPresenter.shared.isPresented else { return }
                setPortraitControlsVisible(false)
            }
    }

    private func portraitLayoutContent(size: CGSize) -> some View {
        let isNarrow = size.width < 600
        let inset: CGFloat = isNarrow ? 24 : min(72, size.width * 0.06)
        let width = max(0, min(size.width - inset * 2, 960))
        // The header and panels share the progress bar's width, as on Mac.
        let contentWidth = portraitControlsWidth(availableWidth: width)
        let showsFullControls = iPadPanel == .lyrics && playlistTrack == nil
        let showsArtwork = !showsSingleColumnLyrics && showsFullControls
        let lyricsVisible = !showsArtwork && portraitLyricsEntrancePresented
        // Lyrics, comments, queue and playlist are independent pages: the
        // artwork switches straight to a panel and back, never via the lyrics.
        let contentPage = currentPortraitContentPage
        let displayedPage = showsArtwork ? portraitPageBehindArtwork : contentPage
        let trackID = player.currentTrack?.id
        let lyricsPrepared = !showsFullControls || player.lyrics?.isEmpty != false
            || portraitPreparedLyricsTrackID == trackID
        return ZStack(alignment: .bottom) {
            // Keep the lyric viewport alive across artwork toggles. Recreating
            // its native text hosts during the transition stalls the first frames.
            VStack(spacing: isNarrow ? Theme.Spacing.small : Theme.Spacing.component) {
                singleColumnTrackHeader(width: contentWidth)
                    .offset(y: showsArtwork && !reducePlayerMotion ? 40 : 0)
                    .opacity(showsArtwork ? 0 : 1)
                    .animation(PortraitPageMotion.header(presented: !showsArtwork, reduced: reducePlayerMotion),
                               value: showsArtwork)

                // Pages crossfade only while the panel is on screen; a page
                // chosen from the artwork is in place before the panel appears.
                playbackContentPanel(page: displayedPage,
                                     animated: !showsArtwork && !portraitArtworkWasShown)
                    .environment(\.nowPlayingLyricsPresented, !showsArtwork)
                    .environment(\.nowPlayingLyricsInitialFocusPrepared, {
                        guard player.currentTrack?.id == trackID else { return }
                        portraitPreparedLyricsTrackID = trackID
                    })
                    .environment(\.nowPlayingLyricsInterface, usesPortraitLyricsInterface ? NowPlayingLyricsInterface(
                        isVisible: !portraitControlsCollapsed,
                        bottomOverlayHeight: portraitControlsHeight,
                        onVisibilityChange: { setPortraitControlsVisible($0) },
                        onInteraction: togglePortraitControlsFromTap
                    ) : nil)
                    .padding(.bottom, usesPortraitLyricsInterface ? 0 : portraitControlsHeight)
                    // As on Mac, lyrics, comments, queue and playlist panels
                    // start at the header's leading edge with no own gutter.
                    .environment(\.nowPlayingFlushPanelEdges, true)
                    .overlay(alignment: .bottomTrailing) {
                        if iPadPanel == .lyrics && playlistTrack == nil {
                            iPadLyricsAnnotationButtons
                                .offset(y: portraitControlsCollapsed ? 64 : -portraitControlsHeight)
                                .scaleEffect(portraitControlsCollapsed ? 0.82 : 1)
                                .opacity(portraitControlsCollapsed ? 0 : 1)
                                .allowsHitTesting(!portraitControlsCollapsed)
                                .accessibilityHidden(portraitControlsCollapsed)
                                .animation(portraitInterfaceAnimation(duration: 0.24,
                                    delay: portraitControlsCollapsed ? 0.10 : 0), value: portraitControlsCollapsed)
                        }
                    }
                    .layoutPriority(-1)
                    .scaleEffect(!lyricsVisible && !reducePlayerMotion ? 0.90 : 1)
                    .animation(PortraitPageMotion.lyricsSpatial(reduced: reducePlayerMotion), value: lyricsVisible)
                    .opacity(lyricsVisible ? 1 : 0)
                    .animation(PortraitPageMotion.opacity(reduced: reducePlayerMotion), value: lyricsVisible)
            }
            .frame(width: contentWidth)
            .allowsHitTesting(!showsArtwork)
            .accessibilityHidden(showsArtwork)

            portraitArtworkContent(width: width)
                .offset(y: showsArtwork || reducePlayerMotion ? 0 : -300)
                .opacity(showsArtwork ? 1 : 0)
                .allowsHitTesting(showsArtwork)
                .accessibilityHidden(!showsArtwork)
                .animation(reducePlayerMotion ? nil : PortraitPageMotion.smooth(
                    duration: showsArtwork ? 0.22 : 0.24).delay(showsArtwork ? 0.07 : 0), value: showsArtwork)

            if showsArtwork && showsPortraitVerticalMV && portraitControlsCollapsed {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        registerPortraitControlsActivity()
                    }
            }

            // Issue #39: Persistent subtle restore pill when portrait lyrics controls are collapsed,
            // so users never have to hunt for a tiny gap between lyric lines.
            if !showsArtwork && portraitControlsCollapsed && usesPortraitLyricsInterface {
                VStack {
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(portraitInterfaceAnimation(duration: 0.24)) {
                            portraitControlsCollapsed = false
                        }
                        registerPortraitControlsActivity()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 11, weight: .bold))
                            Text("显示控制栏")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 0.7))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 10)
                    .accessibilityLabel("显示播放控制栏")
                    .accessibilityIdentifier("restorePortraitLyricsControls")
                }
            }

            // One controls tree remains in place for both content presentations.
            Group {
                if showsFullControls {
                    portraitPlaybackControls(width: width, allowsArtwork: true)
                } else {
                    portraitUtilityBar(allowsArtwork: true)
                        .frame(width: portraitControlsWidth(availableWidth: width),
                               height: ControlMetrics(width: portraitControlsWidth(availableWidth: width)).utilityHeight)
                }
            }
            .background {
                GeometryReader { controls in
                    Color.clear.preference(key: PortraitControlsHeightKey.self, value: controls.size.height)
                }
            }
            .allowsHitTesting(!showsFullControls || !portraitControlsCollapsed)
            .accessibilityHidden(showsFullControls && portraitControlsCollapsed)
        }
        .frame(width: width)
        .background {
            portraitArtworkContent(width: width, measuresArtwork: true)
                .hidden()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay {
            portraitSharedArtwork(expanded: showsArtwork, headerLeading: (width - contentWidth) / 2)
        }
        .coordinateSpace(name: "NowPlayingPortraitArtwork")
        .onPreferenceChange(PortraitArtworkFrameKey.self) { frame in
            guard frame.width > 0, frame.height > 0,
                  frame.minX.isFinite, frame.minY.isFinite,
                  frame.width.isFinite, frame.height.isFinite else { return }
            if abs(frame.minX - portraitArtworkPageFrame.minX) > 0.5
                || abs(frame.minY - portraitArtworkPageFrame.minY) > 0.5
                || abs(frame.width - portraitArtworkPageFrame.width) > 0.5
                || abs(frame.height - portraitArtworkPageFrame.height) > 0.5 {
                portraitArtworkPageFrame = frame
            }
        }
        .padding(.top, UIDevice.current.userInterfaceIdiom == .pad ? 64 : 34)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onChange(of: contentPage) { page in
            if !showsArtwork { portraitPageBehindArtwork = page }
        }
        .onAppear { portraitArtworkWasShown = showsArtwork }
        .onChange(of: showsArtwork) { expanded in
            portraitArtworkWasShown = expanded
            registerPortraitControlsActivity()
            if !expanded { portraitPageBehindArtwork = contentPage }
            if expanded {
                portraitLyricsExitStartedAt = .now
                portraitLyricsEntrancePresented = false
                portraitLyricsEntranceStartedAt = nil
            } else {
                // Reversing an unfinished exit continues immediately.
                let reversesExit = portraitLyricsExitStartedAt.map {
                    $0.duration(to: .now) < .seconds(0.18)
                } ?? false
                portraitLyricsEntrancePresented = reversesExit || reducePlayerMotion
                portraitLyricsEntranceStartedAt = .now
            }
        }
        .task(id: showsArtwork) {
            guard showsArtwork, portraitPageBehindArtwork != .lyrics else { return }
            do { try await Task.sleep(for: .seconds(0.6)) } catch { return }
            guard showsArtwork else { return }
            portraitPageBehindArtwork = .lyrics
        }
        .task(id: PortraitLyricsEntranceID(expanded: showsArtwork, trackID: trackID, prepared: lyricsPrepared)) {
            guard !showsArtwork, !portraitLyricsEntrancePresented else { return }
            await Task.yield()
            let start = portraitLyricsEntranceStartedAt ?? .now
            let deadline = start.advanced(by: .seconds(reducePlayerMotion ? 0 : lyricsPrepared ? 0.07 : 0.35))
            do {
                let remaining = ContinuousClock.now.duration(to: deadline)
                if remaining > .zero { try await Task.sleep(for: remaining) }
                try Task.checkCancellation()
            } catch { return }
            portraitLyricsEntrancePresented = true
        }
        .accessibilityIdentifier("portraitNowPlaying")
    }

    /// Artwork occupies the space above metadata and the same playback controls.
    /// Its size follows the available height so small phones keep every control reachable.
    private func portraitArtworkContent(width: CGFloat, measuresArtwork: Bool = false) -> some View {
        GeometryReader { available in
            let controlsWidth = portraitControlsWidth(availableWidth: width)
            let metrics = ControlMetrics(width: controlsWidth)
            let controlsHeight = metrics.progressHeight + metrics.progressGap
                + metrics.transportHeight + metrics.transportGap
                + metrics.volumeHeight + metrics.utilityGap + metrics.utilityHeight
            let coverSize = max(0, min(width,
                available.size.height - controlsHeight - iPadMetadataHeight - 32))
            VStack(spacing: 0) {
                portraitArtworkLink(size: coverSize, expanded: true)
                    .background {
                        if measuresArtwork {
                            GeometryReader { geometry in
                                Color.clear.preference(key: PortraitArtworkFrameKey.self,
                                    value: geometry.frame(in: .named("NowPlayingPortraitArtwork")))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                NowPlayingTrackInfoRow(
                    onOpenDestination: openTrackDestination,
                    largeMetadata: true,
                    usesPortraitHeaderSizing: true,
                    movesMoreToDeviceRow: true,
                    showsMoreBesideFavorite: true,
                    metadataWidth: max(0, controlsWidth - portraitMetadataActionsWidth),
                    onAddToPlaylist: togglePlaylistPanel
                )
                .frame(width: controlsWidth, alignment: .leading)
                .frame(minHeight: iPadMetadataHeight)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
                .padding(.bottom, 12)
                .offset(y: showsPortraitVerticalMV && portraitControlsCollapsed && !reducePlayerMotion ? 90 : 0)
                .opacity(showsPortraitVerticalMV && portraitControlsCollapsed ? 0 : 1)
                .allowsHitTesting(!(showsPortraitVerticalMV && portraitControlsCollapsed))
                .animation(portraitInterfaceAnimation(duration: 0.24), value: portraitControlsCollapsed)
                Color.clear.frame(height: controlsHeight)
                    .accessibilityHidden(true)
            }
            .frame(width: width, height: available.size.height)
        }
    }

    /// One overlay travels between the stationary artwork-page measurement and
    /// the 72pt song header; page details animate independently underneath it.
    @ViewBuilder
    private func portraitSharedArtwork(expanded: Bool, headerLeading: CGFloat) -> some View {
        if portraitArtworkPageFrame.width > 0 {
            let frame = expanded ? portraitArtworkPageFrame : CGRect(x: headerLeading, y: 0, width: 72, height: 72)
            let pausedInset = expanded && !player.isPlaying ? frame.width * (1 - 0.74) / 2 : 0
            let displayedFrame = frame.insetBy(dx: pausedInset, dy: pausedInset)
            let motionReady = motionCover.isReady(for: player.currentTrack)
            let hideStillCover = expanded && (motionReady || showsPortraitVerticalMV)
            NowPlayingPortraitArtwork(
                image: displayedArtworkImage ?? artworkImage,
                isArtworkPage: expanded,
                isPlaying: player.isPlaying,
                rippleTransition: activeRippleTransition
            )
                .modifier(MotionCoverBreathingModifier(active: expanded && showsBreathingFallbackMotion))
                .frame(width: displayedFrame.width, height: displayedFrame.height)
                .position(x: displayedFrame.midX, y: displayedFrame.midY)
                .animation(PortraitPageMotion.artwork(reduced: reducePlayerMotion), value: expanded)
                .animation(reducePlayerMotion ? nil : PortraitPageMotion.smooth(duration: 0.48),
                           value: player.isPlaying)
                // The motion cover or pure vertical MV takes over the page; the still cover
                // comes back as it travels to the lyrics header or when MV exits.
                .opacity(hideStillCover ? 0 : 1)
                .animation(.easeInOut(duration: 0.35), value: hideStillCover)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func portraitArtworkLink(size: CGFloat, expanded: Bool) -> some View {
        if expanded && showsPortraitVerticalMV {
            // In Portrait pure-MV mode (lyrics hidden), the album cover is hidden so the full-screen MV
            // shines through directly on the main screen; tapping the video cleanly toggles the controls HUD.
            Color.clear
                .frame(width: size, height: size)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(portraitInterfaceAnimation(duration: 0.30)) {
                        portraitControlsCollapsed.toggle()
                    }
                }
                .accessibilityLabel(portraitControlsCollapsed ? "显示播放控制栏" : "隐藏播放控制栏纯享 MV")
        } else if !expanded && settings.enhancedFeaturesEnabled && settings.lyricsTapMiniCoverReturnsToCover {
            // Issue #7(3): Tapping the compact cover in portrait Lyrics view switches back to the
            // large artwork view (while tapping the large cover still opens the Album detail page).
            Button {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    portraitControlsCollapsed = false
                }
                playlistTrack = nil
                iPadPanel = .lyrics
                showsSingleColumnLyrics = false
            } label: {
                Color.clear
                    .frame(width: size, height: size)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .noFocusRing()
            .accessibilityLabel("切换回大封面视图")
            .accessibilityIdentifier("portraitSmallArtwork")
        } else if expanded && settings.enhancedFeaturesEnabled && settings.tapArtworkToToggleLyrics {
            // Issue #43(2): Mirror of lyricsTapMiniCoverReturnsToCover — tapping the large cover
            // switches directly to the lyrics page instead of opening Album detail.
            Button {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    portraitControlsCollapsed = false
                }
                playlistTrack = nil
                iPadPanel = .lyrics
                showsSingleColumnLyrics = true
            } label: {
                Color.clear
                    .frame(width: size, height: size)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .noFocusRing()
            .accessibilityLabel("切换至歌词视图")
            .accessibilityIdentifier("portraitLargeArtwork")
        } else if let album = player.currentTrack?.album, album.id != 0 {
            Button {
                openTrackDestination(.album(album.id))
            } label: {
                Color.clear
                    .frame(width: size, height: size)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .noFocusRing()
            .accessibilityLabel("打开专辑：\(album.name)")
            .accessibilityIdentifier(expanded ? "portraitLargeArtwork" : "portraitSmallArtwork")
        } else {
            Color.clear.frame(width: size, height: size)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var portraitMetadataActionsWidth: CGFloat {
        player.currentTrack == nil ? 0 : 88 + 2 * Theme.Spacing.small
    }

    private var usesPortraitLyricsInterface: Bool {
        iPadPanel == .lyrics && playlistTrack == nil && player.lyrics?.isEmpty == false
    }

    private func portraitControlsWidth(availableWidth: CGFloat) -> CGFloat {
        UIDevice.current.userInterfaceIdiom == .pad
            ? max(0, availableWidth) : max(0, min(availableWidth - 16, 420))
    }

    private func portraitPlaybackControls(width: CGFloat, allowsArtwork: Bool,
                                          metrics: ControlMetrics? = nil) -> some View {
        let controlsWidth = portraitControlsWidth(availableWidth: width)
        return playbackControls(width: controlsWidth, animated: true, metrics: metrics) {
            portraitUtilityBar(allowsArtwork: allowsArtwork)
        }
        .background {
            Color.clear.contentShape(Rectangle()).onTapGesture {}
        }
        .background {
            NowPlayingControlsTouchObserver(isEnabled: !portraitControlsCollapsed) { active in
                portraitControlsInteractionActive = active
            }
        }
        .onChange(of: portraitControlsInteractionActive) { active in
            // Cancel the pending hide on touch-down; on release (including
            // gesture cancellation), restart the idle interval without
            // force-revealing controls that were already collapsed.
            if active {
                registerPortraitControlsActivity()
            } else {
                restartPortraitControlsIdleTimer()
            }
        }
    }

    private func portraitControlLayer<Content: View>(
        offset: CGFloat, showDelay: Double, hideDelay: Double,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .offset(y: portraitControlsCollapsed && !reducePlayerMotion ? offset : 0)
            .opacity(portraitControlsCollapsed ? 0 : 1)
            .animation(portraitInterfaceAnimation(duration: 0.24,
                delay: portraitControlsCollapsed ? hideDelay : showDelay), value: portraitControlsCollapsed)
    }

    private func portraitInterfaceAnimation(duration: Double, delay: Double = 0) -> Animation? {
        guard !reducePlayerMotion else { return nil }
        if #available(iOS 17, *) {
            return .smooth(duration: duration).delay(delay)
        }
        // SwiftUI's smooth spring is unavailable on the deployment target.
        return .timingCurve(0.4, 0, 0.2, 1, duration: duration).delay(delay)
    }

    private func registerPortraitControlsActivity() {
        portraitControlsActivityGeneration &+= 1
        withAnimation(portraitInterfaceAnimation(duration: 0.34)) {
            portraitControlsCollapsed = false
        }
    }

    /// Restarts the 3s idle interval without revealing collapsed controls.
    private func restartPortraitControlsIdleTimer() {
        portraitControlsActivityGeneration &+= 1
    }

    /// A tap on blank lyric space toggles the controls. Hiding by hand also
    /// works while paused; VoiceOver keeps them visible.
    private func togglePortraitControlsFromTap() {
        guard !portraitControlsCollapsed, usesPortraitLyricsInterface, !playerVoiceOverEnabled,
              !portraitControlsInteractionActive, !portraitMoreMenuOpen else {
            registerPortraitControlsActivity()
            return
        }
        QuickQualityPopoverPresenter.shared.dismiss()
        portraitControlsActivityGeneration &+= 1
        withAnimation(portraitInterfaceAnimation(duration: 0.34)) {
            portraitControlsCollapsed = true
        }
    }

    @discardableResult
    private func setPortraitControlsVisible(_ visible: Bool) -> Bool {
        if visible {
            registerPortraitControlsActivity()
            return true
        } else {
            guard !settings.lockPortraitLyricsControls,
                  player.isPlaying, usesPortraitLyricsInterface, !playerVoiceOverEnabled,
                  !portraitControlsCollapsed, !portraitControlsInteractionActive, !portraitMoreMenuOpen,
                  !QuickQualityPopoverPresenter.shared.isPresented else { return false }
            QuickQualityPopoverPresenter.shared.dismiss()
            portraitControlsActivityGeneration &+= 1
            withAnimation(portraitInterfaceAnimation(duration: 0.24)) {
                portraitControlsCollapsed = true
            }
            return true
        }
    }

    private func portraitUtilityBar(allowsArtwork: Bool) -> some View {
        let items = PlayerActionBarItem.visibleItems(
            from: settings.playerActionBarItems,
            enhancedFeaturesEnabled: settings.enhancedFeaturesEnabled,
            mvFeatureEnabled: settings.mvFeatureEnabled
        )
        return HStack(spacing: 0) {
            CurrentPlaybackDeviceButton()
                .layoutPriority(-1)
            Spacer(minLength: 6)
            if items.count > 6 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.small) {
                        ForEach(items) { item in
                            customActionBarButton(item, allowsArtwork: allowsArtwork, singleColumn: true, isPortrait: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                HStack(spacing: Theme.Spacing.small) {
                    ForEach(items) { item in
                        customActionBarButton(item, allowsArtwork: allowsArtwork, singleColumn: true, isPortrait: true)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    #endif

    private var currentPortraitContentPage: NowPlayingContentPage {
        if let playlistTrack { return .playlist(playlistTrack) }
        switch iPadPanel {
        case .lyrics: return .lyrics
        case .queue: return .queue
        case .comments: return .comments
        }
    }

    private var currentSplitContentPage: NowPlayingContentPage {
        if let playlistTrack { return .playlist(playlistTrack) }
        switch iPadPanel {
        case .lyrics: return .lyrics
        case .queue: return .queue
        case .comments: return .comments
        }
    }

    private var playbackContentPanel: some View {
        playbackContentPanel(page: currentSplitContentPage, animated: true)
    }

    /// Shows exactly one page. Only the outgoing and incoming pages take part
    /// in a switch; nothing else is mounted underneath.
    private func playbackContentPanel(page: NowPlayingContentPage, animated: Bool) -> some View {
        ZStack {
            switch page {
            case .playlist(let track):
                NowPlayingAddToPlaylistColumn(track: track) { playlistTrack = nil }
                    .id(track.id)
                    .transition(.opacity)
            case .comments:
                if let track = player.currentTrack, let comments = iPadComments,
                   comments.trackID == track.id {
                    SongCommentsColumn(track: track, model: comments)
                        .id(track.id)
                        .transition(.opacity)
                }
            case .queue:
                IOSInlinePlaybackQueueView()
                    .transition(.opacity)
            case .mv(let track):
                NowPlayingEmbeddedMVCard(
                    track: track,
                    onExpandFullScreen: { openFullScreenMV(for: track, startImmersive: true) },
                    onCloseEmbedded: { mvController.setInlineMV(false, track: track, player: player) }
                )
                .id("mv-\(track.id)")
                .transition(.opacity)
            case .lyrics:
                lyricsPanelContent
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(animated ? .easeInOut(duration: 0.24) : nil, value: page)
    }

    @ViewBuilder
    private var lyricsPanelContent: some View {
        if hasLyricsColumn || player.lyrics?.isInstrumental == true {
            lyricsColumn
        } else {
            VStack(spacing: Theme.Spacing.control) {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 32, weight: .light))
                Text("暂无歌词")
                    .font(.subheadline)
            }
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func iPadRegularLayout(size: CGSize) -> some View {
        #if os(macOS)
        let allowsHidingVolume = true
        #else
        let allowsHidingVolume = !settings.showInAppVolumeControl
        #endif
        // Cover, controls and gaps are solved together so tall viewports
        // scale and center the column instead of leaving a hole above the footer.
        let plan = NowPlayingSplitColumnPlan(size: size, metadataHeight: iPadMetadataHeight,
                                             allowsHidingVolume: allowsHidingVolume)
        let layout = plan.geometry
        let footerHeight = plan.footerHeight
        return HStack(spacing: 0) {
            playbackControlColumn(plan: plan, columnWidth: layout.halfWidth,
                                  onAddToPlaylist: togglePlaylistPanel)
                .frame(height: layout.contentHeight, alignment: .top)
            VStack(spacing: Theme.Spacing.small) {
                playbackContentPanel
                    .environment(\.nowPlayingFlushPanelEdges, true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                HStack {
                    Spacer(minLength: 0)
                    splitLyricsAnnotationButtons
                }
                .frame(height: footerHeight, alignment: .bottom)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("splitPlayerRightFooter")
            }
            .frame(width: layout.panelWidth, height: layout.contentHeight)
            .padding(.trailing, layout.horizontalInset)
        }
        .frame(width: size.width, height: layout.contentHeight, alignment: .top)
        .padding(.top, layout.top)
        .padding(.bottom, layout.verticalInset)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    #if os(iOS)
    /// iPhone landscape: dedicated two-column split layout.
    /// Left column carries the compact artwork + song info header and all playback controls
    /// (scrubber, transport, volume, custom utility bar) scaled cleanly to landscape height.
    /// Right column gives the full vertical height exclusively to Lyrics / Queue / Comments
    /// with zero playback-control overlap or cut-off lines.
    private func phoneRegularLayout(size: CGSize) -> some View {
        let layout = NowPlayingSplitGeometry(
            size: size,
            reservedLeftHeight: 0,
            handleWidth: NowPlayingPresentationMetrics.indicatorWidth,
            handleToContentSpacing: 16,
            preferredHorizontalInset: 20
        )
        let contentHeight = max(240, layout.contentHeight)
        let leftWidth = max(260, layout.halfWidth)
        let rightWidth = max(220, layout.panelWidth)
        let controlWidth = max(220, min(leftWidth - layout.horizontalInset - 12, 400))
        let compactCoverSize = min(104, max(72, (contentHeight * 0.27).rounded()))
        let tightHeight = contentHeight < 340
        let scrubberHeight: CGFloat = tightHeight ? 36 : 42
        let transportHeight: CGFloat = tightHeight ? 46 : 54
        let volumeHeight: CGFloat = tightHeight ? 24 : 28
        let utilityHeight: CGFloat = tightHeight ? 38 : 42
        let sectionGap: CGFloat = tightHeight ? 6 : 10
        let trackHeight: CGFloat = tightHeight ? 5.5 : 6.5

        return HStack(spacing: 0) {
            // Left column: compact cover + metadata on top, full controls below (always accessible)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    artworkView(size: compactCoverSize, cornerRadius: 12, swipesTracks: true)
                        .accessibilityIdentifier("landscapePlayerArtwork")

                    NowPlayingTrackInfoRow(
                        onOpenDestination: openTrackDestination,
                        largeMetadata: true,
                        usesPortraitHeaderSizing: true,
                        movesMoreToDeviceRow: true,
                        showsMoreBesideFavorite: true,
                        metadataWidth: max(0, controlWidth - compactCoverSize - 12 - portraitMetadataActionsWidth),
                        onAddToPlaylist: togglePlaylistPanel
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: controlWidth, height: compactCoverSize, alignment: .center)

                Spacer(minLength: sectionGap)

                VStack(spacing: 0) {
                    NowPlayingScrubber(
                        showsRemainingTime: true,
                        rowHeight: scrubberHeight,
                        trackHeight: trackHeight
                    )
                    Color.clear.frame(height: sectionGap)
                    PlayerTransportControls(width: controlWidth, height: transportHeight)
                    Color.clear.frame(height: sectionGap)
                    volumeControl(rowHeight: volumeHeight, trackHeight: trackHeight)
                    Color.clear.frame(height: max(4, sectionGap * 0.6))
                    portraitUtilityBar(allowsArtwork: false)
                        .frame(width: controlWidth, height: utilityHeight)
                }
                .frame(width: controlWidth)
            }
            .frame(width: leftWidth, height: contentHeight, alignment: .center)

            // Right column: 100% full-height Lyrics / Queue / Comments / Playlist with zero control obstruction
            ZStack(alignment: .bottomTrailing) {
                playbackContentPanel
                    .environment(\.nowPlayingLyricsPresented, true)
                    .environment(\.nowPlayingLyricsInterface, nil)
                    .environment(\.nowPlayingFlushPanelEdges, true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                if iPadPanel == .lyrics && playlistTrack == nil {
                    splitLyricsAnnotationButtons
                        .padding(.bottom, 2)
                }
            }
            .frame(width: rightWidth, height: contentHeight, alignment: .top)
            .padding(.trailing, layout.horizontalInset)
        }
        .frame(width: size.width, height: contentHeight, alignment: .top)
        .padding(.top, layout.top)
        .padding(.bottom, layout.verticalInset)
        .frame(width: size.width, height: size.height, alignment: .top)
        .accessibilityIdentifier("landscapeNowPlaying")
    }
    #endif

    private var chorusJumpUtilityButton: some View {
        ChorusJumpButton()
    }

    private func lyricsPanelSelected(singleColumn: Bool) -> Bool {
        guard !isInlineMVEnabled else { return false }
        #if os(macOS)
        return iPadPanel == .lyrics && playlistTrack == nil
            && (!singleColumn || showLyricsOnMobile)
        #else
        return iPadPanel == .lyrics && playlistTrack == nil
        #endif
    }

    private func playbackPanelButtons(singleColumn: Bool = false) -> some View {
        let items = PlayerActionBarItem.visibleItems(
            from: settings.playerActionBarItems,
            enhancedFeaturesEnabled: settings.enhancedFeaturesEnabled,
            mvFeatureEnabled: settings.mvFeatureEnabled
        )
        return Group {
            if items.count > 6 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.small) {
                        ForEach(items) { item in
                            customActionBarButton(item, allowsArtwork: false, singleColumn: singleColumn, isPortrait: false)
                        }
                    }
                }
            } else {
                HStack(spacing: Theme.Spacing.small) {
                    ForEach(items) { item in
                        customActionBarButton(item, allowsArtwork: false, singleColumn: singleColumn, isPortrait: false)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func customActionBarButton(
        _ item: PlayerActionBarItem,
        allowsArtwork: Bool,
        singleColumn: Bool,
        isPortrait: Bool
    ) -> some View {
        switch item {
        case .chorus:
            chorusJumpUtilityButton

        case .folia:
            iPadPanelButton("sparkles.tv", label: "Folia 动态歌词", selected: settings.foliaKineticLyricsEnabled) {
                toggleFoliaDynamicLyrics()
            }

        case .driving:
            iPadPanelButton("car.fill", label: "车载驾驶模式", selected: isDrivingModeActive) {
                toggleDrivingMode()
            }

        case .comments:
            iPadPanelButton("text.bubble", label: "歌曲评论", selected: iPadPanel == .comments && playlistTrack == nil) {
                if let track = player.currentTrack, iPadComments?.trackID != track.id {
                    iPadComments = SongCommentsStore(track: track)
                }
                iPadPanel = iPadPanel == .comments && playlistTrack == nil ? .lyrics : .comments
                playlistTrack = nil
            }
            .disabled(player.currentTrack == nil)

        case .queue:
            iPadPanelButton("list.bullet", label: isPortrait ? "待播清单" : "播放队列",
                            selected: iPadPanel == .queue && playlistTrack == nil) {
                iPadPanel = iPadPanel == .queue && playlistTrack == nil ? .lyrics : .queue
                playlistTrack = nil
            }

        case .lyrics:
            if isPortrait {
                #if os(iOS)
                iPadPanelButton("quote.bubble", label: "歌词",
                                selected: iPadPanel == .lyrics && playlistTrack == nil
                                    && (!allowsArtwork || showsSingleColumnLyrics)) {
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        portraitControlsCollapsed = false
                    }
                    if allowsArtwork {
                        showsSingleColumnLyrics = iPadPanel == .lyrics && playlistTrack == nil
                            ? !showsSingleColumnLyrics : true
                    }
                    playlistTrack = nil
                    iPadPanel = .lyrics
                }
                .accessibilityValue(iPadPanel == .lyrics && playlistTrack == nil
                    && (!allowsArtwork || showsSingleColumnLyrics) ? "已显示" : "已收起")
                .accessibilityHint(allowsArtwork ? "切换歌词与大封面" : "显示歌词")
                .accessibilityIdentifier("portraitLyricsToggle")
                #else
                EmptyView()
                #endif
            } else {
                iPadPanelButton("quote.bubble", label: "歌词", selected: lyricsPanelSelected(singleColumn: singleColumn)) {
                    if mvController.isInlineMVActive {
                        mvController.setInlineMV(false, track: player.currentTrack, player: player)
                        showLyricsOnMobile = true
                    } else {
                        #if os(macOS)
                        showLyricsOnMobile = singleColumn ? !lyricsPanelSelected(singleColumn: true) : true
                        #else
                        showLyricsOnMobile = true
                        #endif
                    }
                    playlistTrack = nil
                    iPadPanel = .lyrics
                }
            }

        case .audioStudio:
            iPadPanelButton("slider.horizontal.3", label: "专业音效 / EQ",
                            selected: audioStudio.fxEnabled && !settings.lowPowerMode) {
                activeActionSheet = .audioStudio
            }

        case .karaoke:
            iPadPanelButton("mic.fill", label: "K 歌房", selected: false) {
                if let track = player.currentTrack {
                    activeActionSheet = .karaoke(track)
                }
            }
            .disabled(player.currentTrack == nil)

        case .sleepTimer:
            iPadPanelButton("moon.zzz.fill", label: "睡眠定时", selected: sleepTimer.state != .inactive) {
                activeActionSheet = .sleepTimer
            }

        case .similarSongs:
            iPadPanelButton("sparkles", label: "相似歌曲", selected: false) {
                if let track = player.currentTrack {
                    activeActionSheet = .similarSongs(track)
                }
            }
            .disabled(player.currentTrack == nil)

        case .lyricShare:
            iPadPanelButton("square.and.arrow.up", label: "歌词分享卡片", selected: false) {
                guard let track = player.currentTrack,
                      let lyrics = player.lyrics,
                      !lyrics.lines.isEmpty else {
                    ToastCenter.shared.show("当前歌曲暂无可分享的歌词")
                    return
                }
                let anchor = min(max(0, player.lyricsCursor.activeIndex ?? 0), lyrics.lines.count - 1)
                activeActionSheet = .lyricShare(LyricExcerpt(
                    track: track,
                    lines: lyrics.lines.map(\.text),
                    anchor: anchor
                ))
            }
            .disabled(player.currentTrack == nil)

        case .playbackSpeed:
            let speedChanged = abs(audioStudio.tuning.speed - 1.0) > 0.01
            Menu {
                ForEach([0.75, 0.85, 1.0, 1.1, 1.25, 1.5], id: \.self) { rate in
                    Button {
                        audioStudio.tuning.speed = rate
                        let label = rate == 1.0 ? "1.0x 原速" : String(format: "%.2gx", rate)
                        ToastCenter.shared.show("播放速度已调整为 \(label)")
                    } label: {
                        HStack {
                            Text(rate == 1.0 ? "1.0x 原速" : String(format: "%.2gx", rate))
                            if abs(audioStudio.tuning.speed - rate) < 0.015 {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: CodaSymbols.playbackSpeed)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(speedChanged ? Theme.accent : .white.opacity(0.65))
                    .frame(width: 44, height: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.white.opacity(speedChanged ? 0.16 : 0))
                            .padding(3)
                    }
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("倍速调节")

        case .abLoop:
            let hasA = audioStudio.tuning.abLoopStart != nil
            let looping = audioStudio.tuning.abLoopEnabled
            iPadPanelButton(looping ? "repeat.1.circle.fill" : "repeat.1.circle",
                            label: "A-B 片段循环",
                            selected: hasA || looping) {
                cycleABLoop()
            }
            .disabled(player.currentTrack == nil)

        case .download:
            let track = player.currentTrack
            let isDown = track.map { downloads.isDownloaded(trackID: $0.id) } ?? false
            iPadPanelButton(isDown ? "checkmark.circle.fill" : "arrow.down.circle",
                            label: isDown ? "已下载" : "一键下载",
                            selected: isDown) {
                guard let track else { return }
                if isDown {
                    ToastCenter.shared.show("《\(track.name)》已离线下载")
                } else {
                    let quality = settings.preferredDownloadQuality.rawValue
                    MeteredDownloadCenter.shared.request(bulk: false, count: 1, network: downloads.network) { metered in
                        Task {
                            let started = await downloads.enqueue(track: track, quality: quality, allowsMetered: metered)
                            if !started, let msg = downloads.errorMessage, !msg.isEmpty {
                                ToastCenter.shared.show(msg)
                            }
                        }
                    }
                }
            }
            .disabled(track == nil)

        case .addToPlaylist:
            iPadPanelButton("text.badge.plus", label: "收藏到歌单", selected: playlistTrack != nil) {
                togglePlaylistPanel()
            }
            .disabled(player.currentTrack == nil)

        case .mv:
            mvActionBarButton(isPortrait: isPortrait)

        case .transition:
            let active = settings.gaplessPlaybackEnabled || settings.automixEnabled
            Menu {
                songTransitionMenuButtons(settings: settings)
            } label: {
                Image(systemName: "arrow.triangle.merge")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(active ? Theme.accent : .white.opacity(0.65))
                    .frame(width: 44, height: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.white.opacity(active ? 0.16 : 0))
                            .padding(3)
                    }
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("歌曲过渡")
        }
    }

    private func mvActionBarButton(isPortrait: Bool) -> some View {
        let enabled = player.currentTrack != nil && settings.mvFeatureEnabled
        let isActive: Bool = {
            if isPortrait {
                return mvController.isInlineMVActive || settings.mvAsDynamicBackgroundEnabled
            }
            return isSplitRightColumnMVActive
        }()
        // Pure borderless "MV" glyph matching the exact optical scale, opacity, and soft
        // selection highlight of `iPadPanelButton` (`quote.bubble`, `list.bullet`, `car.fill`).
        let mvLabel = Text("MV")
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(isActive ? 1 : (enabled ? 0.65 : 0.30)))
            .frame(width: 44, height: 44)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(isActive ? 0.16 : 0))
                    .padding(3)
            }
            .contentShape(Rectangle())
            .animation(reducePlayerMotion ? nil : .easeInOut(duration: 0.2), value: isActive)

        return Group {
            #if os(iOS)
            Menu {
                mvQuickActionMenuItems(isPortrait: isPortrait)
            } label: {
                mvLabel
            } primaryAction: {
                handleMVPrimaryTap(isPortrait: isPortrait)
            }
            .menuOrder(.fixed)
            #else
            Button {
                handleMVPrimaryTap(isPortrait: isPortrait)
            } label: {
                mvLabel
            }
            .buttonStyle(.pressable)
            .contextMenu {
                mvQuickActionMenuItems(isPortrait: isPortrait)
            }
            #endif
        }
        .disabled(!enabled)
        .help("点按开启/关闭播放页 MV；长按/右键可全屏、换源、切 MV 原声或微调画面时间")
        .accessibilityLabel("MV，长按打开 MV 快捷菜单")
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    private func handleMVPrimaryTap(isPortrait: Bool) {
        guard let track = player.currentTrack, settings.mvFeatureEnabled else { return }
        switch settings.mvPresentationStyle {
        case .embedded:
            if isPortrait {
                #if os(iOS)
                portraitControlsCollapsed = false
                #endif
                if settings.mvAsDynamicBackgroundEnabled && !mvController.isInlineMVActive {
                    settings.mvAsDynamicBackgroundEnabled = false
                    ToastCenter.shared.show("已关闭竖屏 MV")
                } else {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        mvController.toggleInlineMV(for: track, player: player, preferHighQuality: false)
                    }
                }
            } else {
                playlistTrack = nil
                if iPadPanel != .lyrics {
                    iPadPanel = .lyrics
                    showLyricsOnMobile = true
                    mvController.setInlineMV(true, track: track, player: player, preferHighQuality: true)
                } else {
                    showLyricsOnMobile = true
                    withAnimation(.easeInOut(duration: 0.24)) {
                        mvController.toggleInlineMV(for: track, player: player, preferHighQuality: true)
                    }
                }
            }
        case .background:
            settings.mvAsDynamicBackgroundEnabled.toggle()
            ToastCenter.shared.show(settings.mvAsDynamicBackgroundEnabled ? "已开启竖屏全幅 MV" : "已关闭竖屏全幅 MV")
        case .standalone:
            openFullScreenMV(for: track, startImmersive: false)
        }
    }

    @ViewBuilder
    private func mvQuickActionMenuItems(isPortrait: Bool) -> some View {
        if let track = player.currentTrack {
            Button {
                handleMVPrimaryTap(isPortrait: isPortrait)
            } label: {
                let on = isPortrait
                    ? (mvController.isInlineMVActive || settings.mvAsDynamicBackgroundEnabled)
                    : isInlineMVEnabled
                if on {
                    Label(isPortrait ? "关闭竖屏融合 MV" : "关闭横版全幅 MV（回到歌词）", systemImage: "checkmark")
                } else {
                    Label(isPortrait ? "一键开启竖屏 MV + 同步歌词" : "一键开启横版全幅影院 MV", systemImage: "sparkles.rectangle.stack")
                }
            }

            Button {
                openFullScreenMV(for: track, startImmersive: false)
            } label: {
                Label("全屏独立播放 MV", systemImage: "arrow.up.left.and.arrow.down.right")
            }

            Divider()

            Button {
                mvController.setAudioSourceMode(.followTrackAudio, player: player)
            } label: {
                if settings.mvAudioSourceMode == .followTrackAudio {
                    Label("跟随歌曲高音质音源（MV 静音同步）", systemImage: "checkmark")
                } else {
                    Label("跟随歌曲高音质音源（MV 静音同步）", systemImage: "waveform")
                }
            }

            Button {
                if !mvController.isInlineMVActive && !settings.mvAsDynamicBackgroundEnabled {
                    mvController.setInlineMV(true, track: track, player: player, preferHighQuality: !isPortrait)
                }
                mvController.setAudioSourceMode(.mvOriginalAudio, player: player)
            } label: {
                if settings.mvAudioSourceMode == .mvOriginalAudio {
                    Label("直接使用 MV 原声音轨", systemImage: "checkmark")
                } else {
                    Label("直接使用 MV 原声音轨", systemImage: "speaker.wave.2.fill")
                }
            }

            if !mvController.isControllingPlayerAudio {
                let offset = mvController.currentTrackMVOffset
                let offsetDesc = abs(offset) < 0.05 ? "默认" : String(format: "%@%.1fs", offset > 0 ? "+" : "", offset)
                Menu("MV 画面同步微调（\(offsetDesc)）") {
                    Button("画面快进 +2.0 秒（跳过片头）") {
                        mvController.adjustMVOffset(by: 2.0, for: track, player: player)
                    }
                    Button("画面快进 +0.5 秒") {
                        mvController.adjustMVOffset(by: 0.5, for: track, player: player)
                    }
                    Button("还原默认时间对齐") {
                        mvController.resetMVOffset(for: track, player: player)
                    }
                    Button("画面延后 -0.5 秒") {
                        mvController.adjustMVOffset(by: -0.5, for: track, player: player)
                    }
                    Button("画面延后 -2.0 秒") {
                        mvController.adjustMVOffset(by: -2.0, for: track, player: player)
                    }
                }
            }

            if mvController.candidates.count > 1 {
                Divider()
                Button {
                    showMVCandidatePicker = true
                } label: {
                    Label("切换 MV 版本（\(mvController.candidates.count)）", systemImage: "rectangle.stack.badge.play")
                }
            }

            if let stream = mvController.activeStream, stream.variants.count > 1 {
                Menu("清晰度（\(mvController.activeVariant?.label ?? settings.mvPreferredQuality.displayName)）") {
                    ForEach(stream.variants) { variant in
                        Button {
                            mvController.selectVariant(variant, player: player)
                        } label: {
                            if variant.id == mvController.activeVariant?.id {
                                Label(variant.label, systemImage: "checkmark")
                            } else {
                                Text(variant.label)
                            }
                        }
                    }
                }
            }
        }
    }

    private func cycleABLoop() {
        let now = player.livePlaybackTime
        if audioStudio.tuning.abLoopEnabled {
            audioStudio.clearABLoop()
            ToastCenter.shared.show("已关闭 A-B 片段循环")
        } else if let start = audioStudio.tuning.abLoopStart {
            if now > start + 0.5 {
                audioStudio.setABEnd(now)
                ToastCenter.shared.show("已开启 A-B 循环（\(Formatters.duration(start)) – \(Formatters.duration(now))）")
            } else {
                audioStudio.clearABLoop()
                ToastCenter.shared.show("B 点需晚于 A 点，已重置 A-B 循环")
            }
        } else {
            audioStudio.setABStart(now)
            ToastCenter.shared.show("已设 A 点 \(Formatters.duration(now))，再次点击设置 B 点开始循环")
        }
    }

    private var splitLyricsAnnotationButtons: some View {
        HStack(spacing: Theme.Spacing.small) {
            if iPadPanel == .lyrics && playlistTrack == nil && !isInlineMVEnabled {
                lyricsAnnotationButtonContents
            }
        }
        .frame(height: 44)
        .accessibilityIdentifier("splitLyricsAnnotationControls")
    }

    private func togglePlaylistPanel() {
        playlistTrack = playlistTrack == nil ? player.currentTrack : nil
    }

    private var iPadLyricsAnnotationButtons: some View {
        VStack(spacing: Theme.Spacing.small) {
            lyricsAnnotationButtonContents
        }
    }

    @ViewBuilder
    private var lyricsAnnotationButtonContents: some View {
        if hasLyricsRomaji {
            iPadPanelButton("", label: "罗马音",
                            selected: settings.lyricsAnnotation == .romaji,
                            customIcon: Image("LyricsRomaji").renderingMode(.template)) {
                settings.lyricsAnnotation = settings.lyricsAnnotation == .romaji ? .off : .romaji
            }
            .accessibilityValue(settings.lyricsAnnotation == .romaji ? "已显示" : "已隐藏")
            .accessibilityHint("切换罗马音的显示")
            .accessibilityIdentifier("iPadLyricsRomajiButton")
        }
        if hasLyricsTranslation {
            iPadPanelButton("translate", label: "歌词翻译",
                            selected: settings.showLyricsTranslation,
                            customIcon: Image("LyricsLanguages").renderingMode(.template)) {
                settings.showLyricsTranslation.toggle()
            }
            .accessibilityValue(settings.showLyricsTranslation ? "已显示" : "已隐藏")
            .accessibilityHint("切换歌词翻译的显示")
            .accessibilityIdentifier("iPadLyricsTranslationButton")
        }
    }

    private var hasLyricsRomaji: Bool {
        player.lyrics?.lines.contains { line in
            guard let romaji = line.romaji else { return false }
            return !romaji.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } == true
    }

    private var hasLyricsTranslation: Bool {
        player.lyrics?.lines.contains { line in
            guard let translation = line.translation else { return false }
            return !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } == true
    }

    private func iPadPanelButton(_ icon: String, label: String, selected: Bool,
                                 customIcon: Image? = nil,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let customIcon {
                    customIcon.resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 20)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .medium))
                }
            }
                .foregroundStyle(.white.opacity(selected ? 1 : 0.65))
                .frame(width: 44, height: 44)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(selected ? 0.16 : 0))
                        .padding(3)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .animation(reducePlayerMotion ? nil : .easeInOut(duration: 0.2), value: selected)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func playbackControlColumn(plan: NowPlayingSplitColumnPlan, columnWidth: CGFloat,
                                       onAddToPlaylist: (() -> Void)? = nil) -> some View {
        let controlsWidth = plan.controlsWidth
        let trackHeight = 7 * min(1.1, plan.scale)
        return VStack(spacing: 0) {
            Color.clear.frame(height: plan.topPadding)
            artworkView(size: plan.coverSize, swipesTracks: true)
                .accessibilityIdentifier("splitPlayerArtwork")
                .padding(.bottom, plan.artworkGap)
            VStack(spacing: 0) {
                NowPlayingTrackInfoRow(onOpenDestination: openTrackDestination,
                                       largeMetadata: true, movesMoreToDeviceRow: true,
                                       showsMoreBesideFavorite: true,
                                       metadataScale: plan.scale * iPadMetadataHeight
                                           / NowPlayingSplitColumnPlan.baseMetadataHeight,
                                       onAddToPlaylist: onAddToPlaylist)
                    .frame(height: plan.metadataHeight)
                    .padding(.bottom, plan.metadataGap)
                NowPlayingScrubber(showsRemainingTime: true, rowHeight: plan.progressHeight,
                                   trackHeight: trackHeight)
                    .padding(.bottom, plan.progressGap)
                PlayerTransportControls(width: controlsWidth, height: plan.transportHeight,
                                        maxGlyphScale: plan.scale)
                if plan.showsVolume {
                    volumeControl(rowHeight: plan.volumeHeight, trackHeight: trackHeight)
                        .padding(.top, plan.transportGap)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: controlsWidth)
            Spacer(minLength: NowPlayingSplitColumnPlan.minimumFooterGap)
            HStack {
                CurrentPlaybackDeviceButton()
                    .layoutPriority(-1)
                Spacer(minLength: 0)
                playbackPanelButtons()
            }
            .frame(width: controlsWidth, height: 44)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("splitPlayerLeftFooter")
        }
        .frame(width: columnWidth)
    }

    @ViewBuilder
    private func volumeControl(rowHeight: CGFloat,
                               trackHeight: CGFloat = NowPlayingSliderStyle.trackHeight) -> some View {
        if settings.showInAppVolumeControl {
            #if os(iOS) && !targetEnvironment(simulator)
            if settings.preferSystemVolumeHUD {
                InAppVolumeControlBar(
                    player: player,
                    trackHeight: trackHeight,
                    buttonSize: min(30, max(24, rowHeight - 2)),
                    badgeText: "应用内增益"
                )
                .frame(height: rowHeight)
            } else {
                HStack(spacing: Theme.Spacing.control) {
                    IOSSystemVolumeSlider(trackHeight: trackHeight, showsLevelIcon: true, showsStepButtons: true, showsPercentage: true)
                        .frame(height: rowHeight)
                }
                .foregroundStyle(.white.opacity(0.8))
                .frame(height: rowHeight)
            }
            #else
            InAppVolumeControlBar(
                player: player,
                trackHeight: trackHeight,
                buttonSize: min(28, max(22, rowHeight - 4))
            )
            .frame(height: rowHeight)
            #endif
        } else {
            EmptyView()
        }
    }

    private func desktopRegularLayout(size: CGSize) -> some View {
        iPadRegularLayout(size: size)
    }

    private func compactLayout(size: CGSize) -> some View {
        let width = max(0, min(size.width - 64, 420))
        let artworkDim = max(0, min(width, size.height - 420))
        let metrics = ControlMetrics(width: width)
        let showsContentPanel = isInlineMVEnabled || showLyricsOnMobile || playlistTrack != nil || iPadPanel != .lyrics
        return VStack(spacing: Theme.Spacing.small) {
            if showsContentPanel {
                singleColumnTrackHeader(width: width)
                playbackContentPanel
                    .environment(\.nowPlayingFlushPanelEdges, true)
                    .frame(maxHeight: .infinity)
            } else {
                artworkView(size: artworkDim)
                    .frame(maxHeight: .infinity)
            }
            if !showsContentPanel {
                NowPlayingTrackInfoRow(onOpenDestination: openTrackDestination,
                                       largeMetadata: true, usesPortraitHeaderSizing: true,
                                       movesMoreToDeviceRow: true, showsMoreBesideFavorite: true,
                                       onAddToPlaylist: togglePlaylistPanel)
            }
            NowPlayingScrubber(showsRemainingTime: true, rowHeight: metrics.progressHeight,
                               trackHeight: metrics.trackHeight)
                .frame(width: width)
            PlayerTransportControls(width: width)
            volumeControl(rowHeight: metrics.volumeHeight, trackHeight: metrics.trackHeight)
            HStack {
                CurrentPlaybackDeviceButton(showsName: false)
                Spacer()
                playbackPanelButtons(singleColumn: true)
            }
        }
        .frame(width: width)
        .padding(.top, 34)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Views

    private func artworkView(size: CGFloat, cornerRadius: CGFloat? = nil,
                             swipesTracks: Bool = false) -> some View {
        Group {
            #if os(iOS)
            if swipesTracks, player.currentTrack != nil {
                swipeableArtwork(size: size, cornerRadius: cornerRadius)
            } else {
                tappableArtwork(size: size, cornerRadius: cornerRadius)
            }
            #else
            tappableArtwork(size: size, cornerRadius: cornerRadius)
            #endif
        }
    }

    #if os(iOS)
    /// Landscape artwork: swipe left/right to skip, tap to open the album.
    private func swipeableArtwork(size: CGFloat, cornerRadius: CGFloat?) -> some View {
        let album = player.currentTrack?.album
        let opensAlbum = album.map { $0.id != 0 && !$0.name.isEmpty } ?? false
        let canGoPrevious = PlaybackAdvancePlan.previousIndex(
            queueCount: player.activeQueue.count, currentIndex: player.currentIndex,
            isFM: player.isFMMode, repeatMode: player.repeatMode) != nil
        return NowPlayingArtworkSwipe(
            cardWidth: size,
            canGoPrevious: canGoPrevious,
            onOpen: opensAlbum ? { if let id = album?.id { openTrackDestination(.album(id)) } } : nil,
            onPrevious: { player.previous() },
            onNext: { player.next() }
        ) {
            artworkSurface(size: size, cornerRadius: cornerRadius)
        }
        .accessibilityLabel(opensAlbum ? "打开专辑：\(album?.name ?? "")" : "专辑封面")
        .accessibilityHint("左右滑动切换上一首或下一首")
    }
    #endif

    @ViewBuilder
    private func tappableArtwork(size: CGFloat, cornerRadius: CGFloat?) -> some View {
        Group {
            if let album = player.currentTrack?.album, album.id != 0, !album.name.isEmpty {
                Button {
                    openTrackDestination(.album(album.id))
                } label: {
                    artworkSurface(size: size, cornerRadius: cornerRadius)
                }
                .buttonStyle(.plain)
                .noFocusRing()
                .accessibilityLabel("打开专辑：\(album.name)")
            } else {
                artworkSurface(size: size, cornerRadius: cornerRadius)
            }
        }
    }

    private func artworkSurface(size: CGFloat, cornerRadius: CGFloat? = nil) -> some View {
        ZStack {
            Rectangle()
                .fill(.white.opacity(0.06))
                .overlay(
                    Image(systemName: "music.note")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.3))
                )
            if let shownImage = displayedArtworkImage ?? artworkImage {
                Image(platformImage: shownImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .modifier(MotionCoverBreathingModifier(active: showsBreathingFallbackMotion))
                    .transition(.opacity)
            }
            if let ripple = activeRippleTransition {
                RippleCoverTransitionView(transition: ripple)
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
            }
            #if os(macOS)
            if motionCoverEnabled, let cover = motionCover.cover {
                MacLoopingCoverVideo(
                    url: cover.url,
                    playing: player.isPlaying && player.showNowPlaying && !settings.lowPowerMode && windowVisibility.isVisible,
                    onReady: { motionCover.markReady(cover) }
                )
                .frame(width: size, height: size)
                .opacity(motionCover.isReady(for: player.currentTrack) ? 1 : 0)
                .animation(.easeInOut(duration: 0.45), value: motionCover.isReady(for: player.currentTrack))
                .id(cover.url)
            }
            #else
            if motionCoverEnabled, let cover = motionCover.cover {
                LoopingVideo(
                    url: cover.url,
                    playing: player.isPlaying && player.showNowPlaying && !settings.lowPowerMode && scenePhase == .active,
                    onReady: { motionCover.markReady(cover) }
                )
                .frame(width: size, height: size)
                .opacity(motionCover.isReady(for: player.currentTrack) ? 1 : 0)
                .animation(.easeInOut(duration: 0.45), value: motionCover.isReady(for: player.currentTrack))
                .id(cover.url)
            }
            #endif
        }
        .modifier(PlayerArtworkFrame(size: size, style: .detail, cornerRadius: cornerRadius))
        .shadow(color: .black.opacity(0.45), radius: 36, y: 18)
        .animation(.easeIn(duration: 0.25), value: (displayedArtworkImage ?? artworkImage) != nil)
        .scaleEffect(player.isPlaying ? 1 : 0.90)
        .animation(AppAnimation.bouncy, value: player.isPlaying)
    }

    @ViewBuilder
    private var nowPlayingTopStatusPills: some View {
        HStack(spacing: 8) {
            if mvSessionShouldRun {
                MVLoadingStatusPill()
            }
            #if os(iOS)
            if showsPortraitVerticalMV && portraitShowsArtwork && !portraitControlsCollapsed {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            portraitMVFillScreen.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: portraitMVFillScreen ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(portraitMVFillScreen ? "铺满" : "原比例")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.54), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)

                    if let track = player.currentTrack {
                        Button {
                            openFullScreenMV(for: track, startImmersive: true)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 10, weight: .bold))
                                Text("横屏全屏")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.54), in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            settings.mvAsDynamicBackgroundEnabled = false
                            mvController.setInlineMV(false, track: player.currentTrack, player: player)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color.black.opacity(0.54), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("退出 MV")
                }
                .transition(.opacity)
            }
            #endif
            if autoMixStatus.isActive {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.accent)
                    Text("混音中 · \(autoMixStatus.incomingTitle)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: 160, alignment: .leading)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.56), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
    }

    private var aiStemsFloatingPill: some View {
        Button {
            activeActionSheet = .accompaniment
        } label: {
            HStack(spacing: 5) {
                Image(systemName: StemMixerPlayer.shared.isLoaded ? "waveform.circle.fill" : "music.mic")
                    .font(.system(size: 13, weight: .bold))
                Text(StemMixerPlayer.shared.isLoaded ? "双轨伴奏" : "AI 伴奏")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                (StemMixerPlayer.shared.isLoaded ? Theme.accent : Color.black.opacity(0.62)),
                in: Capsule()
            )
            .overlay(Capsule().stroke(.white.opacity(0.26), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.32), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .offset(
            x: aiStemsPillOffset.width + aiStemsPillDragDelta.width,
            y: aiStemsPillOffset.height + aiStemsPillDragDelta.height
        )
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in aiStemsPillDragDelta = value.translation }
                .onEnded { value in
                    aiStemsPillOffset.width += value.translation.width
                    aiStemsPillOffset.height += value.translation.height
                    aiStemsPillDragDelta = .zero
                }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 14)
    }

    // MARK: - Lyrics column

    @ViewBuilder
    private var lyricsColumn: some View {
        if let lyrics = player.lyrics, !lyrics.isEmpty {
            AppleMusicLyricsColumn(lyrics: lyrics)
                .id(player.currentTrack?.id)
        } else if player.lyrics?.isInstrumental == true {
            VStack(spacing: 10) {
                Image(systemName: "music.quarternote.3")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(.white.opacity(0.4))
                Text("纯音乐，请欣赏")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if player.lyrics != nil {
            Text("暂无歌词")
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: Theme.Spacing.control) {
                #if os(iOS)
                if player.lyricsLoadFailed {
                    Text("歌词加载失败")
                        .foregroundStyle(.white.opacity(0.6))
                    Button("重新加载") {
                        Task { await player.loadCurrentLyricsIfNeeded() }
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                } else {
                    ProgressView().controlSize(.small).tint(.white)
                }
                #else
                ProgressView().controlSize(.small).tint(.white)
                #endif
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }


}


/// The main lyric line. Renders karaoke-style per-character highlighting from
/// verbatim (`yrc`) timings, driven live by the player, when the line is active
/// and verbatim data exists; otherwise a plain line.
///
/// Whether the line carries furigana is `LyricText`'s decision; the wipe is
/// handed down as per-character opacity so it reads the same either way.
struct LyricMainText: View {
    let line: LyricLine
    let isActive: Bool
    let size: CGFloat
    let weight: Font.Weight
    let verbatim: Bool
    var alignment: NSTextAlignment = .left
    var inactiveOpacity: Double = 0.45

    var body: some View {
        let words = line.words ?? []
        let wordTimed = verbatim && !words.isEmpty
        let karaoke = isActive && wordTimed
        // The same static Core Text typesetting owns row geometry in both
        // modes: SwiftUI's Text may wrap elsewhere, so the line would rewrap
        // when it activates. The resting ink also keeps one color; brightening
        // it while it fades out would flash the unsung words.
        LyricText(
            line: line, size: size, weight: weight,
            color: .white.opacity(isActive && !wordTimed ? 1 : (verbatim ? min(inactiveOpacity, 0.25) : inactiveOpacity)),
            alignment: alignment,
            coreTextLayout: wordTimed
        )
        .opacity(karaoke ? 0 : 1)
        .overlay(alignment: alignment == .right ? .topTrailing : .topLeading) {
            if karaoke {
                ActiveKaraokeLyricText(line: line, words: words, size: size, weight: weight, alignment: alignment)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityRepresentation { Text(line.text.isEmpty ? "♪" : line.text) }
    }

    /// One opacity per character of `line.text`: sung characters are bright,
    /// the current one fades in, unsung stay dim.
    static func alphas(for line: LyricLine, words: [LyricWord], at time: TimeInterval) -> [Double] {
        let syllables = words.map {
            LyricSyllable(text: $0.text, startTime: $0.start, endTime: $0.end)
        }
        let timing = TimedLyricTextBuilder.attributes(from: syllables)
        let alphas = timing.map {
            let progress = LyricHighlightRevealProgress.progress(
                playbackTime: time, timing: $0, detectionMode: .character,
                durationThreshold: 0.95)
            return 0.28 + 0.72 * progress
        }
        let joined = words.map(\.text).joined()
        guard joined.count != line.text.count else { return alphas }
        let leading = joined.count - joined.drop(while: \.isWhitespace).count
        return Array(alphas.dropFirst(leading).prefix(line.text.count))
    }
}

private struct ActiveKaraokeLyricText: View {
    let line: LyricLine
    let words: [LyricWord]
    let size: CGFloat
    let weight: Font.Weight
    var alignment: NSTextAlignment = .left
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var cursor = PlayerService.shared.lyricsCursor
    @ObservedObject private var windowVisibility = MainWindowVisibility.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.nowPlayingLyricsPresented) private var lyricsPresented

    private var allowsAnimation: Bool {
        #if os(iOS)
        // KaraokeLineView suspends on didEnterBackground and resumes on
        // didBecomeActive itself. On iPadOS 16 the scenePhase environment
        // inside the equatable lyric row stays `.background` after returning,
        // which froze the active line's wipe.
        return true
        #else
        // A visible Mac window keeps singing when another app takes focus.
        return scenePhase != .background
        #endif
    }

    var body: some View {
        // Native display-link drawing on iOS too: SwiftUI never receives a
        // playback tick or re-lays out LazyVStack during a karaoke wipe.
        KaraokeLyricLine(
            line: line, words: words, size: size, weight: weight,
            alignment: alignment,
            revision: cursor.seekRevision,
            playing: lyricsPresented && player.isPlaying && windowVisibility.isVisible && allowsAnimation
        )
        .padding(-24) // Native drawing reserves room for dual-pass bloom and lifted ascenders.
    }
}

// MARK: - Track info row

private struct NowPlayingTrackInfoRow: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.playlistPanelSelected) private var playlistPanelSelected
    @State private var showAddToPlaylist = false
    let onOpenDestination: (Destination) -> Void
    var metadataOnly = false
    var actionsOnly = false
    var largeMetadata = false
    var usesPortraitHeaderSizing = false
    var movesMoreToDeviceRow = false
    var showsMoreBesideFavorite = false
    var metadataWidth: CGFloat? = nil
    /// Split player: metadata text follows the cover scale (Dynamic Type included).
    var metadataScale: CGFloat? = nil
    var onAddToPlaylist: (() -> Void)? = nil

    private var titleFont: Font {
        if let metadataScale { return .system(size: 17 * metadataScale, weight: .semibold) }
        return usesPortraitHeaderSizing ? .title3.weight(.semibold) : (largeMetadata ? Theme.Typography.cardTitle : Theme.Typography.trackTitle)
    }

    private var subtitleFont: Font {
        if let metadataScale { return .system(size: 15 * metadataScale) }
        return usesPortraitHeaderSizing ? .title3 : Theme.Typography.secondary
    }

    var body: some View {
        Group {
            if metadataOnly {
                metadata(alignment: .center, textAlignment: .center)
                    .padding(.horizontal, 48)
            } else if actionsOnly {
                if let track = player.currentTrack {
                    HStack {
                        favoriteButton(for: track)
                        Spacer()
                        NowPlayingTrackMoreMenu(track: track, onOpenDestination: onOpenDestination)
                    }
                }
            } else {
                HStack(spacing: Theme.Spacing.small) {
                    metadata(alignment: .leading, textAlignment: .leading)
                        .frame(width: metadataWidth, alignment: .leading)
                        .clipped()
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let track = player.currentTrack {
                        favoriteButton(for: track)
                        if !movesMoreToDeviceRow || showsMoreBesideFavorite {
                            NowPlayingTrackMoreMenu(track: track, onOpenDestination: onOpenDestination)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showAddToPlaylist) {
            if let track = player.currentTrack {
                AddToPlaylistSheet(track: track)
            }
        }
    }

    @ViewBuilder
    private func metadata(
        alignment: HorizontalAlignment,
        textAlignment: TextAlignment
    ) -> some View {
        let spacing = usesPortraitHeaderSizing ? 2 : Theme.Spacing.tight
        Group {
            if settings.titleMarqueeEnabled && !settings.lowPowerMode, let track = player.currentTrack {
                SyncedMarqueePair(
                    resetKey: "\(track.provider.rawValue):\(track.id):\(track.name)",
                    spacing: spacing,
                    alignment: alignment,
                    showsSecondary: true,
                    pauseDuration: 1.6,
                    speed: 32
                ) {
                    Text(track.name)
                        .font(titleFont)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                } secondary: {
                    NowPlayingTrackDestinationLinks(
                        track: track,
                        font: subtitleFont,
                        color: .white.opacity(0.62),
                        onOpenDestination: onOpenDestination
                    )
                }
            } else {
                VStack(alignment: alignment, spacing: spacing) {
                    HStack(spacing: 6) {
                        Text(player.currentTrack?.name ?? "")
                            .font(titleFont)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    if let track = player.currentTrack {
                        NowPlayingTrackDestinationLinks(
                            track: track,
                            font: subtitleFont,
                            color: .white.opacity(0.62),
                            onOpenDestination: onOpenDestination
                        )
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            if let track = player.currentTrack {
                Button {
                    copyTextToPasteboard(track.name)
                    ToastCenter.shared.show("已复制歌名：《\(track.name)》")
                } label: {
                    Label("复制歌名", systemImage: "doc.on.doc")
                }
                if !track.artistNames.isEmpty {
                    Button {
                        copyTextToPasteboard("\(track.name) - \(track.artistNames)")
                        ToastCenter.shared.show("已复制「\(track.name) - \(track.artistNames)」")
                    } label: {
                        Label("复制歌名与歌手", systemImage: "music.note")
                    }
                }
                if !track.album.name.isEmpty {
                    Button {
                        copyTextToPasteboard(track.album.name)
                        ToastCenter.shared.show("已复制专辑名：《\(track.album.name)》")
                    } label: {
                        Label("复制专辑名", systemImage: "square.stack")
                    }
                }
            }
        }
        .multilineTextAlignment(textAlignment)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("immersiveTrackMetadata")
    }

    /// 「收藏」 replaces the separate heart and add-to-playlist buttons; it
    /// opens every playlist of the user's, 「我喜欢」 included.
    private func favoriteButton(for track: Track) -> some View {
        PlayerFavoriteButton(
            track: track, size: 22, side: 44, tint: .white,
            isSelected: playlistPanelSelected || showAddToPlaylist,
            onOpen: { if let onAddToPlaylist { onAddToPlaylist() } else { showAddToPlaylist = true } }
        )
        .accessibilityIdentifier("iPadAddToPlaylistButton")
    }
}

@MainActor
@ViewBuilder
private func songTransitionMenuButtons(settings: SettingsManager) -> some View {
    let prefs = AutoMixPreferences.shared
    let isOff = !settings.gaplessPlaybackEnabled && !settings.automixEnabled
    let isGapless = settings.gaplessPlaybackEnabled && !settings.automixEnabled
    let isSmart = settings.automixEnabled && prefs.mode == .smart
    let isFixed = settings.automixEnabled && prefs.mode == .fixed

    Button {
        settings.gaplessPlaybackEnabled = false
        settings.automixEnabled = false
        ToastCenter.shared.show("歌曲过渡已关闭（普通切歌）")
    } label: {
        Label("关闭（普通切歌）", systemImage: isOff ? "checkmark" : "arrow.right")
    }

    Button {
        settings.automixEnabled = false
        settings.gaplessPlaybackEnabled = true
        ToastCenter.shared.show(settings.lowPowerMode ? "已设为无间隙播放（关闭省电模式后生效）" : "已开启无间隙播放（0ms）")
    } label: {
        Label("无间隙播放（0ms）", systemImage: isGapless ? "checkmark" : "waveform")
    }

    Button {
        settings.gaplessPlaybackEnabled = false
        prefs.mode = .smart
        settings.automixEnabled = true
        ToastCenter.shared.show(settings.lowPowerMode ? "已设为智能混音（关闭省电模式后生效）" : "已开启 AutoMix · 智能混音")
    } label: {
        Label("AutoMix · 智能混音", systemImage: isSmart ? "checkmark" : "sparkles")
    }

    Button {
        settings.gaplessPlaybackEnabled = false
        prefs.mode = .fixed
        settings.automixEnabled = true
        ToastCenter.shared.show(settings.lowPowerMode ? "已设为固定交叉淡化（关闭省电模式后生效）" : "已开启固定交叉淡化（\(Int(prefs.fixedDuration)) 秒）")
    } label: {
        Label("AutoMix · 固定交叉淡化（\(Int(prefs.fixedDuration)) 秒）", systemImage: isFixed ? "checkmark" : "slider.horizontal.3")
    }

    if settings.lowPowerMode {
        Divider()
        Text("轻量省电模式已开启，过渡将在关闭后生效")
    }
}

struct NowPlayingTrackMoreMenu: View {
    @EnvironmentObject private var player: PlayerService
    let track: Track
    var tint: Color = .white
    var accessibilityID = "immersiveMoreMenu"
    var showsLyricsAdjustment = true
    var showsPlaybackControls = false
    var showsPlaybackPanels = false
    var usesPortraitStyle = true
    var compactButtonSize: CGFloat? = nil
    var onAddToPlaylist: (() -> Void)? = nil
    var onOpenDestination: ((Destination) -> Void)? = nil
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var mode = AggregateMode.shared
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.nowPlayingToggleDrivingMode) private var toggleDrivingModeAction
    @State private var studioSheetTab: AudioStudioTab?
    @State private var showKaraokeStudio = false
    @State private var showSimilarSongs = false
    @State private var showSongRecognition = false
    @State private var showCustomSleepTimer = false
    @State private var showListeningStats = false
    @State private var showFoliaCast = false
    @State private var showMusicVideo = false

    #if os(macOS)
    @State private var showsMorePopover = false
    #else
    @Environment(\.nowPlayingMoreMenuPresentedChanged) private var onMoreMenuPresentedChanged
    @State private var showsMoreSheet = false
    @State private var pendingSheetAction: (() -> Void)?
    #endif

    var body: some View {
        menu
            .sheet(item: $studioSheetTab) { tab in
                AudioStudioSheet(initialTab: tab)
                    .environmentObject(player)
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showKaraokeStudio) {
                KaraokeStudioView(track: track)
                    .environmentObject(player)
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showSimilarSongs) {
                SimilarSongsSheet(seedTrack: track)
                    .environmentObject(player)
            }
            .sheet(isPresented: $showSongRecognition) {
                SongRecognitionSheet()
                    .environmentObject(player)
            }
            .sheet(isPresented: $showCustomSleepTimer) {
                CustomSleepTimerSheet(player: player)
            }
            .sheet(isPresented: $showListeningStats) {
                NavigationStack {
                    ListeningReportView(showsDoneButton: true)
                }
                #if os(macOS)
                .frame(minWidth: 680, minHeight: 620)
                #endif
            }
            .sheet(isPresented: $showFoliaCast) {
                FoliaCastSheet()
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    #endif
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $showMusicVideo) {
                MusicVideoPlayerSheet(track: track)
                    .environmentObject(player)
            }
            #endif
    }

    @ViewBuilder
    private var menu: some View {
        #if os(macOS)
        Button { showsMorePopover.toggle() } label: {
            moreButtonLabel
        }
        .buttonStyle(.pressable)
        .popover(isPresented: $showsMorePopover, arrowEdge: .bottom) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    if showsPlaybackPanels {
                        Button {
                            player.activePanel = player.activePanel == .lyrics ? nil : .lyrics
                            showsMorePopover = false
                        } label: { Label("歌词", systemImage: "quote.bubble") }
                        Button {
                            settings.showDesktopLyrics.toggle()
                            showsMorePopover = false
                        } label: { Label("桌面歌词", systemImage: CodaSymbols.desktopLyrics) }
                        Button {
                            player.activePanel = player.activePanel == .queue ? nil : .queue
                            showsMorePopover = false
                        } label: { Label("播放列表", systemImage: "list.bullet") }
                        .disabled(player.isFMMode)
                        Divider()
                    }
                    menuContents
                }
                .padding(12)
            }
            .frame(width: 292)
            .frame(maxHeight: 560)
            .fixedSize(horizontal: false, vertical: true)
            .buttonStyle(LyricsMoreMenuRowStyle())
            // Submenus reuse the row button style so they match the other rows.
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .labelStyle(.titleAndIcon)
        }
        .accessibilityLabel("更多操作")
        .accessibilityIdentifier(accessibilityID)
        #else
        Button {
            showsMoreSheet = true
        } label: {
            moreButtonLabel
        }
        .buttonStyle(.pressable)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .accessibilityLabel("更多操作")
        .accessibilityIdentifier(accessibilityID)
        .onChange(of: showsMoreSheet) { isOpen in
            onMoreMenuPresentedChanged?(isOpen)
        }
        .sheet(isPresented: $showsMoreSheet, onDismiss: {
            onMoreMenuPresentedChanged?(false)
            if let action = pendingSheetAction {
                pendingSheetAction = nil
                action()
            }
        }) {
            iosMoreSheetContent
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        #endif
    }

    #if os(iOS)
    private func dismissMoreSheetAndRun(_ action: @escaping () -> Void) {
        pendingSheetAction = action
        showsMoreSheet = false
    }

    private var iosMoreSheetContent: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(120))
                            .frame(width: 46, height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.name)
                                .font(.headline)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(track.artistNames.isEmpty ? track.album.name : track.artistNames)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .listRowBackground(Color.white.opacity(0.06))
                }

                if showsPlaybackControls {
                    Section("播放控制") {
                        playbackControls
                    }
                    .listRowBackground(Color.white.opacity(0.06))
                }

                Section("音源与歌词") {
                    Button {
                        dismissMoreSheetAndRun {
                            MeteredDownloadCenter.shared.playbackSourceRequest = DownloadSourceRequest(track: track)
                        }
                    } label: {
                        Label("音源优选", systemImage: "slider.horizontal.3")
                    }
                    .disabled(player.currentTrack?.id != track.id)

                    LyricsSourceMenu()

                    if showsLyricsAdjustment {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("歌词时间调节", systemImage: "clock.arrow.2.circlepath")
                                    .font(.subheadline)
                                Spacer()
                                if abs(player.lyricsTimeOffset) > 0.01 {
                                    Text(String(format: "%+.1fs", player.lyricsTimeOffset))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            HStack(spacing: 8) {
                                iosTimingStepButton("-0.2s", symbol: "arrow.left") {
                                    player.adjustLyricsTiming(by: -2)
                                }
                                iosTimingStepButton("还原", symbol: "arrow.counterclockwise") {
                                    player.setLyricsTiming(steps: 0)
                                }
                                iosTimingStepButton("+0.2s", symbol: "arrow.right") {
                                    player.adjustLyricsTiming(by: 2)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .disabled(player.lyrics?.isEmpty != false || player.currentTrack?.id != track.id)
                    }
                }
                .listRowBackground(Color.white.opacity(0.06))

                Section("专业功能与工具") {
                    Button {
                        dismissMoreSheetAndRun { showSimilarSongs = true }
                    } label: {
                        Label("查看相似音乐", systemImage: "sparkles")
                    }

                    if let toggleDrivingModeAction {
                        Button {
                            dismissMoreSheetAndRun { toggleDrivingModeAction() }
                        } label: {
                            Label("车载驾驶模式（居中音效与大按键）", systemImage: "car.fill")
                        }
                    }

                    Button {
                        dismissMoreSheetAndRun { studioSheetTab = .effects }
                    } label: {
                        Label("专业音效与均衡器", systemImage: "slider.vertical.3")
                    }

                    Button {
                        dismissMoreSheetAndRun { studioSheetTab = .tuning }
                    } label: {
                        Label("专业音乐调节（升降调 / 变速）", systemImage: "tuningfork")
                    }

                    Button {
                        dismissMoreSheetAndRun { studioSheetTab = .accompaniment }
                    } label: {
                        Label("伴奏与 AI 分轨", systemImage: "waveform.and.mic")
                    }

                    if settings.mvFeatureEnabled {
                        Button {
                            dismissMoreSheetAndRun { showMusicVideo = true }
                        } label: {
                            Label("播放高清 MV", systemImage: "film")
                        }
                    }

                    Button {
                        dismissMoreSheetAndRun { showKaraokeStudio = true }
                    } label: {
                        Label("进入 K 歌房", systemImage: "mic.fill")
                    }

                    Button {
                        dismissMoreSheetAndRun { showSongRecognition = true }
                    } label: {
                        Label("听歌识曲", systemImage: CodaSymbols.songRecognition)
                    }

                    Button {
                        dismissMoreSheetAndRun { showListeningStats = true }
                    } label: {
                        Label("听歌时长统计", systemImage: "chart.bar.fill")
                    }

                    SleepTimerMenu(player: player, onOpenCustom: {
                        dismissMoreSheetAndRun { showCustomSleepTimer = true }
                    })

                    Menu {
                        songTransitionMenuButtons(settings: settings)
                    } label: {
                        Label("歌曲过渡", systemImage: "arrow.triangle.merge")
                    }

                    Toggle(isOn: Binding(
                        get: { settings.foliaKineticLyricsEnabled },
                        set: { newValue in
                            settings.foliaKineticLyricsEnabled = newValue
                            ToastCenter.shared.show(newValue ? "已开启原版 Folia 19 套动态歌词舞台" : "已切回经典滚动歌词")
                        }
                    )) {
                        Label("Folia 动态歌词舞台（19 套特效）", systemImage: "sparkles.tv")
                    }
                    .tint(Theme.accent)

                    Button {
                        dismissMoreSheetAndRun { showFoliaCast = true }
                    } label: {
                        Label("投屏 Folia 动态歌词到大屏", systemImage: "tv.and.mediabox")
                    }

                    Toggle(isOn: Binding(
                        get: { settings.lowPowerMode },
                        set: { newValue in
                            settings.lowPowerMode = newValue
                            ToastCenter.shared.show(newValue ? "已开启轻量省电模式（已降耗电）" : "已关闭轻量省电模式")
                        }
                    )) {
                        Label("轻量省电模式", systemImage: settings.lowPowerMode ? "leaf.fill" : "leaf")
                    }
                    .tint(.green)
                }
                .listRowBackground(Color.white.opacity(0.06))

                if usesPortraitStyle {
                    Section("歌曲信息") {
                        if track.album.id != 0 {
                            let album = track.album
                            Button {
                                dismissMoreSheetAndRun { onOpenDestination?(.album(album.id)) }
                            } label: {
                                Label("前往专辑：" + album.name, systemImage: "music.note.list")
                            }
                        }
                        let validArtists = track.artists.filter { $0.id != 0 }
                        if validArtists.count == 1, let artist = validArtists.first {
                            Button {
                                dismissMoreSheetAndRun { onOpenDestination?(.artist(artist.id)) }
                            } label: {
                                Label("前往歌手：" + artist.name, systemImage: "music.mic")
                            }
                        } else if !validArtists.isEmpty {
                            Menu {
                                ForEach(validArtists) { artist in
                                    Button(artist.name) {
                                        dismissMoreSheetAndRun { onOpenDestination?(.artist(artist.id)) }
                                    }
                                }
                            } label: {
                                Label("前往歌手", systemImage: "music.mic")
                            }
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.06))
                }

                Section("分享与下载") {
                    if let url = track.musicShareURL {
                        ShareLink(item: url) {
                            Label("分享", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        let shareText = track.musicShareURL?.absoluteString ?? "\(track.name) - \(track.artistNames)"
                        dismissMoreSheetAndRun {
                            Platform.copyToPasteboard(string: shareText)
                            ToastCenter.shared.show(String(localized: "链接已复制"))
                        }
                    } label: {
                        Label("复制链接", systemImage: "link")
                    }

                    TrackDownloadActions(track: track, showsIcons: true, onBeforePresent: dismissMoreSheetAndRun)
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.10, green: 0.10, blue: 0.13).ignoresSafeArea())
            .foregroundStyle(.white)
            .tint(.white)
            .navigationTitle("更多操作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showsMoreSheet = false }
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private func iosTimingStepButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
    #endif

    private var moreButtonLabel: some View {
        let side = compactButtonSize ?? (usesPortraitStyle ? 40 : 44)
        return Image(systemName: "ellipsis")
            .font(compactButtonSize != nil
                  ? .system(size: 16.5, weight: .semibold)
                  : (usesPortraitStyle ? .title3.weight(.semibold) : .system(size: 22, weight: .medium)))
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .contentShape(Circle())
    }

    @ViewBuilder
    private var menuContents: some View {
        if usesPortraitStyle {
            portraitMenuContents
        } else {
            standardMenuContents
        }
    }

    @ViewBuilder
    private var portraitMenuContents: some View {
        if showsPlaybackControls {
            playbackControls
            Divider()
        }
        LyricsSourceMenu()
        if showsLyricsAdjustment {
            lyricsTimingControls
        }
        #if os(iOS)
        Divider()
        SleepTimerMenu(player: player, onOpenCustom: { showCustomSleepTimer = true })
        #else
        Divider()
        SleepTimerMenu(player: player, onOpenCustom: {
            showsMorePopover = false
            showCustomSleepTimer = true
        })
        #endif
        Divider()
        studioMenuItems
        Divider()
        if track.album.id != 0 {
            let album = track.album
            Button { onOpenDestination?(.album(album.id)) } label: {
                Label("前往专辑：" + album.name, systemImage: "music.note.list")
            }
        }
        Menu {
            ForEach(track.artists.filter { $0.id != 0 }) { artist in
                Button(artist.name) { onOpenDestination?(.artist(artist.id)) }
            }
        } label: { Label("前往歌手", systemImage: "music.mic") }
        Divider()
        if let url = track.musicShareURL {
            ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
        }
        TrackDownloadActions(track: track, showsIcons: true)
    }

    @ViewBuilder
    private var standardMenuContents: some View {
        if showsPlaybackControls {
            playbackControls
            Divider()
        }
        Button {
            let shareText = track.musicShareURL?.absoluteString ?? "\(track.name) - \(track.artistNames)"
            Platform.copyToPasteboard(string: shareText)
            ToastCenter.shared.show(String(localized: "链接已复制"))
            #if os(macOS)
            showsMorePopover = false
            #endif
        } label: {
            Label("复制链接", systemImage: "link")
        }

        #if os(iOS)
        Divider()
        SleepTimerMenu(player: player, onOpenCustom: { showCustomSleepTimer = true })
        #else
        Divider()
        SleepTimerMenu(player: player, onOpenCustom: {
            showsMorePopover = false
            showCustomSleepTimer = true
        })
        #endif
        Menu {
            songTransitionMenuButtons(settings: settings)
        } label: {
            Label("歌曲过渡", systemImage: "arrow.triangle.merge")
        }

        Divider()
        LyricsSourceMenu()
        if showsLyricsAdjustment {
            lyricsTimingControls
        }

        Divider()
        studioMenuItems

        Divider()
        TrackDownloadActions(track: track, showsIcons: true)
    }

    @ViewBuilder
    private var studioMenuItems: some View {
        if settings.mvFeatureEnabled {
            Button {
                #if os(macOS)
                showsMorePopover = false
                MusicVideoPresentationController.shared.open(for: track)
                #else
                showMusicVideo = true
                #endif
            } label: {
                Label("播放高清 MV", systemImage: "film")
            }
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            showSimilarSongs = true
        } label: {
            Label("查看相似音乐", systemImage: "sparkles")
        }
        if let toggleDrivingModeAction {
            Button {
                #if os(macOS)
                showsMorePopover = false
                #endif
                toggleDrivingModeAction()
            } label: {
                Label("车载驾驶模式（居中音效与大按键）", systemImage: "car.fill")
            }
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            studioSheetTab = .effects
        } label: {
            Label("专业音效与均衡器", systemImage: "slider.vertical.3")
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            studioSheetTab = .tuning
        } label: {
            Label("专业音乐调节（升降调 / 变速）", systemImage: "tuningfork")
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            studioSheetTab = .accompaniment
        } label: {
            Label("伴奏与 AI 分轨", systemImage: "waveform.and.mic")
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            showKaraokeStudio = true
        } label: {
            Label("进入 K 歌房", systemImage: "mic.fill")
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            showSongRecognition = true
        } label: {
            Label("听歌识曲", systemImage: CodaSymbols.songRecognition)
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            showListeningStats = true
        } label: {
            Label("听歌时长统计", systemImage: "chart.bar.fill")
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            settings.foliaKineticLyricsEnabled.toggle()
            ToastCenter.shared.show(settings.foliaKineticLyricsEnabled ? "已开启原版 Folia 19 套动态歌词舞台" : "已切回经典滚动歌词")
        } label: {
            Label(settings.foliaKineticLyricsEnabled ? "切回经典歌词布局" : "Folia 动态歌词舞台（19 套）",
                  systemImage: "sparkles.tv")
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            showFoliaCast = true
        } label: {
            Label("投屏 Folia 动态歌词到大屏", systemImage: "tv.and.mediabox")
        }
        Button {
            #if os(macOS)
            showsMorePopover = false
            #endif
            settings.lowPowerMode.toggle()
            ToastCenter.shared.show(settings.lowPowerMode ? "已开启轻量省电模式（已降耗电）" : "已关闭轻量省电模式")
        } label: {
            Label(settings.lowPowerMode ? "关闭轻量省电模式" : "开启轻量省电模式",
                  systemImage: settings.lowPowerMode ? "leaf.fill" : "leaf")
        }
    }

    @ViewBuilder
    private var playbackControls: some View {
        Menu {
            ForEach(PlaybackMode.allCases) { mode in
                Button {
                    player.setPlaybackMode(mode, triggeredByUser: true)
                } label: {
                    if player.playbackMode == mode {
                        Label("\(mode.displayName) ✓", systemImage: mode.symbolName)
                    } else {
                        Label(mode.displayName, systemImage: mode.symbolName)
                    }
                }
            }
        } label: {
            Label("播放模式（\(player.playbackMode.displayName)）", systemImage: player.playbackMode.symbolName)
        }
        Button {
            player.requestOpenPlaylistSwitcher()
        } label: {
            Label("快捷切换歌单", systemImage: "music.note.list")
        }
        #if os(iOS)
        Button {
            player.activePanel = player.activePanel == .queue ? nil : .queue
        } label: {
            Label("播放列表", systemImage: "list.bullet")
        }
        #endif
    }

    @ViewBuilder
    private var lyricsTimingControls: some View {
        #if os(iOS)
        if #available(iOS 16.4, *) {
            lyricsTimingButtons.menuActionDismissBehavior(.disabled)
        } else {
            lyricsTimingButtons
        }
        #else
        VStack(alignment: .leading, spacing: 10) {
            Text("歌词时间调节")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                timingButton("-0.2s", symbol: "arrow.left") {
                    player.adjustLyricsTiming(by: -2)
                }
                timingButton("还原", symbol: "arrow.counterclockwise") {
                    player.setLyricsTiming(steps: 0)
                }
                timingButton("+0.2s", symbol: "arrow.right") {
                    player.adjustLyricsTiming(by: 2)
                }
            }
        }
        .padding(.vertical, 4)
        .disabled(player.lyrics?.isEmpty != false || player.currentTrack?.id != track.id)
        #endif
    }

    #if os(macOS)
    private func timingButton(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .medium))
                    .frame(height: 25)
                Text(title)
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel(title)
    }
    #endif

    #if os(iOS)
    private var lyricsTimingButtons: some View {
        ControlGroup {
            Button {
                player.adjustLyricsTiming(by: -2)
            } label: {
                lyricsTimingLabel("-0.2s", image: "LyricsTimingEarlier")
            }
            .accessibilityLabel("歌词快了，延后零点二秒")

            Button {
                player.setLyricsTiming(steps: 0)
            } label: {
                lyricsTimingLabel("还原", image: "LyricsTimingReset")
            }
            .accessibilityLabel("还原歌词时间")

            Button {
                player.adjustLyricsTiming(by: 2)
            } label: {
                lyricsTimingLabel("+0.2s", image: "LyricsTimingLater")
            }
            .accessibilityLabel("歌词慢了，提前零点二秒")
        }
        .disabled(player.lyrics?.isEmpty != false || player.currentTrack?.id != track.id)
    }

    private func lyricsTimingLabel(_ title: String, image: String) -> some View {
        Label {
            Text(title)
                .font(.system(size: 12))
        } icon: {
            Image(image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundStyle(.white)
        }
    }
    #endif

}


#if os(macOS)
struct LyricsMoreMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .background(configuration.isPressed ? Color.primary.opacity(0.1) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
    }
}
#endif

// MARK: - Scrubber (white-on-dark variant)

/// What the scrubber's refresh task depends on; a change restarts it.
private struct ScrubberTick: Equatable {
    var interval: TimeInterval
    var running: Bool
}

struct NowPlayingScrubber: View {
    var showsRemainingTime = false
    var rowHeight: CGFloat = 44
    var trackHeight: CGFloat = NowPlayingSliderStyle.trackHeight
    var tint: Color = .white
    var showsQualityControl = true
    var alignsWithTrackSummary = false
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var clock = PlayerService.shared.clock
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared
    @ObservedObject private var windowVisibility = MainWindowVisibility.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var isDragging = false
    @State private var dragProgress: Double = 0
    @State private var dragDuration: TimeInterval = 0
    @State private var dragTrackID: Int?
    @State private var cancelledDuringGesture = false
    @State private var tick: UInt = 0
    /// The quality badge's drawn capsule in the row; `.null` when hidden.
    @State private var qualityBadgeFrame: CGRect = .null

    private var updatesContinuously: Bool {
        player.isPlaying && !player.isBuffering && !isDragging
            && (windowVisibility.isVisible || scenePhase == .active) && scenePhase != .background
    }

    var body: some View {
        // Read the engine clock without publishing per-frame playback updates
        // to the rest of the player; see `refreshInterval(width:)` for the rate.
        // No TimelineView: on macOS a running one, whatever its schedule, kept
        // the hosting view re-laying out the whole window on every display
        // frame for as long as music played. A sleeping task bumps `tick`, and
        // reading it here re-runs this body, which samples the live clock.
        let _ = tick
        GeometryReader { geo in
            let interval = refreshInterval(width: geo.size.width)
            let duration = isDragging ? dragDuration : player.duration
            let position = isDragging ? dragProgress : player.livePlaybackTime
            let elapsed = position.isFinite ? max(position, 0) : clock.progress
            let fraction = duration.isFinite && duration > 0 ? min(elapsed / duration, 1) : 0
            scrubber(fraction: fraction, elapsed: elapsed, size: geo.size)
                #if os(iOS)
                // iOS 16: a finger's ~30pt contact radius on the quality badge
                // reaches the seek bar right above it, so the touch lands on
                // the slider (which ignores touches starting outside it) and
                // the badge's Button never fires; a Pencil tap still works.
                // This row is not on the badge's hit path, so when the badge
                // takes the tap itself (Pencil, iOS 17+) this does not run.
                // Only a tap whose point is on the drawn badge counts.
                .contentShape(Rectangle())
                .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(NowPlayingQualityControl.rowSpace)).onEnded { value in
                    guard showsQualityControl, qualityBadgeFrame.contains(value.location) else { return }
                    NowPlayingQualityControl.open(player: player)
                })
                #endif
                .task(id: ScrubberTick(interval: interval, running: updatesContinuously)) {
                    guard updatesContinuously else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(interval))
                        guard !Task.isCancelled else { return }
                        self.tick &+= 1
                    }
                }
        }
        .frame(height: rowHeight)
        // Keep quality controls outside the seek gesture's subtree.
        .overlay(alignment: .bottom) {
            if showsQualityControl {
                NowPlayingQualityControl(visibleFrame: $qualityBadgeFrame)
                    .frame(width: NowPlayingQualityControl.slotSize.width,
                           height: NowPlayingQualityControl.slotSize.height)
            }
        }
        .coordinateSpace(name: NowPlayingQualityControl.rowSpace)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nowPlayingProgress")
        .onChange(of: player.currentTrack?.id) { _ in
            if isDragging {
                cancelledDuringGesture = true
                cancelScrubbing()
            }
        }
        .onDisappear { cancelScrubbing() }
    }

    private func scrubber(fraction: Double, elapsed: TimeInterval, size: CGSize) -> some View {
        let chorusRange = chorusLocator
            .segment(for: player.currentTrack?.id)?
            .fractionRange(duration: player.duration)
        return VStack(spacing: 5) {
            PlayerSlider(fraction: fraction, fillColor: tint,
                         trackColor: tint.opacity(NowPlayingSliderStyle.trackOpacity),
                         trackHeight: trackHeight, onChanged: { value in
                guard !cancelledDuringGesture else { return }
                if !isDragging {
                    guard player.duration.isFinite, player.duration > 0 else { return }
                    dragDuration = player.duration
                    dragTrackID = player.currentTrack?.id
                    isDragging = true
                    player.isScrubbing = true
                }
                guard dragTrackID == player.currentTrack?.id else {
                    cancelledDuringGesture = true
                    cancelScrubbing()
                    return
                }
                dragProgress = value * dragDuration
            }, onEnded: { value in
                if isDragging, dragTrackID == player.currentTrack?.id {
                    player.seek(to: value * dragDuration)
                }
                cancelScrubbing()
                cancelledDuringGesture = false
            }, onCancelled: {
                cancelScrubbing()
                cancelledDuringGesture = false
            })
            .trackpadScrollAdjust(isEnabled: SettingsManager.shared.macTrackpadScrollAdjustEnabled) { delta in
                guard player.duration.isFinite, player.duration > 0 else { return false }
                let base = isDragging ? dragProgress : player.livePlaybackTime
                let next = min(player.duration, max(0, base + Double(delta) * player.duration))
                player.seek(to: next)
                return true
            }
            .overlay {
                let chorusStyle = SettingsManager.shared.enhancedFeaturesEnabled ? SettingsManager.shared.chorusHighlightStyle : .hidden
                if let chorusRange, chorusStyle != .hidden {
                    GeometryReader { barGeo in
                        let w = max(1, barGeo.size.width)
                        let startX = w * chorusRange.lowerBound
                        let spanW = max(6, w * (chorusRange.upperBound - chorusRange.lowerBound))
                        let midY = barGeo.size.height * 0.5
                        let spanColor: Color = chorusStyle == .classicRed
                            ? Theme.accent.opacity(0.65)
                            : Color.white.opacity(0.36)
                        let dotStroke: Color = chorusStyle == .classicRed
                            ? Theme.accent
                            : Color.white.opacity(0.8)
                        ZStack(alignment: .topLeading) {
                            if chorusStyle != .startMarkerOnly {
                                Capsule()
                                    .fill(spanColor)
                                    .frame(width: spanW, height: max(3, trackHeight))
                                    .position(x: startX + spanW * 0.5, y: midY)
                            }

                            Circle()
                                .fill(Color.white)
                                .frame(width: max(6.5, trackHeight + 2), height: max(6.5, trackHeight + 2))
                                .overlay(Circle().stroke(dotStroke, lineWidth: 1.5))
                                .shadow(color: dotStroke.opacity(0.75), radius: 3)
                                .position(x: startX, y: midY)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(height: 24)
            // The dock title is centered 9.5pt above the summary's midpoint.
            .offset(y: alignsWithTrackSummary ? -(16 + 3) / 2 : 0)

            if !alignsWithTrackSummary {
                timeLabels(elapsed: elapsed)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay {
            if alignsWithTrackSummary {
                // Match the dock's 18pt title + 3pt gap above its 16pt artist line.
                timeLabels(elapsed: elapsed).offset(y: (18 + 3) / 2)
            }
        }
    }

    /// Steps the fill about half a point (a pixel on Retina) at a time: a
    /// four-minute song on a 400 pt bar moves under 2 pt a second, so a fixed
    /// 30 Hz spent most ticks re-rendering and re-laying out the window for no
    /// visible change. Never slower than the time labels need, never faster
    /// than 30 Hz.
    private func refreshInterval(width: CGFloat) -> TimeInterval {
        let duration = player.duration
        guard duration.isFinite, duration > 0, width > 0 else { return 1.0 / 30 }
        return min(max(duration / Double(width) * 0.5, 1.0 / 30), 0.25)
    }

    private func timeLabels(elapsed: TimeInterval) -> some View {
        HStack {
            Text(Formatters.duration(elapsed))
                .accessibilityIdentifier("nowPlayingElapsedTime")
            Spacer()
            if showsRemainingTime {
                Text("−" + Formatters.duration(max(0, player.duration - elapsed)))
                    .accessibilityIdentifier("nowPlayingRemainingTime")
            } else {
                Text(Formatters.duration(player.duration))
            }
        }
        .font(Theme.Typography.caption.monospacedDigit())
        .foregroundStyle(tint.opacity(0.55))
    }

    private func cancelScrubbing() {
        guard isDragging else { return }
        isDragging = false
        dragTrackID = nil
        dragDuration = 0
        player.isScrubbing = false
    }


}

/// One-tap Chorus / Climax jump button + live Chorus Preview countdown matching `NowPlayingView`'s native toolbar chrome.
/// On iOS, short-tapping jumps to the chorus and long-pressing opens the native dropdown menu list;
/// on macOS, clicking jumps to the chorus and right-clicking opens the same context menu.
private struct ChorusJumpButton: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared
    @ObservedObject private var settings = SettingsManager.shared

    var body: some View {
        let chorus = chorusLocator.segment(for: player.currentTrack?.id)
        let inChorus = chorus?.contains(player.livePlaybackTime) ?? false
        let previewActive = chorusLocator.isPreviewCountdownActive
        let previewOn = settings.chorusPreviewModeEnabled
        let enabled = player.currentTrack != nil && player.duration > 10

        let flameLabel = HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .font(.system(size: previewActive ? 13 : 16, weight: .semibold))
            if previewActive, let rem = chorusLocator.previewRemainingSeconds {
                Text("\(rem)s")
                    .font(.caption2.weight(.bold).monospacedDigit())
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle((inChorus || previewActive) ? .white : (previewOn ? Theme.accent : .white.opacity(enabled ? 0.82 : 0.35)))
        .padding(.horizontal, previewActive ? 8 : 0)
        .frame(minWidth: 34, minHeight: 34)
        .background(
            (inChorus || previewActive) ? Theme.accent.opacity(0.88) : (previewOn ? Theme.accent.opacity(0.22) : Color.clear),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

        Group {
            #if os(iOS)
            Menu {
                ChorusQuickMenuItems(player: player)
            } label: {
                flameLabel
            } primaryAction: {
                chorusLocator.jumpToChorus(in: player)
            }
            .menuOrder(.fixed)
            #else
            Button {
                chorusLocator.jumpToChorus(in: player)
            } label: {
                flameLabel
            }
            .buttonStyle(.pressable)
            .contextMenu {
                ChorusQuickMenuItems(player: player)
            }
            #endif
        }
        .disabled(!enabled)
        .help(
            previewActive
                ? "高潮速听连播中（点击重跳高潮，右键/长按可切完整版或调时长）"
                : (chorus.map { "一键直达高潮 \($0.formattedStart)（\($0.source.rawValue)，右键/长按开高潮连播）" } ?? "一键直达音乐高潮")
        )
        .accessibilityLabel(chorus.map { "一键直达高潮 \($0.formattedStart)，长按打开高潮速听菜单" } ?? "一键直达音乐高潮，长按打开高潮速听菜单")
    }
}

// MARK: - Mini lyrics (compact now-playing)


/// Shared by the iPad/iPhone detail controls and the desktop detail menu.
private struct LyricsSourceMenu: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var plugins = PluginManager.shared

    private var selectedSourceTitle: String {
        let mode = LyricsSource.saved(for: player.currentTrack?.id ?? 0)
        if mode == .automatic && player.lyricsSourceLoading { return "自动优选中…" }
        guard let source = player.resolvedLyricsSource else { return "" }
        let wordTimed = player.lyrics?.lines.contains { ($0.words?.count ?? 0) > 1 } == true
        let format = player.lyrics?.isInstrumental == true ? "纯音乐" : (wordTimed ? "逐字歌词" : "逐行歌词")
        return "当前：\(source.title) · \(format)"
    }

    private var sources: [LyricsSource] {
        _ = plugins.lyricProviders
        return LyricsSource.menuSources(including: [player.lyricsSource, player.resolvedLyricsSource].compactMap { $0 })
    }

    var body: some View {
        Menu {
            ForEach(sources) { source in
                Button {
                    Task { await player.selectLyricsSource(source) }
                } label: {
                    if source == player.lyricsSource {
                        Label(source.title, systemImage: "checkmark")
                    } else {
                        Text(source.title)
                    }
                }
                .disabled(player.lyricsSourcesWithoutLyrics.contains(source))
            }
            if !selectedSourceTitle.isEmpty {
                Divider()
                Text(selectedSourceTitle)
            }
        } label: {
            Label(player.lyricsSourceLoading ? "歌词来源（加载中…）" : "歌词来源", systemImage: "quote.bubble")
        }
        .disabled(player.currentTrack == nil)
        .accessibilityIdentifier("lyricsSourceMenu")
    }
}

#if os(iOS)
private struct PortraitControlsHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
#endif

enum NowPlayingContentPage: Equatable {
    case lyrics, queue, comments
    case playlist(Track)
    case mv(Track)
}

private struct PlaylistPanelSelectedKey: EnvironmentKey {
    static let defaultValue = false
}

private struct NowPlayingToggleDrivingModeKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

#if os(iOS)
private struct NowPlayingMoreMenuPresentedChangedKey: EnvironmentKey {
    static let defaultValue: ((Bool) -> Void)? = nil
}
#endif

private extension EnvironmentValues {
    var playlistPanelSelected: Bool {
        get { self[PlaylistPanelSelectedKey.self] }
        set { self[PlaylistPanelSelectedKey.self] = newValue }
    }

    var nowPlayingToggleDrivingMode: (() -> Void)? {
        get { self[NowPlayingToggleDrivingModeKey.self] }
        set { self[NowPlayingToggleDrivingModeKey.self] = newValue }
    }

    #if os(iOS)
    var nowPlayingMoreMenuPresentedChanged: ((Bool) -> Void)? {
        get { self[NowPlayingMoreMenuPresentedChangedKey.self] }
        set { self[NowPlayingMoreMenuPresentedChangedKey.self] = newValue }
    }
    #endif
}

#if os(macOS)
/// The player's top handle: click to close, or drag down to pull the player
/// away and release past the threshold to close it.
private struct DesktopPlayerHandle: View {
    let close: () -> Void
    @Environment(\.desktopNowPlayingDrag) private var drag
    @State private var isDragging = false
    @State private var isHovering = false

    var body: some View {
        Capsule().fill(.white.opacity(isDragging || isHovering ? 0.6 : 0.38))
            .frame(width: 44, height: NowPlayingSplitGeometry.handleHeight)
            .frame(width: 120, height: 24, alignment: .top)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: isDragging || isHovering)
            .onHover { isHovering = $0 }
            .gesture(
                // Global space: the surface moves under the pointer while dragging.
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { value in
                        let moved = abs(value.translation.height) > 3 || abs(value.translation.width) > 3
                        guard isDragging || moved else { return }
                        isDragging = true
                        drag?.changed(value.translation.height)
                    }
                    .onEnded { value in
                        guard isDragging else {
                            close()
                            return
                        }
                        isDragging = false
                        let shouldClose = drag?.ended(value.translation.height,
                                                      value.predictedEndTranslation.height) ?? false
                        if shouldClose { close() }
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("收起播放页")
            .accessibilityHint("向下拖动或点按以收起")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { close() }
    }
}
#endif
