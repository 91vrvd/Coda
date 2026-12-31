import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Focused Home-tab settings slice so unrelated SettingsManager mutations never
/// invalidate `AggregateHomeView` or its featured shelf.
@MainActor
private final class HomeLayoutPreferences: ObservableObject {
    static let shared = HomeLayoutPreferences()
    @Published private(set) var enhancedFeaturesEnabled: Bool
    @Published private(set) var compactFeaturedCards: Bool
    @Published private(set) var hideHomePlaylistsAndRadios: Bool
    @Published private(set) var featuredCardOrder: [String]

    private init() {
        let s = SettingsManager.shared
        enhancedFeaturesEnabled = s.enhancedFeaturesEnabled
        compactFeaturedCards = s.compactFeaturedCards
        hideHomePlaylistsAndRadios = s.hideHomePlaylistsAndRadios
        featuredCardOrder = s.featuredCardOrder
        s.$enhancedFeaturesEnabled.removeDuplicates().assign(to: &$enhancedFeaturesEnabled)
        s.$compactFeaturedCards.removeDuplicates().assign(to: &$compactFeaturedCards)
        s.$hideHomePlaylistsAndRadios.removeDuplicates().assign(to: &$hideHomePlaylistsAndRadios)
        s.$featuredCardOrder.removeDuplicates().assign(to: &$featuredCardOrder)
    }
}

/// Isolated leaf view for the Chorus quick-preview chip so 1Hz countdown ticks
/// only update this tiny pill instead of re-diffing the entire featured card shelf.
private struct ChorusQuickToggleChip: View {
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared
    @StateObject private var chorusPrefs = ChorusChipPrefs()

    @MainActor
    private final class ChorusChipPrefs: ObservableObject {
        @Published private(set) var previewEnabled: Bool
        @Published private(set) var previewDuration: Int

        init() {
            let s = SettingsManager.shared
            previewEnabled = s.chorusPreviewModeEnabled
            previewDuration = s.chorusPreviewDurationSeconds
            s.$chorusPreviewModeEnabled.removeDuplicates().assign(to: &$previewEnabled)
            s.$chorusPreviewDurationSeconds.removeDuplicates().assign(to: &$previewDuration)
        }
    }

    var body: some View {
        let enabled = chorusPrefs.previewEnabled
        let remaining = chorusLocator.previewRemainingSeconds
        let dur = chorusPrefs.previewDuration
        let labelText: String = {
            if enabled, let rem = remaining, chorusLocator.isPreviewCountdownActive {
                return "高潮速听 · \(rem)s"
            }
            return enabled ? "高潮连播 · \(dur == 60 ? "1分钟" : "\(dur)s")" : "高潮速听 \(dur == 60 ? "1分钟" : "\(dur)s")"
        }()
        let pillLabel = HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .font(.system(size: 11, weight: .bold))
            Text(labelText)
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(enabled ? .white : Theme.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            enabled ? Theme.accent : Theme.accent.opacity(0.13),
            in: Capsule()
        )

        Group {
            #if os(iOS)
            Menu {
                ChorusQuickMenuItems(player: PlayerService.shared, includeJumpToChorus: false)
            } label: {
                pillLabel
            } primaryAction: {
                chorusLocator.toggleChorusPreviewMode(in: PlayerService.shared)
            }
            .menuOrder(.fixed)
            #else
            Button {
                chorusLocator.toggleChorusPreviewMode(in: PlayerService.shared)
            } label: {
                pillLabel
            }
            .buttonStyle(.plain)
            .contextMenu {
                ChorusQuickMenuItems(player: PlayerService.shared, includeJumpToChorus: false)
            }
            #endif
        }
        .help("一键开启/关闭高潮速听连播（右键或长按可快速切换时长）")
        .accessibilityLabel(enabled ? "关闭高潮速听连播，长按切换时长" : "开启高潮速听连播，长按切换时长")
    }
}

/// Recommendations of every enabled platform on one page.
struct AggregateHomeView: View {
    private var phoneLayout = PhonePageLayout()
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var mode = AggregateMode.shared
    @StateObject private var model = AggregateHomeModel.shared
    @ObservedObject private var accounts = MusicAccountManager.shared
    @ObservedObject private var layoutPrefs = HomeLayoutPreferences.shared

    private var providerKey: String {
        mode.browsingProviders.map { "\($0.rawValue):\(mode.userID(of: $0) ?? "")" }.joined(separator: "|")
    }

    /// The liked library arrives after the page; similar songs wait for it.
    private var likedKey: String {
        mode.browsingProviders.map { "\($0.rawValue):\(mode.likedIDs(of: $0).isEmpty)" }.joined(separator: "|")
    }

