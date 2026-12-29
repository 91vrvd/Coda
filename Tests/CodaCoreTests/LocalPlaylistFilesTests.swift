import AVFoundation
import Foundation
import SwiftUI
import Testing
@testable import CodaCore

@Suite("Local playlist files, CUE splitting, and opt-in host defaults")
struct LocalPlaylistFilesTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("coda-local-files-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeAudioItem(url: URL, id: Int, artist: String = "Artist", title: String = "Title", durationMS: Int = 2000) throws -> LocalAudioItem {
        let attrs = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return LocalAudioItem(
            id: id,
            filePath: url.path,
            fileName: url.lastPathComponent,
            folderName: url.deletingLastPathComponent().lastPathComponent,
            formatExtension: url.pathExtension.lowercased(),
            fileSize: Int64(attrs.fileSize ?? 0),
            modifiedAt: attrs.contentModificationDate ?? Date(),
            title: title,
            artist: artist,
            album: "Album",
            durationMS: durationMS,
            artworkPath: nil,
            isManagedCopy: false
        )
    }

    private func writeTestWAV(to url: URL, seconds: Double = 2.0, sampleRate: Double = 44_100) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2))
        let totalFrames = AVAudioFrameCount((seconds * sampleRate).rounded())
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: totalFrames))
        buffer.frameLength = totalFrames
        for ch in 0..<Int(format.channelCount) {
            if let data = buffer.floatChannelData?[ch] {
                for frame in 0..<Int(totalFrames) {
                    data[frame] = sin(Float(frame) * 0.05) * 0.2
                }
            }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    @Test func m3uImportExportHandlesEncodingSecurityAndDisambiguation() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let disc1 = root.appendingPathComponent("Disc1", isDirectory: true)
        let disc2 = root.appendingPathComponent("Disc2", isDirectory: true)
        try FileManager.default.createDirectory(at: disc1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disc2, withIntermediateDirectories: true)
        let fileA = disc1.appendingPathComponent("song.wav")
        let fileB = disc2.appendingPathComponent("song.wav")
        let fileC = disc1.appendingPathComponent("中文歌.wav")
        for u in [fileA, fileB, fileC] { try Data("audio".utf8).write(to: u) }

        let a = try makeAudioItem(url: fileA, id: -1, artist: "A", title: "One")
        let b = try makeAudioItem(url: fileB, id: -2, artist: "B", title: "Two")
        let c = try makeAudioItem(url: fileC, id: -3, artist: "歌手", title: "中文歌")
        let exchange = LocalPlaylistFiles(items: [a, b, c])

        // Reject HLS streaming manifest
        #expect(throws: LocalPlaylistFiles.Failure.streaming) {
            try exchange.parse(Data("#EXTM3U\n#EXT-X-VERSION:3\nsong.wav\n".utf8))
        }

        // Reject traversal, home-relative, URL, and ambiguous bare filenames
        let unsafe = """
        #EXTM3U
        ../secret.wav
        ~/Music/secret.wav
        file:///etc/passwd
        https://example.invalid/track.mp3
        song.wav
        Disc1/song.wav
        Disc2\\song.wav
        中文歌.wav
        """
        let imported = try exchange.parse(Data(unsafe.utf8))
        #expect(imported.items.map(\.id) == [-1, -2, -3])
        #expect(imported.skipped == 5)

        // Support GB18030 encoded text
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let gbData = try #require("#EXTM3U\n中文歌.wav\n".data(using: .init(rawValue: gb)))
        #expect(try exchange.parse(gbData).items.map(\.id) == [-3])

        // Export never emits absolute paths or remote track IDs
        let exported = try exchange.export(trackIDs: [-1, 99999, -3])
        let text = String(decoding: exported.data, as: UTF8.self)
        #expect(exported.count == 2)
        #expect(exported.skipped == 1)
        #expect(!text.contains(root.path))
        #expect(!text.contains("99999"))
        #expect(text.contains("Disc1/song.wav"))
        #expect(text.contains("中文歌.wav"))
    }

    @Test func cueParsingValidatesSyntaxAndTimestamps() throws {
        let valid = """
        PERFORMER "Album Artist"
        TITLE "Test Album"
        FILE "album.wav" WAVE
          TRACK 01 AUDIO
            TITLE "Intro"
            INDEX 01 00:00:00
          TRACK 02 AUDIO
            TITLE "Second"
            PERFORMER "Guest"
            INDEX 00 00:00:70
            INDEX 01 00:01:15
        """
        let sheet = try LocalPlaylistFiles.parseCue(Data(valid.utf8))
        #expect(sheet.albumTitle == "Test Album")
        #expect(sheet.fileReference == "album.wav")
        #expect(sheet.tracks.count == 2)
        #expect(sheet.tracks[0].startSeconds == 0)
        #expect(sheet.tracks[0].endSeconds == 1.2)
        #expect(abs((sheet.tracks[1].startSeconds) - 1.2) < 0.0001)
        #expect(sheet.tracks[1].endSeconds == nil)
        #expect(sheet.tracks[1].performer == "Guest")

        // Missing FILE
        #expect(throws: LocalPlaylistFiles.Failure.invalidCue) {
            try LocalPlaylistFiles.parseCue(Data("TRACK 01 AUDIO\nINDEX 01 00:00:00\n".utf8))
        }
        // Non-AUDIO track
        #expect(throws: LocalPlaylistFiles.Failure.invalidCue) {
            try LocalPlaylistFiles.parseCue(Data("FILE \"a.wav\" WAVE\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00\n".utf8))
        }
        // Non-increasing timestamp
        let backwards = """
        FILE "a.wav" WAVE
        TRACK 01 AUDIO
          INDEX 01 00:01:00
        TRACK 02 AUDIO
          INDEX 01 00:00:30
        """
        #expect(throws: LocalPlaylistFiles.Failure.invalidCue) {
            try LocalPlaylistFiles.parseCue(Data(backwards.utf8))
        }
        // Out-of-range frames
        #expect(throws: LocalPlaylistFiles.Failure.invalidCue) {
            try LocalPlaylistFiles.parseCue(Data("FILE \"a.wav\" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:75\n".utf8))
        }
    }

    @Test func cueSplittingCreatesPlayableTracksAndGuardsAgainstOverwriteAndLowSpace() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceURL = root.appendingPathComponent("album.wav")
        let outputRoot = root.appendingPathComponent("Output", isDirectory: true)
        try writeTestWAV(to: sourceURL, seconds: 2.0, sampleRate: 44_100)
        let audio = try makeAudioItem(url: sourceURL, id: -10, artist: "Tester", title: "Album", durationMS: 2000)

        let cue = """
        TITLE "Mini"
        FILE "album.wav" WAVE
          TRACK 01 AUDIO
            TITLE "First/Cut"
            INDEX 01 00:00:00
          TRACK 02 AUDIO
            TITLE "Second"
            INDEX 01 00:01:00
        """
        let sheet = try LocalPlaylistFiles.parseCue(Data(cue.utf8))

        // Low-space refusal
        #expect(throws: LocalPlaylistFiles.Failure.noSpace) {
            try LocalPlaylistFiles.splitCue(sheet, audio: audio, destinationRoot: outputRoot, minimumFreeBytes: Int64.max / 2)
        }

        // Actual split into 2 readable tracks
        let outputs = try LocalPlaylistFiles.splitCue(sheet, audio: audio, destinationRoot: outputRoot)
        #expect(outputs.count == 2)
        for output in outputs {
            #expect(FileManager.default.fileExists(atPath: output.path))
            let reader = try AVAudioFile(forReading: output)
            #expect(reader.length > 40_000)
            #expect(reader.length < 48_000)
        }

        // Duplicate import rejected and existing files preserved
        #expect(throws: LocalPlaylistFiles.Failure.alreadyImported) {
            try LocalPlaylistFiles.splitCue(sheet, audio: audio, destinationRoot: outputRoot)
        }
        #expect(outputs.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })

        // Missing audio in authorized library returns nil from match
        #expect(LocalPlaylistFiles(items: []).match(sheet.fileReference) == nil)
    }

    @Test func optInDefaultsAndResetProtectExistingSettings() throws {
        let suite = "coda.test.hostfeatures.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let expectedOptIn: Set<HostFeature> = [
            .cueImport, .playlistFiles, .customNavigation, .readingSize,
            .interfaceScale, .returnToTrack, .playOnSettle, .resumeOnReturn, .exploreFocus, .podcastQueue
        ]
        #expect(Set(HostFeature.optInExtensions) == expectedOptIn)
        for feature in expectedOptIn {
            #expect(!feature.enabled(in: defaults))
            defaults.set(true, forKey: feature.key)
            #expect(feature.enabled(in: defaults))
        }
        defaults.set(false, forKey: HostFeature.searchHistory.key)
        HostFeature.resetOptInExtensions(in: defaults)
        for feature in expectedOptIn {
            #expect(!feature.enabled(in: defaults))
        }
        // Existing default-true features are untouched by opt-in reset.
        #expect(!HostFeature.searchHistory.enabled(in: defaults))
        #expect(HostFeature.shortcuts.enabled(in: defaults))
    }

    @Test func resumeGateNavigationAndReadingLayoutStaySafe() {
        var gate = ForegroundResumeGate()
        let beforeBg = gate.becameActive(enabled: true)
        #expect(!beforeBg)
        gate.background()
        let disabledReturn = gate.becameActive(enabled: false)
        #expect(!disabledReturn)
        let consumedAfterDisabled = gate.becameActive(enabled: true)
        #expect(!consumedAfterDisabled)
        gate.background()
        let validReturn = gate.becameActive(enabled: true)
        #expect(validReturn)
        let duplicateReturn = gate.becameActive(enabled: true)
        #expect(!duplicateReturn)

        #expect(NavigationPreferences.tabs("bad,value") == [.home, .search, .library])
        #expect(NavigationPreferences.tabs("home,home,library") == [.home, .search, .library])
        #expect(NavigationPreferences.tabs("library,search,home") == [.library, .search, .home])

        #expect(ReadingLayout.size(.accessibility2, step: 2) == .accessibility2)
        #expect(ReadingLayout.size(.large, step: 99) == .xxLarge)
        #expect(ReadingLayout.size(.large, step: -99) == .medium)
        #expect(ReadingLayout.factor(125, in: .zero) == 1)
        #expect(ReadingLayout.factor(125, in: CGSize(width: 500, height: 400)) == 1)
        #expect(ReadingLayout.factor(85, in: CGSize(width: 1200, height: 900)) == 0.85)
    }
}
