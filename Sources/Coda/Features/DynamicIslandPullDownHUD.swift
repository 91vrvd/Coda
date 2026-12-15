import SwiftUI
#if os(iOS)
import UIKit

/// Presentation state for the top-center Dynamic Island long-press player HUD.
@MainActor
final class DynamicIslandHUDController: ObservableObject {
    static let shared = DynamicIslandHUDController()
    @Published var isPresented = false

    func open() {
        guard !isPresented else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            isPresented = true
        }
    }

    func close() {
        guard isPresented else { return }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            isPresented = false
        }
    }
}

/// Window-level top-center long-press recognizer anchored strictly to the
/// Dynamic Island / top notch band so pressing and holding the Dynamic Island
/// expands the floating player HUD without interfering with Notification Center,
/// Control Center, NavigationBar buttons, or normal scrolling/long-presses.
struct DynamicIslandPullDownHost: UIViewRepresentable {
    let isEnabled: Bool
    let onTrigger: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isEnabled: isEnabled, onTrigger: onTrigger)
    }

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onTrigger = onTrigger
        uiView.attachIfNeeded()
    }

    final class HostView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard let window, let coordinator else { return }
            coordinator.attach(to: window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var onTrigger: () -> Void
        private weak var attachedWindow: UIWindow?
        private var recognizer: UILongPressGestureRecognizer?

        init(isEnabled: Bool, onTrigger: @escaping () -> Void) {
            self.isEnabled = isEnabled
            self.onTrigger = onTrigger
        }

        func attach(to window: UIWindow) {
            if attachedWindow === window, recognizer != nil { return }
            if let old = recognizer, let oldWindow = attachedWindow {
                oldWindow.removeGestureRecognizer(old)
            }
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            press.numberOfTouchesRequired = 1
            press.minimumPressDuration = 0.32
            press.allowableMovement = 18
            press.cancelsTouchesInView = false
            press.delaysTouchesBegan = false
            press.delaysTouchesEnded = false
            press.delegate = self
            window.addGestureRecognizer(press)
            attachedWindow = window
            recognizer = press
        }

        private func isInsideDynamicIslandZone(_ point: CGPoint, in window: UIWindow) -> Bool {
            let islandBandMaxY = max(68.0, window.safeAreaInsets.top + 18.0)
            let centerHalfWidth = max(92.0, window.bounds.width * 0.28)
            return point.y <= islandBandMaxY
                && abs(point.x - window.bounds.midX) <= centerHalfWidth
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard isEnabled, gesture.state == .began, let window = attachedWindow else { return }
            let location = gesture.location(in: window)
            guard isInsideDynamicIslandZone(location, in: window),
                  !PlayerService.shared.showNowPlaying,
                  !DynamicIslandHUDController.shared.isPresented else { return }
            let feedback = UIImpactFeedbackGenerator(style: .medium)
            feedback.impactOccurred()
            onTrigger()
        }

        nonisolated func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            MainActor.assumeIsolated {
                guard isEnabled, let window = attachedWindow else { return false }
                let point = gestureRecognizer.location(in: window)
                return isInsideDynamicIslandZone(point, in: window)
                    && !PlayerService.shared.showNowPlaying
                    && !DynamicIslandHUDController.shared.isPresented
            }
        }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

/// Matte-black Dynamic Island expanded floating HUD showing cover art, title/artist,
/// live synchronized lyrics, interactive scrubbable progress bar, track switch controls,
/// horizontal swipe-to-skip, and upward swipe-to-collapse.
struct DynamicIslandPullDownOverlay: View {
    @ObservedObject private var hud = DynamicIslandHUDController.shared
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var settings = SettingsManager.shared

    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0
    @State private var cardDragOffset: CGSize = .zero
    @State private var swipeStatusBadge: String?

