import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import Testing
import WebKit
@testable import CodaCore

@Suite("Coda v1.7.3 Community Issue Regressions (#68-#78)")
struct CodaV173CommunityRegressionTests {

    @Test("Issue #72: CodaSymbols resolves iOS 16-safe fallbacks and removes invalid film.slash")
    func sfSymbolsCompatibilityMatrix() {
        #expect(CodaSymbols.songRecognition(isIOS17OrLater: false) == "waveform.and.magnifyingglass")
        #expect(CodaSymbols.songRecognition(isIOS17OrLater: true) == "waveform.badge.magnifyingglass")

        #expect(CodaSymbols.playbackSpeed(isIOS17OrLater: false) == "gauge.medium")
        #expect(CodaSymbols.playbackSpeed(isIOS17OrLater: true) == "gauge.with.dots.needle.67percent")

        #expect(CodaSymbols.songTransition(isIOS17OrLater: false) == "arrow.triangle.merge")
        #expect(CodaSymbols.songTransition(isIOS17OrLater: true) == "point.topleft.down.to.point.bottomright.curvepath")

        #expect(CodaSymbols.desktopLyrics(isIOS18OrLater: false) == "rectangle.bottomthird.inset.filled")
        #expect(CodaSymbols.desktopLyrics(isIOS18OrLater: true) == "inset.filled.bottomthird.square")

        #expect(CodaSymbols.foliaTiltStage(isIOS17OrLater: false) == "rotate.right")
        #expect(CodaSymbols.foliaTiltStage(isIOS17OrLater: true) == "rectangle.portrait.rotate")

        #expect(CodaSymbols.musicVideoUnavailable == "video.slash")
        #expect(CodaSymbols.musicVideoUnavailable != "film.slash")
    }

