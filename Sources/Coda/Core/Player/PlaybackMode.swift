import Foundation

/// Unified, mutually-exclusive playback mode shared across PlayerService, Now Playing,
/// Mini Player, Driving Mode, Lock Screen / Control Center, WidgetKit, and CarPlay.
public enum PlaybackMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case sequential
    case listLoop
    case singleLoop
    case shuffle
    case roaming
    case libraryShuffle
    case stopAfterCurrent

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sequential: return "顺序播放"
        case .listLoop: return "列表循环"
        case .singleLoop: return "单曲循环"
        case .shuffle: return "随机播放"
        case .roaming: return "音乐漫游"
        case .libraryShuffle: return "全库随机"
        case .stopAfterCurrent: return "播完停止"
        }
    }

    public var shortTitle: String {
        switch self {
        case .sequential: return "顺序"
        case .listLoop: return "循环"
        case .singleLoop: return "单曲"
        case .shuffle: return "随机"
        case .roaming: return "漫游"
        case .libraryShuffle: return "全库"
        case .stopAfterCurrent: return "播完停"
        }
    }

    public var subtitle: String {
        switch self {
        case .sequential: return "按歌单顺序播完后停止"
        case .listLoop: return "播完列表后从头循环播放"
        case .singleLoop: return "持续循环播放当前歌曲"
        case .shuffle: return "乱序播放当前列表，不重复已播曲目"
        case .roaming: return "结合口味、收藏与跳过记录智能续播相似好歌"
        case .libraryShuffle: return "打散曲库所有收藏、歌单与历史曲目随机播放"
        case .stopAfterCurrent: return "当前歌曲自然播放结束后自动暂停"
        }
    }

    public var symbolName: String {
        switch self {
        case .sequential: return "arrow.right.to.line"
        case .listLoop: return "repeat"
        case .singleLoop: return "repeat.1"
        case .shuffle: return "shuffle"
        case .roaming: return "dot.radiowaves.left.and.right"
        case .libraryShuffle: return "shuffle.circle.fill"
        case .stopAfterCurrent: return "stop.circle"
        }
    }

    /// Migrates legacy `(repeatMode, shuffled, isFM)` state into one mutually exclusive mode.
    init(migratingRepeat repeatMode: RepeatMode, shuffled: Bool, isFM: Bool) {
        if isFM {
            self = .roaming
        } else if shuffled {
            self = .shuffle
        } else {
            switch repeatMode {
            case .off: self = .sequential
            case .all: self = .listLoop
            case .one: self = .singleLoop
            }
        }
    }

    /// Legacy projection for older subsystems & `PlaybackSession` backwards compatibility.
    var legacyRepeatMode: RepeatMode {
        switch self {
        case .singleLoop: return .one
        case .listLoop, .shuffle, .libraryShuffle: return .all
        case .sequential, .roaming, .stopAfterCurrent: return .off
        }
    }

    var usesShuffledOrder: Bool {
        self == .shuffle || self == .libraryShuffle
    }

    var isHighlighted: Bool {
        self != .sequential
    }

    /// Deterministic cycle order for compact external buttons (Lock Screen widget / CarPlay).
    public var nextExternalCycle: PlaybackMode {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .listLoop }
        return all[(idx + 1) % all.count]
    }
}

/// Describes which playlist / collection is currently driving playback.
public struct ActivePlaylistDescriptor: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case favorites
        case userPlaylist
        case localPlaylist
        case recent
        case allSongs
        case currentQueue
        case roaming
        case libraryShuffle
        case other
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let trackCount: Int
    public let providerRaw: String?
    public let playlistNumericID: Int?
    public let localPlaylistUUID: UUID?

    public init(
        id: String,
        kind: Kind,
        title: String,
        trackCount: Int = 0,
        providerRaw: String? = nil,
        playlistNumericID: Int? = nil,
        localPlaylistUUID: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.trackCount = trackCount
        self.providerRaw = providerRaw
        self.playlistNumericID = playlistNumericID
        self.localPlaylistUUID = localPlaylistUUID
    }

    public static let roaming = ActivePlaylistDescriptor(
        id: "builtin:roaming",
        kind: .roaming,
        title: "音乐漫游"
    )

    public static func libraryShuffle(count: Int) -> ActivePlaylistDescriptor {
        ActivePlaylistDescriptor(
            id: "builtin:library-shuffle",
            kind: .libraryShuffle,
            title: "全库随机",
            trackCount: count
        )
    }

    public static func favorites(count: Int) -> ActivePlaylistDescriptor {
        ActivePlaylistDescriptor(
            id: "builtin:favorites",
            kind: .favorites,
            title: "我的收藏",
            trackCount: count
        )
    }

    public static func recent(count: Int) -> ActivePlaylistDescriptor {
        ActivePlaylistDescriptor(
            id: "builtin:recent",
            kind: .recent,
            title: "最近播放",
            trackCount: count
        )
    }

    public static func allSongs(count: Int) -> ActivePlaylistDescriptor {
        ActivePlaylistDescriptor(
            id: "builtin:all-songs",
            kind: .allSongs,
            title: "全部歌曲",
            trackCount: count
        )
    }

    public static func currentQueue(count: Int) -> ActivePlaylistDescriptor {
        ActivePlaylistDescriptor(
            id: "builtin:current-queue",
            kind: .currentQueue,
            title: "当前播放列表",
            trackCount: count
        )
    }
}

/// User choice when switching playlists while a song is already playing.
public enum PlaylistSwitchTiming: String, CaseIterable, Identifiable, Sendable {
    case immediate
    case afterCurrentTrack

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .immediate: return "立即切换"
        case .afterCurrentTrack: return "播完当前切换"
        }
    }
}

/// Deferred playlist switch executed seamlessly as soon as the current song finishes.
struct PendingPlaylistSwitch: Equatable, Sendable {
    let descriptor: ActivePlaylistDescriptor
    let tracks: [Track]
    let source: PlaySource
    let context: PlayContext?
    let isRoamingTarget: Bool

    static func == (lhs: PendingPlaylistSwitch, rhs: PendingPlaylistSwitch) -> Bool {
        lhs.descriptor == rhs.descriptor
            && lhs.isRoamingTarget == rhs.isRoamingTarget
            && lhs.source == rhs.source
            && lhs.tracks.count == rhs.tracks.count
    }
}
