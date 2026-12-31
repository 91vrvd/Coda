import Foundation
import XCTest
@testable import CodaCore
#if os(macOS)
import AppKit
import SwiftUI
#endif

final class CodaV174ReleaseRegressionTests: XCTestCase {
    func testStaleReleaseAnnouncementSuppressedOnNewerAppVersion() {
        let ann = RemoteAnnouncement(
            id: "rel-173",
            enabled: true,
            title: "Coda 7obu 增强版 v1.7.3 四端同号发布",
            message: "更新说明",
            badge: "新版本 · v1.7.3",
            maxVersion: nil
        )
        XCTAssertFalse(RemoteAnnouncementPolicy.shouldPresent(
            announcement: ann,
            currentVersion: "1.7.4",
            dismissedIDs: []
        ))
        XCTAssertTrue(RemoteAnnouncementPolicy.shouldPresent(
            announcement: ann,
            currentVersion: "1.7.3",
            dismissedIDs: []
        ))
    }

    @MainActor
    func testPlayShuffledSetsShuffleModeAndShuffledQueue() {
        let player = PlayerService.shared
        let savedMode = player.playbackMode
        let tracks = (1...6).map { i in
            try! JSONDecoder().decode(Track.self, from: Data("{\"id\":\(999000 + i),\"name\":\"S\(i)\",\"dt\":180000}".utf8))
        }
        defer { player.setPlaybackMode(savedMode, triggeredByUser: false) }

        player.setPlaybackMode(.listLoop, triggeredByUser: false)
        XCTAssertFalse(player.shuffleEnabled)
        player.playShuffled(tracks: tracks, source: .none)
        XCTAssertEqual(player.playbackMode, .shuffle)
        XCTAssertTrue(player.shuffleEnabled)
        XCTAssertEqual(player.queueOrder, .shuffled)
        XCTAssertEqual(player.shuffledQueue.count, tracks.count)
    }

    @MainActor
    func testIssue79NonReentrantSingletonInitialization() {
        let player = PlayerService.shared
        let cast = FoliaCastServer.shared
        XCTAssertNotNil(player)
        XCTAssertNotNil(cast)
    }

    #if os(macOS)
    @MainActor
    func testFoliaStageSquareArtworkDoesNotExpandViewportWidth() {
        let img = NSImage(size: NSSize(width: 1000, height: 1000))
        img.lockFocus()
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 0, width: 1000, height: 1000).fill()
        img.unlockFocus()

        let stage = FoliaSeamlessStageView(
            palette: .fallback,
            artworkImage: img,
            onCloseNowPlaying: {},
            onToggleDrivingMode: {}
        )
        .environmentObject(PlayerService.shared)
        .environmentObject(AccountStore.shared)
        .frame(width: 390, height: 844)

        let host = NSHostingView(rootView: stage)
        host.frame = NSRect(x: 0, y: 0, width: 390, height: 844)
        host.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(host.fittingSize.width, 391, "Square artwork placeholder must never widen Folia stage beyond viewport width")
    }
    #endif

    func testRecordingTitleAndMatcherNormalizedFastPathAndRegexes() {
        XCTAssertEqual(RecordingMatcher.normalized("Hello, World! 2026 - (Remaster)"), "helloworld2026remaster")
        XCTAssertEqual(RecordingMatcher.normalized(""), "")

        let first = RecordingMatcher.normalized("晴天（現場版）")
        let second = RecordingMatcher.normalized("晴天 (现场版)")
        let third = RecordingMatcher.normalized("晴天（現場版）")
        XCTAssertEqual(first, second)
        XCTAssertEqual(first, third)
        XCTAssertEqual(RecordingMatcher.normalized("Café ＡＢＣ"), "cafeabc")

        let liveDash = RecordingTitle("晴天 - Live")
        XCTAssertEqual(liveDash.base, "晴天")
        XCTAssertEqual(liveDash.versions, ["live"])

        let featTitle = RecordingTitle("Song Name feat. Guest Artist")
        XCTAssertEqual(featTitle.base, "songname")
        XCTAssertTrue(featTitle.versions.isEmpty)

        XCTAssertEqual(RecordingTitle("Track (2x)").versions, ["speed"])
        XCTAssertEqual(RecordingTitle("Track (伴奏)").versions, ["inst"])
        XCTAssertEqual(RecordingTitle("Track (Remix)").versions, ["remix"])
        XCTAssertEqual(RecordingTitle("Track (Female)").versions, ["female"])
        XCTAssertEqual(RecordingTitle("Track (Male)").versions, ["male"])
    }

    @MainActor
    func testPlaylistContentAlphabetIndexStaysInSync() async {
        func makeTrack(_ id: Int, _ name: String) -> Track {
            try! JSONDecoder().decode(
                Track.self,
                from: Data("{\"id\":\(id),\"name\":\"\(name)\",\"dt\":180000,\"ar\":[{\"id\":1,\"name\":\"A\"}],\"al\":{\"id\":1,\"name\":\"Al\"}}".utf8)
            )
        }
        let tracks = [
            makeTrack(1, "Bravo"),
            makeTrack(2, "Alpha"),
            makeTrack(3, "Charlie"),
            makeTrack(4, "Delta"),
            makeTrack(5, "Echo"),
            makeTrack(6, "Foxtrot"),
        ]
        let model = PlaylistContent(playlistID: 999_001, snapshots: nil, accountScope: { "test" })
        model.tracks = tracks
        XCTAssertEqual(model.filteredTracks.count, 6)
        XCTAssertEqual(model.alphabetIndex?.requiresAlphabetSort, true)

        model.sortOrder = .songName
        XCTAssertEqual(model.filteredTracks.first?.name, "Alpha")
        XCTAssertEqual(model.alphabetIndex?.requiresAlphabetSort, false)
        XCTAssertEqual(model.alphabetIndex?.letters, ["A", "B", "C", "D", "E", "F"])

        model.filter = "Alpha"
        XCTAssertEqual(model.filteredTracks.count, 1)
        XCTAssertNil(model.alphabetIndex)

        model.filter = ""
        XCTAssertEqual(model.filteredTracks.count, 6)
        await model.remove(tracks[1])
        XCTAssertEqual(model.filteredTracks.count, 5)
        XCTAssertNil(model.alphabetIndex)
    }

    @MainActor
    func testDownloadManagerMatchingOfflineTracksEmptyFastPath() {
        let track = try! JSONDecoder().decode(
            Track.self,
            from: Data("{\"id\":888777666,\"name\":\"Nonexistent Test Track\",\"dt\":200000,\"ar\":[{\"id\":1,\"name\":\"Tester\"}],\"al\":{\"id\":1,\"name\":\"Album\"}}".utf8)
        )
        XCTAssertTrue(DownloadManager.shared.matchingOfflineTracks(for: track).isEmpty)
    }
}