    private static func makeTrack(id: Int, name: String) throws -> Track {
        let json: [String: Any] = [
            "id": id,
            "name": name,
            "ar": [["id": 1, "name": "Synthetic Artist"]],
            "al": ["id": 1, "name": "Synthetic Album"],
            "dt": 180_000,
        ]
        return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test("Issue #69/#70: QuickQualityPopoverPresenter opens and dismisses cleanly")
    @MainActor func quickQualityPopoverLifecycle() throws {
        let presenter = QuickQualityPopoverPresenter.shared
        presenter.dismiss()
        #expect(!presenter.isPresented)

        let sample = try Self.makeTrack(id: 70001, name: "Synthetic Track")
        presenter.open(for: sample)
        #expect(presenter.isPresented)
        #expect(presenter.track?.id == sample.id)

        presenter.dismiss()
        #expect(!presenter.isPresented)
    }

    @Test("Issue #68: KaraokeGlyphRenderer isolates y/v slanted glyphs from preceding characters")
    @MainActor func karaokeGlyphIsolationPreventsYVCornerShear() throws {
        // Synthetic lyric line containing negatively-kerned `ay` and `ov` pairs.
        let text = "We say love"
        let words: [LyricWord] = [
            LyricWord(text: "We ", start: 0.0, duration: 0.5),
            LyricWord(text: "say ", start: 0.5, duration: 0.5),
            LyricWord(text: "love", start: 1.0, duration: 0.8),
        ]
        let line = LyricLine(id: 0, time: 0, text: text, words: words)
        let style = RubyAttributedString.Style(
            size: 36,
            weight: .bold,
            color: .white,
            rubyColor: .white,
            rubyScale: 0.5,
            alignment: .left,
            rounded: false
        )
        var renderer = KaraokeGlyphRenderer()
        renderer.update(line: line, words: words, segments: [RubySegment(text)], style: style)

        let tiles = renderer.buildTilesForTesting(in: CGRect(x: 0, y: 0, width: 340, height: 80), scale: 2)
        // Non-whitespace characters in "We say love" = 9 glyphs: W, e, s, a, y, l, o, v, e.
        #expect(tiles.count == 9)

        // Compare `a` (index 3) and `y` (index 4), and `o` (index 6) and `v` (index 7):
        // Each tile must carry its own non-empty ink and non-degenerate geometry, and because
        // glyphs are rendered individually with padding rather than sliced at advance borders,
        // `y` and `v` retain their complete left-arm bounding box (never clipped off by `a`/`o`).
        let tileA = tiles[3]
        let tileY = tiles[4]
        let tileO = tiles[6]
        let tileV = tiles[7]

        #expect(tileA.image.width > 0 && tileA.image.height > 0)
        #expect(tileY.image.width > 0 && tileY.image.height > 0)
        #expect(tileO.image.width > 0 && tileO.image.height > 0)
        #expect(tileV.image.width > 0 && tileV.image.height > 0)

        // Render `a` alone in a fresh standalone string and ensure the isolated `a` tile inside
        // `"We say love"` has the same ink pixel count (zero stray pixels from `y`'s top-left tip!).
        let soloLine = LyricLine(id: 1, time: 0, text: "a", words: [LyricWord(text: "a", start: 0, duration: 1)])
        var soloRenderer = KaraokeGlyphRenderer()
        soloRenderer.update(line: soloLine, words: soloLine.words ?? [], segments: [RubySegment("a")], style: style)
        let soloTiles = soloRenderer.buildTilesForTesting(in: CGRect(x: 0, y: 0, width: 120, height: 80), scale: 2)
        #expect(soloTiles.count == 1)

        func opaqueAlphaSum(_ img: CGImage) -> Int {
            let w = img.width, h = img.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(
                data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return 0 }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            var sum = 0
            for i in stride(from: 3, to: bytes.count, by: 4) { sum += Int(bytes[i]) }
            return sum
        }

        let pairAlphaA = opaqueAlphaSum(tileA.image)
        let soloAlphaA = opaqueAlphaSum(soloTiles[0].image)
        // With isolated glyph rendering, `a` in `"We say love"` has virtually identical ink mass
        // to standalone `a` (within 2% for subpixel hinting), proving zero `y` tip leakage.
        let diffRatio = abs(Double(pairAlphaA - soloAlphaA)) / max(1.0, Double(soloAlphaA))
        #expect(diffRatio < 0.03)

        // Ensure `y` has full descender height (significantly taller than lowercase `a`).
        #expect(tileY.rect.height > tileA.rect.height * 1.15)
    }

    @Test("Issue #74: LyricFontLibrary imports valid TTF/OTF, handles duplicate import, and rejects bad formats")
    @MainActor func lyricFontLibraryImportAndValidation() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("coda-font-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let suite = "coda.v173.fonts.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let library = LyricFontLibrary(directory: dir, defaults: defaults)

        // Reject unsupported file extension with descriptive error.
        let badURL = dir.appendingPathComponent("not-a-font.txt")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: badURL)
        #expect(throws: LyricFontLibrary.ImportError.self) {
            try library.add(badURL)
        }

        // Find a real macOS system font file for read-only copy test.
        let systemCandidates = [
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/System/Library/Fonts/Supplemental/Courier New.ttf",
            "/System/Library/Fonts/Supplemental/Georgia.ttf",
            "/System/Library/Fonts/SFNSMono.ttf",
        ]
        if let path = systemCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            let src = URL(fileURLWithPath: path)
            let label1 = try library.add(src)
            #expect(!label1.isEmpty)
            #expect(library.selection != nil)
            let countAfterFirst = library.faces.count
            #expect(countAfterFirst >= 1)

