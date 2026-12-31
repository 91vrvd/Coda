import Combine
import SwiftUI

/// Focused settings slice for `LibraryView` so unrelated writes (EQ, Bluetooth,
/// lyrics, etc.) never trigger a full diff of 100+ playlists on the Library tab.
@MainActor
private final class LibraryChromeSettings: ObservableObject {
    static let shared = LibraryChromeSettings()

    @Published private(set) var enhancedFeaturesEnabled: Bool
    @Published private(set) var socialDiscoveryEnabled: Bool
    @Published private(set) var localAudioLibraryEnabled: Bool
    @Published private(set) var localPlaylistsEnabled: Bool

    private init() {
        let s = SettingsManager.shared
        enhancedFeaturesEnabled = s.enhancedFeaturesEnabled
        socialDiscoveryEnabled = s.socialDiscoveryEnabled
        localAudioLibraryEnabled = s.localAudioLibraryEnabled
        localPlaylistsEnabled = s.localPlaylistsEnabled

        s.$enhancedFeaturesEnabled.removeDuplicates().assign(to: &$enhancedFeaturesEnabled)
        s.$socialDiscoveryEnabled.removeDuplicates().assign(to: &$socialDiscoveryEnabled)
        s.$localAudioLibraryEnabled.removeDuplicates().assign(to: &$localAudioLibraryEnabled)
        s.$localPlaylistsEnabled.removeDuplicates().assign(to: &$localPlaylistsEnabled)
    }
}

// The same library page is used by phone tabs and compact windows.

struct LibraryView: View {
    @Binding var showLogin: Bool
    @Environment(\.openDestination) private var openDestination
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var aggregate = AggregateMode.shared
    @ObservedObject private var librarySettings = LibraryChromeSettings.shared
    @State private var showSettings = false
    @State private var showLibraryVisibility = false
    @AppStorage(HostFeature.podcastLibrary.key) private var podcastsEnabled = true

    var phoneLayout = PhonePageLayout()
    private var isPhone: Bool { phoneLayout.isEnabled }

    var body: some View {
        libraryPage
        .textCase(nil)
        .appTabRootNavigationTitle(String(localized: "音乐库"))
        // Do NOT include `account.libraryRevision` in the key: finishing a refresh increments
        // `libraryRevision`, which previously cancelled & re-triggered the refresh task itself.
        .panelRefresh(key: "ios-library:\(account.sessionRevision):\(SidebarResources.playbackRevision)") { force in
            async let saved: Void = AggregateCollections.shared.refresh(force: force)
            await refresh(force: force)
            await saved
        }
        .task(id: account.authenticatedAccountID) {
            guard account.isLoggedIn, account.userPlaylists.isEmpty, !account.isRefreshingLibrary else { return }
            await account.refreshLibrary(force: true)
        }
        .toolbar {
            if isPhone {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheetHost(
                onDismiss: { showSettings = false },
                onExternalDestination: { destination in
                    showSettings = false
                    openDestination(destination)
                }
            )
            .onReceive(NotificationCenter.default.publisher(for: .codaDismissSettingsForBackgroundAdjust)) { _ in
                showSettings = false
            }
        }
        .sheet(isPresented: $showLibraryVisibility) {
            LibraryVisibilitySheet()
                .environmentObject(account)
        }
    }

    private func refresh(force: Bool) async {
        // Always refresh playlists for the active + aggregated platforms (including NetEase on iPhone);
        // never skip `refreshLibrary` just because the provider also supports profile statistics.
        await account.refreshLibrary(force: force || account.userPlaylists.isEmpty)
        if account.provider.supports(.collectionArtists)
            || (isPhone && account.provider.supports(.profileStatistics) && account.authenticatedAccountID != nil) {
            await account.refreshSublists(force: force)
        }
    }

    private var libraryPage: some View {
        let entries = LibraryAccountEntry.enabled
        return ProfileDetailPage(artworkBackdropURL: isPhone ? nil : entries.first?.avatarURL,
                                 usesArtworkBackdrop: !isPhone) {
            // Its own stack, so the title can lift it on phone/compact; same spacing as the page's.
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                // The section spacing, then the account header's top padding.
                AppTabRootTitleHeader(pageGapBelow: Theme.Spacing.section + Theme.Spacing.component)
                accountHeader
                    .padding(.horizontal, phoneLayout.contentInset)
                    .padding(.top, Theme.Spacing.component)
                if librarySettings.localAudioLibraryEnabled {
                    LocalAudioLibrarySection()
                        .padding(.horizontal, phoneLayout.contentInset)
                }
                if librarySettings.localPlaylistsEnabled {
                    LocalPlaylistsLibrarySection()
                        .padding(.horizontal, phoneLayout.contentInset)
                }
                LocalFavoritesLibrarySection()
                    .padding(.horizontal, phoneLayout.contentInset)
                if !aggregate.providers.isEmpty { AggregateLibrarySections() }
                PlayerClearanceSpacer()
            }
            .appTabRootTitleLift()
        }
    }

