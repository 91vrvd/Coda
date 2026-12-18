import SwiftUI

/// Pure hysteresis state machine deciding whether the Safari / Apple Music collapsible bottom bar
/// should collapse on downward scroll and expand on upward scroll / near top.
struct SafariBarScrollCollapsePolicy {
    static let topExpandThreshold: CGFloat = 12
    static let collapseMinOffset: CGFloat = 20
    static let collapseDistanceThreshold: CGFloat = 16
    static let expandDistanceThreshold: CGFloat = 12

    private(set) var isCollapsed: Bool = false
    private var lastOffset: CGFloat = 0
    private var directionAnchor: CGFloat = 0
    private var scrollingDown: Bool = false

    mutating func reset() {
        isCollapsed = false
        lastOffset = 0
        directionAnchor = 0
        scrollingDown = false
    }

    /// Updates state from vertical content offset relative to the top content inset (`>= 0` when scrolled down).
    /// When `maxScrollableOffset` is supplied, rubber-band bouncing past the bottom edge will not falsely re-expand the bar.
    @discardableResult
    mutating func update(relativeOffsetY: CGFloat, isUserInteracting: Bool, maxScrollableOffset: CGFloat? = nil) -> Bool {
        let rawClamped = max(0, relativeOffsetY)
        let clamped: CGFloat
        if let maxScrollableOffset, maxScrollableOffset > Self.topExpandThreshold {
            // Ignore bottom rubber-band bounce oscillations so the bar stays stably collapsed at the bottom.
            if rawClamped >= maxScrollableOffset - 2 && isCollapsed {
                lastOffset = min(rawClamped, maxScrollableOffset)
                directionAnchor = lastOffset
                return isCollapsed
            }
            clamped = min(rawClamped, maxScrollableOffset)
        } else {
            clamped = rawClamped
        }
        if clamped <= Self.topExpandThreshold {
            isCollapsed = false
            lastOffset = clamped
            directionAnchor = clamped
            scrollingDown = false
            return isCollapsed
        }
        guard isUserInteracting else {
            lastOffset = clamped
            directionAnchor = clamped
            return isCollapsed
        }
        let delta = clamped - lastOffset
        if abs(delta) < 0.5 { return isCollapsed }
        let nowDown = delta > 0
        if nowDown != scrollingDown {
            scrollingDown = nowDown
            directionAnchor = lastOffset
        }
        lastOffset = clamped
        let traveled = abs(clamped - directionAnchor)
        if nowDown && clamped >= Self.collapseMinOffset && traveled >= Self.collapseDistanceThreshold {
            isCollapsed = true
        } else if !nowDown && traveled >= Self.expandDistanceThreshold {
            isCollapsed = false
        }
        return isCollapsed
    }
}

#if os(iOS)
import UIKit

/// Shared scroll-collapse coordinator for the Safari compact bottom bar (all iOS versions)
/// and the iOS 16–18 fallback Apple Music collapsible bottom bar.
@MainActor
final class SafariBarScrollController: ObservableObject {
    static let shared = SafariBarScrollController()

    @Published private(set) var isCollapsed: Bool = false
    private var policy = SafariBarScrollCollapsePolicy()
    private var activeScrollID: ObjectIdentifier?

    private init() {}

    func handleScroll(scrollView: UIScrollView) {
        let settings = SettingsManager.shared
        let supportsCollapse = settings.iosBottomBarStyle == .safariCompact
            || settings.iosBottomBarStyle == .appleMusicCollapsible
        guard settings.enhancedFeaturesEnabled,
              supportsCollapse,
              settings.safariBarScrollCollapseEnabled else {
            if isCollapsed { expand() }
            return
        }
        // Only track scrollable vertical pages (ignore tiny non-scrolling containers or horizontal shelves).
        guard scrollView.contentSize.height > scrollView.bounds.height + 60 else { return }
        let id = ObjectIdentifier(scrollView)
        let relativeY = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        if activeScrollID != id {
            activeScrollID = id
            policy.reset()
            if relativeY <= SafariBarScrollCollapsePolicy.topExpandThreshold && isCollapsed {
                isCollapsed = false
            }
            return
        }
        let interacting = scrollView.isDragging || scrollView.isDecelerating
        let maxScroll = max(0, scrollView.contentSize.height - scrollView.bounds.height
            + scrollView.adjustedContentInset.top + scrollView.adjustedContentInset.bottom)
        let next = policy.update(relativeOffsetY: relativeY, isUserInteracting: interacting, maxScrollableOffset: maxScroll)
        if next != isCollapsed {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.84, blendDuration: 0.12)) {
                isCollapsed = next
            }
        }
    }

    func expand() {
        policy.reset()
        if isCollapsed {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                isCollapsed = false
            }
        }
    }
}