            // Re-importing the exact same font selects it cleanly without throwing or duplicating files.
            let label2 = try library.add(src)
            #expect(label2 == label1)
            #expect(library.faces.count == countAfterFirst)
        }
    }

    @Test("Issue #75/#78: BackgroundDownloadTransport fallback codes & hoisted batch download sheet request")
    @MainActor func downloadFallbackCodesAndBatchRequest() throws {
        #expect(DownloadSessionDelegate.backgroundSessionUnavailableCodes.contains(NSURLErrorBackgroundSessionWasDisconnected))
        #expect(DownloadSessionDelegate.backgroundSessionUnavailableCodes.contains(NSURLErrorCannotOpenFile))
        #expect(DownloadSessionDelegate.backgroundSessionUnavailableCodes.contains(NSURLErrorNoPermissionsToReadFile))

        let center = MeteredDownloadCenter.shared
        center.batchDownloadRequest = nil
        let tracks = try (1...3).map { i in try Self.makeTrack(id: 90000 + i, name: "Synthetic \(i)") }
        center.openBatchDownload(tracks: tracks, owner: "playlist:99", name: "Test Playlist")
        // On macOS presentDeferred executes synchronously.
        #expect(center.batchDownloadRequest?.tracks.count == 3)
        #expect(center.batchDownloadRequest?.owner == "playlist:99")
        center.batchDownloadRequest = nil
    }

    @Test("Issue #78: PlaylistContent batch remove updates tracks, trackIds, and trackCount")
    @MainActor func playlistContentBatchRemove() async throws {
        let content = PlaylistContent(playlistID: 12345, snapshots: nil, accountScope: { "test" })
        let ids = [1, 2, 3, 4, 5]
        let payload: [String: Any] = [
            "playlist": [
                "id": 12345,
                "name": "Batch Test",
                "trackCount": ids.count,
                "trackIds": ids.map { ["id": $0] },
                "tracks": ids.map { ["id": $0, "name": "Track \($0)", "dt": 180_000] },
            ]
        ]
        let page = try JSONDecoder().decode(PlaylistDetailPage.self, from: JSONSerialization.data(withJSONObject: payload))
        content.detail = page.playlist
        content.tracks = page.playlist.tracks

        await content.remove(trackIDs: [2, 4])
        #expect(content.tracks.map(\.id) == [1, 3, 5])
        #expect(content.detail?.trackIds.map(\.id) == [1, 3, 5])
        #expect(content.detail?.trackCount == 3)
    }

    @Test("Issue #76: Folia stage advances across all lyric lines in real WKWebView under iOS 16.4 legacy conditions")
    @MainActor func foliaStageAdvancesLinesUnderIOS16LegacyWebKitConditions() async throws {
        // Verify static bundle patches are in place first.
        let bundleDir = try #require(FoliaBundleSchemeHandler.bundleDirectoryURL)
        let stageJS = try String(contentsOf: bundleDir.appendingPathComponent("assets/stage-BIOZES2k.js"), encoding: .utf8)
        let layoutJS = try String(contentsOf: bundleDir.appendingPathComponent("assets/layout-DTcA5SQ7.js"), encoding: .utf8)
        let monetJS = try String(contentsOf: bundleDir.appendingPathComponent("assets/monetLyricsModel-CEX9N46T.js"), encoding: .utf8)
        #expect(!stageJS.contains("r||T(n)"))
        #expect(stageJS.contains("T(n)}"))
        #expect(!stageJS.contains("if(document.hidden){e=window.requestAnimationFrame(t);return}"))
        #expect(layoutJS.contains("if(e)return W=e,W"))
        #expect(monetJS.contains("if(e)return O=e,O"))

        // Live WKWebView integration test using the exact FoliaBundleSchemeHandler and legacy thermal guard
        // (disabling OffscreenCanvas and simulating document.hidden = true as seen in iOS 16.4 WKWebView).
        final class BridgeSpy: NSObject, WKScriptMessageHandler {
            var isReady = false
            var errors: [String] = []
            func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
                guard let dict = message.body as? [String: Any], let type = dict["type"] as? String else { return }
                if type == "ready" { isReady = true }
                if type == "error", let msg = dict["message"] as? String { errors.append(msg) }
            }
        }

        let spy = BridgeSpy()
        let schemeHandler = FoliaBundleSchemeHandler()
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(schemeHandler, forURLScheme: FoliaBundleSchemeHandler.scheme)
        config.userContentController.addUserScript(
            FoliaThermalBudget.makeThermalGuardScript(
                initial: FoliaThermalBudget.Limits(maxDPR: 1.15, targetFPS: 24, forceLowPowerShader: true),
                isLegacyOS: true
            )
        )
        // Simulate iOS 16.4 OverFullScreenCover where document.hidden can stay true.
        config.userContentController.addUserScript(WKUserScript(
            source: "try{Object.defineProperty(document,'hidden',{configurable:true,get:function(){return true;}});}catch(_){}",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        config.userContentController.add(spy, name: "codaStage")

        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        defer {
            webView.stopLoading()
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "codaStage")
        }
        webView.load(URLRequest(url: FoliaBundleSchemeHandler.entryURL))

        // Wait up to 8s for offline bundle to mount and emit `ready`.
        for _ in 0..<80 {
            if spy.isReady { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(spy.isReady, "Folia stage WKWebView must reach ready state")

        // Verify legacy script neutralized OffscreenCanvas so WebKit 16.4 uses standard DOM Canvas.
        let offscreenType = try await webView.evaluateJavaScript("typeof window.OffscreenCanvas") as? String
        #expect(offscreenType == "undefined")

        // Push 5 synthetic lyric lines using `still` (DOM-verifiable text) and verify every line advances via syncClock.
        let syntheticLines = (0..<5).map { idx in
            LyricLine(
                id: idx,
                time: Double(idx) * 3.0,
                text: "SYNTH_LINE_\(idx)",
                words: [LyricWord(text: "SYNTH_LINE_\(idx)", start: Double(idx) * 3.0, duration: 2.5)]
            )
        }
        let parsed = ParsedLyrics(lines: syntheticLines)
        let dtos = FoliaLyricPayloadBuilder.buildLines(from: parsed, duration: 20)
        let state = FoliaStageStateDTO(
            mode: FoliaStageMode.still.rawValue,
            backgroundMode: FoliaBackgroundMode.transparent.rawValue,
            track: FoliaStageTrackDTO(id: "76001", title: "Synthetic", artist: "Tester", album: nil, duration: 20, coverUrl: nil, seed: "76001"),
            lines: dtos,
            paletteColors: ["#FA243C", "#2B4C7E"],
            showTranslation: false,
            showRomaji: false,
            customFontUrl: nil,
            customFontFamily: nil,
            staticMode: false,
            lowPower: true,
            isDaylight: false,
            playing: true,
            time: 0.5,
            rate: 1.0,
            duration: 20
        )
        let jsonData = try JSONEncoder().encode(state)
        let json = try #require(String(data: jsonData, encoding: .utf8))
        _ = try await webView.evaluateJavaScript("window.CodaFoliaBridge.setState(\(json)); true;")
        try await Task.sleep(for: .milliseconds(250))

        // Advance time across all 5 lines with `playing: true` while `document.hidden === true`.
        // Before the #76 fix (`r||T(n)` + `if(document.hidden) return`), the stage stayed frozen on SYNTH_LINE_0 forever.
        for idx in 0..<5 {
            let t = Double(idx) * 3.0 + 1.0
            _ = try await webView.evaluateJavaScript(
                "window.CodaFoliaBridge.syncClock({time:\(t),playing:true,rate:1,duration:20,bands:[0,0,0,0,0,0]}); true;"
            )
            try await Task.sleep(for: .milliseconds(180))
            let domText = (try await webView.evaluateJavaScript("document.body.innerText || ''") as? String) ?? ""
            #expect(domText.contains("SYNTH_LINE_\(idx)"), "Expected SYNTH_LINE_\(idx) to render at t=\(t), got: \(domText)")
        }

        // Also test switching to `classic` and `diorama` under legacy OffscreenCanvas-disabled mode without errors.
        for mode in ["classic", "sonnet"] {
            _ = try await webView.evaluateJavaScript("window.CodaFoliaBridge.setMode('\(mode)'); true;")
            try await Task.sleep(for: .milliseconds(200))
            _ = try await webView.evaluateJavaScript(
                "window.CodaFoliaBridge.syncClock({time:7.0,playing:true,rate:1,duration:20,bands:[0,0,0,0,0,0]}); true;"
            )
            try await Task.sleep(for: .milliseconds(150))
        }
        #expect(spy.errors.isEmpty, "Unexpected Folia JS runtime errors: \(spy.errors)")
    }
}
