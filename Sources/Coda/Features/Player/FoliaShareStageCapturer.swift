import Foundation
import SwiftUI
import WebKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Synthetic Excerpt Payload Builder for Real Folia Share Cards

enum FoliaShareStagePayloadBuilder {
    /// Builds a clean timed `FoliaStageStateDTO` for the user's chosen lyric excerpt so the
    /// real bundled `folia-major` WebGL/PixiJS/Three.js stage renders authentic typography,
    /// shaders, particles, chat bubbles, and album cover textures for all 19 modes & 5 backgrounds.
    static func buildState(
        mode: FoliaStageMode,
        backgroundMode: FoliaBackgroundMode,
        track: Track,
        selectedLines: [String],
        focusOffset: Int,
        beatPhase: Int,
        coverURLString: String?,
        paletteHex: [String],
        customFontURLString: String?,
        customFontFamily: String?
    ) -> FoliaStageStateDTO {
        let safeLines = selectedLines.isEmpty ? [track.name] : selectedLines
        let lineSpan: Double = 3.4
        var builtLines: [FoliaStageLineDTO] = []
        builtLines.reserveCapacity(safeLines.count)

        for (idx, rawText) in safeLines.enumerated() {
            let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            let start = Double(idx) * lineSpan
            let end = start + lineSpan - 0.15
            let words = buildWordTokens(text: text, start: start, duration: lineSpan - 0.35)
            builtLines.append(FoliaStageLineDTO(
                id: "share-\(idx)",
                startTime: start,
                endTime: end,
                fullText: text,
                translation: nil,
                romanization: nil,
                words: words
            ))
        }

        let clampedFocus = min(max(0, focusOffset), max(0, builtLines.count - 1))
        let progressWithinLine = 0.58 + Double(beatPhase % 3) * 0.10
        let activeTime = Double(clampedFocus) * lineSpan + (lineSpan - 0.35) * min(0.88, progressWithinLine)
        let totalDuration = max(lineSpan, Double(builtLines.count) * lineSpan + 1.0)
        let resolvedBg: FoliaBackgroundMode = (backgroundMode == .transparent) ? .latent : backgroundMode

        let trackDTO = FoliaStageTrackDTO(
            id: "\(track.id)-share",
            title: track.name,
            artist: track.artistNames,
            album: track.album.name.isEmpty ? nil : track.album.name,
            duration: totalDuration,
            coverUrl: coverURLString,
            seed: "\(track.id)-\(mode.rawValue)-\(beatPhase)"
        )

        return FoliaStageStateDTO(
            mode: mode.rawValue,
            backgroundMode: resolvedBg.rawValue,
            track: trackDTO,
            lines: builtLines,
            paletteColors: paletteHex,
            showTranslation: false,
            showRomaji: false,
            customFontUrl: customFontURLString,
            customFontFamily: customFontFamily,
            staticMode: false,
            lowPower: false,
            isDaylight: false,
            playing: true,
            time: activeTime,
            rate: 1.0,
            duration: totalDuration
        )
    }

    private static func buildWordTokens(text: String, start: Double, duration: Double) -> [FoliaStageWordDTO] {
        guard !text.isEmpty else {
            return [FoliaStageWordDTO(text: "♪", startTime: start, endTime: start + max(0.3, duration))]
        }
        let hasCJK = text.unicodeScalars.contains { s in
            (0x4E00...0x9FFF).contains(s.value)
                || (0x3040...0x30FF).contains(s.value)
                || (0xAC00...0xD7AF).contains(s.value)
        }
        let tokens: [String]
        if hasCJK {
            tokens = text.map { String($0) }
        } else {
            var list: [String] = []
            var cur = ""
            for ch in text {
                cur.append(ch)
                if ch == " " { list.append(cur); cur = "" }
            }
            if !cur.isEmpty { list.append(cur) }
            tokens = list.isEmpty ? [text] : list
        }
        let weights = tokens.map { max(1.0, Double($0.trimmingCharacters(in: .whitespaces).count)) }
        let total = max(1.0, weights.reduce(0, +))
        var out: [FoliaStageWordDTO] = []
        out.reserveCapacity(tokens.count)
        var cursor = start
        for (i, tok) in tokens.enumerated() {
            let share = duration * (weights[i] / total)
            let end = (i == tokens.count - 1) ? (start + duration) : (cursor + share)
            out.append(FoliaStageWordDTO(text: tok, startTime: cursor, endTime: max(cursor + 0.04, end)))
            cursor = end
        }
        return out
    }
}

// MARK: - Live Snapshot Controller

@MainActor
final class FoliaShareStageController: ObservableObject {
    @Published private(set) var isStageReady = false
    weak var webView: WKWebView?

    func markReady(_ ready: Bool) {
        if isStageReady != ready {
            isStageReady = ready
        }
    }

