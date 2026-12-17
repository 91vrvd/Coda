import AVFoundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// A motion cover on disk and the colour the page continues in below it.
struct MotionCover: Equatable {
    let url: URL
    let base: Color

    /// The video's bottom edge, darkened until white text reads on it.
    /// Runs off the main actor and skips GPU decode while backgrounded on iOS.
    static func load(_ url: URL) async -> MotionCover? {
        #if os(iOS)
        let isBackground = await MainActor.run { UIApplication.shared.applicationState == .background }
        guard !isBackground else { return nil }
        #endif
        return await Task.detached(priority: .utility) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.maximumSize = CGSize(width: 240, height: 320)
            guard let frame = try? await generator.image(at: .zero).image else { return nil }
            let strip = CGRect(x: 0, y: frame.height * 9 / 10, width: frame.width, height: max(1, frame.height / 10))
            var pixel = [UInt8](repeating: 0, count: 4)
            guard let edge = frame.cropping(to: strip),
                  let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .medium
            context.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return MotionCover(url: url, base: readable(pixel.prefix(3).map { Double($0) / 255 }))
        }.value
    }

    /// Scales the colour down to a relative luminance of 0.16, where white
    /// text keeps a contrast of 5:1. Darker colours stay as they are.
    static func readable(_ rgb: [Double]) -> Color {
        let linear = rgb.map { pow($0, 2.2) }
        let luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        let scale = luminance > 0.16 ? pow(0.16 / luminance, 1 / 2.2) : 1
        return Color(red: rgb[0] * scale, green: rgb[1] * scale, blue: rgb[2] * scale)
    }
}

/// The motion cover of the song that is playing: nil until it is matched and
/// saved, so the page starts with the still cover.
@MainActor
final class MotionCoverModel: ObservableObject {
    @Published private(set) var cover: MotionCover?
    @Published private var isReady = false
    private var album: AlbumRef?
    private let store: MotionCoverStore

    init() { store = .shared }

    /// Runs inside the view's task; a track change cancels the wait, not the
    /// lookup itself.
    func load(_ track: Track?) async {
        guard let track else { album = nil; return show(nil) }
        let saved = store.cached(for: track)
        album = track.album
        // The next song of the album keeps the video running.
        if let saved, saved == cover?.url { return objectWillChange.send() }
        show(nil)
        if saved == nil {
            // Skipping through songs should not search for each of them.
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
        }
        guard let url = await store.video(for: track), !Task.isCancelled else { return }
        let loaded = await MotionCover.load(url)
        guard !Task.isCancelled else { return }
        show(loaded)
    }

    /// Whether the video can stand in for this song's cover right now; false
    /// for the moment between a track change and the lookup it starts.
    func isReady(for track: Track?) -> Bool {
        isReady && cover != nil && album != nil && album == track?.album
    }

    func markReady(_ cover: MotionCover) {
        if self.cover == cover { isReady = true }
    }

    private func show(_ cover: MotionCover?) {
        guard self.cover != cover else { return }
        isReady = false
        self.cover = cover
    }
}

#if os(iOS)
/// Motion artwork across the top of the page, dissolving into its own colour
/// behind the song title and the controls.
struct NowPlayingMotionCover: View {
    let cover: MotionCover
    let playing: Bool
    let onReady: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            // Apple's phone cut is 3:4; a square video is cropped to it.
            let height = min(width * 4 / 3, geometry.size.height)
            ZStack(alignment: .top) {
                cover.base
                LoopingVideo(url: cover.url, playing: playing, onReady: onReady)
                    .frame(width: width, height: height)
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.58),
                                               .init(color: .black.opacity(0.82), location: 0.70),
                                               .init(color: .black.opacity(0.28), location: 0.85),
                                               .init(color: .clear, location: 0.97)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                // Status bar and grabber stay visible on a bright video.
                LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 110)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct LoopingVideo: UIViewRepresentable {
    let url: URL
    let playing: Bool
    let onReady: () -> Void

    func makeUIView(context: Context) -> LoopingVideoView { LoopingVideoView(url: url) }

    func updateUIView(_ view: LoopingVideoView, context: Context) {
        view.onReady = onReady
        view.playing = playing
    }

    static func dismantleUIView(_ view: LoopingVideoView, coordinator: ()) { view.stop() }
}

