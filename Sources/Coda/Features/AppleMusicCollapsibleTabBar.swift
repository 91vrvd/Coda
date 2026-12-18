import SwiftUI
#if os(iOS)
import UIKit

/// Apple Music / iOS 26 Safari-style continuous fluid scroll-collapsible bottom bar for iPhone portrait:
/// Uses ONE continuous GeometryReader + ZStack inside a Liquid Glass container (NO `if/else` crossfade!),
/// matching the exact physical trajectory from iOS 26 Liquid Glass:
/// - **Expanded** (top of page / scrolling up):
///   - Upper row: full-width frosted mini-player capsule (`Cover + Title/Artist + Prev / Play-Pause / Next`),
///     supporting tap or upward swipe to open Now Playing, and horizontal swipe to skip tracks.
///   - Lower row: left wide frosted capsule (`推荐 | 探索 | 搜索`) + right detached circular button (`音乐库`).
/// - **Scrolling down → Collapsed** (single continuous spring morph):
///   - Left wide `[推荐 | 探索 | 搜索]` capsule smoothly shrinks right-to-left into a 50pt circle `[🏠/🧭/🔍]`.
///   - Upper full-width mini-player smoothly drops straight downward (`y: -66 → 0`) and narrows inward to slot
///     precisely between the left active-tab orb and the right `音乐库` orb, fading out `Prev`/`Next`.
///   - Right `音乐库` orb stays anchored at bottom-right the entire time.
/// - **Single `nowPlayingTransitionSource`**: eliminates duplicate-ID transition conflicts on iOS 18/26.
struct AppleMusicCollapsibleTabBar: View {
    @Binding var selectedTab: IOSTab
    var onReselect: (IOSTab) -> Void
    var onOpenSearch: () -> Void
    var transitionNamespace: Namespace.ID

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var lyricsCursor = PlayerService.shared.lyricsCursor
    @ObservedObject private var scrollController = SafariBarScrollController.shared
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeLeadingKind: LeadingKind = .home
    @State private var dragOffsetX: CGFloat = 0
    @State private var swipeBadge: String?
    @Namespace private var tabPillNamespace

    private enum LeadingKind: String, CaseIterable {
        case home
        case explore
        case search

