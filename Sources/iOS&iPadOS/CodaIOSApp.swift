import SwiftUI
import Intents
import CodaCore

@main
struct CodaIOSApp: App {
    @UIApplicationDelegateAdaptor(DownloadAppDelegate.self) private var downloadDelegate
    @ObservedObject private var rootAppearance = IOSAppRootAppearance.shared
    var body: some Scene {
        WindowGroup {
            IOSMainWindow()
                .preferredColorScheme(rootAppearance.colorScheme)
                .onOpenURL { url in
                    let scheme = url.scheme?.lowercased()
                    if scheme == "coda-widget" {
                        WidgetSyncBridge.shared.handleWidgetOpenURL(url)
                        return
                    }
                    guard scheme == "coda" else { return }
                    let host = (url.host ?? "").lowercased()
                    if host == "nowplaying" || host == "player" {
                        SiriPlaybackBridge.shared.openNowPlayingIfActive()
                    } else if host == "listen-together" {
                        ListenTogetherService.shared.handleInviteURL(url)
                    } else if host == "settings" {
                        NotificationCenter.default.post(name: Notification.Name("Coda.showSettings"), object: nil)
                    }
                }
        }
    }
}

final class DownloadAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        RunLog.recordLaunch()
        CodaMemoryPressure.installObservers()
        // Defer hardware/scene observers past `didFinishLaunching` so sandboxed containers
        // (e.g. zContainer / LiveContainer on iOS 16–27) finish hooking UIWindowScene before activation.
        DispatchQueue.main.async {
            CrashReportManager.shared.install()
            PerformanceMonitor.shared.start()
            ShakeOrientationController.shared.activate()
            FoliaExternalDisplayController.shared.activate()
            #if canImport(ActivityKit)
            if #available(iOS 16.2, *) {
                WidgetSyncBridge.shared.onLiveActivitySnapshot = { snapshot in
                    CodaPlaybackLiveActivityManager.shared.apply(snapshot)
                }
            }
            #endif
            WidgetSyncBridge.shared.start()
            ControlCenterMediaSuggestionService.shared.start()
        }
        return true
    }

    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        if intent is INPlayMediaIntent {
            return PlayMediaIntentHandler()
        }
        return nil
    }

    func application(_ application: UIApplication,
                     continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any UIUserActivityRestoring]?) -> Void) -> Bool {
        SiriPlaybackBridge.shared.openNowPlayingIfActive()
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        OfflineDownloadEvents.handleBackgroundSession(identifier: identifier, completion: completionHandler)
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        ShakeOrientationController.supportedOrientations
    }
}

// MARK: - Lock Screen Live Activity Manager (Interactive Mode / Shuffle / Playlist / Like)

#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.2, *)
@MainActor
final class CodaPlaybackLiveActivityManager {
    static let shared = CodaPlaybackLiveActivityManager()
    private var currentActivity: Activity<CodaPlaybackActivityAttributes>?

    private init() {
        currentActivity = Activity<CodaPlaybackActivityAttributes>.activities.first
    }

    func apply(_ snapshot: WidgetSyncBridge.LiveActivitySnapshot) {
        let shouldShow = snapshot.isEnabled
            && !snapshot.title.isEmpty
            && snapshot.title != "暂无播放"
            && ActivityAuthorizationInfo().areActivitiesEnabled

        guard shouldShow else {
            endAll()
            return
        }

        let state = CodaPlaybackActivityAttributes.ContentState(
            title: snapshot.title,
            artist: snapshot.artist,
            playlistTitle: snapshot.playlistTitle,
            isPlaying: snapshot.isPlaying,
            playbackModeRaw: snapshot.playbackModeRaw,
            playbackModeShortTitle: snapshot.playbackModeShortTitle,
            playbackModeSymbol: snapshot.playbackModeSymbol,
            liked: snapshot.liked,
            elapsed: snapshot.elapsed,
            duration: snapshot.duration,
            updatedAt: Date()
        )
        let content = ActivityContent(state: state, staleDate: nil)

        if let activity = currentActivity ?? Activity<CodaPlaybackActivityAttributes>.activities.first {
            currentActivity = activity
            Task {
                await activity.update(content)
            }
        } else {
            do {
                currentActivity = try Activity<CodaPlaybackActivityAttributes>.request(
                    attributes: CodaPlaybackActivityAttributes(appName: "Coda"),
                    content: content,
                    pushType: nil
                )
            } catch {
                // System may refuse when Live Activities are disabled or app is suspended in background.
            }
        }
    }