/// Safari-style ultra-compact Liquid Glass bottom bar for iPhone portrait:
/// - Left glass circle: 推荐 (Home)
/// - Center glass capsule: Now Playing mini capsule
///   - Tap: open full-screen Now Playing (or expand when scroll-collapsed)
///   - Swipe Left / Right: Next / Previous song
///   - Swipe Up: jump straight into 探索 (Explore / Search)
///   - Optional live synced lyrics subtitle when `appleMusicBarLiveLyricsEnabled` is on
/// - Right glass circle: 音乐库 (Library)
/// - Scroll down: smoothly shrinks into a sleek bottom mini-capsule just like iOS Safari;
///   scroll up or tap to expand back.
struct SafariCompactBottomBar: View {
    @Binding var selectedTab: IOSTab
    let onReselect: (IOSTab) -> Void
    let transitionNamespace: Namespace.ID

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var scrollController = SafariBarScrollController.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var dragOffset: CGSize = .zero
    @State private var activeSwipeHint: String?
    @State private var swipeUpHapticFired = false

    private var isCollapsed: Bool {
        settings.safariBarScrollCollapseEnabled
            && scrollController.isCollapsed
            && activeSwipeHint == nil
            && dragOffset == .zero
    }

    private let circleSize: CGFloat = 52
    private var capsuleHeight: CGFloat { isCollapsed ? 38 : 52 }