/// A silent looping video that keeps out of the app's own playback: no sound,
/// no AirPlay video, and no hold on the screen's auto-lock.
final class LoopingVideoView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    var onReady: () -> Void = {}
    var playing = false { didSet { if playing != oldValue { apply() } } }

    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var readiness: NSKeyValueObservation?
    private var lifecycleObservers: [NSObjectProtocol] = []

    init(url: URL) {
        super.init(frame: .zero)
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        let layer = layer as! AVPlayerLayer
        layer.videoGravity = .resizeAspectFill
        layer.player = player
        readiness = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { self?.onReady() }
        }
        // Strictly pause on background / resign active and resume only when foreground active.
        let center = NotificationCenter.default
        lifecycleObservers = [
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.apply()
            },
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.player.pause()
            },
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.player.pause()
            }
        ]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func apply() {
        let foreground = UIApplication.shared.applicationState == .active
        if playing && foreground { player.play() } else { player.pause() }
    }

    func stop() {
        looper?.disableLooping()
        player.pause()
        player.removeAllItems()
        (layer as? AVPlayerLayer)?.player = nil
    }
}
#elseif os(macOS)
import AppKit

/// Square/cropped Apple Music motion cover video player for macOS Now Playing artwork,
/// automatically pausing on pause, window occlusion, or Low Power Mode.
struct MacLoopingCoverVideo: NSViewRepresentable {
    let url: URL
    let playing: Bool
    let onReady: () -> Void

    func makeNSView(context: Context) -> MacLoopingCoverNSView {
        MacLoopingCoverNSView(url: url, onReady: onReady)
    }

    func updateNSView(_ view: MacLoopingCoverNSView, context: Context) {
        view.onReady = onReady
        view.update(url: url, playing: playing)
    }

    static func dismantleNSView(_ view: MacLoopingCoverNSView, coordinator: ()) {
        view.stop()
    }
}

final class MacLoopingCoverNSView: NSView {
    var onReady: () -> Void
    private var playing = false
    private var currentURL: URL
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var playerLayer = AVPlayerLayer()
    private var readiness: NSKeyValueObservation?
    private var windowObserver: NSObjectProtocol?

    init(url: URL, onReady: @escaping () -> Void) {
        self.currentURL = url
        self.onReady = onReady
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = true
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.player = player
        layer?.addSublayer(playerLayer)

        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        configureItem(url: url)

        readiness = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { self?.onReady() }
        }
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, let window = note.object as? NSWindow, window == self.window else { return }
            self.applyPlayback()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        readiness = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
        applyPlayback()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    func update(url: URL, playing: Bool) {
        if currentURL != url {
            currentURL = url
            configureItem(url: url)
        }
        self.playing = playing
        if playerLayer.isReadyForDisplay {
            DispatchQueue.main.async { [weak self] in self?.onReady() }
        }
        applyPlayback()
    }

    private func configureItem(url: URL) {
        looper?.disableLooping()
        player.pause()
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }

    private func applyPlayback() {
        let visible = window?.occlusionState.contains(.visible) ?? true
        if playing && visible {
            player.play()
        } else {
            player.pause()
        }
    }

    func stop() {
        looper?.disableLooping()
        player.pause()
        player.removeAllItems()
        playerLayer.player = nil
    }
}
#endif

/// Gentle Apple-style Ken Burns breathing zoom & micro-drift applied to static artwork
/// whenever Motion Cover is enabled and an album has no official Apple Music video.
/// Runs with pure Core Animation (minimal GPU/CPU cost) and pauses immediately when paused.
struct MotionCoverBreathingModifier: ViewModifier {
    let active: Bool
    @State private var phase = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(active ? (phase ? 1.075 : 1.015) : 1.0)
            .offset(x: active ? (phase ? 4 : -4) : 0, y: active ? (phase ? -3 : 3) : 0)
            .animation(
                active
                    ? .easeInOut(duration: 7.5).repeatForever(autoreverses: true)
                    : .easeOut(duration: 0.45),
                value: active ? phase : false
            )
            .onAppear {
                if active { phase = true }
            }
            .onChange(of: active) { isActive in
                phase = isActive
            }
    }
}