    var body: some View {
        let slots = model.featureSlots
        let featured = Set(slots.compactMap { $0.feature?.playlistID })
        ScenePreservingScrollView {
            // The title stays outside the lazy stack: once unloaded it could no
            // longer report that it has scrolled away.
            VStack(alignment: .leading, spacing: HomeLayout.sectionSpacing) {
                AppTabRootTitleHeader(pageGapBelow: HomeLayout.sectionSpacing + 8)
                PageSectionStack(spacing: HomeLayout.sectionSpacing) {
                    if mode.browsingProviders.isEmpty {
                        emptyPage
                    } else {
                        if layoutPrefs.compactFeaturedCards {
                            AggregateFeaturedRow(slots: slots, resetKey: providerKey)
                                .equatable()
                        } else {
                            AggregateFeaturedRow(slots: slots, resetKey: providerKey)
                                .equatable()
                                .pageSection(kind: "home-featured", estimatedHeight: 380)
                        }
                        AggregateRoamingBannerCard()
                            .padding(.horizontal, phoneLayout.contentInset)
                            .pageSection(kind: "home-aggregate-roaming", estimatedHeight: 72)
                        // One flat list, one view per section: platforms that expand into a
                        // changing number of rows make the lazy stack lose track of its rows.
                        ForEach(AggregateSection.all(
                            in: model.homes,
                            featured: featured,
                            hidePlaylistsAndRadios: layoutPrefs.enhancedFeaturesEnabled && layoutPrefs.hideHomePlaylistsAndRadios
                        )) { section in
                            AggregateSectionView(section: section)
                                .equatable()
                                .pageSection(kind: section.kind, estimatedHeight: section.estimatedHeight)
                        }
                    }
                    PlayerClearanceSpacer()
                }
            }
            .pageHeaderTopPadding(phoneLayout.contentInset - 8)
            .appTabRootTitleLift(pageTopPadding: phoneLayout.contentInset - 8)
            .padding(.bottom, phoneLayout.contentInset - 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.denseTrackRows, true)
        .environment(\.isRecommendationSurface, true)
        .background(CustomBackgroundPageSurface(fallback: Theme.LikedMusic.background(colorScheme), clearsOnMac: true))
        .appTabRootNavigationTitle(String(localized: "推荐"))
        .task(id: likedKey) {
            for home in model.homes { await home.loadSuggestions(force: false) }
        }
        .onChange(of: mode.browsingProviders) { _ in model.sync() }
        .panelRefresh(key: "aggregate-home:\(providerKey)") { force in
            async let library: Void = mode.refresh(force: force)
            await model.load(force: force)
            await library
        }
    }

    private var emptyPage: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note.house")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text("尚未加载到推荐内容")
                .font(.headline)
            Text("连接音乐账号或启用音源插件后，即可在此浏览专属推荐。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            HStack(spacing: 12) {
                Button {
                    NotificationCenter.default.post(name: .showSettings, object: nil)
                } label: {
                    Label("前往设置", systemImage: "gearshape")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}

/// 「专属精选推荐」: one row of tall cards across all platforms.
private struct AggregateFeaturedRow: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rawSlots == rhs.rawSlots && lhs.resetKey == rhs.resetKey
    }

    private let rawSlots: [AggregateFeatureSlot]
    private let resetKey: String
    private var phoneLayout = PhonePageLayout()
    @ObservedObject private var layoutPrefs = HomeLayoutPreferences.shared
    @State private var draggedFeatureID: String?
    @State private var lastReorderStamp: (from: String, to: String, time: TimeInterval)?
    @State private var compactGridWidth: CGFloat = 0

    /// Before the first platform's page exists, the row is all placeholders.
    init(slots: [AggregateFeatureSlot], resetKey: String) {
        self.rawSlots = slots.isEmpty ? (0..<5).map { .placeholder(id: "initial\($0)") } : slots
        self.resetKey = resetKey
    }

    private var slots: [AggregateFeatureSlot] {
        _ = layoutPrefs.featuredCardOrder
        return SettingsManager.shared.orderedFeatureSlots(rawSlots)
    }

    private var loadedFeatureIDs: [String] {
        slots.compactMap { $0.feature?.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            HStack(spacing: 8) {
                Text("专属精选推荐")
                    .font(Theme.Typography.sectionTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if layoutPrefs.enhancedFeaturesEnabled {
                    ChorusQuickToggleChip()
                }
                if layoutPrefs.enhancedFeaturesEnabled && !layoutPrefs.featuredCardOrder.isEmpty {
                    Button("恢复排序") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            SettingsManager.shared.resetFeaturedCardOrder()
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, phoneLayout.contentInset)

            if layoutPrefs.compactFeaturedCards {
                compactSquareGrid
            } else {
                tallHorizontalRow
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("aggregateFeaturedRow")
    }

    private var tallHorizontalRow: some View {
        HorizontalPagingScrollView(itemCount: slots.count, resetKey: resetKey,
                                   pageSize: 10, horizontalInset: phoneLayout.contentInset,
                                   spacing: Theme.Spacing.control,
                                   paginatesLocally: false) { visibleCount in
            LazyHStack(spacing: Theme.Spacing.control) {
                ForEach(slots.prefix(visibleCount)) { slot in
                    if let feature = slot.feature {
                        #if os(iOS)
                        AggregateFeatureCard(feature: feature, compact: false)
                            .equatable()
                            .opacity(draggedFeatureID == feature.id ? 0.55 : 1)
                            .onDrag {
                                draggedFeatureID = feature.id
                                return NSItemProvider(object: feature.id as NSString)
                            }
                            .onDrop(
                                of: [UTType.text],
                                delegate: FeaturedCardReorderDropDelegate(
                                    targetID: feature.id,
                                    draggedID: $draggedFeatureID,
                                    lastReorderStamp: $lastReorderStamp,
                                    currentIDs: { loadedFeatureIDs },
                                    onMove: { from, to, ids in
                                        withAnimation(.spring(duration: 0.25)) {
                                            SettingsManager.shared.moveFeaturedCard(draggedID: from, toTargetID: to, currentIDs: ids)
                                        }
                                    }
                                )
                            )
                            .contextMenu {
                                featuredOrderContextMenu(for: feature)
                            }
                        #else
                        // On macOS, `.onDrag` intercepts subsequent clicks on cards inside a horizontal ScrollView.
                        // Keep full reordering in the right-click context menu so every click opens reliably.
                        AggregateFeatureCard(feature: feature, compact: false)
                            .equatable()
                            .contextMenu {
                                featuredOrderContextMenu(for: feature)
                            }
                        #endif
                    } else {
                        SkeletonView(cornerRadius: Theme.Radius.cover)
                            .frame(width: FeaturedCard.width, height: FeaturedCard.height)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("正在加载推荐卡片")
                    }
                }
            }
            .frame(height: FeaturedCard.height)
        } placeholder: {
            EmptyView()
        }
        .compatScrollClipDisabled()
    }

    private var compactSquareGrid: some View {
        let inset = phoneLayout.contentInset
        #if os(iOS)
        let spacing: CGFloat = 10
        let columnCount = 3
        #else
        let spacing: CGFloat = 12
        let estimatedInner = max(360, compactGridWidth - inset * 2)
        let columnCount = max(3, Int((estimatedInner + spacing) / 132))
        #endif
        let availableWidth = max(200, compactGridWidth > 0 ? compactGridWidth : 390)
        let tileSide = max(60, floor((availableWidth - 2 * inset - spacing * CGFloat(columnCount - 1)) / CGFloat(columnCount)))
        let rowCount = (slots.count + columnCount - 1) / columnCount
        let totalGridHeight = rowCount > 0
            ? CGFloat(rowCount) * tileSide + CGFloat(max(0, rowCount - 1)) * spacing
            : 0

        return VStack(alignment: .leading, spacing: spacing) {
            ForEach(0..<rowCount, id: \.self) { rowIndex in
                let start = rowIndex * columnCount
                let end = min(slots.count, start + columnCount)
                HStack(spacing: spacing) {
                    ForEach(start..<end, id: \.self) { idx in
                        let slot = slots[idx]
                        if let feature = slot.feature {
                            #if os(iOS)
                            AggregateFeatureCard(feature: feature, compact: true, compactTileSide: tileSide)
                                .equatable()
                                .frame(width: tileSide, height: tileSide)
                                .opacity(draggedFeatureID == feature.id ? 0.55 : 1)
                                .onDrag {
                                    draggedFeatureID = feature.id
                                    return NSItemProvider(object: feature.id as NSString)
                                }
                                .onDrop(
                                    of: [UTType.text],
                                    delegate: FeaturedCardReorderDropDelegate(
                                        targetID: feature.id,
                                        draggedID: $draggedFeatureID,
                                        lastReorderStamp: $lastReorderStamp,
                                        currentIDs: { loadedFeatureIDs },
                                        onMove: { from, to, ids in
                                            withAnimation(.spring(duration: 0.25)) {
                                                SettingsManager.shared.moveFeaturedCard(draggedID: from, toTargetID: to, currentIDs: ids)
                                            }
                                        }
                                    )
                                )
                                .contextMenu {
                                    featuredOrderContextMenu(for: feature)
                                }
                            #else
                            AggregateFeatureCard(feature: feature, compact: true, compactTileSide: tileSide)
                                .equatable()
                                .frame(width: tileSide, height: tileSide)
                                .contextMenu {
                                    featuredOrderContextMenu(for: feature)
                                }
                            #endif
                        } else {
                            SkeletonView(cornerRadius: 15)
                                .frame(width: tileSide, height: tileSide)
                        }
                    }
                    if end - start < columnCount {
                        ForEach(0..<(columnCount - (end - start)), id: \.self) { _ in
                            Color.clear.frame(width: tileSide, height: tileSide)
                        }
                    }
                }
                .frame(height: tileSide)
            }
        }
        .frame(height: totalGridHeight > 0 ? totalGridHeight : nil, alignment: .top)
        .padding(.horizontal, inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if width > 1, abs(width - compactGridWidth) > 0.5 {
                compactGridWidth = width
            }
        }
    }

    @ViewBuilder
    private func featuredOrderContextMenu(for feature: AggregateFeature) -> some View {
        let ids = loadedFeatureIDs
        if let idx = ids.firstIndex(of: feature.id) {
            if idx > 0 {
                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        SettingsManager.shared.moveFeaturedCard(draggedID: feature.id, toTargetID: ids[0], currentIDs: ids)
                    }
                } label: {
                    Label("移到最前", systemImage: "arrow.up.to.line")
                }
                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        SettingsManager.shared.moveFeaturedCard(draggedID: feature.id, toTargetID: ids[idx - 1], currentIDs: ids)
                    }
                } label: {
                    Label("向前移一位", systemImage: "arrow.left")
                }
            }
            if idx + 1 < ids.count {
                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        SettingsManager.shared.moveFeaturedCard(draggedID: feature.id, toTargetID: ids[idx + 1], currentIDs: ids)
                    }
                } label: {
                    Label("向后移一位", systemImage: "arrow.right")
                }
            }
            if !layoutPrefs.featuredCardOrder.isEmpty {
                Divider()
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        SettingsManager.shared.resetFeaturedCardOrder()
                    }
                } label: {
                    Label("恢复默认排序", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }
}

private struct AggregateFeatureCard: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.feature == rhs.feature && lhs.compact == rhs.compact && lhs.compactTileSide == rhs.compactTileSide
    }

    let feature: AggregateFeature
    var compact: Bool = false
    var compactTileSide: CGFloat = 104
    @Environment(\.openDestination) private var openDestination
    @State private var isHovering = false
    @State private var hoverExit: Task<Void, Never>?
    private let player = PlayerService.shared

    init(feature: AggregateFeature, compact: Bool = false, compactTileSide: CGFloat = 104) {
        self.feature = feature
        self.compact = compact
        self.compactTileSide = compactTileSide
    }

    var body: some View {
        Button(action: open) {
            Group {
                if compact {
                    CompactFeaturedSquareCard(
                        provider: feature.provider,
                        coverURL: feature.coverURL,
                        headline: feature.headline,
                        side: compactTileSide
                    )
                } else {
                    FeaturedCard(provider: feature.provider, coverURL: feature.coverURL, headline: feature.headline,
                                 caption: feature.caption, detail: feature.detail, hidesMark: isHovering)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: compact ? 15 : Theme.Radius.cover, style: .continuous))
        }
        // FeaturedCard already carries its own shared cached shadow.
        .buttonStyle(InteractiveCardStyle(showShadow: false))
        // Keep playButton outside the outer Button label on both macOS and iOS so
        // hover transitions never nest buttons or break subsequent clicks.
        .overlay(alignment: .topTrailing) {
            if !compact { playButton }
        }
        .scrollAwareHover(perform: hover)
        .onDisappear {
            hoverExit?.cancel()
            isHovering = false
        }
        .contextMenu { Button("播放", systemImage: "play.fill", action: play) }
        .accessibilityAction(named: "播放", play)
    }

    @ViewBuilder
    private var playButton: some View {
        ZStack {
            if isHovering {
                FeaturedCardPlayButton(provider: feature.provider, visible: true, action: play)
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .animation(AppAnimation.spring, value: isHovering)
    }

    private func hover(_ hovering: Bool) {
        hoverExit?.cancel()
        #if os(iOS)
        // Pencil hovering ends as the tip touches down; the button must outlive
        // that tap instead of letting it fall through to the card.
        if !hovering {
            hoverExit = Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if !Task.isCancelled { isHovering = false }
            }
            return
        }
        #endif
        isHovering = hovering
    }

    private func open() {
        if case .open(let destination) = feature.action { openDestination(destination) } else { play() }
    }

    private func play() {
        switch feature.action {
        case .fm(let provider): player.startFM(provider: provider)
        case .qqScene: player.startFM(provider: .qq, qqScene: .guessYouLike)
        case .qishuiScene: player.playQishuiScene(.defaultRecommendation)
        case .open:
            if !feature.tracks.isEmpty {
                player.play(tracks: feature.tracks, source: .none, isRecommendation: true)
            } else if let id = feature.playlistID {
                player.play(context: .playlist(id: id, name: feature.headline), isRecommendation: true)
            }
        }
    }
}