    private func endAll() {
        let existing = Activity<CodaPlaybackActivityAttributes>.activities
        currentActivity = nil
        guard !existing.isEmpty else { return }
        Task {
            for activity in existing {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
#endif

// MARK: - CarPlay

import CarPlay
import UIKit

/// CarPlay template scene delegate — instantiated automatically by UIApplicationSceneManifest in Info.plist.
/// It just forwards the connect/disconnect callbacks into `CarPlayConnector` inside CodaCore;
/// the app target itself stays as a thin bridge and owns no CarPlay logic of its own.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {}

extension CarPlaySceneDelegate {
    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        CarPlayConnector.shared.didConnect(
            interfaceController: interfaceController,
            window: scene.carWindow
        )
    }

    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController
    ) {
        CarPlayConnector.shared.didDisconnect()
    }
}

// MARK: - Shortcuts / Siri App Intents (ported from Heartbeat)

import AppIntents

struct CodaPlaylistEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "歌单" }
    static var defaultQuery = CodaPlaylistEntityQuery()

    let id: Int
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct CodaPlaylistEntityQuery: EntityStringQuery {
    func entities(for identifiers: [Int]) async throws -> [CodaPlaylistEntity] {
        let playlists = await SiriPlaybackBridge.shared.playlists()
        return identifiers.compactMap { id in
            playlists.first(where: { $0.id == id }).map { CodaPlaylistEntity(id: $0.id, name: $0.name) }
        }
    }

    func entities(matching string: String) async throws -> [CodaPlaylistEntity] {
        let playlists = await SiriPlaybackBridge.shared.playlists()
        let spoken = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return playlists.map { CodaPlaylistEntity(id: $0.id, name: $0.name) } }
        let exact = playlists.filter { $0.name == spoken }
        if !exact.isEmpty { return exact.map { CodaPlaylistEntity(id: $0.id, name: $0.name) } }
        return playlists
            .filter { $0.name.localizedCaseInsensitiveContains(spoken) || spoken.localizedCaseInsensitiveContains($0.name) }
            .map { CodaPlaylistEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [CodaPlaylistEntity] {
        await SiriPlaybackBridge.shared.playlists().map { CodaPlaylistEntity(id: $0.id, name: $0.name) }
    }
}

struct ResumePlaybackIntent: AppIntent {
    static var title: LocalizedStringResource { "继续播放" }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await SiriPlaybackBridge.shared.resume())")
    }
}

struct PausePlaybackIntent: AppIntent {
    static var title: LocalizedStringResource { "暂停播放" }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(SiriPlaybackBridge.shared.pause())")
    }
}

struct NextTrackIntent: AppIntent {
    static var title: LocalizedStringResource { "下一首" }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(SiriPlaybackBridge.shared.next())")
    }
}

struct PreviousTrackIntent: AppIntent {
    static var title: LocalizedStringResource { "上一首" }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(SiriPlaybackBridge.shared.previous())")
    }
}

struct PlayDailyRecommendationsIntent: AppIntent {
    static var title: LocalizedStringResource { "播放每日推荐" }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await SiriPlaybackBridge.shared.playDailyRecommendations())")
    }
}

struct PlayLikedSongsShuffledIntent: AppIntent {
    static var title: LocalizedStringResource { "随机播放我喜欢的音乐" }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await SiriPlaybackBridge.shared.playLikedSongs(shuffle: true))")
    }
}

struct PlayLikedSongsInOrderIntent: AppIntent {
    static var title: LocalizedStringResource { "顺序播放我喜欢的音乐" }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await SiriPlaybackBridge.shared.playLikedSongs(shuffle: false))")
    }
}

struct PlayPlaylistIntent: AppIntent {
    static var title: LocalizedStringResource { "播放歌单" }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "歌单")
    var playlist: CodaPlaylistEntity

    static var parameterSummary: some ParameterSummary {
        Summary("播放歌单 \(\.$playlist)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await SiriPlaybackBridge.shared.playPlaylist(id: playlist.id, name: playlist.name))")
    }
}

struct ToggleChorusPreviewIntent: AppIntent {
    static var title: LocalizedStringResource { "切换高潮速听连播" }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(SiriPlaybackBridge.shared.toggleChorusPreview())")
    }
}