    private var accountHeader: some View {
        LibraryAccountHeader(
            entries: LibraryAccountEntry.enabled,
            hasCloud: aggregate.hasCloud,
            onLogin: { showLogin = true },
            onCloud: { openPhoneShortcut(.cloud) },
            onRecents: { openPhoneShortcut(.recents, requiresLogin: false) },
            onDownloads: { openPhoneShortcut(.downloaded, requiresLogin: false) },
            extras: profileExtras
        )
    }

    private func openPhoneShortcut(_ destination: Destination, requiresLogin: Bool = true) {
        if requiresLogin && !account.hasAuthCookie {
            showLogin = true
        } else {
            openDestination(destination)
        }
    }

    private var profileExtras: [LibraryShortcut] {
        var extras: [LibraryShortcut] = []
        if !aggregate.providers.isEmpty {
            extras.append(LibraryShortcut(title: String(localized: "我的收藏"), icon: "star") {
                openPhoneShortcut(.collections, requiresLogin: false)
            })
        }
        if account.provider.supports(.playRanking), isPhone {
            extras.append(LibraryShortcut(title: String(localized: "播放排行"), icon: "chart.bar") {
                openPhoneShortcut(.playRanking)
            })
        }
        if podcastsEnabled && account.isLoggedIn(on: .netease) {
            extras.append(LibraryShortcut(title: String(localized: "网易云播客"), icon: "dot.radiowaves.left.and.right") {
                openPhoneShortcut(.neteasePodcasts, requiresLogin: false)
            })
        }
        extras.append(LibraryShortcut(title: String(localized: "听歌报告"), icon: "chart.pie") {
            openPhoneShortcut(.listeningReport, requiresLogin: false)
        })
        if librarySettings.enhancedFeaturesEnabled && librarySettings.socialDiscoveryEnabled {
            extras.append(LibraryShortcut(title: String(localized: "动态与关注"), icon: "sparkles.rectangle.stack") {
                openPhoneShortcut(.socialFeed, requiresLogin: false)
            })
        }
        extras.append(LibraryShortcut(title: String(localized: "管理歌单与分区显示"), icon: "eye") {
            showLibraryVisibility = true
        })
        return extras
    }
}

/// Hands the settings sheet a navigation action that stays equal across body
/// passes. The router is held here, not as `LibraryView`'s own `@State`:
/// `LibraryView` is a tab root rebuilt on every window body pass, and a fresh
/// reference-typed initial value made each copy differ from the last. The
/// iOS 26 TabView then reconfigured itself on every pass, swapping in a new,
/// still empty mini player accessory, so opening the player found no zoom
/// source and grew it out of the middle of the screen.
struct SettingsSheetHost: View {
    let onDismiss: () -> Void
    let onExternalDestination: (Destination) -> Void

    var body: some View {
        NavigationStack {
            SettingsView()
                .navigationTitle("设置")
                .navigationDestination(for: Destination.self) { destination in
                    if case .settings(let page) = destination {
                        SettingsPageView(page: page)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成", action: onDismiss)
                    }
                }
        }
        .modifier(SettingsDestinationRouting(handler: onExternalDestination))
    }
}

private struct SettingsDestinationRouting: ViewModifier {
    let handler: (Destination) -> Void
    @State private var router = DestinationRouter()

    func body(content: Content) -> some View {
        content.environment(\.openDestination, router.action(handler))
    }
}
