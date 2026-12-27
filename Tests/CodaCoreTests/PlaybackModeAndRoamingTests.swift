import Foundation
import Testing
@testable import CodaCore

private func makeTrack(
    _ id: Int,
    name: String = "",
    artist: String = "Artist",
    album: String = "Album",
    durationMs: Int = 200_000
) throws -> Track {
    let payload: [String: Any] = [
        "id": id,
        "name": name.isEmpty ? "Song \(id)" : name,
        "dt": durationMs,
        "ar": [["id": id * 10, "name": artist]],
        "al": ["id": id * 100, "name": album]
    ]
    return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: payload))
}

@Suite("Unified 7-mode playback and smart roaming")
struct PlaybackModeAndRoamingTests {
    @Test func allSevenModesAreMutuallyExclusiveAndCycleCleanly() {
        let all = PlaybackMode.allCases
        #expect(all.count == 7)
        #expect(Set(all.map(\.rawValue)).count == 7)
        #expect(Set(all.map(\.displayName)).count == 7)
        #expect(Set(all.map(\.symbolName)).count == 7)

        // Legacy migration maps cleanly
        #expect(PlaybackMode(migratingRepeat: .off, shuffled: false, isFM: false) == .sequential)
        #expect(PlaybackMode(migratingRepeat: .all, shuffled: false, isFM: false) == .listLoop)
        #expect(PlaybackMode(migratingRepeat: .one, shuffled: false, isFM: false) == .singleLoop)
        #expect(PlaybackMode(migratingRepeat: .off, shuffled: true, isFM: false) == .shuffle)
        #expect(PlaybackMode(migratingRepeat: .all, shuffled: false, isFM: true) == .roaming)

        // Cycle visits every mode once and wraps back
        var cursor: PlaybackMode = all[0]
        var visited: [PlaybackMode] = []
        for _ in 0..<all.count {
            visited.append(cursor)
            cursor = cursor.nextExternalCycle
        }
        #expect(visited == all)
        #expect(cursor == all[0])
    }

