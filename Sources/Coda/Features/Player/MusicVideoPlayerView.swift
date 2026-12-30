import AVFoundation
import AVKit
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Native AirPlay / Screen Cast Route Picker Button

/// Native system AirPlay / Video Cast picker (`AVRoutePickerView`) usable inside both
/// Landscape Cinema MV and Fullscreen MV overlays.
struct MVAirPlayRouteButton: View {
    var body: some View {
        MVAirPlayRouteRepresentable()
            .frame(width: 30, height: 30)
            .background(Color.black.opacity(0.54), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.75))
            .accessibilityLabel("隔空投屏 / 音频输出")
            .help("隔空投屏到电视或切换输出设备")
    }
}

#if os(iOS)
private struct MVAirPlayRouteRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(Theme.accent)
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#else
private struct MVAirPlayRouteRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.white, for: .normal)
        picker.setRoutePickerButtonColor(.white, for: .normalHighlighted)
        picker.setRoutePickerButtonColor(NSColor(Theme.accent), for: .active)
        picker.setRoutePickerButtonColor(NSColor(Theme.accent), for: .activeHighlighted)
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}
#endif

// MARK: - Orientation / Window Fullscreen Helpers

#if os(iOS)
@MainActor
private enum MVScreenOrientation {
    static func request(_ mask: UIInterfaceOrientationMask) {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        if #available(iOS 16.0, *) {
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}
#elseif os(macOS)
@MainActor
private enum MVMacWindowFullscreen {
    static var isFullScreen: Bool {
        targetWindow?.styleMask.contains(.fullScreen) ?? false
    }

    static func toggle() {
        targetWindow?.toggleFullScreen(nil)
    }

    static func exitIfNeeded() {
        if let window = targetWindow, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }

    private static var targetWindow: NSWindow? {
        NSApp.keyWindow ?? AppDelegate.shared?.mainWindow ?? NSApp.windows.first(where: { $0.isVisible })
    }
}
#endif

// MARK: - Shared Candidate Picker Sheet

/// Reusable multi-platform MV picker sheet (shared by Embedded MV card, Long-press menu, and Fullscreen player).
struct MVCandidatePickerSheet: View {
    let track: Track
    let candidates: [MusicVideoMatchScorer.ScoredCandidate]
    let activeCandidateID: String?
    let onSelect: (MusicVideoMatchScorer.ScoredCandidate) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(candidates) { candidate in
                        let isSelected = candidate.id == activeCandidateID
                        Button {
                            dismiss()
                            onSelect(candidate)
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(url: candidate.hit.coverURL?.resizedImageURL(240), animated: false) {
                                    ZStack {
                                        Color.primary.opacity(0.10)
                                        Text("MV")
                                            .font(.caption.weight(.heavy))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 72, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(candidate.hit.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if candidate.hit.isOfficialDirect {
                                            Text("官方关联")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Theme.accent, in: Capsule())
                                        }
                                    }
                                    HStack(spacing: 6) {
                                        if !candidate.hit.providerRaw.isEmpty {
                                            Text(MusicVideoService.providerDisplayName(for: candidate.hit.providerRaw))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Theme.accent)
                                        }
                                        Text(candidate.hit.artist.isEmpty ? track.artistNames : candidate.hit.artist)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        if candidate.hit.duration > 10 {
                                            Text("· \(Formatters.duration(candidate.hit.duration))")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                }
                                Spacer(minLength: 4)
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("跨平台精准匹配结果（网易云 / QQ / 酷狗）")
                } footer: {
                    Text("已过滤歌名与歌手不符的结果，可自由切换不同平台或不同版本的官方 MV。")
                }
            }
            .navigationTitle("选择要播放的 MV")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(minWidth: 480, minHeight: 420)
        #endif
    }
}

// MARK: - Standalone / Fullscreen HD MV Player Sheet

/// Full-featured native HD Music Video player (iOS: AVPlayerViewController with Picture-in-Picture,
/// AirPlay, landscape fullscreen toggle; macOS: AVPlayerView with native window fullscreen toggle).
///
/// Layout uses a dedicated non-overlapping `VStack` header ABOVE the video player so our title,
/// switcher, quality menu, and fullscreen button NEVER collide with `AVPlayerViewController`'s
/// built-in PiP, AirPlay, or Mute controls.
struct MusicVideoPlayerSheet: View {
    let track: Track
    var startInFullScreen: Bool = false
    var onClose: (() -> Void)? = nil

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var mvController = NowPlayingMVController.shared
    @Environment(\.dismiss) private var dismiss

    @State private var candidates: [MusicVideoMatchScorer.ScoredCandidate] = []
    @State private var activeCandidateID: String?
    @State private var showCandidatePicker = false
    @State private var stream: MusicVideoStream?
    @State private var selectedVariant: MusicVideoVariant?
    @State private var avPlayer: AVPlayer?
    @State private var isLoading = true
    @State private var isBuffering = false
    @State private var errorMessage: String?
    @State private var shouldResumeAudioOnDismiss = false
    @State private var isImmersiveFullScreen = false
    @State private var showFullScreenHUD = true
    @State private var fullScreenHUDGeneration = 0
    @State private var enteredNativeMacFullScreen = false
    @State private var didCleanup = false
    @State private var wasOpenedForActiveTrack = false
    @State private var statusObservation: NSKeyValueObservation?
    @State private var timeControlObservation: NSKeyValueObservation?
    @State private var pendingInitialSeekSeconds: TimeInterval?
    @State private var failedCandidateIDs: Set<String> = []
    @State private var autoFailoverCount = 0

