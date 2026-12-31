import Combine
import SwiftUI

@MainActor
private final class SongCollectionChromeSettings: ObservableObject {
    static let shared = SongCollectionChromeSettings()
    @Published private(set) var alphabetIndexBarEnabled: Bool
    #if os(iOS)
    @Published private(set) var enhancedFeaturesEnabled: Bool
    @Published private(set) var iosBottomBarStyle: IOSBottomBarStyle
    #endif

    private init() {
        let s = SettingsManager.shared
        alphabetIndexBarEnabled = s.alphabetIndexBarEnabled
        #if os(iOS)
        enhancedFeaturesEnabled = s.enhancedFeaturesEnabled
        iosBottomBarStyle = s.iosBottomBarStyle
        #endif
        s.$alphabetIndexBarEnabled.removeDuplicates().assign(to: &$alphabetIndexBarEnabled)
        #if os(iOS)
        s.$enhancedFeaturesEnabled.removeDuplicates().assign(to: &$enhancedFeaturesEnabled)
        s.$iosBottomBarStyle.removeDuplicates().assign(to: &$iosBottomBarStyle)
        #endif
    }
}

/// Measured geometry passed to a collection header when it occupies the fixed
/// left column of `SongCollectionSplitPage` on wide windows (Mac & iPad).
struct DetailSidebarLayout: Equatable {
    let width: CGFloat
    let availableHeight: CGFloat
}

private struct DetailSidebarLayoutKey: EnvironmentKey {
    static let defaultValue: DetailSidebarLayout? = nil
}

extension EnvironmentValues {
    var detailSidebarLayout: DetailSidebarLayout? {
        get { self[DetailSidebarLayoutKey.self] }
        set { self[DetailSidebarLayoutKey.self] = newValue }
    }
}

/// Shared two-column default layout for playlist, album, and library song pages.
///
/// - On wide windows (Mac & iPad, `!phoneLayout.isEnabled`): fixed left info
///   column (search bar at top, artwork/metadata/actions centered vertically)
///   beside an independently scrolling song list on the right whose column count
///   adapts automatically to the right pane's own width.
/// - On compact windows & iPhone (`phoneLayout.isEnabled`): preserves the
///   single vertical scroll layout with the hero above the tracks.
struct SongCollectionSplitPage<Sidebar: View, Content: View>: View {
    var phoneLayout = PhonePageLayout()
    @ObservedObject private var settings = SongCollectionChromeSettings.shared
    private let callerFile: StaticString
    private let callerLine: UInt
    var alphabetIndex: AlphabetIndexData? = nil
    var onRequestAlphabetSort: (() -> Void)? = nil
    @State private var locateTarget: TrackLocateTarget?
    @State private var pendingAlphabetLetter: String?
    @State private var pendingJumpTask: Task<Void, Never>?
    @State private var pendingLocateTask: Task<Void, Never>?
    @ViewBuilder var sidebar: () -> Sidebar
    @ViewBuilder var content: () -> Content

    private var activeAlphabetIndex: AlphabetIndexData? {
        guard settings.alphabetIndexBarEnabled, let alphabetIndex, alphabetIndex.isEnabled else { return nil }
        return alphabetIndex
    }