    @Test func stopAfterCurrentStopsOnlyOnNaturalEnd() {
        let naturalEnd = PlaybackAdvancePlan.next(
            queueCount: 5, currentIndex: 1, hasPlayNext: true, isFM: false,
            offlineHasCandidates: false, playbackMode: .stopAfterCurrent,
            userInitiated: false, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(naturalEnd == .endOfQueue)

        let manualNext = PlaybackAdvancePlan.next(
            queueCount: 5, currentIndex: 1, hasPlayNext: false, isFM: false,
            offlineHasCandidates: false, playbackMode: .stopAfterCurrent,
            userInitiated: true, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(manualNext == .queue(index: 2))

        let sequentialEnd = PlaybackAdvancePlan.next(
            queueCount: 3, currentIndex: 2, hasPlayNext: false, isFM: false,
            offlineHasCandidates: false, playbackMode: .sequential,
            userInitiated: false, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(sequentialEnd == .endOfQueue)

        let shuffleWrap = PlaybackAdvancePlan.next(
            queueCount: 3, currentIndex: 2, hasPlayNext: false, isFM: false,
            offlineHasCandidates: false, playbackMode: .shuffle,
            userInitiated: false, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(shuffleWrap == .queue(index: 0))

        let libShuffleWrap = PlaybackAdvancePlan.next(
            queueCount: 3, currentIndex: 2, hasPlayNext: false, isFM: false,
            offlineHasCandidates: false, playbackMode: .libraryShuffle,
            userInitiated: false, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(libShuffleWrap == .queue(index: 0))
    }

    @Test func reshuffledCycleDeduplicatesAndAvoidsBackToBackRepeat() throws {
        let queue = try [
            makeTrack(1), makeTrack(2), makeTrack(1), makeTrack(3), makeTrack(4)
        ]
        // Keep current track pinned at index 0
        let keepFirst = try makeTrack(3)
        let kept = PlaybackQueuePlan.reshuffledCycle(from: queue, keepingFirst: keepFirst)
        #expect(kept.first?.id == 3)
        #expect(kept.count == 4)
        #expect(Set(kept.map(\.id)) == [1, 2, 3, 4])

        // Avoid repeating the song that just ended across multiple random rounds
        for _ in 0..<25 {
            let nextCycle = PlaybackQueuePlan.reshuffledCycle(from: queue, avoidingFirstID: 2, keepingFirst: nil)
            #expect(nextCycle.count == 4)
            #expect(nextCycle.first?.id != 2)
        }
    }

    @Test func roamingRecommenderPrioritizesSimilarityFavoritesCrossPlaylistAndPenalizesSkips() throws {
        let seed = try makeTrack(1, name: "晴天", artist: "周杰伦", album: "叶惠美", durationMs: 269_000)
        let sameArtist = try makeTrack(2, name: "七里香", artist: "周杰伦", album: "七里香", durationMs: 299_000)
        let crossFav = try makeTrack(3, name: "起风了", artist: "买辣椒也用券", album: "起风了", durationMs: 325_000)
        let skippedTrack = try makeTrack(4, name: "噪音测试", artist: "陌生歌手", album: "杂集", durationMs: 260_000)
        let recentTrack = try makeTrack(5, name: "刚听过的歌", artist: "其他歌手", album: "最近", durationMs: 265_000)

        var feedback = RoamingFeedbackState()
        feedback.recordTransition(track: skippedTrack, listenedSeconds: 4, duration: 260, userSkipped: true)
        feedback.recordTransition(track: skippedTrack, listenedSeconds: 3, duration: 260, userSkipped: true)
        feedback.recordTransition(track: recentTrack, listenedSeconds: 200, duration: 265, userSkipped: false)

        let candidates: [MusicRoamingRecommender.Candidate] = [
            .init(track: skippedTrack, originPlaylistID: "pl-current", isFavorite: false),
            .init(track: recentTrack, originPlaylistID: "pl-current", isFavorite: false),
            .init(track: sameArtist, originPlaylistID: "pl-other-1", isFavorite: true),
            .init(track: crossFav, originPlaylistID: "pl-other-2", isFavorite: true)
        ]

        let recs = MusicRoamingRecommender.buildQueue(
            seed: seed,
            currentPlaylistID: "pl-current",
            candidates: candidates,
            taste: .empty,
            feedback: feedback,
            excludingIDs: [seed.id],
            limit: 4
        )
        #expect(recs.count == 4)
        #expect(recs[0].id == sameArtist.id)
        #expect(recs[1].id == crossFav.id)
        // Skipped and recently played tracks are pushed to the back
        let tailIDs = Set(recs.suffix(2).map(\.id))
        #expect(tailIDs == [skippedTrack.id, recentTrack.id])
    }

    @Test func playbackSessionBackwardCompatibilityWithNewModeFields() throws {
        let track = try makeTrack(10)
        let session = PlaybackSession(
            accountID: 9,
            queue: [track],
            orderedQueue: [track],
            currentIndex: 0,
            currentTrack: track,
            playNext: [],
            source: .playlist(7),
            repeatMode: "off",
            shuffled: false,
            automaticOrder: false,
            isFM: false,
            progress: 42,
            playbackMode: PlaybackMode.stopAfterCurrent.rawValue,
            activePlaylistTitle: "我的收藏",
            activePlaylistID: "builtin:favorites"
        )
        let encoded = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(PlaybackSession.self, from: encoded)
        #expect(decoded.playbackMode == "stopAfterCurrent")
        #expect(decoded.activePlaylistTitle == "我的收藏")
        #expect(decoded.activePlaylistID == "builtin:favorites")

        // Strip new fields to simulate an older checkpoint on disk
        var raw = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        raw.removeValue(forKey: "playbackMode")
        raw.removeValue(forKey: "activePlaylistTitle")
        raw.removeValue(forKey: "activePlaylistID")
        let legacyDecoded = try JSONDecoder().decode(PlaybackSession.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(legacyDecoded.playbackMode == nil)
        #expect(legacyDecoded.activePlaylistTitle == nil)
        #expect(legacyDecoded.progress == 42)
    }

    @Test func widgetPredictAdjacentHonorsAllSevenModes() throws {
        let queue = try [makeTrack(1), makeTrack(2), makeTrack(3)]
        let stopPred = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, playbackMode: .stopAfterCurrent)
        #expect(stopPred.prev?.id == 1)
        #expect(stopPred.next == nil)
        #expect(stopPred.repeatModeCode == 0)

        let singlePred = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, playbackMode: .singleLoop)
        #expect(singlePred.next?.id == 2)
        #expect(singlePred.repeatModeCode == 2)

        let roamPred = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, playbackMode: .roaming)
        #expect(roamPred.prev == nil)
        #expect(roamPred.next == nil)

        let libShufflePred = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, playbackMode: .libraryShuffle)
        #expect(libShufflePred.prev == nil)
        #expect(libShufflePred.next == nil)

        let loopWrap = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 2, playbackMode: .listLoop)
        #expect(loopWrap.prev?.id == 2)
        #expect(loopWrap.next?.id == 1)
        #expect(loopWrap.repeatModeCode == 1)
    }
}
