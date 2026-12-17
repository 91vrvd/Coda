import Combine
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Dedicated External Display / AirPlay Screen Mirroring Stage Manager.
///
/// - On **iOS**: listens for Apple TV / AirPlay Screen Mirroring / HDMI external display
///   connections and mounts a dedicated chromeless 16:9 full-screen `UIWindow` rendering
///   the live 19-mode Folia WebGL stage on the TV while leaving the iPhone free for browsing.
/// - On **macOS**: offers a one-tap dedicated chromeless Folia stage window that opens
///   full-screen on any connected AirPlay TV / external display (or main display fallback).
/// - Zero GPU, timers, or WebViews allocated while inactive.
@MainActor
public final class FoliaExternalDisplayController: ObservableObject {
    public static let shared = FoliaExternalDisplayController()

    @Published public private(set) var isExternalDisplayConnected = false
    @Published public private(set) var isProjectingOnExternalDisplay = false
    @Published public private(set) var externalDisplaySummary: String?

    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var isActivated = false

    #if os(iOS)
    private var externalWindow: UIWindow?
    #else
    private var externalWindow: NSWindow?
    private var windowCloseObserver: NSObjectProtocol?
    #endif

    private init() {}

    public func activate() {
        guard !isActivated else { return }
        isActivated = true

        #if os(iOS)
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UIScreen.didConnectNotification,
            UIScreen.didDisconnectNotification,
            UIScene.willConnectNotification,
            UIScene.didDisconnectNotification,
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcileExternalDisplay()
                }
            }
            observers.append(token)
        }

        SettingsManager.shared.$foliaExternalDisplayEnabled
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcileExternalDisplay()
                }
            }
            .store(in: &cancellables)

        reconcileExternalDisplay()
        #else
        let token = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshMacScreenStatus()
            }
        }
        observers.append(token)
        refreshMacScreenStatus()
        #endif
    }

    #if os(iOS)
    func reconcileExternalDisplay() {
        let scenes = UIApplication.shared.connectedScenes
        // Avoid probing UIScreen.screens before any UIWindowScene has attached (prevents
        // early-launch crashes inside container runtimes like zContainer on iOS 27).
        guard !scenes.isEmpty else { return }

        let externalScene = scenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.session.role == .windowExternalDisplayNonInteractive }

        let secondaryScreen: UIScreen? = {
            if let externalScene { return externalScene.screen }
            let screens = UIScreen.screens
            return screens.count > 1 ? screens.last : nil
        }()

        guard let screen = secondaryScreen else {
            isExternalDisplayConnected = false
            externalDisplaySummary = nil
            teardownExternalWindow()
            FoliaCastServer.shared.syncExternalDisplayProjection(connected: false)
            return
        }

        isExternalDisplayConnected = true
        let pxW = Int(screen.nativeBounds.width.rounded())
        let pxH = Int(screen.nativeBounds.height.rounded())
        externalDisplaySummary = "已连接外接大屏（\(max(pxW, pxH)) × \(min(pxW, pxH))）"
        FoliaCastServer.shared.syncExternalDisplayProjection(connected: true)

        guard SettingsManager.shared.foliaExternalDisplayEnabled else {
            teardownExternalWindow()
            return
        }

        if externalWindow == nil {
            let window: UIWindow
            if let externalScene {
                window = UIWindow(windowScene: externalScene)
            } else {
                window = UIWindow(frame: screen.bounds)
                window.screen = screen
            }
            window.backgroundColor = .black
            let host = UIHostingController(rootView: FoliaExternalStageView())
            host.view.backgroundColor = .black
            window.rootViewController = host
            window.isHidden = false
            externalWindow = window
            isProjectingOnExternalDisplay = true
            RunLog.info(.playback, "已在外接电视 / 屏幕镜像上开启独立全屏 Folia 动态歌词舞台")
        }
    }

    private func teardownExternalWindow() {
        guard let window = externalWindow else {
            isProjectingOnExternalDisplay = false
            return
        }
        window.isHidden = true
        window.rootViewController = nil
        externalWindow = nil
        isProjectingOnExternalDisplay = false
    }
    #else
    public func refreshMacScreenStatus() {
        let screens = NSScreen.screens
        if screens.count > 1, let ext = screens.last {
            isExternalDisplayConnected = true
            let w = Int((ext.frame.width * ext.backingScaleFactor).rounded())
            let h = Int((ext.frame.height * ext.backingScaleFactor).rounded())
            externalDisplaySummary = "\(ext.localizedName)（\(w) × \(h)）"
        } else {
            isExternalDisplayConnected = false
            externalDisplaySummary = nil
        }
    }

    public func toggleMacStageWindow() {
        if externalWindow != nil {
            closeMacStageWindow()
        } else {
            openMacStageWindow()
        }
    }

    public func openMacStageWindow() {
        refreshMacScreenStatus()
        if let existing = externalWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let targetScreen = NSScreen.screens.count > 1 ? NSScreen.screens.last! : (NSScreen.main ?? NSScreen.screens.first)
        let frame = targetScreen?.frame ?? NSRect(x: 120, y: 120, width: 1280, height: 720)
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false,
            screen: targetScreen
        )
        window.title = "Folia 动态歌词大屏舞台"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .black
        window.collectionBehavior = [.fullScreenPrimary, .managed]
        window.isReleasedWhenClosed = false

        let host = NSHostingView(rootView: FoliaExternalStageView())
        window.contentView = host
        window.setFrame(frame, display: true)
        window.makeKeyAndOrderFront(nil)

        if let observer = windowCloseObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.cleanupClosedMacWindow()
            }
        }

        externalWindow = window
        isProjectingOnExternalDisplay = true
        FoliaCastServer.shared.syncExternalDisplayProjection(connected: true)

        // Automatically enter full-screen when projecting onto a secondary AirPlay TV / monitor.
        if NSScreen.screens.count > 1 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if !window.styleMask.contains(.fullScreen) {
                    window.toggleFullScreen(nil)
                }
            }
        }
    }

    public func closeMacStageWindow() {
        guard let window = externalWindow else { return }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        window.close()
        cleanupClosedMacWindow()
    }

    private func cleanupClosedMacWindow() {
        if let observer = windowCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            windowCloseObserver = nil
        }
        externalWindow?.contentView = nil
        externalWindow = nil
        isProjectingOnExternalDisplay = false
        FoliaCastServer.shared.syncExternalDisplayProjection(connected: false)
    }
    #endif
}