private struct FeaturedCardReorderDropDelegate: DropDelegate {
    let targetID: String
    @Binding var draggedID: String?
    @Binding var lastReorderStamp: (from: String, to: String, time: TimeInterval)?
    let currentIDs: () -> [String]
    let onMove: (String, String, [String]) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragged = draggedID, dragged != targetID else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastReorderStamp,
           ((last.from == dragged && last.to == targetID) || (last.from == targetID && last.to == dragged)),
           now - last.time < 0.26 {
            return
        }
        lastReorderStamp = (dragged, targetID, now)
        onMove(dragged, targetID, currentIDs())
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedID = nil
        lastReorderStamp = nil
        return true
    }
}

private struct CompactFeaturedSquareCard: View {
    let provider: MusicProvider
    let coverURL: URL?
    let headline: String
    let side: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let coverURL {
                    CachedAsyncImage(url: coverURL, animated: false) {
                        provider.palette[2]
                    }
                } else {
                    provider.palette[2]
                }
            }
            .frame(width: side, height: side)
            .clipped()
            .overlay(
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.06), location: 0),
                        .init(color: .black.opacity(0.65), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    PlatformMark(provider: provider, size: 12)
                    Text(provider.shortName)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
                .opacity(0.94)

                Spacer(minLength: 4)

                Text(headline)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.76)
                    .multilineTextAlignment(.leading)
            }
            .padding(9)
            .frame(width: side, height: side, alignment: .topLeading)
        }
        .frame(width: side, height: side)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(provider.name)，\(headline)")
    }
}

