// SPDX-License-Identifier: GPL-3.0-only
// Ported 1:1 from 5suodiaowei/Heartbeat (adapted from Upstream 4934cc9 / NeteaseCloudMusicApi).
// Runs NetEase's official `afp.js` + `afp.wasm.js` fingerprint runtime inside an isolated
// non-persistent WKWebView, resolving bundled resources safely via `CodaResourceBundle.current`.

import Foundation
@preconcurrency import WebKit

enum NeteaseAudioFingerprintError: LocalizedError {
    case resourcesMissing
    case runtimeFailed(String)
    case invalidResult
    case timedOut

    var errorDescription: String? {
        switch self {
        case .resourcesMissing:
            return String(localized: "指纹资源缺失，无法识别")
        case .runtimeFailed(let message):
            return String(localized: "指纹生成失败：\(message)")
        case .invalidResult:
            return String(localized: "指纹无效")
        case .timedOut:
            return String(localized: "指纹生成超时")
        }
    }
}

@MainActor
final class NeteaseAudioFingerprintGenerator: NSObject, WKNavigationDelegate {
    static let shared = NeteaseAudioFingerprintGenerator()

    private var webView: WKWebView?
    private var preparationContinuation: CheckedContinuation<Void, Error>?
    private var isPrepared = false

    private var generationID = 0
    private var generationContinuation: CheckedContinuation<String, Error>?
    private var generationWorkTask: Task<Void, Never>?
    private var generationFinished = false

    private static let generationTimeout = Duration.seconds(15)

    nonisolated static func resourceURL(named name: String, extension fileExtension: String) -> URL? {
        let candidates: [URL?] = [
            CodaResourceBundle.current?.url(forResource: name, withExtension: fileExtension, subdirectory: "AudioFingerprint"),
            CodaResourceBundle.current?.url(forResource: name, withExtension: fileExtension),
            Bundle.main.url(forResource: name, withExtension: fileExtension, subdirectory: "AudioFingerprint"),
            Bundle.main.url(forResource: name, withExtension: fileExtension, subdirectory: "Resources/AudioFingerprint"),
            Bundle.main.url(forResource: name, withExtension: fileExtension),
        ]
        return candidates.compactMap { $0 }.first
    }

    nonisolated static func hasBundledResources() -> Bool {
        resourceURL(named: "afp.wasm", extension: "js") != nil
            && resourceURL(named: "afp", extension: "js") != nil
    }

    func generate(from samples: [Float]) async throws -> String {
        guard !samples.isEmpty else {
            throw NeteaseAudioFingerprintError.invalidResult
        }

        generationID &+= 1
        let currentGeneration = generationID
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                generationContinuation = continuation
                generationFinished = false
                generationWorkTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        let fingerprint = try await generateUntimed(from: samples)
                        finishGeneration(.success(fingerprint), generation: currentGeneration)
                    } catch {
                        finishGeneration(.failure(error), generation: currentGeneration)
                    }
                }
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: Self.generationTimeout)
                    guard let self else { return }
                    guard currentGeneration == generationID, !generationFinished else { return }
                    generationWorkTask?.cancel()
                    cancelPreparation()
                    finishGeneration(.failure(NeteaseAudioFingerprintError.timedOut), generation: currentGeneration)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelGeneration(currentGeneration)
            }
        }
    }

    /// Releases the hidden WebKit runtime when recognition is no longer active to save RAM & battery.
    func teardownIdleRuntime() {
        guard generationContinuation == nil else { return }
        cancelPreparation()
    }

    private func finishGeneration(_ result: Result<String, Error>, generation: Int) {
        guard generation == generationID,
              !generationFinished,
              let continuation = generationContinuation else {
            return
        }
        generationFinished = true
        generationContinuation = nil
        generationWorkTask = nil
        switch result {
        case .success(let fingerprint):
            continuation.resume(returning: fingerprint)
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }

    private func cancelGeneration(_ generation: Int) {
        guard generation == generationID, !generationFinished else { return }
        generationWorkTask?.cancel()
        cancelPreparation()
        finishGeneration(.failure(CancellationError()), generation: generation)
    }

    private func generateUntimed(from samples: [Float]) async throws -> String {
        try await prepare()
        try Task.checkCancellation()
        guard let webView else {
            throw NeteaseAudioFingerprintError.invalidResult
        }

        let pcmData = samples.withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else { return Data() }
            return Data(bytes: baseAddress, count: buffer.count * MemoryLayout<Float>.size)
        }

        let script = """
        const bytes = Uint8Array.from(
            atob(pcm),
            character => character.charCodeAt(0)
        );
        const sampleCount = Math.floor(bytes.byteLength / 4);
        const floatSamples = new Float32Array(
            bytes.buffer,
            bytes.byteOffset,
            sampleCount
        );
        return await GenerateFP(floatSamples);
        """

        let result: Any?
        do {
            result = try await webView.callAsyncJavaScript(
                script,
                arguments: ["pcm": pcmData.base64EncodedString()],
                in: nil,
                contentWorld: .page
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw NeteaseAudioFingerprintError.runtimeFailed(error.localizedDescription)
        }

        try Task.checkCancellation()
        guard let fingerprint = result as? String,
              let decoded = Data(base64Encoded: fingerprint),
              !decoded.isEmpty else {
            throw NeteaseAudioFingerprintError.invalidResult
        }
        return fingerprint
    }

    private func prepare() async throws {
        if isPrepared { return }
        guard preparationContinuation == nil else {
            throw NeteaseAudioFingerprintError.runtimeFailed(String(localized: "指纹引擎正在初始化"))
        }

        guard let wasmURL = Self.resourceURL(named: "afp.wasm", extension: "js"),
              let fpURL = Self.resourceURL(named: "afp", extension: "js"),
              let wasmSource = try? String(contentsOf: wasmURL, encoding: .utf8),
              let fingerprintSource = try? String(contentsOf: fpURL, encoding: .utf8) else {
            throw NeteaseAudioFingerprintError.resourcesMissing
        }

        let prelude = """
        globalThis.require = function(path) {
            if (path.includes('logger')) {
                return {
                    info: function() {},
                    warn: function() {},
                    error: function() {}
                };
            }
            if (path.includes('afp.wasm')) {
                return { WASM_BINARY: WASM_BINARY };
            }
            throw new Error('Unsupported local module: ' + path);
        };
        """

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: [prelude, wasmSource, fingerprintSource].joined(separator: "\n"),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )

        let runtimeWebView = WKWebView(frame: .zero, configuration: configuration)
        runtimeWebView.navigationDelegate = self
        webView = runtimeWebView

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                preparationContinuation = continuation
                runtimeWebView.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: nil)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelPreparation()
            }
        }
    }

    private func cancelPreparation() {
        isPrepared = false
        webView?.stopLoading()
        webView = nil
        finishPreparation(.failure(CancellationError()))
    }

    private func finishPreparation(_ result: Result<Void, Error>) {
        guard let continuation = preparationContinuation else { return }
        preparationContinuation = nil
        switch result {
        case .success:
            isPrepared = true
            continuation.resume()
        case .failure(let error):
            isPrepared = false
            webView = nil
            continuation.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishPreparation(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishPreparation(.failure(NeteaseAudioFingerprintError.runtimeFailed(error.localizedDescription)))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishPreparation(.failure(NeteaseAudioFingerprintError.runtimeFailed(error.localizedDescription)))
    }
}
