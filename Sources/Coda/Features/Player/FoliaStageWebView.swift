import Foundation
import SwiftUI
import WebKit
import os
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Serializable Stage Bridge DTOs

struct FoliaStageWordDTO: Encodable, Equatable, Sendable {
    let text: String
    let startTime: Double
    let endTime: Double
}

struct FoliaStageLineDTO: Encodable, Equatable, Sendable {
    let id: String
    let startTime: Double
    let endTime: Double
    let fullText: String
    let translation: String?
    let romanization: String?
    let words: [FoliaStageWordDTO]
}

struct FoliaStageTrackDTO: Encodable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let duration: Double
    let coverUrl: String?
    let seed: String
}

struct FoliaStageStateDTO: Encodable, Sendable {
    let mode: String
    let backgroundMode: String
    let track: FoliaStageTrackDTO?
    let lines: [FoliaStageLineDTO]
    let paletteColors: [String]
    let showTranslation: Bool
    let showRomaji: Bool
    let customFontUrl: String?
    let customFontFamily: String?
    let staticMode: Bool
    let lowPower: Bool
    let isDaylight: Bool
    let playing: Bool
    let time: Double
    let rate: Double
    let duration: Double
}

// MARK: - Precise Audio-Synced Lyric Payload Builder

/// Converts Coda's parsed lyrics (verbatim YRC/QRC/TTML or line-timed LRC) into
/// `folia-major`'s exact word-timed `Line[]` contract so kinetic visualizers stay
/// locked to the singer's real vocal timing without dragging across instrumental gaps.
enum FoliaLyricPayloadBuilder {
    static func buildLines(from lyrics: ParsedLyrics?, duration: TimeInterval) -> [FoliaStageLineDTO] {
        guard let lyrics, !lyrics.lines.isEmpty else { return [] }
        let safeDuration = duration.isFinite && duration > 0 ? duration : 0
        let count = lyrics.lines.count
        var result: [FoliaStageLineDTO] = []
        result.reserveCapacity(count)

        for idx in 0..<count {
            let line = lyrics.lines[idx]
            let start = max(0, line.time.isFinite ? line.time : 0)
            let nextStart: TimeInterval = {
                if idx + 1 < count {
                    let candidate = lyrics.lines[idx + 1].time
                    if candidate.isFinite, candidate > start {
                        return candidate
                    }
                }
                if safeDuration > start + 0.3 {
                    return safeDuration
                }
                return start + max(3.5, LyricVocalDurationEstimator.estimatedDuration(for: line.text))
            }()
            let nextGap = max(0.25, nextStart - start)

            let words: [FoliaStageWordDTO]
            let endTime: TimeInterval

            if let rawWords = line.words, !rawWords.isEmpty {
                var built: [FoliaStageWordDTO] = []
                built.reserveCapacity(rawWords.count)
                var maxWordEnd = start + 0.12
                for w in rawWords {
                    guard !w.text.isEmpty else { continue }
                    let ws = max(start, w.start.isFinite ? w.start : start)
                    let we = max(ws + 0.04, w.end.isFinite ? w.end : ws + 0.12)
                    maxWordEnd = max(maxWordEnd, we)
                    built.append(FoliaStageWordDTO(text: w.text, startTime: ws, endTime: we))
                }
                if !built.isEmpty {
                    words = built
                    // Hold the line briefly (<= 0.45s) after its last sung syllable unless the next line arrives earlier,
                    // keeping vocal sweep exact while preventing instrumental gaps from stretching the line.
                    let holdEnd = min(nextStart, maxWordEnd + 0.45)
                    endTime = max(maxWordEnd, holdEnd)
                } else {
                    let fallback = synthesizeWords(text: line.text, start: start, nextStart: nextStart, nextGap: nextGap)
                    words = fallback.words
                    endTime = fallback.endTime
                }
            } else {
                let synth = synthesizeWords(text: line.text, start: start, nextStart: nextStart, nextGap: nextGap)
                words = synth.words
                endTime = synth.endTime
            }

            result.append(FoliaStageLineDTO(
                id: String(line.id),
                startTime: start,
                endTime: max(start + 0.15, endTime),
                fullText: line.text,
                translation: line.translation?.isEmpty == false ? line.translation : nil,
                romanization: line.romaji?.isEmpty == false ? line.romaji : nil,
                words: words
            ))
        }
        return result
    }

    private static func synthesizeWords(
        text: String,
        start: TimeInterval,
        nextStart: TimeInterval,
        nextGap: TimeInterval
    ) -> (words: [FoliaStageWordDTO], endTime: TimeInterval) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let end = min(nextStart, start + 2.0)
            return ([FoliaStageWordDTO(text: "♪", startTime: start, endTime: max(start + 0.2, end))], max(start + 0.2, end))
        }

        let estimatedVocal = LyricVocalDurationEstimator.estimatedDuration(for: trimmed)
        let vocalDuration = min(nextGap, max(0.35, estimatedVocal))
        let tokens = tokenize(trimmed)
        let weights = tokens.map { max(1.0, Double($0.trimmingCharacters(in: .whitespaces).count)) }
        let totalWeight = max(1.0, weights.reduce(0, +))

        var words: [FoliaStageWordDTO] = []
        words.reserveCapacity(tokens.count)
        var cursor = start
        for (i, token) in tokens.enumerated() {
            let share = vocalDuration * (weights[i] / totalWeight)
            let tokenEnd = (i == tokens.count - 1) ? (start + vocalDuration) : (cursor + share)
            words.append(FoliaStageWordDTO(text: token, startTime: cursor, endTime: max(cursor + 0.03, tokenEnd)))
            cursor = tokenEnd
        }

        // Keep line active smoothly across normal pauses (<= 9s), but release during long interludes.
        let lineEnd = nextGap <= 9.0
            ? max(start + vocalDuration, nextStart)
            : min(nextStart, start + vocalDuration + 0.6)
        return (words, max(start + 0.2, lineEnd))
    }

    private static func tokenize(_ text: String) -> [String] {
        let hasCJK = text.unicodeScalars.contains { s in
            (0x4E00...0x9FFF).contains(s.value)
                || (0x3040...0x30FF).contains(s.value)
                || (0xAC00...0xD7AF).contains(s.value)
        }
        if hasCJK {
            return text.map { String($0) }
        }
        var tokens: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == " " {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens.isEmpty ? [text] : tokens
    }
}

