import Combine
import SwiftUI

/// Focused bottom-bar settings slice so unrelated `SettingsManager` writes (EQ, Bluetooth,
/// custom sources, chorus preferences, etc.) never trigger bottom-bar SwiftUI re-diffs.
@MainActor
final class BottomBarPreferences: ObservableObject {
    static let shared = BottomBarPreferences()

    @Published private(set) var enhancedFeaturesEnabled: Bool
    @Published private(set) var safariBarScrollCollapseEnabled: Bool
    @Published private(set) var safariBarShowSearchButton: Bool
    @Published private(set) var appleMusicBarShowSearchTab: Bool
    @Published private(set) var appleMusicBarLiveLyricsEnabled: Bool
    @Published private(set) var liveLyricColorPreset: BottomBarLyricColorPreset
    @Published private(set) var liveLyricCustomHex: String
    @Published private(set) var titleMarqueeEnabled: Bool
    @Published private(set) var lowPowerMode: Bool

    private var cancellables: Set<AnyCancellable> = []

    func resolvedLiveLyricColor(fallbackPrimary: Color = .primary) -> Color {
        liveLyricColorPreset.resolvedColor(customHex: liveLyricCustomHex, fallbackPrimary: fallbackPrimary)
    }

    private init() {
        let s = SettingsManager.shared
        self.enhancedFeaturesEnabled = s.enhancedFeaturesEnabled
        self.safariBarScrollCollapseEnabled = s.safariBarScrollCollapseEnabled
        self.safariBarShowSearchButton = s.safariBarShowSearchButton
        self.appleMusicBarShowSearchTab = s.appleMusicBarShowSearchTab
        self.appleMusicBarLiveLyricsEnabled = s.appleMusicBarLiveLyricsEnabled
        self.liveLyricColorPreset = s.bottomBarLiveLyricColorPreset
        self.liveLyricCustomHex = s.bottomBarLiveLyricCustomHex
        self.titleMarqueeEnabled = s.titleMarqueeEnabled
        self.lowPowerMode = s.lowPowerMode

        s.$enhancedFeaturesEnabled.removeDuplicates().sink { [weak self] in self?.enhancedFeaturesEnabled = $0 }.store(in: &cancellables)
        s.$safariBarScrollCollapseEnabled.removeDuplicates().sink { [weak self] in self?.safariBarScrollCollapseEnabled = $0 }.store(in: &cancellables)
        s.$safariBarShowSearchButton.removeDuplicates().sink { [weak self] in self?.safariBarShowSearchButton = $0 }.store(in: &cancellables)
        s.$appleMusicBarShowSearchTab.removeDuplicates().sink { [weak self] in self?.appleMusicBarShowSearchTab = $0 }.store(in: &cancellables)
        s.$appleMusicBarLiveLyricsEnabled.removeDuplicates().sink { [weak self] in self?.appleMusicBarLiveLyricsEnabled = $0 }.store(in: &cancellables)
        s.$bottomBarLiveLyricColorPreset.removeDuplicates().sink { [weak self] in self?.liveLyricColorPreset = $0 }.store(in: &cancellables)
        s.$bottomBarLiveLyricCustomHex.removeDuplicates().sink { [weak self] in self?.liveLyricCustomHex = $0 }.store(in: &cancellables)
        s.$titleMarqueeEnabled.removeDuplicates().sink { [weak self] in self?.titleMarqueeEnabled = $0 }.store(in: &cancellables)
        s.$lowPowerMode.removeDuplicates().sink { [weak self] in self?.lowPowerMode = $0 }.store(in: &cancellables)
    }
}

