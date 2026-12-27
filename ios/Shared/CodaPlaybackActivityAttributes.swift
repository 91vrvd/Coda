#if canImport(ActivityKit)
import ActivityKit
import Foundation

/// Shared Live Activity model compiled into both `CodaIOS` and `CodaWidget`.
/// Provides real interactive Lock Screen & Dynamic Island controls for playback mode /
/// shuffle switching, quick playlist cycling, favorite toggle, and transport controls.
@available(iOS 16.2, *)
public struct CodaPlaybackActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var title: String
        public var artist: String
        public var playlistTitle: String
        public var isPlaying: Bool
        public var playbackModeRaw: String
        public var playbackModeShortTitle: String
        public var playbackModeSymbol: String
        public var liked: Bool
        public var elapsed: Double
        public var duration: Double
        public var updatedAt: Date

        public init(
            title: String,
            artist: String,
            playlistTitle: String,
            isPlaying: Bool,
            playbackModeRaw: String,
            playbackModeShortTitle: String,
            playbackModeSymbol: String,
            liked: Bool,
            elapsed: Double,
            duration: Double,
            updatedAt: Date = Date()
        ) {
            self.title = title
            self.artist = artist
            self.playlistTitle = playlistTitle
            self.isPlaying = isPlaying
            self.playbackModeRaw = playbackModeRaw
            self.playbackModeShortTitle = playbackModeShortTitle
            self.playbackModeSymbol = playbackModeSymbol
            self.liked = liked
            self.elapsed = elapsed
            self.duration = duration
            self.updatedAt = updatedAt
        }
    }

    public var appName: String

    public init(appName: String = "Coda") {
        self.appName = appName
    }
}
#endif