    /// Detaches the dismantled WebView without emitting any synchronous `@Published` mutation,
    /// avoiding SwiftUI `GraphHost.invalidate()` exclusivity crashes (`SIGABRT`) when the sheet closes.
    func detachSilently(from targetWebView: WKWebView?) {
        if webView === targetWebView {
            webView = nil
        }
    }

    /// Captures the live GPU-composited WebGL / PixiJS / Three.js / Canvas2D frame directly
    /// from the embedded Folia stage `WKWebView` at crisp Retina resolution.
    func captureSnapshot(targetWidth: CGFloat = 760) async -> PlatformImage? {
        guard let webView, webView.window != nil else { return nil }
        // Give WebGL shaders a tiny settle beat after state switches if needed.
        if !isStageReady {
            try? await Task.sleep(for: .milliseconds(320))
        }
        guard webView.window != nil else { return nil }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = true
        config.snapshotWidth = NSNumber(value: Double(targetWidth))

        return await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: config) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}

// MARK: - Weak Script Proxy

private final class WeakShareStageMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: FoliaShareStageCoordinator?
    init(target: FoliaShareStageCoordinator) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.handleMessage(message.body)
    }
}

// MARK: - Embedded Share Stage Coordinator

@MainActor
final class FoliaShareStageCoordinator: NSObject, WKNavigationDelegate {
    let schemeHandler = FoliaBundleSchemeHandler()
    weak var webView: WKWebView?
    weak var controller: FoliaShareStageController?

    private var isReady = false
    private var lastSignature: String = ""
    private var lastCoverKey: String = ""
    private var lastFontKey: String = ""
    private var pendingStateJSON: String?
    private var lastActiveTime: Double = 0
    private var lastDuration: Double = 10
    private var pulseTimer: Timer?
    private var pulseTick: Int = 0

    func configureWebView(_ webView: WKWebView, controller: FoliaShareStageController) {
        self.webView = webView
        self.controller = controller
        controller.webView = webView
        webView.navigationDelegate = self
        webView.load(URLRequest(url: FoliaBundleSchemeHandler.entryURL))
    }

    func update(
        mode: FoliaStageMode,
        backgroundMode: FoliaBackgroundMode,
        track: Track,
        selectedLines: [String],
        focusOffset: Int,
        beatPhase: Int,
        palette: ArtworkColors,
        artworkImage: PlatformImage?,
        customFont: LyricFontLibrary.Face?
    ) {
        let coverKey = artworkImage != nil ? "\(track.id)-\(track.album.picUrl?.hashValue ?? 0)" : ""
        if coverKey != lastCoverKey {
            lastCoverKey = coverKey
            let jpeg = coverKey.isEmpty ? nil : FoliaImageBridge.encodedCoverJPEG(from: artworkImage, maxDimension: 640)
            schemeHandler.updateCover(key: coverKey, jpegData: jpeg)
        }

        let fontKey = customFont?.id ?? ""
        if fontKey != lastFontKey {
            lastFontKey = fontKey
            schemeHandler.updateCustomFont(key: fontKey, fileURL: customFont?.url)
        }

        let linesKey = selectedLines.joined(separator: "\n")
        let sig = "\(mode.rawValue)|\(backgroundMode.rawValue)|\(track.id)|\(coverKey)|\(fontKey)|\(focusOffset)|\(beatPhase)|\(linesKey.hashValue)"
        guard sig != lastSignature else { return }
        lastSignature = sig

        let coverURLString = coverKey.isEmpty ? nil : "coda-folia://stage/__cover/\(coverKey).jpg"
        let fontURLString = customFont.map { _ in "coda-folia://stage/__font/\(abs(fontKey.hashValue))" }
        let fontFamily = customFont == nil ? nil : "CodaCustomLyricFont"
        let paletteHex = [
            FoliaImageBridge.hexString(from: palette.primary),
            FoliaImageBridge.hexString(from: palette.secondary),
        ]

        let dto = FoliaShareStagePayloadBuilder.buildState(
            mode: mode,
            backgroundMode: backgroundMode,
            track: track,
            selectedLines: selectedLines,
            focusOffset: focusOffset,
            beatPhase: beatPhase,
            coverURLString: coverURLString,
            paletteHex: paletteHex,
            customFontURLString: fontURLString,
            customFontFamily: fontFamily
        )
        lastActiveTime = dto.time
        lastDuration = dto.duration

        if let data = try? JSONEncoder().encode(dto),
           let json = String(data: data, encoding: .utf8) {
            pendingStateJSON = json
            if isReady {
                flushPendingState()
            }
        }
    }

    func handleMessage(_ body: Any) {
        guard let dict = body as? [String: Any],
              let type = dict["type"] as? String else { return }
        if type == "ready" {
            isReady = true
            controller?.markReady(true)
            flushPendingState()
            startGentleAmbientPulse()
        }
    }