// MARK: - Pure Chromeless Full-Screen External TV Stage View

private struct FoliaExternalStageView: View {
    @ObservedObject private var player = PlayerService.shared
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var fonts = LyricFontLibrary.shared

    @State private var artwork: PlatformImage?
    @State private var palette: ArtworkColors = .fallback

    private var activeStageMode: FoliaStageMode {
        FoliaStageMode.resolve(settings.foliaStageModeRaw)
    }

    private var activeBackgroundMode: FoliaBackgroundMode {
        let resolved = FoliaBackgroundMode.resolve(settings.foliaBackgroundModeRaw)
        return resolved == .transparent ? .latent : resolved
    }

    private var activeCustomFont: LyricFontLibrary.Face? {
        guard let selectedID = fonts.selection else { return nil }
        return fonts.faces.first { $0.id == selectedID }
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.045, blue: 0.07)
                .ignoresSafeArea()

            FoliaStageWebView(
                mode: activeStageMode,
                backgroundMode: activeBackgroundMode,
                track: player.currentTrack,
                lyrics: player.lyrics,
                palette: palette,
                artworkImage: artwork,
                showTranslation: settings.showLyricsTranslation,
                showRomaji: settings.lyricsAnnotation == .romaji,
                customFont: activeCustomFont,
                staticMode: false,
                lowPower: settings.lowPowerMode,
                isPlaying: player.isPlaying,
                isVisible: true,
                onSeek: { _ in },
                onLongPressLyric: { _ in },
                onTapStage: {}
            )
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .task(id: player.currentTrack?.album.picUrl) {
            guard let url = player.currentTrack?.album.picUrl?.resizedImageURL(1024),
                  let image = await ImageCache.shared.image(for: url),
                  !Task.isCancelled else {
                if player.currentTrack == nil {
                    artwork = nil
                    palette = .fallback
                }
                return
            }
            palette = ArtworkPalette.extract(from: image, cacheKey: url.absoluteString)
            artwork = image
        }
    }
}