    private var isCurrentPlayingTrack: Bool {
        player.currentTrack?.id == track.id
    }

    var body: some View {
        GeometryReader { geo in
            let isCompactHeader = geo.size.width < 560
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    if !isImmersiveFullScreen {
                        nonOverlappingTopBar(isCompact: isCompactHeader)
                    }

                    ZStack {
                        if isLoading && avPlayer == nil {
                            loadingOverlayView(title: "正在多平台匹配高清 MV…", subtitle: "\(track.name) · \(track.artistNames)")
                        } else if let avPlayer {
                            NativeMVPlayerContainer(player: avPlayer) {
                                if isImmersiveFullScreen {
                                    revealOrToggleFullScreenHUD()
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            emptyErrorView
                        }

                        if (isLoading || isBuffering) && avPlayer != nil {
                            VStack {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .tint(.white)
                                        .scaleEffect(0.85)
                                    Text("MV 加载中…")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.black.opacity(0.68), in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // In immersive fullscreen, auto-hide the floating exit/cast bar after 2 seconds
                // and smoothly reveal it whenever the user taps the screen (or moves mouse on Mac).
                if isImmersiveFullScreen && showFullScreenHUD {
                    VStack {
                        HStack(spacing: 8) {
                            Button {
                                exitImmersiveFullScreen()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                                        .font(.system(size: 11.5, weight: .bold))
                                    Text("退出全屏")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.black.opacity(0.60), in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.24), lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)

                            MVAirPlayRouteButton()

                            if candidates.count > 1 {
                                Button {
                                    showCandidatePicker = true
                                } label: {
                                    Text("换源(\(candidates.count))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(Color.black.opacity(0.60), in: Capsule())
                                        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                closePlayer()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(Color.black.opacity(0.60), in: Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.24), lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("关闭 MV 播放器")
                        }
                        .padding(.top, 10)
                        Spacer()
                    }
                    .transition(.opacity)
                }
            }
            #if os(macOS)
            .onContinuousHover { phase in
                guard isImmersiveFullScreen else { return }
                if case .active = phase {
                    revealFullScreenHUD()
                }
            }
            #endif
        }
        .task(id: fullScreenHUDGeneration) {
            guard isImmersiveFullScreen, showFullScreenHUD else { return }
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled, isImmersiveFullScreen, !showCandidatePicker else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                showFullScreenHUD = false
            }
        }
        #if os(macOS)
        .onExitCommand {
            if isImmersiveFullScreen {
                exitImmersiveFullScreen()
            } else {
                closePlayer()
            }
        }
        #endif
        .sheet(isPresented: $showCandidatePicker) {
            MVCandidatePickerSheet(
                track: track,
                candidates: candidates,
                activeCandidateID: activeCandidateID
            ) { candidate in
                Task { await selectCandidate(candidate) }
            }
        }
        .task {
            wasOpenedForActiveTrack = isCurrentPlayingTrack
            shouldResumeAudioOnDismiss = player.isPlaying || mvController.isControllingPlayerAudio
            if isCurrentPlayingTrack && settings.mvSyncWithLyricsAndProgress {
                let liveTime = player.livePlaybackTime
                if liveTime > 0.5 {
                    pendingInitialSeekSeconds = liveTime
                }
            }
            mvController.setExternalFullscreenActive(true, player: player)
            if startInFullScreen {
                enterImmersiveFullScreen()
            }
            await loadMV(forceRefresh: false)
        }
        .onChange(of: player.currentTrack?.id) { newTrackID in
            // If user skipped to another song (via AirPods / Lock Screen / Shortcut), immediately mute & close
            // so the old MV never plays over the new song!
            if wasOpenedForActiveTrack, let newTrackID, newTrackID != track.id {
                shouldResumeAudioOnDismiss = false
                avPlayer?.isMuted = true
                avPlayer?.volume = 0
                avPlayer?.pause()
                closePlayer()
            }
        }
        .onDisappear {
            cleanupAndRestore()
        }
    }

    private func nonOverlappingTopBar(isCompact: Bool) -> some View {
        VStack(spacing: isCompact ? 8 : 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(stream?.title ?? track.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let providerRaw = stream?.providerRaw, !providerRaw.isEmpty {
                            Text("\(MusicVideoService.providerDisplayName(for: providerRaw)) MV")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.accent.opacity(0.88), in: Capsule())
                        }
                    }
                    Text(stream?.artist ?? track.artistNames)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if !isCompact {
                    topBarActionButtons
                }

                Button {
                    closePlayer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭 MV 播放器")
            }

            if isCompact {
                HStack(spacing: 8) {
                    topBarActionButtons
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(Color(white: 0.07))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 0.5)
        }
    }

    @ViewBuilder
    private var topBarActionButtons: some View {
        if candidates.count > 1 {
            Button {
                showCandidatePicker = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.stack.badge.play")
                        .font(.caption.weight(.semibold))
                    Text("切换 MV (\(candidates.count))")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)
        }

        if let stream, stream.variants.count > 1 {
            Menu {
                ForEach(stream.variants) { variant in
                    Button {
                        switchVariant(variant)
                    } label: {
                        HStack {
                            Text(variant.label)
                            if variant.id == selectedVariant?.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(selectedVariant?.label ?? settings.mvPreferredQuality.displayName)
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.16), in: Capsule())
            }
        }

        Button {
            enterImmersiveFullScreen()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .bold))
                Text("全屏")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.accent.opacity(0.88), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("全屏播放 MV")
    }

    private func loadingOverlayView(title: String, subtitle: String) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(.white)
                .scaleEffect(1.15)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.88))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .padding(24)
    }

    private var emptyErrorView: some View {
        VStack(spacing: 14) {
            Image(systemName: CodaSymbols.musicVideoUnavailable)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.white.opacity(0.55))
            Text(errorMessage ?? "未找到《\(track.name)》的可播放 MV")
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("已自动跨网易云、QQ 音乐、酷狗检索匹配。部分纯音乐或冷门曲目暂未发行官方 MV。")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button {
                Task { await loadMV(forceRefresh: true) }
            } label: {
                Label("重新匹配", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
        .padding(24)
    }

    private func revealFullScreenHUD() {
        if !showFullScreenHUD {
            withAnimation(.easeInOut(duration: 0.2)) {
                showFullScreenHUD = true
            }
        }
        fullScreenHUDGeneration &+= 1
    }

    private func revealOrToggleFullScreenHUD() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showFullScreenHUD.toggle()
        }
        if showFullScreenHUD {
            fullScreenHUDGeneration &+= 1
        }
    }

    private func enterImmersiveFullScreen() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isImmersiveFullScreen = true
            showFullScreenHUD = true
        }
        fullScreenHUDGeneration &+= 1
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            MVScreenOrientation.request(.landscapeRight)
        }
        #elseif os(macOS)
        if !MVMacWindowFullscreen.isFullScreen {
            enteredNativeMacFullScreen = true
            MVMacWindowFullscreen.toggle()
        }
        #endif
    }