    private var phoneLocateBottomPadding: CGFloat {
        #if os(iOS)
        let isSafariCompact = settings.enhancedFeaturesEnabled && settings.iosBottomBarStyle == .safariCompact
        if isSafariCompact {
            return 82
        }
        if #available(iOS 26.0, *) {
            // Native TabView + tabViewBottomAccessory already insets this view's bottom safe area.
            return 16
        }
        return 128
        #else
        return 20
        #endif
    }

    init(alphabetIndex: AlphabetIndexData? = nil,
         onRequestAlphabetSort: (() -> Void)? = nil,
         file: StaticString = #fileID, line: UInt = #line,
         @ViewBuilder sidebar: @escaping () -> Sidebar,
         @ViewBuilder content: @escaping () -> Content) {
        self.alphabetIndex = alphabetIndex
        self.onRequestAlphabetSort = onRequestAlphabetSort
        self.callerFile = file
        self.callerLine = line
        self.sidebar = sidebar
        self.content = content
    }

    /// Sidebar width scales gently with the window while staying wide enough for
    /// the three-button action bar (min ~252pt inner) and leaving room on the
    /// right for single- or two-column song rows.
    static func sidebarWidth(for totalWidth: CGFloat) -> CGFloat {
        guard totalWidth.isFinite, totalWidth > 0 else { return 340 }
        let proportional = (totalWidth * 0.32).rounded()
        let preferred = min(384, max(312, proportional))
        // Keep the right list usable even during narrow resize transition frames.
        return min(preferred, max(280, (totalWidth * 0.45).rounded()))
    }

    private func handleAlphabetSelect(_ letter: String, indexData: AlphabetIndexData, using proxy: ScrollViewProxy) {
        if indexData.requiresAlphabetSort, let onRequestAlphabetSort {
            pendingJumpTask?.cancel()
            pendingLocateTask?.cancel()
            let isFirstAutoSwitch = pendingAlphabetLetter == nil
            pendingAlphabetLetter = letter
            onRequestAlphabetSort()
            if isFirstAutoSwitch {
                ToastCenter.shared.show(String(localized: "已按歌曲名排序并定位到 \(letter)"))
            }
            return
        }
        pendingJumpTask?.cancel()
        pendingLocateTask?.cancel()
        if let rowID = indexData.scrollTarget(for: letter) {
            proxy.scrollTo(rowID, anchor: .top)
        }
    }

    private func flushPendingAlphabetJump(indexData: AlphabetIndexData?, using proxy: ScrollViewProxy) {
        guard let letter = pendingAlphabetLetter,
              let indexData,
              !indexData.requiresAlphabetSort else { return }
        pendingAlphabetLetter = nil
        pendingJumpTask?.cancel()
        guard let rowID = indexData.scrollTarget(for: letter) else { return }
        proxy.scrollTo(rowID, anchor: .top)
        pendingJumpTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            proxy.scrollTo(rowID, anchor: .top)
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            proxy.scrollTo(rowID, anchor: .top)
        }
    }

    private func locate(_ target: TrackLocateTarget, using proxy: ScrollViewProxy) {
        pendingJumpTask?.cancel()
        pendingLocateTask?.cancel()
        withAnimation(.easeInOut(duration: 0.35)) {
            proxy.scrollTo(target.rowID, anchor: .center)
        }
        TrackLocateCoordinator.shared.pulse(trackID: target.trackID)
        pendingLocateTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(target.rowID, anchor: .center)
            }
        }
    }

    var body: some View {
        if phoneLayout.isEnabled {
            ScrollViewReader { scrollProxy in
                ScenePreservingScrollView(showsIndicators: activeAlphabetIndex == nil, file: callerFile, line: callerLine) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                        sidebar()
                        content()
                            .padding(.trailing, activeAlphabetIndex != nil ? 24 : 0)
                        PlayerClearanceSpacer()
                    }
                }
                #if os(iOS)
                .scrollDismissesKeyboard(.interactively)
                #endif
                .onPreferenceChange(TrackLocateCandidateKey.self) { locateTarget = $0 }
                .onChange(of: activeAlphabetIndex) { newIndex in
                    flushPendingAlphabetJump(indexData: newIndex, using: scrollProxy)
                }
                #if DEBUG && targetEnvironment(simulator)
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("Coda.simTapAlphabetLetter"))) { note in
                    if let letter = note.object as? String, let indexData = activeAlphabetIndex {
                        handleAlphabetSelect(letter, indexData: indexData, using: scrollProxy)
                    }
                }
                #endif
                .overlay(alignment: .trailing) {
                    if let indexData = activeAlphabetIndex {
                        AlphabetIndexBar(letters: indexData.letters) { letter in
                            handleAlphabetSelect(letter, indexData: indexData, using: scrollProxy)
                        }
                        .padding(.trailing, 4)
                        .padding(.top, 96)
                        .padding(.bottom, phoneLocateBottomPadding + 52)
                        .zIndex(2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let target = locateTarget {
                        LocatePlayingTrackButton {
                            locate(target, using: scrollProxy)
                        }
                        .padding(.trailing, activeAlphabetIndex != nil ? 42 : 16)
                        .padding(.bottom, phoneLocateBottomPadding)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(AppAnimation.quick, value: locateTarget)
                .onDisappear {
                    pendingJumpTask?.cancel()
                    pendingLocateTask?.cancel()
                }
            }
        } else {
            GeometryReader { geometry in
                let leftWidth = Self.sidebarWidth(for: geometry.size.width)
                let rightWidth = max(1, geometry.size.width - leftWidth)
                #if os(macOS)
                let bottomClearance = LandscapeChromeBar.clearance
                #else
                // iPad wide windows already reserve bottom bar clearance via
                // IPadPlayerContentInset.
                let bottomClearance: CGFloat = 0
                #endif
                let sidebarHeight = max(200, geometry.size.height - bottomClearance)

                HStack(alignment: .top, spacing: 0) {
                    sidebar()
                        .environment(\.detailSidebarLayout,
                                     DetailSidebarLayout(width: leftWidth, availableHeight: sidebarHeight))
                        .frame(width: leftWidth, height: sidebarHeight, alignment: .top)
                        .padding(.bottom, bottomClearance)

                    ScrollViewReader { scrollProxy in
                        ScenePreservingScrollView(showsIndicators: activeAlphabetIndex == nil, file: callerFile, line: callerLine) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                                content()
                                    .padding(.trailing, activeAlphabetIndex != nil ? 30 : 0)
                                PlayerClearanceSpacer()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        #if os(iOS)
                        .scrollDismissesKeyboard(.interactively)
                        #endif
                        .environment(\.musicLibraryContentWidth, rightWidth - (activeAlphabetIndex != nil ? 30 : 0))
                        .frame(width: rightWidth, height: geometry.size.height, alignment: .top)
                        .onPreferenceChange(TrackLocateCandidateKey.self) { locateTarget = $0 }
                        .onChange(of: activeAlphabetIndex) { newIndex in
                            flushPendingAlphabetJump(indexData: newIndex, using: scrollProxy)
                        }
                        .overlay(alignment: .trailing) {
                            if let indexData = activeAlphabetIndex {
                                AlphabetIndexBar(letters: indexData.letters) { letter in
                                    handleAlphabetSelect(letter, indexData: indexData, using: scrollProxy)
                                }
                                .padding(.trailing, 8)
                                .padding(.vertical, 24)
                                .zIndex(2)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if let target = locateTarget {
                                LocatePlayingTrackButton {
                                    locate(target, using: scrollProxy)
                                }
                                .padding(.trailing, activeAlphabetIndex != nil ? 48 : 20)
                                .padding(.bottom, bottomClearance + 20)
                                .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .animation(AppAnimation.quick, value: locateTarget)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            }
        }
    }
}