// MARK: - Offline WKURLSchemeHandler (`coda-folia://stage/...`)

/// Serves the offline `folia-major` visualizer bundle, same-origin album artwork JPEG
/// textures, and optional imported custom lyric fonts to `WKWebView` with zero network
/// requests and full CORS/WebGL compatibility on both macOS and iOS.
final class FoliaBundleSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "coda-folia"
    static let entryURL = URL(string: "coda-folia://stage/coda-stage.html?obs=1&splash=0")!

    private struct DynamicAssets: Sendable {
        var coverKey: String = ""
        var coverJPEG: Data?
        var fontKey: String = ""
        var fontData: Data?
        var fontMime: String = "font/ttf"
    }

    private let dynamicAssets = OSAllocatedUnfairLock(initialState: DynamicAssets())
    private let activeTasks = OSAllocatedUnfairLock(initialState: Set<ObjectIdentifier>())

    static var bundleDirectoryURL: URL? {
        if let url = CodaResourceBundle.current?.url(forResource: "FoliaStageBundle", withExtension: nil) {
            return url
        }
        if let fallback = Bundle.main.resourceURL?
            .appendingPathComponent("Coda_CodaCore.bundle/FoliaStageBundle"),
           FileManager.default.fileExists(atPath: fallback.path) {
            return fallback
        }
        return nil
    }

    static var entryHTMLFileURL: URL? {
        guard let dir = bundleDirectoryURL else { return nil }
        let html = dir.appendingPathComponent("coda-stage.html")
        return FileManager.default.fileExists(atPath: html.path) ? html : nil
    }

    func updateCover(key: String, jpegData: Data?) {
        dynamicAssets.withLock { state in
            state.coverKey = key
            state.coverJPEG = jpegData
        }
    }

    func updateCustomFont(key: String, fileURL: URL?) {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL) else {
            dynamicAssets.withLock { state in
                state.fontKey = ""
                state.fontData = nil
            }
            return
        }
        let mime = Self.mimeType(forPathExtension: fileURL.pathExtension)
        dynamicAssets.withLock { state in
            state.fontKey = key
            state.fontData = data
            state.fontMime = mime
        }
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask as AnyObject)
        activeTasks.withLock { _ = $0.insert(taskID) }
        defer { activeTasks.withLock { _ = $0.remove(taskID) } }

        guard let url = urlSchemeTask.request.url else {
            finishWithStatus(400, url: Self.entryURL, task: urlSchemeTask, taskID: taskID)
            return
        }

        let rawPath = url.path
        let cleanPath = rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath

        // 1. Same-origin live album artwork texture (`coda-folia://stage/__cover/<key>.jpg`)
        if cleanPath.hasPrefix("__cover/") {
            let blob = dynamicAssets.withLock { $0.coverJPEG }
            if let blob {
                respond(url: url, data: blob, mimeType: "image/jpeg", task: urlSchemeTask, taskID: taskID)
            } else {
                finishWithStatus(404, url: url, task: urlSchemeTask, taskID: taskID)
            }
            return
        }

        // 2. Same-origin user custom lyric font (`coda-folia://stage/__font/<id>`)
        if cleanPath.hasPrefix("__font/") {
            let fontSnapshot = dynamicAssets.withLock { ($0.fontData, $0.fontMime) }
            if let data = fontSnapshot.0 {
                respond(url: url, data: data, mimeType: fontSnapshot.1, task: urlSchemeTask, taskID: taskID)
            } else {
                finishWithStatus(404, url: url, task: urlSchemeTask, taskID: taskID)
            }
            return
        }

        // 3. Static offline Folia stage bundle assets (`FoliaStageBundle/...`)
        guard let rootDir = Self.bundleDirectoryURL?.standardizedFileURL else {
            finishWithStatus(404, url: url, task: urlSchemeTask, taskID: taskID)
            return
        }

        let relative = cleanPath.isEmpty ? "coda-stage.html" : cleanPath
        let targetURL = rootDir.appendingPathComponent(relative).standardizedFileURL
        guard targetURL.path.hasPrefix(rootDir.path + "/") || targetURL.path == rootDir.path,
              let data = try? Data(contentsOf: targetURL) else {
            finishWithStatus(404, url: url, task: urlSchemeTask, taskID: taskID)
            return
        }

        let mime = Self.mimeType(forPathExtension: targetURL.pathExtension)
        respond(url: url, data: data, mimeType: mime, task: urlSchemeTask, taskID: taskID)
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask as AnyObject)
        activeTasks.withLock { _ = $0.remove(taskID) }
    }

    private func respond(
        url: URL,
        data: Data,
        mimeType: String,
        task: any WKURLSchemeTask,
        taskID: ObjectIdentifier
    ) {
        guard activeTasks.withLock({ $0.contains(taskID) }) else { return }
        let headers: [String: String] = [
            "Content-Type": mimeType,
            "Content-Length": String(data.count),
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-cache",
        ]
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else { return }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private func finishWithStatus(
        _ status: Int,
        url: URL,
        task: any WKURLSchemeTask,
        taskID: ObjectIdentifier
    ) {
        guard activeTasks.withLock({ $0.contains(taskID) }) else { return }
        let headers: [String: String] = [
            "Content-Type": "text/plain; charset=utf-8",
            "Content-Length": "0",
            "Access-Control-Allow-Origin": "*",
        ]
        if let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) {
            task.didReceive(response)
            task.didReceive(Data())
            task.didFinish()
        }
    }

    static func mimeType(forPathExtension ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "ttc": return "font/collection"
        case "wasm": return "application/wasm"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - Artwork JPEG Encoder & Color Hex Helpers

enum FoliaImageBridge {
    static func encodedCoverJPEG(from image: PlatformImage?, maxDimension: CGFloat = 640) -> Data? {
        guard let image, let cgImage = image.cgImageRef else { return nil }
        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        guard srcW > 0, srcH > 0 else { return nil }

        let scale = min(1.0, maxDimension / max(srcW, srcH))
        let dstW = max(1, Int((srcW * scale).rounded()))
        let dstH = max(1, Int((srcH * scale).rounded()))

        #if os(iOS)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: dstW, height: dstH))
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        }
        return scaled.jpegData(compressionQuality: 0.84)
        #else
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: dstW,
            pixelsHigh: dstH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: NSRect(x: 0, y: 0, width: dstW, height: dstH),
            from: .zero,
            operation: .copy,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84])
        #endif
    }

    static func hexString(from color: Color) -> String {
        #if os(iOS)
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        #else
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getRed(&r, green: &g, blue: &b, alpha: &a)
        #endif
        let ri = Int(max(0, min(255, (r * 255).rounded())))
        let gi = Int(max(0, min(255, (g * 255).rounded())))
        let bi = Int(max(0, min(255, (b * 255).rounded())))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

// MARK: - Thermal & GPU Power Budget for Folia WebGL Stage

/// Adaptive DPR and frame-rate budget for the embedded Folia WebGL / PixiJS / Three.js stage.
/// Caps total rendered GPU pixels per device class (modern iPhone, large-screen iPad, and older / low-RAM
/// devices) so fragment shaders stay cool and responsive without saturating the GPU or killing WebContent.
enum FoliaThermalBudget {
    struct Limits: Equatable, Sendable {
        let maxDPR: Double
        let targetFPS: Int
        let forceLowPowerShader: Bool
    }

    static var isCurrentPlatformMobile: Bool {
        #if os(iOS)
        return true
        #else
        return false
        #endif
    }

    static var isCurrentOSLegacy: Bool {
        #if os(iOS)
        if #available(iOS 17.0, *) { return false }
        return true
        #else
        return false
        #endif
    }

    static func currentViewportSize() -> CGSize {
        #if os(iOS)
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let size = scene.screen.bounds.size
            if size.width > 0 && size.height > 0 { return size }
        }
        return CGSize(width: 393, height: 852)
        #else
        return NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900)
        #endif
    }

    static func isLegacyHardware(
        isMobile: Bool,
        physicalMemoryBytes: UInt64,
        isLegacyOS: Bool
    ) -> Bool {
        if isLegacyOS { return true }
        // iPhone 11 / 12 / 13 / SE / older iPads (<= 4 GB RAM) run hotter & hit WebContent OOM faster.
        return isMobile && physicalMemoryBytes > 0 && physicalMemoryBytes < 5_000_000_000
    }

    static func limits(
        thermalState: ProcessInfo.ThermalState,
        userLowPower: Bool,
        isMobile: Bool
    ) -> Limits {
        limits(
            thermalState: thermalState,
            userLowPower: userLowPower,
            isMobile: isMobile,
            viewportSize: isMobile ? CGSize(width: 393, height: 852) : CGSize(width: 1440, height: 900),
            physicalMemoryBytes: 8_000_000_000,
            isLegacyOS: false
        )
    }

    static func limits(
        thermalState: ProcessInfo.ThermalState,
        userLowPower: Bool,
        isMobile: Bool,
        viewportSize: CGSize,
        physicalMemoryBytes: UInt64,
        isLegacyOS: Bool
    ) -> Limits {
        let legacy = isLegacyHardware(
            isMobile: isMobile,
            physicalMemoryBytes: physicalMemoryBytes,
            isLegacyOS: isLegacyOS
        )
        let width = max(320, Double(viewportSize.width))
        let height = max(320, Double(viewportSize.height))
        let area = width * height
        let isLargeTablet = isMobile && max(width, height) >= 950

        func clampedDPR(cap: Double, pixelBudget: Double) -> Double {
            let budgetDPR = sqrt(max(1, pixelBudget) / area)
            return max(1.0, min(cap, (budgetDPR * 100).rounded() / 100))
        }

        if userLowPower || legacy {
            let budget: Double = isMobile ? 650_000 : 1_800_000
            let cap: Double = isMobile ? 1.15 : 1.5
            let fps = thermalState == .critical ? 20 : 24
            return Limits(
                maxDPR: clampedDPR(cap: cap, pixelBudget: budget),
                targetFPS: fps,
                forceLowPowerShader: true
            )
        }

        if isLargeTablet {
            // iPad screens (e.g. iPad Air 7 11"/13") have 3x–4x the point area of an iPhone;
            // cap total WebGL fragment pixels to <= 1.1M so stage transitions stay instant & cool.
            switch thermalState {
            case .nominal:
                return Limits(maxDPR: clampedDPR(cap: 1.25, pixelBudget: 1_100_000), targetFPS: 36, forceLowPowerShader: false)
            case .fair:
                return Limits(maxDPR: clampedDPR(cap: 1.10, pixelBudget: 900_000), targetFPS: 30, forceLowPowerShader: true)
            case .serious:
                return Limits(maxDPR: 1.0, targetFPS: 24, forceLowPowerShader: true)
            case .critical:
                return Limits(maxDPR: 1.0, targetFPS: 20, forceLowPowerShader: true)
            @unknown default:
                return Limits(maxDPR: clampedDPR(cap: 1.10, pixelBudget: 900_000), targetFPS: 30, forceLowPowerShader: true)
            }
        }

        switch thermalState {
        case .nominal:
            let cap: Double = isMobile ? 1.35 : 2.0
            let budget: Double = isMobile ? 1_000_000 : 3_200_000
            return Limits(maxDPR: clampedDPR(cap: cap, pixelBudget: budget), targetFPS: isMobile ? 40 : 60, forceLowPowerShader: false)
        case .fair:
            let cap: Double = isMobile ? 1.20 : 1.75
            let budget: Double = isMobile ? 850_000 : 2_400_000
            return Limits(maxDPR: clampedDPR(cap: cap, pixelBudget: budget), targetFPS: isMobile ? 30 : 48, forceLowPowerShader: isMobile)
        case .serious:
            let cap: Double = isMobile ? 1.05 : 1.5
            let budget: Double = isMobile ? 700_000 : 1_800_000
            return Limits(maxDPR: clampedDPR(cap: cap, pixelBudget: budget), targetFPS: 24, forceLowPowerShader: true)
        case .critical:
            return Limits(maxDPR: 1.0, targetFPS: 20, forceLowPowerShader: true)
        @unknown default:
            let cap: Double = isMobile ? 1.20 : 1.75
            let budget: Double = isMobile ? 850_000 : 2_400_000
            return Limits(maxDPR: clampedDPR(cap: cap, pixelBudget: budget), targetFPS: isMobile ? 30 : 48, forceLowPowerShader: isMobile)
        }
    }

    static func currentLimits(userLowPower: Bool) -> Limits {
        limits(
            thermalState: ProcessInfo.processInfo.thermalState,
            userLowPower: userLowPower,
            isMobile: isCurrentPlatformMobile,
            viewportSize: currentViewportSize(),
            physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory,
            isLegacyOS: isCurrentOSLegacy
        )
    }

    static func makeThermalGuardScript(initial: Limits, isLegacyOS: Bool = FoliaThermalBudget.isCurrentOSLegacy) -> WKUserScript {
        // Cap devicePixelRatio without hijacking requestAnimationFrame.
        // On iOS 16.x (especially 16.4 where OffscreenCanvas was newly introduced with partial
        // 2D/WebGL interop bugs in WKWebView), disable OffscreenCanvas so Three.js, PixiJS,
        // and text-measurement modules cleanly use standard HTMLCanvasElement instead of stalling.
        let source = #"""
        (function(){
          if (window.__codaThermalGuardInstalled) return;
          window.__codaThermalGuardInstalled = true;
          if (__IS_LEGACY_OS__) {
            try {
              Object.defineProperty(window, 'OffscreenCanvas', {
                configurable: true,
                writable: true,
                value: undefined
              });
            } catch(_) {
              try { window.OffscreenCanvas = undefined; } catch(__) {}
            }
          }
          var rawDPR = Math.max(1, Number(window.devicePixelRatio) || 1);
          window.__codaFoliaMaxDPR = __INIT_DPR__;
          try {
            Object.defineProperty(window, 'devicePixelRatio', {
              configurable: true,
              get: function(){ return Math.min(rawDPR, window.__codaFoliaMaxDPR || rawDPR); }
            });
          } catch(_) {}
          window.__codaSetFoliaBudget = function(maxDPR) {
            if (typeof maxDPR === 'number' && isFinite(maxDPR) && maxDPR >= 1) {
              window.__codaFoliaMaxDPR = maxDPR;
            }
          };
          window.addEventListener('error', function(ev) {
            try {
              var msg = (ev && (ev.message || (ev.error && ev.error.message))) || 'Window error';
              window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.codaStage &&
                window.webkit.messageHandlers.codaStage.postMessage({ type: 'error', message: String(msg) });
            } catch(_) {}
          });
          window.addEventListener('unhandledrejection', function(ev) {
            try {
              var r = ev && ev.reason;
              var msg = (r && r.message) ? r.message : String(r || 'Unhandled rejection');
              window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.codaStage &&
                window.webkit.messageHandlers.codaStage.postMessage({ type: 'error', message: String(msg) });
            } catch(_) {}
          });
        })();
        """#
            .replacingOccurrences(of: "__INIT_DPR__", with: String(format: "%.2f", initial.maxDPR))
            .replacingOccurrences(of: "__IS_LEGACY_OS__", with: isLegacyOS ? "true" : "false")

        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }
}

// MARK: - Weak Script Message Proxy (Avoids WKUserContentController Retain Cycle)

private final class WeakStageMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: FoliaStageCoordinator?

    init(target: FoliaStageCoordinator) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.handleMessage(message.body)
    }
}

// MARK: - Shared WebView Coordinator (macOS & iOS)

@MainActor
final class FoliaStageCoordinator: NSObject, WKNavigationDelegate {
    let schemeHandler = FoliaBundleSchemeHandler()
    weak var webView: WKWebView?

    var onSeek: ((TimeInterval) -> Void)?
    var onLongPressLyric: ((Int) -> Void)?
    var onTapStage: (() -> Void)?

    private var isReady = false
    private var lastContentSignature: ContentSignature?
    private var lastModeRaw: String?
    private var lastBackgroundModeRaw: String?
    private var lastCoverKey: String = ""
    private var lastFontKey: String = ""
    private var pendingStateJSON: String?
    private var clockTimer: Timer?
    private var clockInterval: TimeInterval = 0
    private var postSwitchSyncTask: Task<Void, Never>?
    private var foregroundObservers: [NSObjectProtocol] = []
    private var isClockActive = false
    private var isVisible = true
    private var isStaticMode = false
    private var userLowPower = false
    private var lastAppliedLimits: FoliaThermalBudget.Limits?
    private var lastPushedPlaying: Bool = false
    private var lastPushedOffset: TimeInterval = 0
    private var lastPushedTime: TimeInterval = -1
    private var recentCrashDates: [Date] = []
    private var crashFallbackLowPower = false

    private struct ContentSignature: Equatable {
        let trackID: Int?
        let lyricsHash: Int
        let coverKey: String
        let showTranslation: Bool
        let showRomaji: Bool
        let customFontID: String?
        let staticMode: Bool
        let lowPower: Bool
    }

    func configureWebView(_ webView: WKWebView) {
        self.webView = webView
        webView.navigationDelegate = self
        installForegroundObservers()
        webView.load(URLRequest(url: FoliaBundleSchemeHandler.entryURL))
    }

    private func installForegroundObservers() {
        removeForegroundObservers()
        let center = NotificationCenter.default
        #if os(iOS)
        let names: [Notification.Name] = [
            UIApplication.didBecomeActiveNotification,
            UIApplication.willEnterForegroundNotification,
        ]
        #else
        let names: [Notification.Name] = [
            NSApplication.didBecomeActiveNotification,
        ]
        #endif
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleAppForegrounded()
                }
            }
            foregroundObservers.append(token)
        }

        let thermalToken = center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyThermalBudget(force: true)
            }
        }
        foregroundObservers.append(thermalToken)
    }

    private func applyThermalBudget(force: Bool = false) {
        let limits = FoliaThermalBudget.currentLimits(userLowPower: userLowPower)
        guard force || limits != lastAppliedLimits else { return }
        lastAppliedLimits = limits
        guard let webView else { return }
        let js = String(
            format: "window.__codaSetFoliaBudget&&window.__codaSetFoliaBudget(%.2f);",
            limits.maxDPR
        )
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func removeForegroundObservers() {
        let center = NotificationCenter.default
        for token in foregroundObservers {
            center.removeObserver(token)
        }
        foregroundObservers.removeAll()
    }

    private func handleAppForegrounded() {
        guard let webView else { return }
        // Verify that iOS/macOS did not terminate or suspend the WebContent process while backgrounded.
        webView.evaluateJavaScript("typeof window.CodaFoliaBridge === 'object'") { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let alive = (result as? Bool) == true && error == nil
                if !alive {
                    self.recoverWebContentProcess()
                    return
                }
                self.isReady = true
                self.applyThermalBudget(force: true)
                self.pushClockSample()
                let shouldTick = PlayerService.shared.isPlaying && self.isVisible
                self.setClockRunning(false)
                self.setClockRunning(shouldTick)
                self.scheduleFollowUpSyncPulses()
            }
        }
    }

    private func recoverWebContentProcess() {
        guard let webView else { return }
        let now = Date()
        recentCrashDates.append(now)
        recentCrashDates.removeAll { now.timeIntervalSince($0) > 30 }

        if recentCrashDates.count >= 4 {
            RunLog.warning(.playback, "Folia 舞台 WebContent 连续崩溃 \(recentCrashDates.count) 次，已自动切回经典歌词防卡死")
            setClockRunning(false)
            isReady = false
            Task { @MainActor in
                SettingsManager.shared.foliaKineticLyricsEnabled = false
                ToastCenter.shared.show("当前设备显存不足，已自动切回经典歌词以防卡死")
            }
            return
        }

        if recentCrashDates.count >= 2 {
            crashFallbackLowPower = true
            RunLog.warning(.playback, "Folia 舞台 WebContent 显存紧张，自动切换轻量静止模式恢复")
            Task { @MainActor in
                if SettingsManager.shared.foliaStageModeRaw != FoliaStageMode.still.rawValue {
                    SettingsManager.shared.foliaStageModeRaw = FoliaStageMode.still.rawValue
                }
                ToastCenter.shared.show("检测到设备显存吃紧，已自动切至轻量舞台防卡顿")
            }
        } else {
            RunLog.warning(.playback, "Folia 舞台 WebContent 进程已恢复重载")
        }

        isReady = false
        lastAppliedLimits = nil
        setClockRunning(false)
        // Force full state re-push once the reloaded page emits `ready`.
        lastContentSignature = nil
        lastModeRaw = nil
        lastBackgroundModeRaw = nil
        webView.load(URLRequest(url: FoliaBundleSchemeHandler.entryURL))
    }

    private func scheduleFollowUpSyncPulses() {
        postSwitchSyncTask?.cancel()
        postSwitchSyncTask = Task { @MainActor [weak self] in
            for delayMs in [180, 500, 1000] {
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled, let self, self.isReady else { return }
                self.pushClockSample()
            }
        }
    }

    func update(
        mode: FoliaStageMode,
        backgroundMode: FoliaBackgroundMode,
        track: Track?,
        lyrics: ParsedLyrics?,
        palette: ArtworkColors,
        artworkImage: PlatformImage?,
        showTranslation: Bool,
        showRomaji: Bool,
        customFont: LyricFontLibrary.Face?,
        staticMode: Bool,
        lowPower: Bool,
        isPlaying: Bool,
        isVisible: Bool
    ) {
        let wasVisible = self.isVisible
        let wasStaticMode = self.isStaticMode
        self.isVisible = isVisible
        self.isStaticMode = staticMode
        self.userLowPower = lowPower

        let thermalLimits = FoliaThermalBudget.currentLimits(userLowPower: lowPower || crashFallbackLowPower)
        let effectiveLowPower = lowPower || crashFallbackLowPower || thermalLimits.forceLowPowerShader
        applyThermalBudget()

        // Update same-origin cover texture only when track/artwork identity changes.
        let coverKey: String
        if let track, artworkImage != nil {
            coverKey = "\(track.id)-\(track.album.picUrl?.hashValue ?? 0)"
        } else {
            coverKey = ""
        }
        if coverKey != lastCoverKey {
            lastCoverKey = coverKey
            let maxDim: CGFloat = effectiveLowPower ? 384 : 512
            let jpeg = coverKey.isEmpty ? nil : FoliaImageBridge.encodedCoverJPEG(from: artworkImage, maxDimension: maxDim)
            schemeHandler.updateCover(key: coverKey, jpegData: jpeg)
        }

        // Update same-origin custom lyric font only when selection changes.
        let fontKey = customFont?.id ?? ""
        if fontKey != lastFontKey {
            lastFontKey = fontKey
            schemeHandler.updateCustomFont(key: fontKey, fileURL: customFont?.url)
        }

        let contentSignature = ContentSignature(
            trackID: track?.id,
            lyricsHash: lyrics?.hashValue ?? 0,
            coverKey: coverKey,
            showTranslation: showTranslation,
            showRomaji: showRomaji,
            customFontID: customFont?.id,
            staticMode: staticMode,
            lowPower: effectiveLowPower
        )

        let player = PlayerService.shared
        let rawLive = player.livePlaybackTime + player.lyricsTimeOffset
        let liveTime = rawLive.isFinite ? max(0, rawLive) : 0
        let rawRate = Double(AudioStudioManager.shared.tuning.effectivePlaybackRate)
        let rate = rawRate.isFinite ? max(0.25, rawRate) : 1.0
        let safePlayerDuration = player.duration.isFinite && player.duration > 0 ? player.duration : 0
        let effectiveInitialPlaying = isPlaying && isVisible && !staticMode

        if contentSignature != lastContentSignature {
            lastContentSignature = contentSignature
            lastModeRaw = mode.rawValue
            lastBackgroundModeRaw = backgroundMode.rawValue

            let coverURLString: String? = coverKey.isEmpty
                ? nil
                : "coda-folia://stage/__cover/\(coverKey).jpg"
            let fontURLString: String? = customFont.map { _ in
                "coda-folia://stage/__font/\(abs(fontKey.hashValue))"
            }
            let fontFamilyString: String? = customFont == nil ? nil : "CodaCustomLyricFont"

            let trackDTO: FoliaStageTrackDTO? = track.map { t in
                FoliaStageTrackDTO(
                    id: String(t.id),
                    title: t.name,
                    artist: t.artistNames,
                    album: t.album.name.isEmpty ? nil : t.album.name,
                    duration: player.duration > 0 ? player.duration : Double(t.duration) / 1000.0,
                    coverUrl: coverURLString,
                    seed: "\(t.id)-\(t.name)"
                )
            }
            let lineDTOs = FoliaLyricPayloadBuilder.buildLines(
                from: lyrics,
                duration: player.duration > 0 ? player.duration : Double(track?.duration ?? 0) / 1000.0
            )
            let paletteHex = [
                FoliaImageBridge.hexString(from: palette.primary),
                FoliaImageBridge.hexString(from: palette.secondary),
            ]

            let dto = FoliaStageStateDTO(
                mode: mode.rawValue,
                backgroundMode: backgroundMode.rawValue,
                track: trackDTO,
                lines: lineDTOs,
                paletteColors: paletteHex,
                showTranslation: showTranslation,
                showRomaji: showRomaji,
                customFontUrl: fontURLString,
                customFontFamily: fontFamilyString,
                staticMode: staticMode,
                lowPower: effectiveLowPower,
                isDaylight: false,
                playing: effectiveInitialPlaying,
                time: liveTime,
                rate: rate,
                duration: safePlayerDuration
            )

            if let data = try? JSONEncoder().encode(dto),
               let json = String(data: data, encoding: .utf8) {
                pendingStateJSON = json
                if isReady {
                    flushPendingState()
                    scheduleFollowUpSyncPulses()
                }
            }
        } else {
            // Lightweight hot-switch when only visualizer mode or background changes:
            // never re-serialize/reset lyrics or cover palette, and immediately re-lock audio clock.
            if lastModeRaw != mode.rawValue {
                lastModeRaw = mode.rawValue
                if isReady, let webView {
                    webView.evaluateJavaScript(
                        "window.CodaFoliaBridge&&window.CodaFoliaBridge.setMode('\(mode.rawValue)');",
                        completionHandler: nil
                    )
                    pushClockSample()
                    scheduleFollowUpSyncPulses()
                }
            }
            if lastBackgroundModeRaw != backgroundMode.rawValue {
                lastBackgroundModeRaw = backgroundMode.rawValue
                if isReady, let webView {
                    webView.evaluateJavaScript(
                        "window.CodaFoliaBridge&&window.CodaFoliaBridge.setBackgroundMode('\(backgroundMode.rawValue)');",
                        completionHandler: nil
                    )
                    // Changing backgroundMode updates `resetKey` inside stage-BIOZES2k.js and remounts
                    // the visualizer; re-lock the live audio clock immediately so lyrics never stall.
                    pushClockSample()
                    scheduleFollowUpSyncPulses()
                }
            }
        }

        let effectivePlaying = isPlaying && isVisible && !staticMode
        let offsetChanged = abs(player.lyricsTimeOffset - lastPushedOffset) > 0.001
        let jumpedWhilePaused = !effectivePlaying && abs(liveTime - lastPushedTime) > 0.05
        if isReady && (effectivePlaying != lastPushedPlaying || wasVisible != isVisible || wasStaticMode != staticMode || offsetChanged || jumpedWhilePaused) {
            pushClockSample()
        }

        // Keep clockTimer running even in static/low-power mode so JS keeps advancing
        // `currentLineIndex` without continuous 60fps rAF motion.
        let shouldTick = isReady && isPlaying && isVisible
        setClockRunning(shouldTick)
    }

    func handleMessage(_ body: Any) {
        guard let dict = body as? [String: Any],
              let type = dict["type"] as? String else { return }
        switch type {
        case "ready":
            isReady = true
            applyThermalBudget(force: true)
            flushPendingState()
            if let mode = lastModeRaw, let webView {
                webView.evaluateJavaScript("window.CodaFoliaBridge&&window.CodaFoliaBridge.setMode('\(mode)');", completionHandler: nil)
            }
            if let bg = lastBackgroundModeRaw, let webView {
                webView.evaluateJavaScript("window.CodaFoliaBridge&&window.CodaFoliaBridge.setBackgroundMode('\(bg)');", completionHandler: nil)
            }
            pushClockSample()
            scheduleFollowUpSyncPulses()
            let shouldTick = PlayerService.shared.isPlaying && isVisible
            setClockRunning(shouldTick)
        case "requestSync":
            pushClockSample()
            let shouldTick = PlayerService.shared.isPlaying && isVisible
            setClockRunning(shouldTick)
        case "seek":
            if let time = dict["time"] as? Double, time.isFinite, time >= 0 {
                onSeek?(time)
            }
        case "longPressLine":
            let idx = (dict["lineIndex"] as? Int) ?? (dict["lineIndex"] as? Double).map(Int.init) ?? -1
            onLongPressLyric?(idx)
        case "tapStage":
            onTapStage?()
        case "error":
            if let msg = dict["message"] as? String {
                RunLog.error(.playback, "Folia 舞台渲染异常：\(msg)")
            }
        default:
            break
        }
    }

    private func flushPendingState() {
        guard isReady, let json = pendingStateJSON, let webView else { return }
        pendingStateJSON = nil
        webView.evaluateJavaScript("window.CodaFoliaBridge&&window.CodaFoliaBridge.setState(\(json));", completionHandler: nil)
    }

    private func setClockRunning(_ shouldRun: Bool) {
        let desiredInterval: TimeInterval = isStaticMode ? 0.35 : 0.10
        guard shouldRun != isClockActive || (shouldRun && clockInterval != desiredInterval) else { return }
        isClockActive = shouldRun
        clockInterval = shouldRun ? desiredInterval : 0
        clockTimer?.invalidate()
        clockTimer = nil
        guard shouldRun else {
            if isReady {
                pushClockSample()
            }
            return
        }
        // 10 Hz audio-clock + 6-band FFT anchor; JS extrapolates continuously via performance.now()
        // between samples, cutting Swift↔WebContent IPC wakeups by 60% without losing vocal lock.
        // In static/low-power mode, keep ticking at ~3 Hz (0.35s) with `playing: false` so lyrics
        // continue advancing line-by-line without heavy 60fps motion.
        let timer = Timer(timeInterval: desiredInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pushClockSample()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    private func pushClockSample() {
        guard isReady, let webView else { return }
        let player = PlayerService.shared
        let settings = SettingsManager.shared
        let playing = player.isPlaying && isVisible && !isStaticMode
        let rawTime = player.livePlaybackTime + player.lyricsTimeOffset
        let time = rawTime.isFinite ? max(0, rawTime) : 0
        let duration = player.duration.isFinite ? max(0, player.duration) : 0
        let rawRate = Double(AudioStudioManager.shared.tuning.effectivePlaybackRate)
        let rate = rawRate.isFinite ? max(0.25, rawRate) : 1.0
        lastPushedPlaying = playing
        lastPushedOffset = player.lyricsTimeOffset
        lastPushedTime = time

        let thermal = FoliaThermalBudget.currentLimits(userLowPower: userLowPower)
        let skipSpectrum = lastModeRaw == FoliaStageMode.still.rawValue || settings.lowPowerMode || thermal.forceLowPowerShader || !playing
        let spectrum = AudioSpectrum.shared
        let clampBand: (Float) -> Float = { $0.isFinite ? max(0, min(1, $0)) : 0 }
        let b0, b1, b2, b3, b4, b5: Float
        if !skipSpectrum && spectrum.isLive {
            b0 = clampBand(spectrum.backgroundLevel(at: 0))
            b1 = clampBand(spectrum.backgroundLevel(at: 1))
            b2 = clampBand(spectrum.backgroundLevel(at: 2))
            b3 = clampBand(spectrum.backgroundLevel(at: 3))
            b4 = clampBand(spectrum.backgroundLevel(at: 4))
            b5 = clampBand(spectrum.backgroundLevel(at: 5))
        } else {
            b0 = 0; b1 = 0; b2 = 0; b3 = 0; b4 = 0; b5 = 0
        }

        let js = String(
            format: "window.CodaFoliaBridge&&window.CodaFoliaBridge.syncClock({time:%.4f,playing:%@,rate:%.3f,duration:%.3f,bands:[%.3f,%.3f,%.3f,%.3f,%.3f,%.3f]});",
            time,
            playing ? "true" : "false",
            rate,
            duration,
            b0, b1, b2, b3, b4, b5
        )
        webView.evaluateJavaScript(js) { _, error in
            if let error {
                RunLog.warning(.playback, "Folia 时钟同步脚本异常：\(error.localizedDescription)")
            }
        }
    }

    func teardown() {
        removeForegroundObservers()
        postSwitchSyncTask?.cancel()
        postSwitchSyncTask = nil
        clockTimer?.invalidate()
        clockTimer = nil
        clockInterval = 0
        isClockActive = false
        isReady = false
        lastAppliedLimits = nil
        pendingStateJSON = nil
        if let webView {
            webView.navigationDelegate = nil
            // Explicitly halt stage clock and lose WebGL contexts so GPU/VRAM drops to zero immediately.
            webView.evaluateJavaScript(
                """
                try{window.CodaFoliaBridge&&window.CodaFoliaBridge.syncClock({time:0,playing:false,rate:1,duration:0,bands:[0,0,0,0,0,0]});}catch(_){}
                try{document.querySelectorAll('canvas').forEach(function(c){var g=c.getContext('webgl2')||c.getContext('webgl');if(g){var e=g.getExtension('WEBGL_lose_context');if(e)e.loseContext();}});}catch(_){}
                """,
                completionHandler: nil
            )
            webView.stopLoading()
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "codaStage")
            webView.configuration.userContentController.removeAllUserScripts()
            webView.loadHTMLString("", baseURL: nil)
        }
        schemeHandler.updateCover(key: "", jpegData: nil)
        webView = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        recoverWebContentProcess()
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

// MARK: - Platform Representable (macOS NSViewRepresentable / iOS UIViewRepresentable)

struct FoliaStageWebView {
    let mode: FoliaStageMode
    let backgroundMode: FoliaBackgroundMode
    let track: Track?
    let lyrics: ParsedLyrics?
    let palette: ArtworkColors
    let artworkImage: PlatformImage?
    let showTranslation: Bool
    let showRomaji: Bool
    let customFont: LyricFontLibrary.Face?
    let staticMode: Bool
    let lowPower: Bool
    let isPlaying: Bool
    let isVisible: Bool
    let onSeek: (TimeInterval) -> Void
    let onLongPressLyric: (Int) -> Void
    let onTapStage: () -> Void

    @MainActor
    private func makeConfiguration(coordinator: FoliaStageCoordinator) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(coordinator.schemeHandler, forURLScheme: FoliaBundleSchemeHandler.scheme)
        config.userContentController.addUserScript(
            FoliaThermalBudget.makeThermalGuardScript(
                initial: FoliaThermalBudget.currentLimits(userLowPower: lowPower)
            )
        )
        config.userContentController.add(WeakStageMessageHandler(target: coordinator), name: "codaStage")
        config.allowsAirPlayForMediaPlayback = false
        config.suppressesIncrementalRendering = false
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        #endif
        return config
    }

    @MainActor
    private func sync(coordinator: FoliaStageCoordinator) {
        coordinator.onSeek = onSeek
        coordinator.onLongPressLyric = onLongPressLyric
        coordinator.onTapStage = onTapStage
        coordinator.update(
            mode: mode,
            backgroundMode: backgroundMode,
            track: track,
            lyrics: lyrics,
            palette: palette,
            artworkImage: artworkImage,
            showTranslation: showTranslation,
            showRomaji: showRomaji,
            customFont: customFont,
            staticMode: staticMode,
            lowPower: lowPower,
            isPlaying: isPlaying,
            isVisible: isVisible
        )
    }
}

#if os(macOS)
extension FoliaStageWebView: NSViewRepresentable {
    func makeCoordinator() -> FoliaStageCoordinator {
        FoliaStageCoordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = makeConfiguration(coordinator: context.coordinator)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.configureWebView(webView)
        sync(coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        sync(coordinator: context.coordinator)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: FoliaStageCoordinator) {
        coordinator.teardown()
    }
}
#else
extension FoliaStageWebView: UIViewRepresentable {
    func makeCoordinator() -> FoliaStageCoordinator {
        FoliaStageCoordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = makeConfiguration(coordinator: context.coordinator)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isOpaque = false
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.configureWebView(webView)
        sync(coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        sync(coordinator: context.coordinator)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: FoliaStageCoordinator) {
        coordinator.teardown()
    }
}
#endif
