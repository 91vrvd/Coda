#!/bin/bash
# Exercise iOS streaming playback and caching on the Mac host with muted output.
set -euo pipefail
TASK_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$TASK_ROOT/.build"
TASK_HARNESS="$(mktemp -d "$TASK_ROOT/.build/coda-audio-deck.XXXXXX")"
trap 'rm -rf "$TASK_HARNESS"' EXIT
export TASK_ROOT TASK_HARNESS
python3 - <<'PY'
import os, pathlib, shutil
root = pathlib.Path(os.environ['TASK_ROOT'])
harness = pathlib.Path(os.environ['TASK_HARNESS'])
player = root / 'Sources/Coda/Core/Player'
sources = harness / 'Sources/DeckHarness'
shutil.copytree(player / 'Streaming', sources / 'Streaming')
for name in ('StreamingAudioCacheFile.swift', 'ByteRangePlanner.swift', 'FLACSeekTable.swift', 'AudioContainer.swift'):
    shutil.copy2(player / name, sources / name)
for name in ('AudioStudioModels.swift', 'StudioAudioChain.swift', 'CodaSpatialAUAudioUnit.swift'):
    shutil.copy2(player / 'Studio' / name, sources / name)
decrypt = root / 'Sources/Coda/Core/Decryption'
for name in ('ContentDecryption.swift', 'EncryptedAudio.swift', 'QMCDecryptor.swift', 'QishuiAudio.swift'):
    shutil.copy2(decrypt / name, sources / name)
shutil.copy2(root / 'Sources/Coda/Core/Storage/CodaDirectories.swift', sources / 'CodaDirectories.swift')
(sources / 'HarnessShims.swift').write_text('''import Foundation
enum CodaIdentity { static let namespace = "CodaTest" }
enum AudioQuality: String, Sendable { case standard, higher, exhigh, lossless, hires, jyeffect, sky, jymaster }
enum CustomAudioSource { static let lxUserAgent = "lx-music-request/2.1.0" }
enum PlaybackDiagnostics { static func note(_ message: String) {} }
enum QQMusicLyricDecoder { static func decode(_ data: String) -> String? { nil } }
enum KRCDecryptor { static func decrypt(_ data: String) -> String? { nil } }
enum AudioSourceMiss: Error { case noStream(String) }
enum WholeFileDownload { enum Failure: Error { case status(Int) } }
enum LRCXTiming {
    static func factors(in content: String) -> Int { 1 }
    static func decode(_ a: Int, _ b: Int, factors: Int) -> (start: Int, duration: Int)? { nil }
}
enum AudioQualityCheck {
    static func losslessTier(sampleRate: Double, bitDepth: Int) -> AudioQuality {
        sampleRate > 48_000 || bitDepth > 16 ? .hires : .lossless
    }
}
''')
shutil.copytree(root / 'Tests/StreamingPlaybackTests', harness / 'Tests/DeckTests')
(harness / 'Package.swift').write_text('''// swift-tools-version: 6.1
import PackageDescription
let package = Package(name: "DeckHarness", platforms: [.macOS(.v15)], targets: [
    .target(name: "DeckHarness", swiftSettings: [.swiftLanguageMode(.v5), .define("CODA_STREAMING_TESTS")]),
    .testTarget(name: "DeckTests", dependencies: ["DeckHarness"], resources: [.copy("Fixtures")], swiftSettings: [.swiftLanguageMode(.v5)])
])
''')
PY
swift test --package-path "$TASK_HARNESS" --scratch-path "$TASK_ROOT/.build/coda-audio-deck-build" "$@"