    var body: some View {
        GeometryReader { geo in
            let totalWidth = max(240, geo.size.width)
            let sideSpacing: CGFloat = 10
            let expandedCenterWidth = max(140, totalWidth - circleSize * 2 - sideSpacing * 2)
            let collapsedCenterWidth = min(max(196, totalWidth * 0.62), 238)
            let centerWidth: CGFloat = isCollapsed ? collapsedCenterWidth : expandedCenterWidth

            // Keep each glass pill/orb in its own independent coordinate frame (NO outer
            // `GlassEffectContainer` bridging `.scaleEffect`/`.offset` across collapsing orbs),
            // keeping iOS 26/27 Liquid Glass crisp and perfectly aligned.
            ZStack(alignment: .bottom) {
                if !isCollapsed {
                    HStack(spacing: sideSpacing) {
                        // Left circular glass button: 推荐 (Home)
                        Button {
                            dismissKeyboardIfNeeded()
                            triggerLightHaptic()
                            scrollController.expand()
                            if selectedTab == .home {
                                onReselect(.home)
                            } else {
                                selectedTab = .home
                            }
                        } label: {
                            Image(systemName: selectedTab == .home ? "house.fill" : "house")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(selectedTab == .home ? Color.accentColor : Color.secondary)
                                .frame(width: circleSize, height: circleSize)
                                .compatGlass(interactive: true, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("推荐")

                        Spacer(minLength: expandedCenterWidth)

                        // Right circular glass button: 音乐库 (Library)
                        Button {
                            dismissKeyboardIfNeeded()
                            triggerLightHaptic()
                            scrollController.expand()
                            if selectedTab == .library {
                                onReselect(.library)
                            } else {
                                selectedTab = .library
                            }
                        } label: {
                            Image(uiImage: LibraryStackIcon.tabBarImage)
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 22, height: 22)
                                .foregroundStyle(selectedTab == .library ? Color.accentColor : Color.secondary)
                                .frame(width: circleSize, height: circleSize)
                                .compatGlass(interactive: true, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("音乐库")
                    }
                    .frame(width: totalWidth, height: circleSize, alignment: .center)
                    .transition(.opacity.combined(with: .scale(scale: 0.86)))
                }

                // Center swipeable floating mini-player capsule — smoothly narrows, compresses & sinks toward home bar
                centerCapsule
                    .frame(width: centerWidth, height: capsuleHeight)
                    .offset(x: dragOffset.width, y: dragOffset.height + (isCollapsed ? 4 : 0))
                    .nowPlayingTransitionSource(in: transitionNamespace)
                    .gesture(capsuleSwipeGesture)
                    .zIndex(2)
            }
            .frame(width: totalWidth, height: circleSize, alignment: .bottom)
        }
        .frame(height: circleSize)
        .padding(.horizontal, 14)
        .overlay(alignment: .top) {
            if let hint = activeSwipeHint {
                Text(hint)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .compatGlass(interactive: false, in: Capsule())
                    .offset(y: -46 + min(0, dragOffset.height * 0.6))
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .zIndex(50)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("safariCompactBottomBar")
        .animation(.spring(response: 0.42, dampingFraction: 0.84, blendDuration: 0.12), value: isCollapsed)
        .animation(.interactiveSpring(response: 0.28, dampingFraction: 0.78), value: dragOffset)
        .animation(.easeOut(duration: 0.16), value: activeSwipeHint)
        .onChange(of: selectedTab) { _ in
            scrollController.expand()
        }
    }

    private var centerCapsule: some View {
        let marqueeOn = settings.titleMarqueeEnabled && player.isPlaying && !settings.lowPowerMode && !player.showNowPlaying && scenePhase == .active
        return HStack(spacing: isCollapsed ? 8 : 10) {
            // Cover thumbnail (or subtle Explore indicator when idle)
            ZStack {
                let thumbSize: CGFloat = isCollapsed ? 26 : 36
                if let track = player.currentTrack {
                    CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(120), animated: false)
                        .frame(width: thumbSize, height: thumbSize)
                        .clipShape(RoundedRectangle(cornerRadius: isCollapsed ? 7 : 9, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: isCollapsed ? 7 : 9, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay(
                            Image(systemName: selectedTab == .search ? "safari.fill" : "music.note")
                                .font(.system(size: isCollapsed ? 12 : 16, weight: .semibold))
                                .foregroundStyle(selectedTab == .search ? Color.accentColor : Color.secondary)
                        )
                }
            }

            VStack(alignment: .leading, spacing: isCollapsed ? 0 : 1.5) {
                if marqueeOn && activeMiniLyricLine == nil {
                    SyncedMarqueePair(
                        resetKey: "safari:\(player.currentTrack?.id ?? 0):\(player.currentTrack?.name ?? ""):\(subtitleText):\(isCollapsed)",
                        spacing: isCollapsed ? 0 : 1.5,
                        alignment: .leading,
                        showsSecondary: !isCollapsed,
                        pauseDuration: 1.6,
                        speed: 28
                    ) {
                        HStack(spacing: 4) {
                            if selectedTab == .search {
                                Image(systemName: "safari.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(player.currentTrack?.name ?? "未在播放")
                                .font(isCollapsed ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    } secondary: {
                        Text(subtitleText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    HStack(spacing: 4) {
                        if selectedTab == .search {
                            Image(systemName: "safari.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.accentColor)
                        }
                        Text(player.currentTrack?.name ?? "未在播放")
                            .font(isCollapsed ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    if !isCollapsed {
                        if let lyricLine = activeMiniLyricLine {
                            Text(lyricLine)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                                .transition(.opacity)
                        } else {
                            Text(subtitleText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                triggerLightHaptic()
                if player.hasCurrentTrack {
                    player.togglePlayPause()
                } else {
                    scrollController.expand()
                    selectedTab = .search
                }
            } label: {
                Image(systemName: player.hasCurrentTrack ? (player.isPlaying ? "pause.fill" : "play.fill") : "magnifyingglass")
                    .font(.system(size: isCollapsed ? 14 : 17, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: isCollapsed ? 28 : 36, height: isCollapsed ? 28 : 36)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
        }
        .padding(.leading, isCollapsed ? 7 : 8)
        .padding(.trailing, isCollapsed ? 8 : 10)
        .frame(height: capsuleHeight)
        .frame(maxWidth: .infinity)
        .compatGlass(interactive: true, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture {
            dismissKeyboardIfNeeded()
            if isCollapsed {
                triggerLightHaptic()
                scrollController.expand()
                return
            }
            if player.hasCurrentTrack {
                player.showNowPlaying = true
            } else {
                selectedTab = .search
            }
        }
    }

    private var activeMiniLyricLine: String? {
        guard settings.appleMusicBarLiveLyricsEnabled,
              player.hasCurrentTrack,
              let lines = player.lyrics?.lines,
              let idx = player.lyricsCursor.activeIndex,
              lines.indices.contains(idx) else {
            return nil
        }
        let text = lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private var subtitleText: String {
        if let track = player.currentTrack {
            if !track.artistNames.isEmpty {
                return track.artistNames
            }
            return track.album.name
        }
        return "上划进探索 · 左右滑切歌"
    }

    private var capsuleSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx) && dy < 0 {
                    dragOffset = CGSize(width: 0, height: max(-22, dy * 0.35))
                    if dy < -26 {
                        if !swipeUpHapticFired {
                            swipeUpHapticFired = true
                            triggerLightHaptic()
                        }
                        activeSwipeHint = "松手进入探索"
                    } else {
                        activeSwipeHint = "上划进入探索"
                    }
                } else if abs(dx) > abs(dy) {
                    dragOffset = CGSize(width: max(-26, min(26, dx * 0.32)), height: 0)
                    if dx < -24 {
                        activeSwipeHint = "下一首"
                    } else if dx > 24 {
                        activeSwipeHint = "上一首"
                    } else {
                        activeSwipeHint = nil
                    }
                }
            }
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                dragOffset = .zero
                activeSwipeHint = nil
                swipeUpHapticFired = false

                if dy < -32 && abs(dy) > abs(dx) {
                    triggerLightHaptic()
                    if selectedTab == .search {
                        onReselect(.search)
                    } else {
                        selectedTab = .search
                    }
                } else if abs(dx) > 36 && abs(dx) > abs(dy) {
                    guard player.hasCurrentTrack else { return }
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.impactOccurred()
                    if dx < 0 {
                        player.next()
                    } else {
                        player.previous()
                    }
                }
            }
    }

    private func dismissKeyboardIfNeeded() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func triggerLightHaptic() {
        let impact = UIImpactFeedbackGenerator(style: .light)
        impact.impactOccurred()
    }
}
#endif
