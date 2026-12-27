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

@Suite("Unified 5-mode playback and smart roaming")
struct PlaybackModeAndRoamingTests {
    @Test func allFiveModesAreMutuallyExclusiveAndMigrateLegacyValues() {
        let all = PlaybackMode.allCases
        #expect(all.count == 5)
        #expect(Set(all.map(\.rawValue)).count == 5)
        #expect(Set(all.map(\.displayName)).count == 5)
        #expect(Set(all.map(\.symbolName)).count == 5)

        // Legacy migration maps cleanly
        #expect(PlaybackMode(migratingRepeat: .off, shuffled: false, isFM: false) == .sequential)
        #expect(PlaybackMode(migratingRepeat: .all, shuffled: false, isFM: false) == .listLoop)
        #expect(PlaybackMode(migratingRepeat: .one, shuffled: false, isFM: false) == .singleLoop)
        #expect(PlaybackMode(migratingRepeat: .off, shuffled: true, isFM: false) == .shuffle)
        #expect(PlaybackMode(migratingRepeat: .all, shuffled: false, isFM: true) == .roaming)

        // Removed 7-mode values migrate cleanly
        #expect(PlaybackMode.fromPersisted("libraryShuffle") == .shuffle)
        #expect(PlaybackMode.fromPersisted("stopAfterCurrent") == .sequential)
        #expect(PlaybackMode.fromPersisted("roaming") == .roaming)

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

    @Test func advanceRulesHandleSequentialLoopAndShuffleWrap() {
        let sequentialEnd = PlaybackAdvancePlan.next(
            queueCount: 3, currentIndex: 2, hasPlayNext: false, isFM: false,
            offlineHasCandidates: false, playbackMode: .sequential,
            userInitiated: false, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(sequentialEnd == .endOfQueue)

        let listLoopWrap = PlaybackAdvancePlan.next(
            queueCount: 3, currentIndex: 2, hasPlayNext: false, isFM: false,
            offlineHasCandidates: false, playbackMode: .listLoop,
            userInitiated: false, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(listLoopWrap == .queue(index: 0))

        let shuffleWrap = PlaybackAdvancePlan.next(
            queueCount: 3, currentIndex: 2, hasPlayNext: false, isFM: false,
            offlineHasCandidates: false, playbackMode: .shuffle,
            userInitiated: false, qishuiFeed: nil, isLoadingQishuiFeed: false
        )
        #expect(shuffleWrap == .queue(index: 0))
    }

    @Test func reshuffledCycleDeduplicatesAndAvoidsBackToBackRepeat() throws {
        let queue = try [
            makeTrack(1), makeTrack(2), makeTrack(1), makeTrack(3), makeTrack(4)
        ]
        let keepFirst = try makeTrack(3)
        let kept = PlaybackQueuePlan.reshuffledCycle(from: queue, keepingFirst: keepFirst)
        #expect(kept.first?.id == 3)
        #expect(kept.count == 4)
        #expect(Set(kept.map(\.id)) == [1, 2, 3, 4])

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
            playbackMode: PlaybackMode.roaming.rawValue,
            activePlaylistTitle: "我的收藏",
            activePlaylistID: "builtin:favorites"
        )
        let encoded = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(PlaybackSession.self, from: encoded)
        #expect(decoded.playbackMode == "roaming")
        #expect(decoded.activePlaylistTitle == "我的收藏")
        #expect(decoded.activePlaylistID == "builtin:favorites")

        var raw = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        raw.removeValue(forKey: "playbackMode")
        raw.removeValue(forKey: "activePlaylistTitle")
        raw.removeValue(forKey: "activePlaylistID")
        let legacyDecoded = try JSONDecoder().decode(PlaybackSession.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(legacyDecoded.playbackMode == nil)
        #expect(legacyDecoded.progress == 42)
    }

    @Test func widgetPredictAdjacentHonorsAllFiveModes() throws {
        let queue = try [makeTrack(1), makeTrack(2), makeTrack(3)]
        let singlePred = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, playbackMode: .singleLoop)
        #expect(singlePred.next?.id == 2)
        #expect(singlePred.repeatModeCode == 2)

        // activeQueue is already ordered for roaming & shuffle, so next/prev predict exact tracks
        let roamPred = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, playbackMode: .roaming)
        #expect(roamPred.prev?.id == 1)
        #expect(roamPred.next?.id == 3)

        let shufflePred = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 1, playbackMode: .shuffle)
        #expect(shufflePred.prev?.id == 1)
        #expect(shufflePred.next?.id == 3)
        #expect(shufflePred.repeatModeCode == 1)

        let loopWrap = WidgetSyncBridge.predictAdjacentTracks(queue: queue, currentIndex: 2, playbackMode: .listLoop)
        #expect(loopWrap.prev?.id == 2)
        #expect(loopWrap.next?.id == 1)
        #expect(loopWrap.repeatModeCode == 1)
    }