/// One section of one platform, as data.
private struct AggregateSection: Identifiable, Equatable {
    enum Content: Equatable {
        case failure(title: String, message: String)
        case loading(title: String)
        case songs([Track], title: String, page: AggregatePage)
        case scenes([QishuiListeningScene], isLoading: Bool)
        case playlists([PlaylistSummary], slot: HomeDiscoverySlot)
        case albums([AlbumSummary])
        case artists([ArtistSummary])
    }

    let id: String
    let home: AggregateProviderHome
    let content: Content

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.home === rhs.home && lhs.content == rhs.content
    }

    /// Qishui's listening modes, every platform's songs, then playlists, then albums and artists.
    /// `featured` playlists already have a card in the first row.
    @MainActor
    static func all(
        in homes: [AggregateProviderHome],
        featured: Set<Int>,
        hidePlaylistsAndRadios: Bool = false
    ) -> [AggregateSection] {
        var sections = homes.flatMap { modules(of: $0, featured: featured) }
        if hidePlaylistsAndRadios {
            sections.removeAll { section in
                if case .playlists = section.content { return true }
                return false
            }
        }
        return (0...4).flatMap { group in sections.filter { $0.group == group } }
    }

    /// Sections of one kind are equally tall.
    var kind: String {
        switch content {
        case .failure: return "home-failure"
        case .loading, .songs: return "home-songs"
        case .scenes: return "home-scenes"
        case .playlists: return "home-playlists"
        case .albums: return "home-albums"
        case .artists: return "home-artists"
        }
    }

    var estimatedHeight: CGFloat {
        switch content {
        case .scenes: return 498
        case .failure: return 120
        case .loading, .songs: return 240
        case .playlists, .albums, .artists: return 260
        }
    }

    private var group: Int {
        switch content {
        case .scenes: return 0
        case .failure, .loading, .songs: return 1
        case .playlists: return 2
        case .albums: return 3
        case .artists: return 4
        }
    }

    @MainActor
    private static func modules(of home: AggregateProviderHome, featured: Set<Int>) -> [AggregateSection] {
        let discovery = home.discovery
        let songSlots = Set(home.songSlots)
        let shelves = Dictionary(home.playlistShelves(excluding: featured).map { ($0.slot, $0.playlists) },
                                 uniquingKeysWith: { first, _ in first })
        var result: [AggregateSection] = []
        // Daily songs live in their featured card; only a failure needs a row here.
        if home.daily.isEmpty, !home.isLoadingDaily, let error = home.dailyError {
            result.append(.init(id: "daily:\(home.id)", home: home,
                                content: .failure(title: home.dailyTitle, message: error)))
        }
        for module in home.provider.homeModules {
            let content: Content?
            switch module {
            case .similar:
                let tracks = home.suggestions.likedTracks
                content = tracks.isEmpty ? nil : .songs(tracks, title: String(localized: "根据你喜爱的歌曲推荐"),
                                                        page: .liked(home.provider))
            case .scenes:
                content = .scenes(home.scenes, isLoading: home.isLoadingScenes)
            case .albums:
                content = home.albums.isEmpty ? nil : .albums(home.albums)
            case .artists:
                content = home.artists.isEmpty ? nil : .artists(home.artists)
            case .discovery(let slot) where home.provider.showsSongRows(slot):
                if !songSlots.contains(slot) {
                    content = nil
                } else if case .songs(let tracks) = discovery.contents[slot], !tracks.isEmpty {
                    content = .songs(tracks, title: home.provider.homeTitle(for: slot), page: .discovery(home.provider, slot))
                } else {
                    content = discovery.loadingSlots.contains(slot) && discovery.isLoading ? .loading(title: home.provider.homeTitle(for: slot)) : nil
                }
            case .discovery(let slot):
                content = shelves[slot].map { .playlists($0, slot: slot) }
            }
            if let content { result.append(.init(id: "\(module.id):\(home.id)", home: home, content: content)) }
        }
        if !discovery.failedSlots.isEmpty, !discovery.isLoading, discovery.contents.isEmpty {
            result.append(.init(id: "failed:\(home.id)", home: home,
                                content: .failure(title: String(localized: "推荐"),
                                                  message: String(localized: "推荐加载失败，请重试"))))
        }
        return result
    }
}