    private func exitImmersiveFullScreen() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isImmersiveFullScreen = false
        }
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            MVScreenOrientation.request(.portrait)
        }
        #elseif os(macOS)
        if enteredNativeMacFullScreen {
            enteredNativeMacFullScreen = false
            MVMacWindowFullscreen.exitIfNeeded()
        }
        #endif
    }

    private func closePlayer() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    private func cleanupAndRestore() {
        guard !didCleanup else { return }
        didCleanup = true
        let watchedTime: TimeInterval? = {
            guard let t = avPlayer?.currentTime(), t.isValid && t.isNumeric else { return nil }
            let s = CMTimeGetSeconds(t)
            return s.isFinite && s > 0.5 ? s : nil
        }()
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        avPlayer?.isMuted = true
        avPlayer?.volume = 0
        avPlayer?.pause()
        avPlayer?.replaceCurrentItem(with: nil)
        avPlayer = nil

        #if os(iOS)
        if isImmersiveFullScreen && UIDevice.current.userInterfaceIdiom == .phone {
            MVScreenOrientation.request(.portrait)
        }
        #elseif os(macOS)
        if enteredNativeMacFullScreen {
            enteredNativeMacFullScreen = false
            MVMacWindowFullscreen.exitIfNeeded()
        }
        #endif

        if isCurrentPlayingTrack {
            if settings.mvSyncWithLyricsAndProgress, let watchedTime {
                player.seek(to: watchedTime)
            }
            if shouldResumeAudioOnDismiss, !player.isPlaying {
                player.togglePlayPause()
            }
        }
        mvController.setExternalFullscreenActive(false, player: player)
    }

    private func loadMV(forceRefresh: Bool) async {
        isLoading = true
        errorMessage = nil
        failedCandidateIDs = []
        autoFailoverCount = 0

        // Instant handoff when opening fullscreen from an already-resolved NowPlayingMVController!
        if !forceRefresh,
           mvController.activeTrackID == track.id,
           let existingStream = mvController.activeStream,
           let existingVariant = MusicVideoService.selectVariant(from: existingStream.variants, preferred: settings.mvPreferredQuality),
           let existingCandID = mvController.activeCandidateID {
            candidates = mvController.candidates
            playResolvedStream(existingStream, variant: existingVariant, candidateID: existingCandID)
            return
        }

        let matched = await MusicVideoService.shared.searchMatchingMVs(for: track, forceRefresh: forceRefresh)
        guard !Task.isCancelled else { return }
        candidates = matched
        guard !matched.isEmpty else {
            stream = nil
            selectedVariant = nil
            activeCandidateID = nil
            avPlayer = nil
            errorMessage = "暂无《\(track.name)》的官方 MV"
            isLoading = false
            return
        }
        for candidate in matched.prefix(4) {
            if Task.isCancelled { return }
            if let resolved = await MusicVideoService.shared.resolveStream(
                for: candidate,
                preferredQuality: settings.mvPreferredQuality,
                forceRefresh: forceRefresh
            ),
               let variant = MusicVideoService.selectVariant(from: resolved.variants, preferred: settings.mvPreferredQuality) {
                playResolvedStream(resolved, variant: variant, candidateID: candidate.id)
                return
            }
        }
        stream = nil
        selectedVariant = nil
        activeCandidateID = nil
        avPlayer = nil
        errorMessage = "暂无《\(track.name)》的可播放高清 MV"
        isLoading = false
    }

    private func selectCandidate(_ candidate: MusicVideoMatchScorer.ScoredCandidate) async {
        isLoading = true
        errorMessage = nil
        let keepTime = avPlayer?.currentTime().seconds
        if let keepTime, keepTime.isFinite, keepTime > 0.5 {
            pendingInitialSeekSeconds = keepTime
        }
        avPlayer?.pause()
        guard let resolved = await MusicVideoService.shared.resolveStream(
            for: candidate,
            preferredQuality: settings.mvPreferredQuality,
            forceRefresh: false
        ),
              let variant = MusicVideoService.selectVariant(from: resolved.variants, preferred: settings.mvPreferredQuality) else {
            isLoading = false
            ToastCenter.shared.show("该 MV 源暂时无法播放，请尝试其他版本")
            avPlayer?.play()
            return
        }
        playResolvedStream(resolved, variant: variant, candidateID: candidate.id)
    }

    private func playResolvedStream(_ resolved: MusicVideoStream, variant: MusicVideoVariant, candidateID: String) {
        activeCandidateID = candidateID
        stream = resolved
        selectedVariant = variant
        if player.isPlaying {
            player.togglePlayPause()
        }
        let item = makePlayerItem(for: variant)
        isBuffering = true

        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        let targetPlayer: AVPlayer
        if let existing = avPlayer {
            existing.replaceCurrentItem(with: item)
            targetPlayer = existing
        } else {
            let newPlayer = AVPlayer(playerItem: item)
            newPlayer.allowsExternalPlayback = true
            avPlayer = newPlayer
            targetPlayer = newPlayer
        }

        timeControlObservation = targetPlayer.observe(\.timeControlStatus, options: [.new, .initial]) { observed, _ in
            Task { @MainActor in
                isBuffering = observed.timeControlStatus == .waitingToPlayAtSpecifiedRate
            }
        }

        let initialSeek = pendingInitialSeekSeconds
        pendingInitialSeekSeconds = nil
        statusObservation = item.observe(\.status, options: [.new, .initial]) { observedItem, _ in
            Task { @MainActor in
                if observedItem.status == .readyToPlay {
                    if let initialSeek, initialSeek > 0.5 {
                        let itemDur = CMTimeGetSeconds(observedItem.duration)
                        let safeTarget = MusicVideoService.syncedTargetTime(
                            songTime: initialSeek,
                            songDuration: player.duration,
                            mvDuration: itemDur.isFinite && itemDur > 2 ? itemDur : resolved.duration
                        )
                        if safeTarget > 0.5 {
                            await targetPlayer.seek(
                                to: CMTime(seconds: safeTarget, preferredTimescale: 600),
                                toleranceBefore: .zero,
                                toleranceAfter: .zero
                            )
                        }
                    }
                    isBuffering = targetPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
                } else if observedItem.status == .failed {
                    isBuffering = false
                    failedCandidateIDs.insert(candidateID)
                    if autoFailoverCount < 2,
                       let nextCandidate = candidates.first(where: { !failedCandidateIDs.contains($0.id) }) {
                        autoFailoverCount += 1
                        Task { await selectCandidate(nextCandidate) }
                    } else {
                        targetPlayer.pause()
                        avPlayer = nil
                        errorMessage = "MV 视频流加载失败，请点击重新匹配或切换其他源"
                    }
                }
            }
        }

        targetPlayer.play()
        isLoading = false
    }

    private func switchVariant(_ variant: MusicVideoVariant) {
        guard variant.id != selectedVariant?.id else { return }
        let currentTime = avPlayer?.currentTime() ?? .zero
        let wasPlaying = (avPlayer?.rate ?? 0) > 0
        selectedVariant = variant
        isBuffering = true
        statusObservation?.invalidate()
        statusObservation = nil
        let item = makePlayerItem(for: variant)
        avPlayer?.replaceCurrentItem(with: item)
        if currentTime.isValid && currentTime.seconds > 0.5 {
            avPlayer?.seek(to: currentTime, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if wasPlaying {
            avPlayer?.play()
        }
        ToastCenter.shared.show("MV 清晰度已切换为 \(variant.label)")
    }

    private func makePlayerItem(for variant: MusicVideoVariant) -> AVPlayerItem {
        if variant.headers.isEmpty {
            return AVPlayerItem(url: variant.url)
        }
        let asset = AVURLAsset(url: variant.url, options: ["AVURLAssetHTTPHeaderFieldsKey": variant.headers])
        return AVPlayerItem(asset: asset)
    }
}

// MARK: - Isolated MV Loading / Buffering Pill

/// Tiny isolated observer for `MVLoadingStatus` so buffering flickers never re-render `NowPlayingView`.
struct MVLoadingStatusPill: View {
    @ObservedObject private var loading = NowPlayingMVController.shared.loadingStatus

    var body: some View {
        if loading.isLoading {
            HStack(spacing: 6) {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(0.75)
                Text(loading.isResolving ? "正在匹配 MV…" : "MV 加载中…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.62), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

// MARK: - Right-Column Embedded MV Stage (Landscape / iPad / macOS)

/// Embedded directly into the Right (Lyrics) Column of `NowPlayingView` in Landscape / iPad / macOS,
/// keeping the Left Column's Album Cover, Track Info, Scrubber, and Transport 100% cohesive & intact.
struct NowPlayingEmbeddedMVCard: View {
    let track: Track
    let onExpandFullScreen: () -> Void
    let onCloseEmbedded: () -> Void

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var mvController = NowPlayingMVController.shared
    @ObservedObject private var loading = NowPlayingMVController.shared.loadingStatus
    @ObservedObject private var settings = SettingsManager.shared
    @State private var showOverlayHUD = true
    @State private var hudGeneration = 0
    @State private var showCandidatePicker = false
    #if os(macOS)
    @State private var isHovering = false
    #endif

    private var hudVisible: Bool {
        #if os(macOS)
        return showOverlayHUD || isHovering || mvController.errorMessage != nil
        #else
        return showOverlayHUD || mvController.errorMessage != nil
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            let availW = max(120, geo.size.width)
            let availH = max(120, geo.size.height)
            // Harmonious 16:9 widescreen stage centered vertically in the right lyrics column
            // so it lines up naturally with the left album artwork & controls.
            let idealH = min(availH, availW * 9.0 / 16.0)
            let stageW = min(availW, idealH * 16.0 / 9.0)
            let stageH = max(140, idealH)

            VStack {
                Spacer(minLength: 0)
                ZStack {
                    Color.black.opacity(0.72)

                    if mvController.activeVariant != nil, let vp = mvController.activeVideoPlayer {
                        SyncedMVVideoSurface(player: vp, videoGravity: .resizeAspect)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                onExpandFullScreen()
                            }
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showOverlayHUD.toggle()
                                }
                                if showOverlayHUD {
                                    hudGeneration &+= 1
                                }
                            }
                    } else if let errorMessage = mvController.errorMessage, !loading.isLoading {
                        VStack(spacing: 12) {
                            Image(systemName: CodaSymbols.musicVideoUnavailable)
                                .font(.system(size: 30, weight: .light))
                                .foregroundStyle(.white.opacity(0.60))
                            Text(errorMessage)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.88))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                            HStack(spacing: 10) {
                                Button {
                                    mvController.reload(for: track, player: player)
                                } label: {
                                    Label("重新匹配", systemImage: "arrow.clockwise")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Theme.accent.opacity(0.88), in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    onCloseEmbedded()
                                } label: {
                                    Text("切回歌词")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.88))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.white.opacity(0.16), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }

                    MVLoadingStatusPill()

                    if hudVisible {
                        VStack {
                            HStack(spacing: 6) {
                                if let providerRaw = mvController.activeStream?.providerRaw, !providerRaw.isEmpty {
                                    Text("\(MusicVideoService.providerDisplayName(for: providerRaw)) MV")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(Color.white.opacity(0.18), in: Capsule())
                                }

                                Button {
                                    let nextMode: MVAudioSourceMode = settings.mvAudioSourceMode == .mvOriginalAudio
                                        ? .followTrackAudio : .mvOriginalAudio
                                    mvController.setAudioSourceMode(nextMode, player: player)
                                    hudGeneration &+= 1
                                } label: {
                                    HStack(spacing: 3.5) {
                                        Image(systemName: mvController.isControllingPlayerAudio ? "speaker.wave.2.fill" : "waveform")
                                            .font(.system(size: 9.5, weight: .bold))
                                        Text(mvController.isControllingPlayerAudio ? "MV 原声" : "跟随音乐")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        mvController.isControllingPlayerAudio
                                            ? Theme.accent.opacity(0.82) : Color.black.opacity(0.55),
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                                .help("点击在「跟随歌曲高音质音源」与「直接使用 MV 原声音轨」之间切换")

                                Spacer(minLength: 4)

                                if mvController.candidates.count > 1 {
                                    Button {
                                        showCandidatePicker = true
                                    } label: {
                                        Text("换源(\(mvController.candidates.count))")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.black.opacity(0.55), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }

                                if let stream = mvController.activeStream, stream.variants.count > 1 {
                                    Menu {
                                        ForEach(stream.variants) { variant in
                                            Button {
                                                mvController.selectVariant(variant, player: player)
                                            } label: {
                                                HStack {
                                                    Text(variant.label)
                                                    if variant.id == mvController.activeVariant?.id {
                                                        Image(systemName: "checkmark")
                                                    }
                                                }
                                            }
                                        }
                                    } label: {
                                        Text(mvController.activeVariant?.label ?? "1080P")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.black.opacity(0.55), in: Capsule())
                                    }
                                }

                                Button {
                                    onExpandFullScreen()
                                } label: {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 28, height: 28)
                                        .background(Color.black.opacity(0.58), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("全屏播放 MV")
                                .help("全屏播放 MV")

                                Button {
                                    onCloseEmbedded()
                                } label: {
                                    Image(systemName: "quote.bubble")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 28, height: 28)
                                        .background(Color.black.opacity(0.58), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("切回歌词")
                                .help("关闭 MV 切回歌词")
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 10)
                            .padding(.bottom, 16)
                            .background(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.66), Color.black.opacity(0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            Spacer()
                        }
                        .transition(.opacity)
                    }
                }
                .frame(width: stageW, height: stageH)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(.white.opacity(0.14), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.42), radius: 28, y: 14)
                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.18)) {
                isHovering = hovering
            }
        }
        #endif
        .task(id: hudGeneration) {
            guard showOverlayHUD, mvController.activeVariant != nil else { return }
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled, player.isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                showOverlayHUD = false
            }
        }
        .sheet(isPresented: $showCandidatePicker) {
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

// MARK: - Landscape Full-Bleed Cinema MV Stage (Scheme A — Fused into Now Playing)

/// Full-bleed widescreen Cinema MV experience directly fused into the Now Playing main screen
/// for iPhone Landscape, iPad Landscape, and macOS Desktop:
/// - No split boxes, no lyrics clutter — full-screen MV framed with subtle album-color theme glow.
/// - Floating Liquid Glass bottom playback dock (mini cover + title + draggable scrubber + transport
///   + AirPlay cast + MV/Lyrics switch) auto-hides after 2.5s while playing and reveals cleanly on tap/hover.
struct NowPlayingLandscapeCinemaMVView: View {
    let palette: ArtworkColors
    let artworkImage: PlatformImage?
    let onExpandFullScreen: () -> Void
    let onExitMV: () -> Void
    let onCloseNowPlaying: () -> Void
    let onOpenDestination: (Destination) -> Void

    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var mvController = NowPlayingMVController.shared
    @ObservedObject private var loading = NowPlayingMVController.shared.loadingStatus
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared

    @State private var hudVisible = true
    @State private var hudGeneration = 0
    @State private var showCandidatePicker = false
    /// Default `true`: true edge-to-edge full-screen cinema fill (`.resizeAspectFill`) with zero
    /// colored or black side bars. Users can toggle `原比例` on the top bar anytime.
    @State private var fillScreen = true

    private var track: Track? { player.currentTrack }

    var body: some View {
        GeometryReader { geo in
            let isCompactLandscape = geo.size.height < 480
            ZStack {
                // Pure pitch-black cinema canvas so there are NEVER red/colored side pillars
                // in either full-bleed fill or original 16:9 aspect ratio mode.
                Color.black
                    .ignoresSafeArea()

                if mvController.activeVariant != nil, let vp = mvController.activeVideoPlayer {
                    SyncedMVVideoSurface(
                        player: vp,
                        videoGravity: fillScreen ? .resizeAspectFill : .resizeAspect
                    )
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            onExpandFullScreen()
                        }
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                hudVisible.toggle()
                            }
                            if hudVisible { hudGeneration &+= 1 }
                        }
                } else if let errorMessage = mvController.errorMessage, !loading.isLoading {
                    VStack(spacing: 14) {
                        Image(systemName: CodaSymbols.musicVideoUnavailable)
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(.white.opacity(0.62))
                        Text(errorMessage)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        Text("已自动跨网易云、QQ 音乐、酷狗精准匹配。")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                        HStack(spacing: 12) {
                            if let track {
                                Button {
                                    mvController.reload(for: track, player: player)
                                } label: {
                                    Label("重新匹配", systemImage: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Theme.accent.opacity(0.9), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            Button {
                                onExitMV()
                            } label: {
                                Text("回到封面与歌词")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.white.opacity(0.18), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(24)
                }

                // Isolated loading pill ("正在匹配 MV…" / "MV 加载中…")
                MVLoadingStatusPill()

                // Auto-hiding top + bottom translucent cinema controls
                if hudVisible || !player.isPlaying || mvController.errorMessage != nil {
                    VStack(spacing: 0) {
                        cinemaTopBar(isCompact: isCompactLandscape)
                        Spacer(minLength: 0)
                        cinemaBottomDock(availableWidth: geo.size.width, isCompact: isCompactLandscape)
                    }
                    .transition(.opacity)
                }
            }
            #if os(macOS)
            .onContinuousHover { phase in
                if case .active = phase {
                    if !hudVisible {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            hudVisible = true
                        }
                    }
                    hudGeneration &+= 1
                }
            }
            #endif
        }
        .task(id: hudGeneration) {
            guard hudVisible, player.isPlaying, !player.isScrubbing, mvController.activeVariant != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, player.isPlaying, !player.isScrubbing, !showCandidatePicker else { return }
            withAnimation(.easeInOut(duration: 0.28)) {
                hudVisible = false
            }
        }
        .onChange(of: player.isPlaying) { playing in
            if playing { hudGeneration &+= 1 }
        }
        .onChange(of: player.isScrubbing) { scrubbing in
            if scrubbing {
                hudVisible = true
            } else {
                hudGeneration &+= 1
            }
        }
        .sheet(isPresented: $showCandidatePicker) {
            if let track {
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

    private func cinemaTopBar(isCompact: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                onCloseNowPlaying()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.52), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.20), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起播放页")

            if let providerRaw = mvController.activeStream?.providerRaw, !providerRaw.isEmpty {
                Text("\(MusicVideoService.providerDisplayName(for: providerRaw)) MV")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.52), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
            }

            Button {
                let nextMode: MVAudioSourceMode = settings.mvAudioSourceMode == .mvOriginalAudio
                    ? .followTrackAudio : .mvOriginalAudio
                mvController.setAudioSourceMode(nextMode, player: player)
                hudGeneration &+= 1
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: mvController.isControllingPlayerAudio ? "speaker.wave.2.fill" : "waveform")
                        .font(.system(size: 10, weight: .bold))
                    Text(mvController.isControllingPlayerAudio ? "MV 原声" : "跟随歌曲")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(
                    mvController.isControllingPlayerAudio ? Theme.accent.opacity(0.85) : Color.black.opacity(0.52),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 6)

            if mvController.candidates.count > 1 {
                Button {
                    showCandidatePicker = true
                } label: {
                    Text("换源(\(mvController.candidates.count))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(Color.black.opacity(0.52), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }

            if let stream = mvController.activeStream, stream.variants.count > 1 {
                Menu {
                    ForEach(stream.variants) { variant in
                        Button {
                            mvController.selectVariant(variant, player: player)
                        } label: {
                            HStack {
                                Text(variant.label)
                                if variant.id == mvController.activeVariant?.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(mvController.activeVariant?.label ?? "1080P")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(Color.black.opacity(0.52), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
                }
            }

            if !mvController.isControllingPlayerAudio, let track {
                let offset = mvController.currentTrackMVOffset
                let label = abs(offset) < 0.05 ? "微调" : String(format: "%@%.1fs", offset > 0 ? "+" : "", offset)
                Menu {
                    Button("画面快进 +2.0s") { mvController.adjustMVOffset(by: 2.0, for: track, player: player) }
                    Button("画面快进 +0.5s") { mvController.adjustMVOffset(by: 0.5, for: track, player: player) }
                    Button("还原默认对齐") { mvController.resetMVOffset(for: track, player: player) }
                    Button("画面延后 -0.5s") { mvController.adjustMVOffset(by: -0.5, for: track, player: player) }
                    Button("画面延后 -2.0s") { mvController.adjustMVOffset(by: -2.0, for: track, player: player) }
                } label: {
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(Color.black.opacity(0.52), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
                }
            }

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    fillScreen.toggle()
                }
                hudGeneration &+= 1
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: fillScreen ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(fillScreen ? "铺满" : "原比例")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(Color.black.opacity(0.52), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(fillScreen ? "切换为原比例 16:9 显示" : "切换为全屏铺满")
            .help("一键切换全屏铺满（无黑边）或原比例 16:9 显示")

            MVAirPlayRouteButton()

            Button {
                onExpandFullScreen()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.52), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.20), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("独立全屏播放 MV")
            .help("进入系统原生全屏 / 画中画")

            Button {
                onExitMV()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 11, weight: .semibold))
                    if !isCompact {
                        Text("切回歌词")
                            .font(.caption2.weight(.semibold))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompact ? 9 : 11)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.52), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.20), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("退出 MV 切回封面与歌词")
        }
        .padding(.horizontal, 18)
        .padding(.top, isCompact ? 10 : 18)
        .padding(.bottom, 18)
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.68), Color.black.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
        )
    }

    private func cinemaBottomDock(availableWidth: CGFloat, isCompact: Bool) -> some View {
        let dockWidth = min(max(320, availableWidth - 36), 860)
        return VStack(spacing: isCompact ? 4 : 6) {
            NowPlayingScrubber(
                showsRemainingTime: true,
                rowHeight: isCompact ? 30 : 34,
                trackHeight: 5.5,
                showsQualityControl: false
            )

            HStack(spacing: 12) {
                // Left: mini album cover + track title/artist + favorite
                HStack(spacing: 10) {
                    Button {
                        if let albumID = track?.album.id, albumID != 0 {
                            onOpenDestination(.album(albumID))
                        }
                    } label: {
                        Group {
                            if let artworkImage {
                                Image(platformImage: artworkImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } else {
                                Color.white.opacity(0.12)
                                    .overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.5)))
                            }
                        }
                        .frame(width: isCompact ? 34 : 40, height: isCompact ? 34 : 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(.white.opacity(0.22), lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(track?.name ?? "")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track?.artistNames ?? "")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: isCompact ? 150 : 220, alignment: .leading)

                    if let track {
                        let liked = account.isLiked(track.id)
                        Button {
                            Task { await account.toggleLike(trackID: track.id) }
                            hudGeneration &+= 1
                        } label: {
                            Image(systemName: liked ? "star.fill" : "star")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(liked ? Theme.accent : .white.opacity(0.72))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 8)

                // Center: Chorus + Prev / Play-Pause / Next
                HStack(spacing: isCompact ? 12 : 18) {
                    Button {
                        chorusLocator.jumpToChorus(in: player)
                        hudGeneration &+= 1
                    } label: {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .help("一键直达歌曲高潮")

                    Button {
                        player.previous()
                        hudGeneration &+= 1
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)

                    Button {
                        player.togglePlayPause()
                        hudGeneration &+= 1
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: isCompact ? 38 : 42, height: isCompact ? 38 : 42)
                            .background(.white, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        player.next()
                        hudGeneration &+= 1
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)

                // Right: lyrics return + borderless MV toggle
                HStack(spacing: 4) {
                    Button {
                        onExitMV()
                    } label: {
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 38, height: 38)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("切回歌词")

                    Button {
                        onExitMV()
                    } label: {
                        Text("MV")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(.white.opacity(0.18))
                                    .padding(2)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭 MV 切回普通播放界面")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, isCompact ? 8 : 11)
        .frame(width: dockWidth)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.56))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.20), lineWidth: 0.85)
        )
        .shadow(color: .black.opacity(0.42), radius: 22, y: 10)
        .padding(.bottom, isCompact ? 10 : 18)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0), Color.black.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }
}

// MARK: - Platform Native Video Player Container

#if os(iOS)
private struct NativeMVPlayerContainer: UIViewControllerRepresentable {
    let player: AVPlayer
    var onUserTap: (() -> Void)? = nil

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onUserTap: (() -> Void)?

        @objc func handleTap() {
            onUserTap?()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }

    func makeCoordinator() -> Coordinator {
        let c = Coordinator()
        c.onUserTap = onUserTap
        return c
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.updatesNowPlayingInfoCenter = false
        controller.videoGravity = .resizeAspect
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        controller.view.addGestureRecognizer(tap)
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        context.coordinator.onUserTap = onUserTap
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        uiViewController.player = nil
        NowPlayingManager.shared.reassertRemoteCommands()
        if PlayerService.shared.hasCurrentTrack {
            NowPlayingManager.shared.forceRefresh(player: PlayerService.shared)
        }
    }
}
#else
private struct NativeMVPlayerContainer: NSViewRepresentable {
    let player: AVPlayer
    var onUserTap: (() -> Void)? = nil

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = true
        view.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}
#endif

// MARK: - Unified Synchronized AVPlayerLayer Surface (Embedded & Background MV)

/// Lightweight synchronized `AVPlayerLayer` host bound directly to `NowPlayingMVController.activeVideoPlayer`.
#if os(iOS)
struct SyncedMVVideoSurface: UIViewRepresentable {
    let player: AVPlayer
    let videoGravity: AVLayerVideoGravity

    final class PlayerHostView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = videoGravity
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        if uiView.playerLayer.videoGravity != videoGravity {
            uiView.playerLayer.videoGravity = videoGravity
        }
    }

    static func dismantleUIView(_ uiView: PlayerHostView, coordinator: ()) {
        uiView.playerLayer.player = nil
    }
}
#else
struct SyncedMVVideoSurface: NSViewRepresentable {
    let player: AVPlayer
    let videoGravity: AVLayerVideoGravity

    final class PlayerHostView: NSView {
        let playerLayer = AVPlayerLayer()
        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer = CALayer()
            layer?.addSublayer(playerLayer)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        view.playerLayer.videoGravity = videoGravity
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ nsView: PlayerHostView, context: Context) {
        if nsView.playerLayer.player !== player {
            nsView.playerLayer.player = player
        }
        if nsView.playerLayer.videoGravity != videoGravity {
            nsView.playerLayer.videoGravity = videoGravity
        }
    }

    static func dismantleNSView(_ nsView: PlayerHostView, coordinator: ()) {
        nsView.playerLayer.player = nil
    }
}
#endif

// MARK: - Synchronized MV Dynamic Background Layer for Now Playing

/// Full-bleed vertical synchronized MV background layer backed by `NowPlayingMVController.activeVideoPlayer`
/// so lyrics, progress bar scrubbing, chorus jump, and pause/resume stay strictly in sync.
struct NowPlayingMVBackgroundLayer: View {
    let videoPlayer: AVPlayer
    var fillScreen: Bool = true
    var lighterScrim: Bool = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            SyncedMVVideoSurface(
                player: videoPlayer,
                videoGravity: fillScreen ? .resizeAspectFill : .resizeAspect
            )
            LinearGradient(
                colors: lighterScrim
                    ? [
                        Color.black.opacity(0.14),
                        Color.black.opacity(0.04),
                        Color.black.opacity(0.44),
                    ]
                    : [
                        Color.black.opacity(0.38),
                        Color.black.opacity(0.28),
                        Color.black.opacity(0.58),
                    ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Root-level host presenting `MusicVideoPlayerSheet` when triggered from track rows or browsing pages.
/// On macOS uses a full-window overlay (instead of a constrained sheet) so native macOS fullscreen works cleanly.
struct MusicVideoPresentationHost: ViewModifier {
    @ObservedObject private var controller = MusicVideoPresentationController.shared

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(item: $controller.presentedTrack) { track in
            MusicVideoPlayerSheet(track: track, startInFullScreen: controller.startInFullScreen)
                .environmentObject(PlayerService.shared)
        }
        #else
        ZStack {
            content
            if let track = controller.presentedTrack {
                MusicVideoPlayerSheet(
                    track: track,
                    startInFullScreen: controller.startInFullScreen,
                    onClose: { controller.close() }
                )
                .environmentObject(PlayerService.shared)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .zIndex(999)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: controller.presentedTrack?.id)
        #endif
    }
}