    var body: some View {
        ZStack(alignment: .top) {
            // Tap outside to dismiss cleanly.
            Color.black.opacity(0.30)
                .ignoresSafeArea()
                .onTapGesture { hud.close() }
                .transition(.opacity)

            VStack(spacing: 8) {
                islandCard
                    .offset(x: cardDragOffset.width, y: cardDragOffset.height)
                    .gesture(cardGesture)

                if let badge = swipeStatusBadge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.88), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .transition(.asymmetric(
                insertion: .scale(scale: 0.55, anchor: .top).combined(with: .opacity),
                removal: .scale(scale: 0.65, anchor: .top).combined(with: .opacity)
            ))
        }
        .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.80), value: cardDragOffset)
        .animation(.easeOut(duration: 0.16), value: swipeStatusBadge)
        .onChange(of: player.showNowPlaying) { showing in
            if showing { hud.close() }
        }
    }

    private var islandCard: some View {
        VStack(spacing: 12) {
            // Subtle top grabber aligned below the physical Dynamic Island.
            Capsule()
                .fill(.white.opacity(0.22))
                .frame(width: 36, height: 4)
                .padding(.top, 2)

            // 1. Track Header (tap to expand full Now Playing)
            HStack(spacing: 11) {
                Button {
                    hud.close()
                    if player.hasCurrentTrack {
                        player.showNowPlaying = true
                    }
                } label: {
                    HStack(spacing: 11) {
                        Group {
                            if let track = player.currentTrack {
                                CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(180), animated: false)
                            } else {
                                Color.white.opacity(0.10)
                                    .overlay(
                                        Image(systemName: "music.note")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.65))
                                    )
                            }
                        }
                        .frame(width: 46, height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(.white.opacity(0.14), lineWidth: 0.6)
                        )

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(player.currentTrack?.name ?? "未在播放")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(artistLine)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if player.isPlaying && !settings.lowPowerMode {
                    IslandMiniWaveform()
                        .frame(width: 22, height: 18)
                }

                Button {
                    hud.close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起灵动岛播控")
            }

            // 2. Live Synchronized Lyrics Strip
            lyricsBox

            // 3. Interactive Progress Scrubber
            progressScrubber

            // 4. Transport Controls Row
            HStack(spacing: 0) {
                Button {
                    triggerLightHaptic()
                    player.cycleRepeatMode()
                    ToastCenter.shared.show(repeatModeLabel(player.repeatMode))
                } label: {
                    Image(systemName: repeatModeIcon(player.repeatMode))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.65) : Theme.accent)
                        .frame(width: 42, height: 42)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(repeatModeLabel(player.repeatMode))

                Spacer(minLength: 4)

                Button {
                    triggerLightHaptic()
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!player.hasCurrentTrack)
                .opacity(player.hasCurrentTrack ? 1 : 0.4)
                .accessibilityLabel("上一首")

                Spacer(minLength: 4)

                Button {
                    triggerLightHaptic()
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.black)
                        .offset(x: player.isPlaying ? 0 : 1.5)
                        .frame(width: 50, height: 50)
                        .background(.white, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!player.hasCurrentTrack)
                .opacity(player.hasCurrentTrack ? 1 : 0.45)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

                Spacer(minLength: 4)

                Button {
                    triggerLightHaptic()
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!player.hasCurrentTrack)
                .opacity(player.hasCurrentTrack ? 1 : 0.4)
                .accessibilityLabel("下一首")

                Spacer(minLength: 4)

                Button {
                    triggerLightHaptic()
                    hud.close()
                    if player.hasCurrentTrack {
                        player.showNowPlaying = true
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 42, height: 42)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!player.hasCurrentTrack)
                .opacity(player.hasCurrentTrack ? 1 : 0.4)
                .accessibilityLabel("打开完整播放页")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: 420)
        .background(
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(Color.black.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .stroke(.white.opacity(0.16), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
    }

    private var artistLine: String {
        guard let track = player.currentTrack else { return "选择一首歌曲开始播放" }
        if !track.artistNames.isEmpty { return track.artistNames }
        return track.album.name.isEmpty ? "正在播放" : track.album.name
    }

    private var activeLyricPair: (current: String, next: String?) {
        guard let lines = player.lyrics?.lines, !lines.isEmpty else {
            return (player.hasCurrentTrack ? "暂无同步歌词 · 左右滑可切歌" : "长按灵动岛展开悬浮播控", nil)
        }
        let idx = player.lyricsCursor.activeIndex ?? 0
        guard lines.indices.contains(idx) else {
            return (lines.first?.text ?? "暂无同步歌词", lines.dropFirst().first?.text)
        }
        let current = lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        var nextText: String?
        if lines.indices.contains(idx + 1) {
            let candidate = lines[idx + 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty { nextText = candidate }
        }
        return (current.isEmpty ? "…" : current, nextText)
    }

    private var lyricsBox: some View {
        let pair = activeLyricPair
        return VStack(spacing: 3) {
            Text(pair.current)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            if let next = pair.next {
                Text(next)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.white.opacity(0.50))
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var progressScrubber: some View {
        let duration = max(player.duration, 0.1)
        let displayed = isScrubbing ? scrubTime : player.progress
        let clamped = min(max(displayed, 0), duration)
        let fraction = player.duration > 0 ? clamped / duration : 0

        return VStack(spacing: 5) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = max(6, width * CGFloat(fraction))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.18))
                        .frame(height: isScrubbing ? 7 : 5)
                    Capsule()
                        .fill(.white)
                        .frame(width: min(width, fillWidth), height: isScrubbing ? 7 : 5)
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard player.duration > 0 else { return }
                            isScrubbing = true
                            let ratio = min(max(value.location.x / width, 0), 1)
                            scrubTime = TimeInterval(ratio) * player.duration
                        }
                        .onEnded { value in
                            guard player.duration > 0 else { isScrubbing = false; return }
                            let ratio = min(max(value.location.x / width, 0), 1)
                            let target = TimeInterval(ratio) * player.duration
                            isScrubbing = false
                            player.seek(to: target)
                        }
                )
            }
            .frame(height: 22)

            HStack {
                Text(formatClock(clamped))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
                Text("-\(formatClock(max(0, player.duration - clamped)))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
    }

    private var cardGesture: some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .onChanged { value in
                guard !isScrubbing else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx) && dy < 0 {
                    cardDragOffset = CGSize(width: 0, height: max(-64, dy * 0.65))
                    swipeStatusBadge = dy < -32 ? "松手收起" : nil
                } else if abs(dx) > abs(dy) && player.hasCurrentTrack {
                    cardDragOffset = CGSize(width: max(-32, min(32, dx * 0.30)), height: 0)
                    if dx <= -36 {
                        swipeStatusBadge = "下一首"
                    } else if dx >= 36 {
                        swipeStatusBadge = "上一首"
                    } else {
                        swipeStatusBadge = nil
                    }
                }
            }
            .onEnded { value in
                guard !isScrubbing else {
                    cardDragOffset = .zero
                    swipeStatusBadge = nil
                    return
                }
                let dx = value.translation.width
                let dy = value.translation.height
                cardDragOffset = .zero
                swipeStatusBadge = nil

                if abs(dy) > abs(dx) && dy < -34 {
                    triggerLightHaptic()
                    hud.close()
                } else if abs(dx) > abs(dy) && player.hasCurrentTrack {
                    if dx <= -44 {
                        triggerMediumHaptic()
                        player.next()
                    } else if dx >= 44 {
                        triggerMediumHaptic()
                        player.previous()
                    }
                }
            }
    }

    private func repeatModeIcon(_ mode: RepeatMode) -> String {
        switch mode {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    private func repeatModeLabel(_ mode: RepeatMode) -> String {
        switch mode {
        case .off: return "顺序播放"
        case .all: return "列表循环"
        case .one: return "单曲循环"
        }
    }

    private func formatClock(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "0:00" }
        let total = Int(time)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func triggerLightHaptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func triggerMediumHaptic() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}

/// Lightweight 4-bar equalizer animation shown inside the Dynamic Island pill while playing.
private struct IslandMiniWaveform: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase = false

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            bar(height: phase ? 14 : 6, delay: 0.0)
            bar(height: phase ? 7 : 16, delay: 0.12)
            bar(height: phase ? 15 : 8, delay: 0.24)
            bar(height: phase ? 6 : 12, delay: 0.36)
        }
        .onAppear {
            if scenePhase == .active {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    phase = true
                }
            }
        }
        .onChange(of: scenePhase) { next in
            if next != .active {
                phase = false
            } else {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    phase = true
                }
            }
        }
    }

    private func bar(height: CGFloat, delay: Double) -> some View {
        Capsule()
            .fill(Theme.accent)
            .frame(width: 3, height: height)
            .animation(
                .easeInOut(duration: 0.50).repeatForever(autoreverses: true).delay(delay),
                value: phase
            )
    }
}
#endif
