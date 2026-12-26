import Foundation
#if os(iOS)
import Combine

/// A user playlist exposed to iOS Shortcuts / Siri App Intents.
public struct SiriPlaylistRef: Sendable, Equatable {
    public let id: Int
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

/// Public bridge for the iOS app target's App Intents (ported from 5suodiaowei/Heartbeat).
/// Routes all Shortcuts actions straight through `PlayerService` and `AccountStore`.
@MainActor
public final class SiriPlaybackBridge {
    public static let shared = SiriPlaybackBridge()

    private var bootstrapTask: Task<Void, Never>?

    private init() {}

    public func openNowPlayingIfActive() {
        if PlayerService.shared.hasCurrentTrack {
            PlayerService.shared.showNowPlaying = true
        }
    }

    public func playlists() async -> [SiriPlaylistRef] {
        guard HostFeature.shortcuts.enabled() else { return [] }
        await ensureReady()
        guard HostFeature.shortcuts.enabled() else { return [] }
        var seen = Set<Int>()
        var result: [SiriPlaylistRef] = []
        for provider in AggregateMode.shared.browsingProviders {
            for pl in AggregateMode.shared.playlists(of: provider) {
                guard !pl.isLikedSongsList, !pl.name.isEmpty, seen.insert(pl.id).inserted else { continue }
                result.append(SiriPlaylistRef(id: pl.id, name: pl.name))
            }
        }
        if result.isEmpty {
            for pl in AccountStore.shared.userPlaylists where !pl.isLikedSongsList && !pl.name.isEmpty {
                if seen.insert(pl.id).inserted {
                    result.append(SiriPlaylistRef(id: pl.id, name: pl.name))
                }
            }
        }
        return result
    }

    public func resume() async -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        let player = PlayerService.shared
        guard let track = player.currentTrack else {
            return await playDailyRecommendations()
        }
        if player.isPlaying { return "已经在播放《\(track.name)》" }
        player.togglePlayPause()
        return "继续播放《\(track.name)》"
    }

    public func pause() -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        let player = PlayerService.shared
        guard player.currentTrack != nil else { return "还没有在播放的歌曲" }
        guard player.isPlaying else { return "已经暂停了" }
        player.pause()
        return "已暂停"
    }

    public func next() -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        let player = PlayerService.shared
        guard player.currentTrack != nil else { return "还没有在播放的歌曲" }
        player.next()
        if let track = player.currentTrack { return "下一首，《\(track.name)》" }
        return "已经是最后一首了"
    }

    public func previous() -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        let player = PlayerService.shared
        guard player.currentTrack != nil else { return "还没有在播放的歌曲" }
        player.previous()
        if let track = player.currentTrack { return "上一首，《\(track.name)》" }
        return "已经是第一首了"
    }

    public func toggleChorusPreview() -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        ChorusLocatorService.shared.toggleChorusPreviewMode(in: PlayerService.shared)
        return SettingsManager.shared.chorusPreviewModeEnabled ? "已开启高潮速听连播" : "已关闭高潮速听连播"
    }

    public func playDailyRecommendations() async -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        await ensureReady()
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        guard let tracks = try? await MusicLibrary.dailyRecommendSongs(), !tracks.isEmpty else {
            return "暂时无法获取每日推荐，请先打开 Coda 登录音乐账号"
        }
        guard HostFeature.shortcuts.enabled() else { return "已关闭快捷指令" }
        PlayerService.shared.play(tracks: tracks, source: .daily, context: .daily)
        return "正在播放每日推荐，《\(tracks[0].name)》"
    }

    public func playLikedSongs(shuffle: Bool) async -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        await ensureReady()
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        guard let liked = AccountStore.shared.likedSongsPlaylist else {
            return "还没有找到我喜欢的音乐，请先登录账号"
        }
        return await playPlaylist(id: liked.id, name: "我喜欢的音乐", shuffle: shuffle)
    }

    public func playPlaylist(id: Int, name: String, shuffle: Bool = false) async -> String {
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        await ensureReady()
        guard HostFeature.shortcuts.enabled() else { return "已在 Coda 设置中关闭快捷指令" }
        guard let detail = try? await MusicLibrary.playlistDetail(id: id) else {
            return "歌单《\(name)》暂时无法加载或为空"
        }
        guard HostFeature.shortcuts.enabled() else { return "已关闭快捷指令" }
        let tracks = detail.playlist.tracks
        guard !tracks.isEmpty else {
            return "歌单《\(name)》暂时无法加载或为空"
        }
        if shuffle {
            PlayerService.shared.playShuffled(tracks: tracks, source: .playlist(id), context: .playlist(id: id, name: name))
        } else {
            PlayerService.shared.play(tracks: tracks, source: .playlist(id), context: .playlist(id: id, name: name))
        }
        return "正在播放歌单《\(name)》"
    }

    private func ensureReady() async {
        guard !AccountStore.shared.isBootstrapped else { return }
        if bootstrapTask == nil {
            bootstrapTask = Task { @MainActor in
                await AccountStore.shared.bootstrap()
            }
        }
        await bootstrapTask?.value
        bootstrapTask = nil
    }
}
#endif