    private func flushPendingState() {
        guard isReady, let json = pendingStateJSON, let webView else { return }
        pendingStateJSON = nil
        webView.evaluateJavaScript("window.CodaFoliaBridge&&window.CodaFoliaBridge.setState(\(json));", completionHandler: nil)
        pushShowcaseClock(beatPulse: true)
    }

    /// Keeps shader particles, glows, and kinetic accents alive while holding the lyric spotlight
    /// pinned cleanly on the user's selected excerpt (lightweight 4 Hz pulse, zero heavy CPU).
    private func startGentleAmbientPulse() {
        pulseTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pushShowcaseClock(beatPulse: false)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pulseTimer = timer
    }

    private func pushShowcaseClock(beatPulse: Bool) {
        guard isReady, let webView else { return }
        pulseTick &+= 1
        let wave = Float(0.5 + 0.35 * sin(Double(pulseTick) * 0.65))
        let b0: Float = beatPulse ? 0.78 : (0.45 + wave * 0.35)
        let b1: Float = beatPulse ? 0.68 : (0.40 + wave * 0.28)
        let b2: Float = 0.42 + wave * 0.22
        let b3: Float = 0.48 + wave * 0.24
        let b4: Float = 0.38 + wave * 0.20
        let b5: Float = 0.30 + wave * 0.18
        // Hold rate very low (0.04) while anchored on activeTime so kinetic shimmer breathes
        // without advancing past the user's chosen lyric lines.
        let js = String(
            format: "window.CodaFoliaBridge&&window.CodaFoliaBridge.syncClock({time:%.4f,playing:true,rate:0.04,duration:%.3f,bands:[%.3f,%.3f,%.3f,%.3f,%.3f,%.3f]});",
            lastActiveTime,
            lastDuration,
            b0, b1, b2, b3, b4, b5
        )
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func teardown() {
        pulseTimer?.invalidate()
        pulseTimer = nil
        isReady = false
        controller?.detachSilently(from: webView)
        controller = nil
        if let webView {
            webView.navigationDelegate = nil
            webView.stopLoading()
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "codaStage")
            webView.loadHTMLString("", baseURL: nil)
        }
        webView = nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let scheme = navigationAction.request.url?.scheme?.lowercased(),
           scheme == FoliaBundleSchemeHandler.scheme || scheme == "about" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }
}

// MARK: - Cross-Platform Live Folia Share Preview WebView

struct FoliaShareStageWebView {
    let controller: FoliaShareStageController
    let mode: FoliaStageMode
    let backgroundMode: FoliaBackgroundMode
    let track: Track
    let selectedLines: [String]
    let focusOffset: Int
    let beatPhase: Int
    let palette: ArtworkColors
    let artworkImage: PlatformImage?
    let customFont: LyricFontLibrary.Face?

    @MainActor
    private func makeConfiguration(coordinator: FoliaShareStageCoordinator) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(coordinator.schemeHandler, forURLScheme: FoliaBundleSchemeHandler.scheme)
        config.userContentController.add(WeakShareStageMessageHandler(target: coordinator), name: "codaStage")
        config.allowsAirPlayForMediaPlayback = false
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        #endif
        // Cap DPR gently at 2.0 for sharp share-card snapshots with low memory.
        let dprCapScript = WKUserScript(
            source: """
            (function(){
              try {
                var realDpr = window.devicePixelRatio || 1;
                var capped = Math.min(realDpr, 2.0);
                Object.defineProperty(window, 'devicePixelRatio', { get: function(){ return capped; }, configurable: true });
              } catch(_) {}
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(dprCapScript)
        return config
    }

    @MainActor
    private func sync(coordinator: FoliaShareStageCoordinator) {
        coordinator.update(
            mode: mode,
            backgroundMode: backgroundMode,
            track: track,
            selectedLines: selectedLines,
            focusOffset: focusOffset,
            beatPhase: beatPhase,
            palette: palette,
            artworkImage: artworkImage,
            customFont: customFont
        )
    }
}

#if os(macOS)
extension FoliaShareStageWebView: NSViewRepresentable {
    func makeCoordinator() -> FoliaShareStageCoordinator { FoliaShareStageCoordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: makeConfiguration(coordinator: context.coordinator))
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.configureWebView(webView, controller: controller)
        sync(coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        sync(coordinator: context.coordinator)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: FoliaShareStageCoordinator) {
        coordinator.teardown()
    }
}
#else
extension FoliaShareStageWebView: UIViewRepresentable {
    func makeCoordinator() -> FoliaShareStageCoordinator { FoliaShareStageCoordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: makeConfiguration(coordinator: context.coordinator))
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isOpaque = false
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isUserInteractionEnabled = false
        context.coordinator.configureWebView(webView, controller: controller)
        sync(coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        sync(coordinator: context.coordinator)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: FoliaShareStageCoordinator) {
        coordinator.teardown()
    }
}
#endif