private struct AggregateSectionView: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.section == rhs.section }

    let section: AggregateSection
    @Environment(\.openDestination) private var openDestination

    private var home: AggregateProviderHome { section.home }
    private var provider: MusicProvider { home.provider }

    var body: some View {
        // The container keeps every section exactly one row of the lazy stack.
        VStack(alignment: .leading, spacing: 0) {
            switch section.content {
            case .scenes(let scenes, let isLoading): sceneShelf(scenes, isLoading: isLoading)
            case .failure(let title, let message): failure(title, message: message)
            case .loading(let title): loading(title)
            case .songs(let tracks, let title, let page): songs(tracks, title: title, page: page)
            case .playlists(let playlists, let slot): playlistShelf(playlists, slot: slot)
            case .albums(let albums): albumShelf(albums)
            case .artists(let artists): artistShelf(artists)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func sceneShelf(_ scenes: [QishuiListeningScene], isLoading: Bool) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: String(localized: "听歌模式"))
            QishuiScenesModule(scenes: scenes, isLoading: isLoading)
        }
    }

    private func playlistShelf(_ playlists: [PlaylistSummary], slot: HomeDiscoverySlot) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: provider.homeTitle(for: slot)) {
                openDestination(.aggregate(.discovery(provider, slot)))
            }
            HomeCoverShelf(items: playlists, cardWidth: HomeLayout.coverSize) { playlist in
                NavigationLink(value: Destination.playlist(playlist.id)) {
                    PlaylistCoverCard(playlist: playlist,
                                      subtitle: slot == .radios ? playlist.copywriter ?? playlist.creator?.nickname : nil,
                                      size: HomeLayout.coverSize, cornerRadius: HomeLayout.coverCornerRadius)
                }
                .buttonStyle(.interactiveCard)
            }
        }
    }

    private func albumShelf(_ albums: [AlbumSummary]) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: String(localized: "新碟上架")) {
                openDestination(.aggregate(.albums(provider)))
            }
            HomeCoverShelf(items: albums, cardWidth: HomeLayout.coverSize) { album in
                NavigationLink(value: Destination.album(album.id)) {
                    CoverCardBody(coverURL: album.picUrl?.resizedImageURL(384), title: album.name,
                                  subtitle: album.artistName, size: HomeLayout.coverSize,
                                  cornerRadius: HomeLayout.coverCornerRadius, reservesTitleSpace: true)
                }
                .buttonStyle(.interactiveCard)
            }
        }
    }

    private func artistShelf(_ artists: [ArtistSummary]) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: String(localized: "推荐歌手")) {
                openDestination(.aggregate(.artists(provider)))
            }
            ProfileDetailCoverShelf(itemCount: artists.count, resetKey: artists.first?.id,
                                    artistCards: true) { visibleCount in
                ForEach(artists.prefix(visibleCount)) { artist in
                    NavigationLink(value: Destination.artist(artist.id)) {
                        ProfileDetailArtistCardBody(artist: artist)
                    }
                    .buttonStyle(.interactiveCard)
                }
            }
            .compatScrollClipDisabled()
        }
    }

    private func songs(_ tracks: [Track], title: String, page: AggregatePage) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.songHeaderSpacing) {
            AggregateSectionHeader(provider: provider, title: title) { openDestination(.aggregate(page)) }
            MusicTrackPanel(tracks: tracks, scrollsHorizontally: true,
                            horizontalRowLimit: 3, horizontalInset: Theme.Layout.trackListInset,
                            showsHorizontalPanel: false, showsRowSeparators: false)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func loading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.songHeaderSpacing) {
            AggregateSectionHeader(provider: provider, title: title)
            MusicLibraryLoadingView(rowsPerColumn: 3, scrollsHorizontally: true, showsHorizontalPanel: false,
                                    horizontalInset: Theme.Layout.trackListInset)
        }
    }

    private func failure(_ title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.songHeaderSpacing) {
            AggregateSectionHeader(provider: provider, title: title)
            HStack(spacing: Theme.Spacing.control) {
                Text(message).foregroundStyle(.secondary).lineLimit(2)
                Button("重试") { Task { await home.load(force: true) } }
            }
            .font(Theme.Typography.secondary)
            .frame(maxWidth: .infinity, minHeight: 64)
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }
}