        var title: String {
            switch self {
            case .home: return "推荐"
            case .explore: return "探索"
            case .search: return "搜索"
            }
        }

        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .explore: return "safari.fill"
            case .search: return "magnifyingglass"
            }
        }

        var inactiveIcon: String {
            switch self {
            case .home: return "house"
            case .explore: return "safari"
            case .search: return "magnifyingglass"
            }
        }
    }

    private var isCollapsed: Bool {
        settings.safariBarScrollCollapseEnabled && scrollController.isCollapsed
    }

    private var visibleLeadingKinds: [LeadingKind] {
        settings.appleMusicBarShowSearchTab ? [.home, .explore, .search] : [.home, .explore]
    }

    private var leadingSelection: LeadingKind? {
        switch selectedTab {
        case .home: return .home
        case .search:
            return (settings.appleMusicBarShowSearchTab && activeLeadingKind == .search) ? .search : .explore
        case .library: return nil
        }
    }

    private var activeLiveLyricText: String? {
        guard settings.appleMusicBarLiveLyricsEnabled,
              player.hasCurrentTrack,
              let lyrics = player.lyrics,
              !lyrics.lines.isEmpty,
              let idx = lyricsCursor.activeIndex,
              lyrics.lines.indices.contains(idx) else { return nil }
        let line = lyrics.lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? nil : line
    }

    private var collapsedLeadingIcon: String {
        switch selectedTab {
        case .home: return "house.fill"
        case .search: return activeLeadingKind == .search ? "magnifyingglass" : "safari.fill"
        case .library: return activeLeadingKind.icon
        }
    }

    private var isLeadingTabActive: Bool {
        selectedTab != .library
    }

    private var morphAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.18)
            : .spring(response: 0.44, dampingFraction: 0.84, blendDuration: 0.12)
    }

    // Geometry constants matching iOS 26 Liquid Glass tab bar & mini player proportions.
    private let expandedTabHeight: CGFloat = 56
    private let expandedMiniHeight: CGFloat = 52
    private let expandedRowGap: CGFloat = 10
    private let collapsedRowHeight: CGFloat = 50
    private let sideGap: CGFloat = 10
    private let horizontalMargin: CGFloat = 14

    private var totalContainerHeight: CGFloat {
        expandedTabHeight + expandedRowGap + expandedMiniHeight
    }

    var body: some View {
        VStack(spacing: 8) {
            if let swipeBadge {
                Text(swipeBadge)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.76), in: Capsule())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            GeometryReader { geo in
                let totalWidth = max(240, geo.size.width)
                let rightDiameter: CGFloat = isCollapsed ? collapsedRowHeight : expandedTabHeight
                let leftCollapsedWidth: CGFloat = collapsedRowHeight
                let leftExpandedWidth = max(160, totalWidth - expandedTabHeight - sideGap)
                let leftWidth: CGFloat = isCollapsed ? leftCollapsedWidth : leftExpandedWidth
                let leftHeight: CGFloat = isCollapsed ? collapsedRowHeight : expandedTabHeight

                let miniCollapsedWidth = max(140, totalWidth - leftCollapsedWidth - rightDiameter - sideGap * 2)
                let miniWidth: CGFloat = isCollapsed ? miniCollapsedWidth : totalWidth
                let miniHeight: CGFloat = isCollapsed ? collapsedRowHeight : expandedMiniHeight
                // When expanded, mini player sits directly above the tab row (`-(56 + 10)`).
                // When collapsed, mini player drops smoothly straight down (`y = 0`) into the center slot.
                let miniOffsetY: CGFloat = isCollapsed ? 0 : -(expandedTabHeight + expandedRowGap)

                // Position each floating surface inside its own exact hit-test frame (NO full-width
                // `maxWidth: .infinity` wrapper on `continuousMiniPlayer` at higher `zIndex`) so
                // expanding/collapsing Now Playing NEVER blocks taps on the Home or Library orbs (Issue #17).
                ZStack(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: sideGap) {
                        // 1. Bottom-leading continuous morphing tab capsule
                        morphingLeadingCapsule(width: leftWidth, height: leftHeight)
                            .zIndex(3)

                        Spacer(minLength: 0)

                        // 2. Bottom-trailing anchored Library circle (`音乐库`)
                        libraryCircleButton(diameter: rightDiameter)
                            .zIndex(3)
                    }
                    .frame(width: totalWidth, height: max(leftHeight, rightDiameter), alignment: .bottom)

                    // 3. Continuous floating mini-player capsule (strictly sized to `miniWidth × miniHeight`)
                    continuousMiniPlayer(width: miniWidth, height: miniHeight)
                        .offset(x: dragOffsetX * 0.24, y: miniOffsetY)
                        .zIndex(2)
                }
                .frame(width: totalWidth, height: totalContainerHeight, alignment: .bottom)
            }
            .frame(height: totalContainerHeight)
        }
        .padding(.horizontal, horizontalMargin)
        .animation(morphAnimation, value: isCollapsed)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: swipeBadge)
        .onChange(of: selectedTab) { tab in
            if tab == .home { activeLeadingKind = .home }
            scrollController.expand()
        }
    }

    // MARK: - 1. Morphing Leading Tab Capsule (Wide 3-Tab Capsule ↔ Left Circular Orb)

    private func morphingLeadingCapsule(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            // Expanded tab selector (2 tabs [推荐 | 探索] by default, or 3 tabs with Search toggle)
            HStack(spacing: 0) {
                ForEach(visibleLeadingKinds, id: \.self) { kind in
                    let isSelected = leadingSelection == kind
                    Button {
                        selectLeading(kind)
                    } label: {
                        VStack(spacing: 2.5) {
                            Image(systemName: isSelected ? kind.icon : kind.inactiveIcon)
                                .font(.system(size: 19, weight: .semibold))
                            Text(kind.title)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? Theme.accent : .primary.opacity(0.84))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if isSelected && !isCollapsed {
                                Capsule()
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08))
                                    .padding(4)
                                    .matchedGeometryEffect(id: "amTabPill", in: tabPillNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(kind.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .opacity(isCollapsed ? 0 : 1)
            .scaleEffect(x: isCollapsed ? 0.65 : 1, y: isCollapsed ? 0.85 : 1, anchor: .leading)
            .allowsHitTesting(!isCollapsed)

            // Collapsed single-icon orb button (appears smoothly centered in the contracted left circle)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                scrollController.expand()
            } label: {
                Image(systemName: collapsedLeadingIcon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isLeadingTabActive ? Theme.accent : .primary.opacity(0.86))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(isCollapsed ? 1 : 0)
            .scaleEffect(isCollapsed ? 1 : 0.6)
            .allowsHitTesting(isCollapsed)
            .accessibilityLabel("展开底部导航栏")
        }
        .frame(width: width, height: height)
        .clipped()
        .modifier(FloatingGlassSurface(shape: Capsule(), interactive: true))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.09), radius: 12, y: 5)
    }

    // MARK: - 2. Anchored Trailing Library Orb

    private func libraryCircleButton(diameter: CGFloat) -> some View {
        let isSelected = selectedTab == .library
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
                .foregroundStyle(isSelected ? Theme.accent : .primary.opacity(0.86))
                .frame(width: diameter, height: diameter)
                .modifier(FloatingGlassSurface(shape: Circle(), interactive: true))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.09), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("音乐库")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - 3. Continuous Descending & Narrowing Mini-Player Capsule

    private func continuousMiniPlayer(width: CGFloat, height: CGFloat) -> some View {
        let thumbSize: CGFloat = isCollapsed ? 32 : 36
        let thumbRadius: CGFloat = isCollapsed ? 8 : 9

        return HStack(spacing: isCollapsed ? 8 : 10) {
            coverThumb(size: thumbSize, cornerRadius: thumbRadius)

            let titleText = player.currentTrack?.name ?? "未在播放"
            let subtitleText = activeLiveLyricText ?? player.currentTrack?.artistNames ?? "点击挑选歌曲开始播放"
            if settings.titleMarqueeEnabled && !settings.lowPowerMode && player.hasCurrentTrack && scenePhase == .active {
                SyncedMarqueePair(
                    resetKey: "amBar:\(player.currentTrack?.id ?? 0):\(titleText):\(subtitleText)",
                    spacing: 1.5,
                    alignment: .leading,
                    showsSecondary: true,
                    pauseDuration: 1.6,
                    speed: 30
                ) {
                    Text(titleText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                } secondary: {
                    Text(subtitleText)
                        .font(.caption)
                        .foregroundStyle(activeLiveLyricText != nil ? Theme.accent : .secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(titleText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitleText)
                        .font(.caption)
                        .foregroundStyle(activeLiveLyricText != nil ? Theme.accent : .secondary)
                        .lineLimit(1)
                        .animation(.easeInOut(duration: 0.18), value: activeLiveLyricText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: isCollapsed ? 0 : 2) {
                // Previous track button collapses smoothly in width & opacity when tucked between orbs
                transportButton("backward.fill", label: "上一首") { player.previous() }
                    .frame(width: isCollapsed ? 0 : 34, height: 34)
                    .opacity(isCollapsed ? 0 : 1)
                    .scaleEffect(isCollapsed ? 0.5 : 1)
                    .clipped()
                    .allowsHitTesting(!isCollapsed)

                transportButton(
                    player.isPlaying ? "pause.fill" : "play.fill",
                    label: player.isPlaying ? "暂停" : "播放"
                ) {
                    player.togglePlayPause()
                }
                .frame(width: 34, height: 34)

                // Next track button collapses smoothly in width & opacity when tucked between orbs
                transportButton("forward.fill", label: "下一首") { player.next() }
                    .frame(width: isCollapsed ? 0 : 34, height: 34)
                    .opacity(isCollapsed ? 0 : 1)
                    .scaleEffect(isCollapsed ? 0.5 : 1)
                    .clipped()
                    .allowsHitTesting(!isCollapsed)
            }
        }
        .padding(.leading, isCollapsed ? 9 : 10)
        .padding(.trailing, isCollapsed ? 8 : 10)
        .frame(width: width, height: height)
        .modifier(FloatingGlassSurface(shape: Capsule(), interactive: true))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.10), radius: 14, y: 6)
        .contentShape(Capsule())
        .onTapGesture { openNowPlaying() }
        .simultaneousGesture(miniPlayerGesture)
        .nowPlayingTransitionSource(in: transitionNamespace)
    }

    // MARK: - Subviews & Gestures

    private func coverThumb(size: CGFloat, cornerRadius: CGFloat) -> some View {
        Group {
            if let raw = player.currentTrack?.album.picUrl,
               let url = raw.resizedImageURL(120) {
                CachedAsyncImage(url: url, animated: false) {
                    coverFallback
                }
            } else {
                coverFallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var coverFallback: some View {
        ZStack {
            Color.primary.opacity(0.10)
            Image(systemName: "music.note")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func transportButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!player.hasCurrentTrack)
        .accessibilityLabel(label)
    }

    private var miniPlayerGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) > abs(dy) {
                    dragOffsetX = max(-72, min(72, dx))
                }
            }
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                let predictedY = value.predictedEndTranslation.height
                withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                    dragOffsetX = 0
                }

                // Upward swipe expands Now Playing immediately.
                if (dy < -24 || predictedY < -64) && abs(dy) > abs(dx) * 0.85 {
                    openNowPlaying()
                    return
                }

                // Horizontal swipe skips track.
                guard player.hasCurrentTrack, abs(dx) >= 42, abs(dx) > abs(dy) else { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                if dx < 0 {
                    player.next()
                    flashBadge("下一首")
                } else {
                    player.previous()
                    flashBadge("上一首")
                }
            }
    }

    private func selectLeading(_ kind: LeadingKind) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        scrollController.expand()
        activeLeadingKind = kind
        switch kind {
        case .home:
            if selectedTab == .home { onReselect(.home) } else { selectedTab = .home }
        case .explore:
            if selectedTab == .search { onReselect(.search) } else { selectedTab = .search }
        case .search:
            selectedTab = .search
            onOpenSearch()
        }
    }

    private func openNowPlaying() {
        guard player.hasCurrentTrack else { return }
        if #available(iOS 18.0, *) {
            player.showNowPlaying = true
        } else {
            withAnimation(NowPlayingPresentationMetrics.presentationAnimation) {
                player.showNowPlaying = true
            }
        }
    }

    private func flashBadge(_ text: String) {
        swipeBadge = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if swipeBadge == text { swipeBadge = nil }
        }
    }
}

/// Uses iOS 26 `GlassEffectContainer` when available so neighboring glass pills
/// share authentic Liquid Glass refraction and morphing physics; transparent passthrough on earlier iOS.
struct CompatLiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}
#endif
