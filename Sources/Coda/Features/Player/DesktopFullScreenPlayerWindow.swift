#if os(macOS)
import AppKit
import SwiftUI

private struct DesktopFullScreenPlayerKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isDesktopFullScreenPlayer: Bool {
        get { self[DesktopFullScreenPlayerKey.self] }
        set { self[DesktopFullScreenPlayerKey.self] = newValue }
    }
}

/// Hosts `NowPlayingView` in its own independent full-screen `NSWindow` (macOS Space 2),
/// leaving the main browsing window untouched on Space 1. Pressing Esc or clicking close
/// smoothly exits back to the main window.
@MainActor
final class DesktopFullScreenPlayerWindowController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = DesktopFullScreenPlayerWindowController()

    @Published private(set) var isOpen = false
    var openFromMainWindow: (() -> Void)?
    private var window: NSWindow?
    private var onOpenDestination: ((Destination) -> Void)?
    private var escMonitor: Any?
    private var restoreWindowedPlayerOnExit = true

    func enter(artworkStore: NowPlayingArtworkStore,
               colorScheme: ColorScheme,
               onOpenDestination: @escaping (Destination) -> Void) {
        guard SettingsManager.shared.macIndependentFullScreenPlayerEnabled else { return }
        self.onOpenDestination = onOpenDestination

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            isOpen = true
            return
        }

        let player = PlayerService.shared
        let initialFrame = NSApp.mainWindow?.frame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let window = NSWindow(
            contentRect: initialFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Coda"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.collectionBehavior = [.fullScreenPrimary, .fullScreenAllowsTiling]
        window.delegate = self

        let content = NowPlayingView(
            onOpenDestination: { [weak self] destination in
                self?.openOnMainWindow(destination)
            },
            backgroundColorScheme: colorScheme
        )
        .environmentObject(player)
        .environmentObject(AccountStore.shared)
        .environmentObject(SettingsManager.shared)
        .environmentObject(ToastCenter.shared)
        .environmentObject(artworkStore)
        .environment(\.isDesktopFullScreenPlayer, true)
        .environment(\.scenePhase, .active)
        .tint(Theme.accent)
        .preferredColorScheme(colorScheme)
        .background(ArrowCursorOverride())
        .modifier(ToastOverlay(topPadding: 12))
        .ignoresSafeArea(.container)

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        window.contentView = hosting

        self.window = window
        self.isOpen = true
        self.restoreWindowedPlayerOnExit = true

        installEscapeMonitor()
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak window] in
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            window.toggleFullScreen(nil)
        }
    }

    func exit(restoreWindowedPlayer: Bool = true) {
        restoreWindowedPlayerOnExit = restoreWindowedPlayer
        guard let window else { return }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        } else {
            tearDown()
        }
    }

    private func openOnMainWindow(_ destination: Destination) {
        let callback = onOpenDestination
        exit(restoreWindowedPlayer: false)
        NSApp.windows.first(where: { $0 !== window && $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
        callback?(destination)
    }

    private func installEscapeMonitor() {
        removeEscapeMonitor()
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  event.keyCode == 53,
                  event.window === self.window else {
                return event
            }
            self.exit()
            return nil
        }
    }

    private func removeEscapeMonitor() {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
    }

    private func tearDown() {
        removeEscapeMonitor()
        let shouldRestore = restoreWindowedPlayerOnExit
        restoreWindowedPlayerOnExit = true
        let closingWindow = window
        window = nil
        onOpenDestination = nil
        isOpen = false

        if shouldRestore {
            PlayerService.shared.showNowPlaying = true
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first(where: { $0 !== closingWindow && $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
        }
        if let closingWindow {
            closingWindow.delegate = nil
            closingWindow.orderOut(nil)
            closingWindow.contentView = nil
        }
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        PlayerService.shared.showNowPlaying = false
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        tearDown()
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        tearDown()
    }

    func windowWillClose(_ notification: Notification) {
        tearDown()
    }
}
#endif