/// The platform's mark before the usual section header.
struct AggregateSectionHeader: View {
    let provider: MusicProvider
    let title: String
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: Theme.Spacing.small) {
            PlatformMark(provider: provider, size: 24)
            SectionHeader(title: LocalizedStringKey(title), action: action)
        }
        .frame(maxWidth: .infinity, minHeight: HomeLayout.songHeaderHeight, alignment: .leading)
        .padding(.horizontal, Theme.Layout.contentInset)
        .aboveHorizontalScroller()
    }
}

enum AggregatePage: Hashable {
    case daily(MusicProvider), liked(MusicProvider)
    case discovery(MusicProvider, HomeDiscoverySlot)
    case albums(MusicProvider), artists(MusicProvider)

    var provider: MusicProvider {
        switch self {
        case .daily(let provider), .liked(let provider), .discovery(let provider, _),
             .albums(let provider), .artists(let provider): return provider
        }
    }

    var title: String {
        switch self {
        case .daily(let provider): return AggregateProviderHome.dailyTitle(of: provider)
        case .liked: return String(localized: "根据你喜爱的歌曲推荐")
        case .discovery(let provider, let slot): return provider.homeTitle(for: slot)
        case .albums: return String(localized: "新碟上架")
        case .artists: return String(localized: "推荐歌手")
        }
    }
}

