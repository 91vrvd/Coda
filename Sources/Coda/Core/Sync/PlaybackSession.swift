import Foundation

/// A queue cursor identifies an occurrence, including duplicate songs. A separate
/// current track covers play-next entries and personal FM, outside the main queue.
struct PlaybackSession: Codable, Equatable {
    let accountID: Int?
    let queue: [Track]
    let orderedQueue: [Track]
    let currentIndex: Int
    let currentTrack: Track
    let playNext: [Track]
    let source: PlaySource
    let repeatMode: String
    let shuffled: Bool
    let automaticOrder: Bool
    let isFM: Bool
    let progress: TimeInterval
    let playbackMode: String?
    let activePlaylistTitle: String?
    let activePlaylistID: String?

    init(accountID: Int?, queue: [Track], orderedQueue: [Track], currentIndex: Int,
         currentTrack: Track, playNext: [Track], source: PlaySource, repeatMode: String,
         shuffled: Bool, automaticOrder: Bool, isFM: Bool, progress: TimeInterval,
         playbackMode: String? = nil, activePlaylistTitle: String? = nil,
         activePlaylistID: String? = nil) {
        self.accountID = accountID
        self.queue = queue
        self.orderedQueue = orderedQueue
        self.currentIndex = currentIndex
        self.currentTrack = currentTrack
        self.playNext = playNext
        self.source = source
        self.repeatMode = repeatMode
        self.shuffled = shuffled
        self.automaticOrder = automaticOrder
        self.isFM = isFM
        self.progress = progress
        self.playbackMode = playbackMode
        self.activePlaylistTitle = activePlaylistTitle
        self.activePlaylistID = activePlaylistID
    }

    func validate() throws {
        guard RepeatMode(rawValue: repeatMode) != nil else { throw SyncError.invalidRecord }
        try PlaybackQueueSnapshot(self).validate()
        try Self.validatePosition(currentIndex, progress: progress, count: orderedQueue.count)
    }

    static func validatePosition(_ index: Int, progress: TimeInterval, count: Int) throws {
        guard progress.isFinite, progress >= 0, index == -1 || (0..<count).contains(index)
        else { throw SyncError.invalidRecord }
    }

    func validateAccess(accountID: Int?) throws {
        try validate()
        guard let accountID, accountID > 0, self.accountID == accountID else { throw SyncError.accountMismatch }
    }
}

extension PlaybackSession {
    /// One song table serves all queue occurrences. Full Track equality keeps
    /// distinct metadata for the same song ID instead of silently replacing it.
    private struct Snapshot: Codable {
        let tracks: [Track]
        let queue: [Int]
        let orderedQueue: [Int]
        let currentTrack: Int
        let playNext: [Int]
        let accountID: Int?
        let currentIndex: Int
        let source: PlaySource
        let repeatMode: String
        let shuffled: Bool
        let automaticOrder: Bool
        let isFM: Bool
        let progress: TimeInterval
        let playbackMode: String?
        let activePlaylistTitle: String?
        let activePlaylistID: String?

        private enum CodingKeys: String, CodingKey {
            case tracks, queue, orderedQueue, currentTrack, playNext, accountID,
                 currentIndex, source, repeatMode, shuffled, automaticOrder,
                 isFM, progress, playbackMode, activePlaylistTitle, activePlaylistID
        }

        init(tracks: [Track], queue: [Int], orderedQueue: [Int], currentTrack: Int,
             playNext: [Int], accountID: Int?, currentIndex: Int, source: PlaySource,
             repeatMode: String, shuffled: Bool, automaticOrder: Bool, isFM: Bool,
             progress: TimeInterval, playbackMode: String?, activePlaylistTitle: String?,
             activePlaylistID: String?) {
            self.tracks = tracks
            self.queue = queue
            self.orderedQueue = orderedQueue
            self.currentTrack = currentTrack
            self.playNext = playNext
            self.accountID = accountID
            self.currentIndex = currentIndex
            self.source = source
            self.repeatMode = repeatMode
            self.shuffled = shuffled
            self.automaticOrder = automaticOrder
            self.isFM = isFM
            self.progress = progress
            self.playbackMode = playbackMode
            self.activePlaylistTitle = activePlaylistTitle
            self.activePlaylistID = activePlaylistID
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tracks = try c.decode([Track].self, forKey: .tracks)
            queue = try c.decode([Int].self, forKey: .queue)
            orderedQueue = try c.decode([Int].self, forKey: .orderedQueue)
            currentTrack = try c.decode(Int.self, forKey: .currentTrack)
            playNext = try c.decode([Int].self, forKey: .playNext)
            accountID = try c.decodeIfPresent(Int.self, forKey: .accountID)
            currentIndex = try c.decode(Int.self, forKey: .currentIndex)
            source = try c.decode(PlaySource.self, forKey: .source)
            repeatMode = try c.decode(String.self, forKey: .repeatMode)
            shuffled = try c.decode(Bool.self, forKey: .shuffled)
            automaticOrder = try c.decode(Bool.self, forKey: .automaticOrder)
            isFM = try c.decode(Bool.self, forKey: .isFM)
            progress = try c.decode(TimeInterval.self, forKey: .progress)
            playbackMode = try c.decodeIfPresent(String.self, forKey: .playbackMode)
            activePlaylistTitle = try c.decodeIfPresent(String.self, forKey: .activePlaylistTitle)
            activePlaylistID = try c.decodeIfPresent(String.self, forKey: .activePlaylistID)
        }
    }

    init(from decoder: Decoder) throws {
        let snapshot = try Snapshot(from: decoder)
        self.init(accountID: snapshot.accountID,
                  queue: try snapshot.queue.map { try snapshot.tracks.referencedTrack(at: $0) },
                  orderedQueue: try snapshot.orderedQueue.map { try snapshot.tracks.referencedTrack(at: $0) },
                  currentIndex: snapshot.currentIndex,
                  currentTrack: try snapshot.tracks.referencedTrack(at: snapshot.currentTrack),
                  playNext: try snapshot.playNext.map { try snapshot.tracks.referencedTrack(at: $0) },
                  source: snapshot.source, repeatMode: snapshot.repeatMode,
                  shuffled: snapshot.shuffled, automaticOrder: snapshot.automaticOrder,
                  isFM: snapshot.isFM, progress: snapshot.progress,
                  playbackMode: snapshot.playbackMode,
                  activePlaylistTitle: snapshot.activePlaylistTitle,
                  activePlaylistID: snapshot.activePlaylistID)
        try validate()
    }

    func encode(to encoder: Encoder) throws {
        try validate()
        var table = PlaybackTrackTable()
        let queue = queue.map { table.reference(for: $0) }
        let orderedQueue = orderedQueue.map { table.reference(for: $0) }
        let currentTrack = table.reference(for: currentTrack)
        let playNext = playNext.map { table.reference(for: $0) }
        try Snapshot(tracks: table.tracks, queue: queue, orderedQueue: orderedQueue,
                     currentTrack: currentTrack, playNext: playNext, accountID: accountID,
                     currentIndex: currentIndex, source: source, repeatMode: repeatMode,
                     shuffled: shuffled, automaticOrder: automaticOrder, isFM: isFM,
                     progress: progress, playbackMode: playbackMode,
                     activePlaylistTitle: activePlaylistTitle,
                     activePlaylistID: activePlaylistID).encode(to: encoder)
    }
}
