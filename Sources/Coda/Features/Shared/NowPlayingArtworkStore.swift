import Combine
import Foundation
import SwiftUI

/// Shares the current track artwork and palette between app surfaces.
@MainActor
final class NowPlayingArtworkStore: ObservableObject {
    typealias ImageLoader = (URL, @escaping ImageCache.CachedImageHandler) async -> PlatformImage?

    @Published private(set) var colors: ArtworkColors = .fallback
    @Published private(set) var artwork: PlatformImage?
    @Published private(set) var trackID: Int?

    private struct Request: Equatable {
        let trackID: Int
        let artworkURL: String
        let imageURL: URL
    }

    private weak var player: PlayerService?
    private let imageLoader: ImageLoader
    private var request: Request?
    private var loadTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var artworkURL: String?
    private var artworkIsNeeded = false
    private var attemptedRecoveryTrackIDs = Set<Int>()
    private static var iTunesArtworkCache: [Int: String] = [:]

    init(
        player: PlayerService?,
        imageLoader: @escaping ImageLoader = { url, onCachedImage in
            await ImageCache.shared.image(for: url, onCachedImage: onCachedImage)
        }
    ) {
        self.player = player
        self.imageLoader = imageLoader

        guard let player else { return }
        player.$currentTrack
            .sink { [weak self] track in
                self?.update(trackID: track?.id, artworkURL: track?.album.picUrl)
            }
            .store(in: &cancellables)
    }

    convenience init() {
        self.init(player: PlayerService.shared)
    }

    func update(trackID: Int?, artworkURL: String?) {
        guard self.trackID != trackID || self.artworkURL != artworkURL else { return }

        cancelArtworkLoad()
        self.trackID = trackID
        self.artworkURL = artworkURL
        guard let trackID else {
            artwork = nil
            colors = .fallback
            return
        }
        let trimmed = artworkURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let expired = URL(string: trimmed)?.isExpiredByteDanceImageURL == true
        if trimmed.isEmpty || expired || trimmed.resizedImageURL(1536) == nil {
            artwork = nil
            colors = .fallback
            triggerArtworkRecoveryIfNeeded(trackID: trackID, failedArtworkURL: artworkURL)
            return
        }

        loadArtworkForCurrentTrack()
    }

    func setArtworkNeeded(_ artworkIsNeeded: Bool) {
        guard self.artworkIsNeeded != artworkIsNeeded else { return }
        self.artworkIsNeeded = artworkIsNeeded

        if artworkIsNeeded {
            loadArtworkForCurrentTrack()
        } else {
            cancelArtworkLoad()
            artwork = nil
            colors = .fallback
        }
    }

    private func loadArtworkForCurrentTrack() {
        guard artworkIsNeeded else { return }

        guard let trackID else {
            artwork = nil
            colors = .fallback
            return
        }
        let trimmed = artworkURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let expired = URL(string: trimmed)?.isExpiredByteDanceImageURL == true
        guard !trimmed.isEmpty,
              !expired,
              let artworkURL,
              let imageURL = trimmed.resizedImageURL(1536) else {
            artwork = nil
            colors = .fallback
            triggerArtworkRecoveryIfNeeded(trackID: trackID, failedArtworkURL: artworkURL)
            return
        }

        let request = Request(
            trackID: trackID,
            artworkURL: artworkURL,
            imageURL: imageURL
        )
        self.request = request
        let imageLoader = imageLoader
        loadTask = Task { [weak self] in
            let image = await imageLoader(request.imageURL) { [weak self] preview in
                guard !Task.isCancelled, let self, self.request == request else { return }
                self.artwork = preview
                self.colors = ArtworkPalette.extract(from: preview, cacheKey: request.artworkURL)
            }
            guard !Task.isCancelled,
                  let self,
                  self.request == request else {
                return
            }

            self.loadTask = nil
            guard let image else {
                self.artwork = nil
                self.colors = .fallback
                self.triggerArtworkRecoveryIfNeeded(trackID: trackID, failedArtworkURL: artworkURL)
                return
            }
            self.artwork = image
            self.colors = ArtworkPalette.extract(from: image, cacheKey: request.artworkURL)
        }
    }

    /// One-shot fallback when a track has missing, expired, or unreachable cover art:
    /// (1) refresh via plugin `songs@1.getSongs` (`songDetails`), then
    /// (2) fall back to cached iTunes Search API artwork.
    private func triggerArtworkRecoveryIfNeeded(trackID: Int, failedArtworkURL: String?) {
        guard artworkIsNeeded,
              let player,
              !attemptedRecoveryTrackIDs.contains(trackID),
              let track = player.currentTrack,
              track.id == trackID else {
            return
        }
        attemptedRecoveryTrackIDs.insert(trackID)
        recoveryTask?.cancel()
        let imageLoader = imageLoader
        recoveryTask = Task { [weak self] in
            // (a) Refresh expired or missing artwork through the script platform's songDetails API.
            if let scriptPlatform = track.provider.platform as? ScriptPlatform {
                if let refreshed = try? await scriptPlatform.songDetails(ids: [trackID]),
                   let freshRaw = refreshed.songs.first(where: { $0.id == trackID })?.album.picUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !freshRaw.isEmpty,
                   freshRaw != failedArtworkURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                   URL(string: freshRaw)?.isExpiredByteDanceImageURL != true,
                   let freshURL = freshRaw.resizedImageURL(1536) {
                    if let image = await imageLoader(freshURL, { _ in }),
                       !Task.isCancelled, let self, self.trackID == trackID, self.artworkIsNeeded {
                        self.artworkURL = freshRaw
                        self.artwork = image
                        self.colors = ArtworkPalette.extract(from: image, cacheKey: freshRaw)
                        self.recoveryTask = nil
                        return
                    }
                }
            }
            guard !Task.isCancelled else { return }
            // (b) Fall back to iTunes Search API artwork cached in memory.
            let iTunesURLString: String?
            if let cached = Self.iTunesArtworkCache[trackID] {
                iTunesURLString = cached
            } else {
                iTunesURLString = await Self.fetchITunesArtworkURL(title: track.name, artist: track.artistNames)
                if let urlString = iTunesURLString {
                    Self.iTunesArtworkCache[trackID] = urlString
                }
            }
            guard !Task.isCancelled,
                  let raw = iTunesURLString,
                  let fallbackURL = URL(string: raw),
                  let image = await imageLoader(fallbackURL, { _ in }),
                  !Task.isCancelled,
                  let self,
                  self.trackID == trackID,
                  self.artworkIsNeeded else {
                self?.recoveryTask = nil
                return
            }
            self.artwork = image
            self.colors = ArtworkPalette.extract(from: image, cacheKey: raw)
            self.recoveryTask = nil
        }
    }

    private static func fetchITunesArtworkURL(title: String, artist: String) async -> String? {
        let term = [title, artist]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !term.isEmpty, var components = URLComponents(string: "https://itunes.apple.com/search") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "3"),
            URLQueryItem(name: "term", value: term),
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]],
              let raw = results.compactMap({ $0["artworkUrl100"] as? String }).first else {
            return nil
        }
        return raw.replacingOccurrences(of: "100x100bb", with: "600x600bb")
    }

    private func cancelArtworkLoad() {
        loadTask?.cancel()
        loadTask = nil
        recoveryTask?.cancel()
        recoveryTask = nil
        request = nil
    }
}