/// The full content of one section of the aggregated home page: songs as a
/// playlist page, anything else as a grid.
struct AggregatePageView: View {
    let page: AggregatePage
    @ObservedObject private var model = AggregateHomeModel.shared

    private var home: AggregateProviderHome? { model.home(of: page.provider) }

    private var songs: [Track]? {
        switch page {
        case .daily: return home?.daily ?? []
        case .liked: return home?.suggestions.likedTracks ?? []
        case .discovery(let provider, let slot):
            guard provider.showsSongRows(slot) else { return nil }
            if case .songs(let tracks) = home?.discovery.contents[slot] { return tracks }
            return []
        case .albums, .artists: return nil
        }
    }

    var body: some View {
        Group {
            if let songs {
                AggregateSongsPage(page: page, home: home, tracks: songs)
            } else {
                grid
            }
        }
        .panelRefresh(key: "aggregate-page:\(page):\(home?.id ?? "")") { force in
            model.sync()
            await home?.load(force: force)
        }
    }

    private var grid: some View {
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.component) {
                HStack(spacing: Theme.Spacing.control) {
                    PlatformMark(provider: page.provider, size: 32)
                    Text(page.title).font(Theme.Typography.detailTitle).lineLimit(1)
                }
                CardGrid { cards }
                PlayerClearanceSpacer()
            }
            .padding(.horizontal, Theme.Layout.contentInset)
            .padding(.top, Theme.Layout.contentInset)
        }
        .navigationTitle(page.title)
    }

    @ViewBuilder
    private var cards: some View {
        switch page {
        case .albums:
            ForEach(home?.albums ?? []) { album in
                NavigationLink(value: Destination.album(album.id)) {
                    CoverCardBody(coverURL: album.picUrl?.resizedImageURL(384), title: album.name, subtitle: album.artistName)
                }
                .buttonStyle(.cardPress)
            }
        case .artists:
            ForEach(home?.artists ?? []) { artist in
                NavigationLink(value: Destination.artist(artist.id)) { ProfileDetailArtistCardBody(artist: artist) }
                    .buttonStyle(.cardPress)
            }
        case .discovery(_, let slot):
            ForEach(home?.playlists(in: slot) ?? []) { playlist in
                NavigationLink(value: Destination.playlist(playlist.id)) {
                    PlaylistCoverCard(playlist: playlist, subtitle: playlist.copywriter ?? playlist.creator?.nickname)
                }
                .buttonStyle(.cardPress)
            }
        case .daily, .liked:
            EmptyView()
        }
    }
}