/// Leaf view that isolates `LyricsCursor` observation strictly to the bottom-bar title/subtitle
/// labels so lyric line advances never re-diff surrounding glass capsules, buttons, or geometry.
struct BottomBarLiveTrackLabels: View {
    let title: String
    let fallbackSubtitle: String
    let showsSubtitleWhenNoLyric: Bool
    let liveLyricsEnabled: Bool
    let marqueeEnabled: Bool
    let marqueePrefix: String
    let trackID: Int
    let lyrics: ParsedLyrics?
    var spacing: CGFloat = 1.5
    var titleFont: Font = .subheadline.weight(.semibold)
    var subtitleFont: Font = .caption
    var titleColor: Color = .primary
    var fallbackSubtitleColor: Color = .secondary
    var lyricColor: Color = Theme.accent
    var showsSearchBadge: Bool = false

    @ObservedObject private var lyricsCursor = PlayerService.shared.lyricsCursor

    static func resolvedLiveLyric(enabled: Bool, lyrics: ParsedLyrics?, activeIndex: Int?) -> String? {
        guard enabled,
              let lines = lyrics?.lines,
              !lines.isEmpty,
              let idx = activeIndex,
              lines.indices.contains(idx) else {
            return nil
        }
        let text = lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    var body: some View {
        let liveLyric = Self.resolvedLiveLyric(
            enabled: liveLyricsEnabled,
            lyrics: lyrics,
            activeIndex: lyricsCursor.activeIndex
        )
        let showsSecondary = liveLyric != nil || showsSubtitleWhenNoLyric
        let subtitleText = liveLyric ?? fallbackSubtitle
        let subtitleColor = liveLyric != nil ? lyricColor : fallbackSubtitleColor
        let effectiveSubtitleFont = liveLyric != nil ? subtitleFont.weight(.medium) : subtitleFont

        Group {
            if marqueeEnabled {
                SyncedMarqueePair(
                    resetKey: "\(marqueePrefix):\(trackID):\(title):\(subtitleText):\(showsSecondary)",
                    spacing: spacing,
                    alignment: .leading,
                    showsSecondary: showsSecondary,
                    pauseDuration: liveLyric != nil ? 0.9 : 1.6,
                    speed: liveLyric != nil ? 34 : 28
                ) {
                    titleRow
                } secondary: {
                    Text(subtitleText)
                        .font(effectiveSubtitleFont)
                        .foregroundStyle(subtitleColor)
                        .lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: spacing) {
                    titleRow
                    if showsSecondary {
                        Text(subtitleText)
                            .font(effectiveSubtitleFont)
                            .foregroundStyle(subtitleColor)
                            .lineLimit(1)
                            .animation(.easeInOut(duration: 0.16), value: liveLyric)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleRow: some View {
        HStack(spacing: 4) {
            if showsSearchBadge {
                Image(systemName: "safari.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.accentColor)
            }
            Text(title)
                .font(titleFont)
                .foregroundStyle(titleColor)
                .lineLimit(1)
        }
    }
}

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

    mutating func syncAnchor(relativeOffsetY: CGFloat, collapsed: Bool) {
        let clamped = max(0, relativeOffsetY)
        isCollapsed = clamped <= Self.topExpandThreshold ? false : collapsed
        lastOffset = clamped
        directionAnchor = clamped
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

enum SafariCapsuleSwipeAction: Equatable {
    case openSearch
    case collapseBar
    case nextTrack
    case previousTrack
}

enum SafariCapsuleSwipePolicy {
    static func swipeUpHint(reachedThreshold: Bool) -> String {
        reachedThreshold ? "松手进入探索" : "上划进入探索"
    }

    static func resolveEndAction(
        dx: CGFloat,
        dy: CGFloat,
        predictedX: CGFloat,
        predictedY: CGFloat,
        scrollCollapseEnabled: Bool,
        swipeToSkipEnabled: Bool,
        hasCurrentTrack: Bool
    ) -> SafariCapsuleSwipeAction? {
        if abs(dy) >= abs(dx) && (predictedY < -60 || dy < -28) {
            return .openSearch
        } else if abs(dy) >= abs(dx) && (dy > 28 || predictedY > 60) && scrollCollapseEnabled {
            return .collapseBar
        } else if swipeToSkipEnabled && abs(dx) > abs(dy) && (abs(predictedX) > 72 || abs(dx) > 32) {
            guard hasCurrentTrack else { return nil }
            return dx < 0 ? .nextTrack : .previousTrack
        }
        return nil
    }
}

/// Pure geometric layout calculator for `SafariCompactBottomBar`.
/// Guarantees that the side buttons (`推荐`, optional `探索`, `音乐库`) and the
/// center capsule occupy strictly disjoint horizontal zones with zero overlap.
struct SafariCompactBarLayoutMetrics: Equatable {
    let totalWidth: CGFloat
    let compactButtons: Bool
    let showsSearch: Bool
    let isCollapsed: Bool
    let circleSize: CGFloat
    let sideSpacing: CGFloat
    let rightClusterWidth: CGFloat
    let expandedCenterWidth: CGFloat
    let collapsedCenterWidth: CGFloat
    let centerWidth: CGFloat
    let capsuleLeadingInset: CGFloat
    let capsuleTrailingInset: CGFloat

    init(availableWidth: CGFloat, showsSearch: Bool, isCollapsed: Bool) {
        let totalWidth = max(240, availableWidth)
        let compactButtons = totalWidth < 370
        let circleSize: CGFloat = compactButtons ? 44 : 46
        let sideSpacing: CGFloat = compactButtons ? 6 : 8
        // Optional right-inner Search circle button controlled by `safariBarShowSearchButton` (default OFF).
        let rightClusterWidth = showsSearch ? (circleSize * 2 + sideSpacing) : circleSize
        let expandedCenterWidth = max(84, totalWidth - circleSize - rightClusterWidth - sideSpacing * 2)
        let collapsedCenterWidth = min(max(196, totalWidth * 0.62), 238)
        let centerWidth = isCollapsed ? collapsedCenterWidth : expandedCenterWidth
        let capsuleLeadingInset: CGFloat = isCollapsed
            ? max(0, (totalWidth - collapsedCenterWidth) / 2)
            : circleSize + sideSpacing
        let capsuleTrailingInset: CGFloat = isCollapsed
            ? max(0, totalWidth - collapsedCenterWidth - capsuleLeadingInset)
            : rightClusterWidth + sideSpacing

        self.totalWidth = totalWidth
        self.compactButtons = compactButtons
        self.showsSearch = showsSearch
        self.isCollapsed = isCollapsed
        self.circleSize = circleSize
        self.sideSpacing = sideSpacing
        self.rightClusterWidth = rightClusterWidth
        self.expandedCenterWidth = expandedCenterWidth
        self.collapsedCenterWidth = collapsedCenterWidth
        self.centerWidth = centerWidth
        self.capsuleLeadingInset = capsuleLeadingInset
        self.capsuleTrailingInset = capsuleTrailingInset
    }

    var homeXRange: ClosedRange<CGFloat> { 0...circleSize }
    var capsuleXRange: ClosedRange<CGFloat> { capsuleLeadingInset...(capsuleLeadingInset + centerWidth) }
    var searchXRange: ClosedRange<CGFloat>? {
        guard showsSearch else { return nil }
        let start = totalWidth - rightClusterWidth
        return start...(start + circleSize)
    }
    var libraryXRange: ClosedRange<CGFloat> { (totalWidth - circleSize)...totalWidth }
}

#if os(iOS)
import UIKit

/// Focused playback state slice for `SafariCompactBottomBar` so progress ticks,
/// buffering flags, EQ changes, and queue updates never re-diff the glass capsules.
@MainActor
private final class SafariBarPlaybackState: ObservableObject {
    static let shared = SafariBarPlaybackState()

    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying: Bool
    @Published private(set) var showNowPlaying: Bool
    @Published private(set) var hasLyricsLines: Bool
    @Published private(set) var lyrics: ParsedLyrics?

    private var cancellables: Set<AnyCancellable> = []

    var hasCurrentTrack: Bool { currentTrack != nil }

    private init() {
        let p = PlayerService.shared
        currentTrack = p.currentTrack
        isPlaying = p.isPlaying
        showNowPlaying = p.showNowPlaying
        lyrics = p.lyrics
        hasLyricsLines = !(p.lyrics?.lines.isEmpty ?? true)

        p.$currentTrack
            .removeDuplicates { $0?.id == $1?.id && $0?.name == $1?.name && $0?.album.picUrl == $1?.album.picUrl }
            .sink { [weak self] in self?.currentTrack = $0 }
            .store(in: &cancellables)
        p.$isPlaying
            .removeDuplicates()
            .sink { [weak self] in self?.isPlaying = $0 }
            .store(in: &cancellables)
        p.$showNowPlaying
            .removeDuplicates()
            .sink { [weak self] in self?.showNowPlaying = $0 }
            .store(in: &cancellables)
        p.$lyrics
            .sink { [weak self] next in
                self?.lyrics = next
                let hasLines = !(next?.lines.isEmpty ?? true)
                if self?.hasLyricsLines != hasLines { self?.hasLyricsLines = hasLines }
            }
            .store(in: &cancellables)
    }
}

/// Shared scroll-collapse coordinator for the Safari compact bottom bar (all iOS versions)
/// and the iOS 16–18 fallback Apple Music collapsible bottom bar.
@MainActor
final class SafariBarScrollController: ObservableObject {
    static let shared = SafariBarScrollController()

    @Published private(set) var isCollapsed: Bool = false
    private var policy = SafariBarScrollCollapsePolicy()
    private var activeScrollID: ObjectIdentifier?
    /// Fast non-observed cache so 120Hz scroll-offset KVO exits in O(1) when collapse tracking is inactive.
    private(set) var isCollapseTrackingEnabled: Bool = false
    /// Non-isolated mirror checked directly inside UIKit scroll KVO before hopping to MainActor.
    nonisolated(unsafe) static var isCollapseTrackingEnabledFast: Bool = false
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        let s = SettingsManager.shared
        applySettings(
            enhanced: s.enhancedFeaturesEnabled,
            style: s.iosBottomBarStyle,
            scrollCollapse: s.safariBarScrollCollapseEnabled,
            symmetricCollapse: s.appleMusicBarSymmetricCollapse
        )
        // CRITICAL: Combine `@Published` emits inside `willSet` (BEFORE `s.xxx` updates).
        // Always consume the emitted tuple directly — NEVER re-read `s.xxx` inside `.sink`!
        Publishers.CombineLatest4(
            s.$enhancedFeaturesEnabled.removeDuplicates(),
            s.$iosBottomBarStyle.removeDuplicates(),
            s.$safariBarScrollCollapseEnabled.removeDuplicates(),
            s.$appleMusicBarSymmetricCollapse.removeDuplicates()
        )
        .dropFirst()
        .sink { [weak self] enhanced, style, scrollCollapse, symmetric in
            self?.applySettings(
                enhanced: enhanced,
                style: style,
                scrollCollapse: scrollCollapse,
                symmetricCollapse: symmetric
            )
        }
        .store(in: &cancellables)
    }

    func applySettings(
        enhanced: Bool,
        style: IOSBottomBarStyle,
        scrollCollapse: Bool,
        symmetricCollapse: Bool
    ) {
        let enabled = enhanced
            && scrollCollapse
            && (style == .safariCompact || style == .appleMusicCollapsible)
        isCollapseTrackingEnabled = enabled
        Self.isCollapseTrackingEnabledFast = enabled
        // Reset active scroll tracking & immediately restore expanded bar whenever
        // bottom bar style or collapse toggle changes so changes take effect live.
        activeScrollID = nil
        policy.reset()
        if !enabled || isCollapsed {
            expand()
        }
    }

    func handleScroll(scrollView: UIScrollView) {
        guard isCollapseTrackingEnabled else { return }
        // Ignore hidden/detached scroll views so off-screen tabs never steal collapse tracking.
        guard scrollView.window != nil, !scrollView.isHidden, scrollView.alpha > 0.01 else { return }
        // Only track scrollable vertical pages (ignore tiny non-scrolling containers or horizontal shelves).
        guard scrollView.contentSize.height > scrollView.bounds.height + 60,
              scrollView.contentSize.height >= scrollView.contentSize.width
                  || scrollView.contentSize.width <= scrollView.bounds.width + 24 else { return }
        let id = ObjectIdentifier(scrollView)
        let relativeY = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        let interacting = scrollView.isDragging || scrollView.isDecelerating
        if activeScrollID != id {
            guard interacting else { return }
            activeScrollID = id
            policy.syncAnchor(relativeOffsetY: relativeY, collapsed: isCollapsed)
            if policy.isCollapsed != isCollapsed {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    isCollapsed = policy.isCollapsed
                }
            }
            return
        }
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

    func collapse() {
        guard isCollapseTrackingEnabled else { return }
        if !isCollapsed {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                isCollapsed = true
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
    var onSwipeUpOpenSearch: (() -> Void)? = nil

    @ObservedObject private var player = SafariBarPlaybackState.shared
    @ObservedObject private var prefs = BottomBarPreferences.shared
    @ObservedObject private var scrollController = SafariBarScrollController.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var dragOffset: CGSize = .zero
    @State private var dragStartCollapsed: Bool?
    @State private var activeSwipeHint: String?
    @State private var swipeUpHapticFired = false
    @State private var suppressTapUntil: Date = .distantPast

    private var isCollapsed: Bool {
        if let dragStartCollapsed {
            return dragStartCollapsed
        }
        return prefs.safariBarScrollCollapseEnabled
            && scrollController.isCollapsed
            && activeSwipeHint == nil
    }

    private var liveLyricsEnabled: Bool {
        prefs.enhancedFeaturesEnabled && prefs.appleMusicBarLiveLyricsEnabled && player.hasCurrentTrack
    }

    private var hasCollapsedLiveLyrics: Bool {
        liveLyricsEnabled && player.hasLyricsLines
    }

    private let barHeight: CGFloat = 52
    private var capsuleHeight: CGFloat {
        isCollapsed ? 44 : 50
    }

    var body: some View {
        GeometryReader { geo in
            let metrics = SafariCompactBarLayoutMetrics(
                availableWidth: geo.size.width,
                showsSearch: prefs.safariBarShowSearchButton,
                isCollapsed: isCollapsed
            )
            let totalWidth = metrics.totalWidth
            let showsSearch = metrics.showsSearch
            let circleSize = metrics.circleSize
            let sideSpacing = metrics.sideSpacing
            let centerWidth = metrics.centerWidth

            // Keep each glass pill/orb in its own independent coordinate frame (NO outer
            // `GlassEffectContainer` bridging `.scaleEffect`/`.offset` across collapsing orbs),
            // keeping iOS 26/27 Liquid Glass crisp and perfectly aligned.
            ZStack(alignment: .bottom) {
                // Center capsule positioned by non-interactive clear spacers so:
                // 1. `.nowPlayingTransitionSource` sits at the capsule's true layout rect (zero zoom clipping).
                // 2. `.contentShape(Capsule())` & swipe gestures apply ONLY to `centerWidth × capsuleHeight`,
                //    NEVER as a full-width invisible shield blocking the side buttons.
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: metrics.capsuleLeadingInset, height: 1)
                        .allowsHitTesting(false)

                    centerCapsule
                        .frame(width: centerWidth, height: capsuleHeight)
                        .nowPlayingTransitionSource(in: transitionNamespace)
                        .offset(x: dragOffset.width, y: dragOffset.height)
                        .frame(width: centerWidth, height: capsuleHeight)
                        .contentShape(Capsule())
                        .simultaneousGesture(capsuleSwipeGesture)

                    Color.clear
                        .frame(width: metrics.capsuleTrailingInset, height: 1)
                        .allowsHitTesting(false)
                }
                .frame(width: totalWidth, height: barHeight, alignment: isCollapsed ? .bottom : .center)
                .zIndex(2)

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
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(selectedTab == .home ? Color.accentColor : Color.secondary)
                                .frame(width: circleSize, height: circleSize)
                                .compatGlass(interactive: true, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .blocksTouchPassThrough(in: Circle())
                        .accessibilityLabel("推荐")

                        Spacer(minLength: 0)

                        if showsSearch {
                            // Right-inner circular glass button: 探索 / 搜索 (opt-in via Settings, default OFF)
                            Button {
                                dismissKeyboardIfNeeded()
                                triggerLightHaptic()
                                scrollController.expand()
                                if selectedTab == .search {
                                    onReselect(.search)
                                } else {
                                    selectedTab = .search
                                }
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 18, weight: selectedTab == .search ? .bold : .semibold))
                                    .foregroundStyle(selectedTab == .search ? Color.accentColor : Color.secondary)
                                    .frame(width: circleSize, height: circleSize)
                                    .compatGlass(interactive: true, in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .blocksTouchPassThrough(in: Circle())
                            .accessibilityLabel("探索与搜索")
                            .accessibilityIdentifier("safariBarSearchButton")
                        }

                        // Right-outer circular glass button: 音乐库 (Library)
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
                                .frame(width: 20, height: 20)
                                .foregroundStyle(selectedTab == .library ? Color.accentColor : Color.secondary)
                                .frame(width: circleSize, height: circleSize)
                                .compatGlass(interactive: true, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .blocksTouchPassThrough(in: Circle())
                        .accessibilityLabel("音乐库")
                    }
                    .frame(width: totalWidth, height: barHeight, alignment: .center)
                    .transition(.opacity.combined(with: .scale(scale: 0.86)))
                    .zIndex(3)
                }
            }
            .frame(width: totalWidth, height: barHeight, alignment: .bottom)
        }
        .frame(height: barHeight)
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
        let marqueeOn = prefs.titleMarqueeEnabled && player.isPlaying && !prefs.lowPowerMode && !player.showNowPlaying && scenePhase == .active
        let thumbSize: CGFloat = isCollapsed ? (hasCollapsedLiveLyrics ? 28 : 26) : 36
        return HStack(spacing: isCollapsed ? 8 : 10) {
            // Cover thumbnail (or subtle Explore indicator when idle)
            ZStack {
                if let track = player.currentTrack {
                    CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(120), animated: false)
                        .frame(width: thumbSize, height: thumbSize)
                        .clipShape(RoundedRectangle(cornerRadius: isCollapsed ? 7 : 10, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: isCollapsed ? 7 : 10, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay(
                            Image(systemName: selectedTab == .search ? "safari.fill" : "music.note")
                                .font(.system(size: isCollapsed ? 12 : 16, weight: .semibold))
                                .foregroundStyle(selectedTab == .search ? Color.accentColor : Color.secondary)
                        )
                }
            }

            BottomBarLiveTrackLabels(
                title: player.currentTrack?.name ?? "未在播放",
                fallbackSubtitle: subtitleText,
                showsSubtitleWhenNoLyric: !isCollapsed || hasCollapsedLiveLyrics,
                liveLyricsEnabled: liveLyricsEnabled,
                marqueeEnabled: marqueeOn && !isCollapsed,
                marqueePrefix: "safari:\(isCollapsed)",
                trackID: player.currentTrack?.id ?? 0,
                lyrics: player.lyrics,
                spacing: isCollapsed ? 0.5 : 1.5,
                titleFont: isCollapsed ? .caption.weight(.semibold) : .subheadline.weight(.semibold),
                subtitleFont: isCollapsed ? .system(size: 10.5) : .caption2,
                titleColor: .primary,
                fallbackSubtitleColor: .secondary,
                lyricColor: prefs.resolvedLiveLyricColor(fallbackPrimary: .primary),
                showsSearchBadge: selectedTab == .search
            )

            Button {
                triggerLightHaptic()
                if player.hasCurrentTrack {
                    PlayerService.shared.togglePlayPause()
                } else {
                    scrollController.expand()
                    selectedTab = .search
                }
            } label: {
                Image(systemName: player.hasCurrentTrack ? (player.isPlaying ? "pause.fill" : "play.fill") : "magnifyingglass")
                    .font(.system(size: isCollapsed ? 14 : 15, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .frame(width: 44, height: 44)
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
            guard Date() >= suppressTapUntil else { return }
            dismissKeyboardIfNeeded()
            if isCollapsed {
                triggerLightHaptic()
                scrollController.expand()
                return
            }
            if player.hasCurrentTrack {
                PlayerService.shared.showNowPlaying = true
            } else {
                selectedTab = .search
            }
        }
        .blocksTouchPassThrough(in: Capsule())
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
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                if dragStartCollapsed == nil {
                    dragStartCollapsed = prefs.safariBarScrollCollapseEnabled && scrollController.isCollapsed
                }
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx) && dy < 0 {
                    suppressTapUntil = Date().addingTimeInterval(0.35)
                    dragOffset = CGSize(width: 0, height: max(-24, dy * 0.35))
                    let reached = dy < -24 || value.predictedEndTranslation.height < -60
                    if reached && !swipeUpHapticFired {
                        swipeUpHapticFired = true
                        triggerLightHaptic()
                    }
                    activeSwipeHint = SafariCapsuleSwipePolicy.swipeUpHint(reachedThreshold: reached)
                } else if abs(dy) > abs(dx) && dy > 0 && prefs.safariBarScrollCollapseEnabled && !(dragStartCollapsed ?? false) {
                    suppressTapUntil = Date().addingTimeInterval(0.35)
                    dragOffset = CGSize(width: 0, height: min(18, dy * 0.28))
                    activeSwipeHint = (dy > 24 || value.predictedEndTranslation.height > 60) ? "松手收起底栏" : nil
                } else if HostFeature.swipeToSkip.enabled() && abs(dx) > abs(dy) {
                    suppressTapUntil = Date().addingTimeInterval(0.35)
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
                let predictedX = value.predictedEndTranslation.width
                let predictedY = value.predictedEndTranslation.height
                let startedCollapsed = dragStartCollapsed ?? false
                dragOffset = .zero
                dragStartCollapsed = nil
                activeSwipeHint = nil
                swipeUpHapticFired = false

                guard let action = SafariCapsuleSwipePolicy.resolveEndAction(
                    dx: dx,
                    dy: dy,
                    predictedX: predictedX,
                    predictedY: predictedY,
                    scrollCollapseEnabled: prefs.safariBarScrollCollapseEnabled,
                    swipeToSkipEnabled: HostFeature.swipeToSkip.enabled(),
                    hasCurrentTrack: player.hasCurrentTrack
                ) else { return }

                suppressTapUntil = Date().addingTimeInterval(0.35)
                switch action {
                case .openSearch:
                    triggerLightHaptic()
                    dismissKeyboardIfNeeded()
                    if startedCollapsed {
                        scrollController.expand()
                    }
                    if let onSwipeUpOpenSearch {
                        onSwipeUpOpenSearch()
                    } else if selectedTab == .search {
                        onReselect(.search)
                    } else {
                        selectedTab = .search
                    }
                case .collapseBar:
                    triggerLightHaptic()
                    scrollController.collapse()
                case .nextTrack:
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.impactOccurred()
                    PlayerService.shared.next()
                case .previousTrack:
                    let impact = UIImpactFeedbackGenerator(style: .medium)
                    impact.impactOccurred()
                    PlayerService.shared.previous()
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