    @Test func stableCoverFileNameIsDeterministicAndCollisionFree() {
        let a1 = WidgetSyncBridge.stableCoverFileName(for: "https://example.com/a.jpg")
        let a2 = WidgetSyncBridge.stableCoverFileName(for: "https://example.com/a.jpg")
        let b1 = WidgetSyncBridge.stableCoverFileName(for: "https://example.com/b.jpg")
        #expect(a1 == a2)
        #expect(a1 != b1)
        #expect(a1.hasPrefix("art-") && a1.hasSuffix(".jpg"))
    }

    @Test func roamingScopeRoutesSinglePlatformAndMergedFavoritesCorrectly() throws {
        func makeProviderTrack(_ id: Int, provider: MusicProvider) -> Track {
            let song = ProviderSong(
                id: id, name: "Song \(id)", artists: "Artist", album: "Album",
                coverURL: nil, duration: 180, reference: .init(source: provider),
                fee: 0
            )
            return Track(
                id: id, song: song,
                artists: [ArtistRef(id: id * 10, name: "Artist")],
                album: AlbumRef(id: id * 100, name: "Album", picUrl: nil)
            )
        }

        let neTrack = makeProviderTrack(101, provider: .netease)
        let kgTrack = makeProviderTrack(202, provider: .kugou)
        let qqTrack = makeProviderTrack(303, provider: .qq)
        let qsTrack = makeProviderTrack(404, provider: .qishui)

        // Single-platform tracks/playlists stay strictly inside their own platform
        let nePlaylist = ActivePlaylistDescriptor(id: "playlist:1", kind: .userPlaylist, title: "网易云歌单", providerRaw: MusicProvider.netease.rawValue)
        #expect(MusicRoamingEngine.resolveRoamingScope(activePlaylist: nePlaylist, currentTrack: neTrack, queue: [neTrack], fallbackProvider: .qq) == .singlePlatform(.netease))

        let kgPlaylist = ActivePlaylistDescriptor(id: "playlist:2", kind: .userPlaylist, title: "酷狗歌单", providerRaw: MusicProvider.kugou.rawValue)
        #expect(MusicRoamingEngine.resolveRoamingScope(activePlaylist: kgPlaylist, currentTrack: kgTrack, queue: [kgTrack], fallbackProvider: .netease) == .singlePlatform(.kugou))

        #expect(MusicRoamingEngine.resolveRoamingScope(activePlaylist: nil, currentTrack: qqTrack, queue: [qqTrack], fallbackProvider: .netease) == .singlePlatform(.qq))
        #expect(MusicRoamingEngine.resolveRoamingScope(activePlaylist: nil, currentTrack: qsTrack, queue: [qsTrack], fallbackProvider: .netease) == .singlePlatform(.qishui))

        // Merged favorites playlist ALWAYS routes to cross-platform aggregate roaming even if current song is NetEase
        let mergedDesc = ActivePlaylistDescriptor.mergedFavorites(count: 20)
        #expect(MusicRoamingEngine.resolveRoamingScope(activePlaylist: mergedDesc, currentTrack: neTrack, queue: [neTrack], fallbackProvider: .netease) == .crossPlatformAggregate)

        // Generic favorites descriptor with mixed multi-provider queue also routes to aggregate roaming
        let genericFav = ActivePlaylistDescriptor.favorites(count: 2)
        #expect(MusicRoamingEngine.resolveRoamingScope(activePlaylist: genericFav, currentTrack: neTrack, queue: [neTrack, kgTrack], fallbackProvider: .netease) == .crossPlatformAggregate)

        // LockScreenLeftActionStyle options integrity
        #expect(LockScreenLeftActionStyle.allCases == [.likeAndModeMenu, .modeCycleOnly, .likeOnly])
    }
}