/// A recommended song list, laid out exactly like a playlist.
private struct AggregateSongsPage: View {
    let page: AggregatePage
    let home: AggregateProviderHome?
    let tracks: [Track]
    @State private var filter = ""
    @State private var sort: MusicLibrarySort = .original
    @State private var searchFocused = false
    private let player = PlayerService.shared

    init(page: AggregatePage, home: AggregateProviderHome?, tracks: [Track]) {
        self.page = page
        self.home = home
        self.tracks = tracks
    }

    private var isDaily: Bool { if case .daily = page { return true } else { return false } }

    private var isLoading: Bool {
        guard tracks.isEmpty, let home else { return false }
        switch page {
        case .daily: return home.isLoadingDaily
        case .liked: return home.suggestions.isLoading
        default: return home.discovery.isLoading
        }
    }

    private var error: String? {
        switch page {
        case .daily: return home?.dailyError
        case .liked: return home?.suggestions.likedError
        case .discovery(_, let slot):
            return home?.discovery.failedSlots.contains(slot) == true ? String(localized: "推荐加载失败，请重试") : nil
        case .albums, .artists: return nil
        }
    }

    var body: some View {
        let displayed = sort.tracks(tracks, matching: filter)
        SongCollectionSplitPage(alphabetIndex: sort.alphabetIndexData(for: displayed, filter: filter), onRequestAlphabetSort: { sort = .song }) {
            if isLoading {
                MusicLibraryHeaderSkeleton(showsSaveButton: false)
            } else {
                header(displayed)
            }
        } content: {
            if isLoading {
                MusicLibraryLoadingView()
            } else if tracks.isEmpty, let error {
                ErrorStateView(message: error) { Task { await home?.load(force: true) } }
                    .frame(minHeight: 300)
            } else if tracks.isEmpty {
                EmptyStateView(icon: "music.note.list", title: "暂无推荐歌曲").frame(minHeight: 300)
            } else if displayed.isEmpty {
                EmptyStateView(icon: "magnifyingglass", title: "没有匹配的歌曲",
                               subtitle: "试试其他歌名、歌手或专辑")
                    .frame(minHeight: 180)
            } else {
                MusicTrackPanel(
                    tracks: displayed,
                    showsLikeButton: true,
                    recommendationContext: isDaily && page.provider.supports(.recommendationFeedback) ? .daily : nil,
                    onRecommendationReduced: { home?.replaceDaily($0, with: $1) }
                )
            }
        }
        .loadingCrossfade(isLoading)
        .environment(\.isRecommendationSurface, true)
        .phoneCoverFlow(title: page.title, tracks: tracks, isLoading: isLoading && error == nil, cover: nil, source: .none, context: nil)
        .modifier(DetailArtworkBackground(artworkURL: tracks.first?.album.picUrl))
        .musicLibraryNavigationTitle(page.title, enabled: true)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    private func header(_ displayed: [Track]) -> some View {
        PlaylistHeader(
            artworkURL: tracks.first?.album.picUrl,
            title: page.title,
            subtitle: page.provider.name,
            avatarURL: nil,
            metadataText: [String(localized: "\(tracks.count) 首歌曲"), isDaily ? page.provider.descriptor.dailySongsRefreshNote : nil]
                .compactMap { $0 }.joined(separator: " · "),
            filter: $filter, searchFocused: $searchFocused,
            searchPlaceholder: String(localized: "在推荐中搜索")
        ) {
            PlaylistPrimaryActions(
                isSaved: false, canSave: false, canPlay: !displayed.isEmpty, isSaving: false,
                onToggleSaved: {},
                onPlayAll: { player.play(tracks: displayed, source: .none, isRecommendation: true) },
                showsSaveButton: false
            ) {
                Menu {
                    Menu {
                        Picker("排序方式", selection: $sort) {
                            ForEach(MusicLibrarySort.allCases, id: \.self) { order in
                                Text(LocalizedStringKey(order.rawValue)).tag(order)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: { Label("排序方式", systemImage: "arrow.up.arrow.down") }
                    DownloadCollectionButton(tracks: tracks, owner: "aggregate:\(page):\(SidebarResources.dailyPeriod())",
                                             name: page.title, enabled: !tracks.isEmpty, menuPresentation: true)
                } label: { PlaylistMoreLabel() }
                .accessibilityLabel("更多操作")
            }
        }
    }
}
