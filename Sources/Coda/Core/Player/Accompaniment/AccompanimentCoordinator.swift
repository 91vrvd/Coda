import AVFoundation
import Combine
import Foundation
import os

/// Coordinates both online accompaniment matching and optional local AI stem
/// separation for the currently playing track, and observes `PlayerService`
/// track changes for `AudioStudioManager` (BPM/Key + per-track tuning memory).
@MainActor
final class AccompanimentCoordinator: ObservableObject {
    static let shared = AccompanimentCoordinator()

    enum SeparationPhase: Equatable {
        case idle
        case running(progress: Double, status: String)
        case ready(SeparatedStemsResult, URL)
        case failed(String)
    }

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "accompaniment")

    struct AccompanimentLyricsBinding: Equatable {
        let accompanimentTrackID: Int
        let originalTrack: Track
        let parsedLyrics: ParsedLyrics?
        let resolvedSource: LyricsSource?
        let originalLocalAudioURL: URL?
        let originalRemoteAudioURL: URL?
    }

    @Published private(set) var onlineCandidates: [AccompanimentCandidate] = []
    @Published private(set) var isSearchingOnline = false
    @Published private(set) var onlineSearchedTrackID: Int?
    @Published private(set) var separationPhase: SeparationPhase = .idle
    @Published private(set) var activeAccompanimentBinding: AccompanimentLyricsBinding?

    private var lyricsBindingsByAccompanimentID: [Int: AccompanimentLyricsBinding] = [:]
    private var trackSubscription: AnyCancellable?
    private var studioConfigSubscription: AnyCancellable?
    private var aiStemsToggleObserver: NSObjectProtocol?
    private var onlineSearchTask: Task<Void, Never>?
    private var separationTask: Task<Void, Never>?

    private init() {
        aiStemsToggleObserver = NotificationCenter.default.addObserver(
            forName: .codaAIStemsEnabledChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !SettingsManager.shared.aiStemsEnabled {
                    self.cancelLocalAISeparation()
                    if StemMixerPlayer.shared.isLoaded {
                        StemMixerPlayer.shared.stop()
                    }
                    StemModelManager.shared.cancelAllDownloads()
                    await LocalStemSeparationEngine.shared.unloadModel()
                }
            }
        }
    }

    struct StemCacheMeta: Codable, Equatable, Sendable {
        let trackKey: String
        let title: String
        let artist: String
        let duration: TimeInterval
    }

    nonisolated static func normalizedMatchToken(_ raw: String) -> String {
        let lower = raw.lowercased()
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
        let stripped = lower.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: " ", options: .regularExpression)
        return stripped.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    nonisolated static func fuzzyMatches(meta: StemCacheMeta, title: String, artist: String, duration: TimeInterval) -> Bool {
        let targetTitle = normalizedMatchToken(title)
        let metaTitle = normalizedMatchToken(meta.title)
        guard !targetTitle.isEmpty, targetTitle == metaTitle else { return false }
        let targetArtist = normalizedMatchToken(artist)
        let metaArtist = normalizedMatchToken(meta.artist)
        if !targetArtist.isEmpty && !metaArtist.isEmpty {
            let artistMatch = targetArtist == metaArtist || targetArtist.contains(metaArtist) || metaArtist.contains(targetArtist)
            if !artistMatch { return false }
        }
        if duration > 5 && meta.duration > 5 {
            return abs(duration - meta.duration) <= 4.0
        }
        return true
    }

    nonisolated static func findCachedStems(for track: Track, trackKey: String, cacheRoot: URL) -> (result: SeparatedStemsResult, directory: URL)? {
        let safe = trackKey.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        let directDir = cacheRoot.appendingPathComponent(safe.isEmpty ? "track" : safe, isDirectory: true)
        if let hit = loadValidStemCache(in: directDir) {
            return hit
        }
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for dir in entries {
            let metaURL = dir.appendingPathComponent("meta.json")
            guard let data = try? Data(contentsOf: metaURL),
                  let meta = try? JSONDecoder().decode(StemCacheMeta.self, from: data),
                  fuzzyMatches(meta: meta, title: track.name, artist: track.artistNames, duration: track.duration),
                  let hit = loadValidStemCache(in: dir) else { continue }
            return hit
        }
        return nil
    }

    nonisolated private static func loadValidStemCache(in directory: URL) -> (result: SeparatedStemsResult, directory: URL)? {
        let manifestURL = directory.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let result = try? JSONDecoder().decode(SeparatedStemsResult.self, from: data),
              FileManager.default.fileExists(atPath: directory.appendingPathComponent(result.vocalsFileName).path),
              FileManager.default.fileExists(atPath: directory.appendingPathComponent(result.accompanimentFileName).path) else {
            return nil
        }
        return (result, directory)
    }

    nonisolated private static func writeStemMeta(for track: Track, trackKey: String, in directory: URL) {
        let meta = StemCacheMeta(
            trackKey: trackKey,
            title: track.name,
            artist: track.artistNames,
            duration: track.duration
        )
        if let data = try? JSONEncoder().encode(meta) {
            try? data.write(to: directory.appendingPathComponent("meta.json"), options: Data.WritingOptions.atomic)
        }
    }

    /// Called once when the app starts to wire track-change observation for
    /// AudioStudioManager (per-track tuning + BPM/Key) and cached stems.
    func startObservingPlayer() {
        guard trackSubscription == nil else { return }
        trackSubscription = PlayerService.shared.$currentTrack
            .removeDuplicates(by: { $0?.id == $1?.id })
            .sink { [weak self] track in
                Task { @MainActor [weak self] in
                    await self?.handleTrackChanged(track)
                }
            }
        studioConfigSubscription = AudioStudioManager.shared.objectWillChange
            .sink { _ in
                Task { @MainActor in
                    if StemMixerPlayer.shared.isLoaded {
                        StemMixerPlayer.shared.applyStudioConfiguration(AudioStudioManager.shared.currentRenderConfiguration)
                    }
                }
            }
    }

    static func trackKey(for track: Track) -> String {
        let provider = track.platformSong?.source.rawValue ?? track.provider.rawValue
        return "\(provider):\(track.id)"
    }

    func handleTrackChanged(_ track: Track?) async {
        onlineSearchTask?.cancel()
        onlineSearchTask = nil
        onlineCandidates = []
        onlineSearchedTrackID = nil
        isSearchingOnline = false

        if StemMixerPlayer.shared.isLoaded,
           let track, StemMixerPlayer.shared.loadedTrackKey != Self.trackKey(for: track) {
            StemMixerPlayer.shared.stop()
        }

        guard let track else {
            AudioStudioManager.shared.handleTrackChanged(trackKey: nil, localFileURL: nil)
            separationPhase = .idle
            return
        }

        let key = Self.trackKey(for: track)
        activeAccompanimentBinding = lyricsBindingsByAccompanimentID[track.id]
        let localURL = await resolveCachedLocalAudioURL(for: track)
        guard !Task.isCancelled,
              let live = PlayerService.shared.currentTrack,
              live.id == track.id, live.provider == track.provider else { return }
        AudioStudioManager.shared.handleTrackChanged(trackKey: key, localFileURL: localURL)

        // Check if this track already has cached AI stems on disk (exact or cross-platform fuzzy match, zero model load).
        if SettingsManager.shared.aiStemsEnabled {
            let cacheRoot = StemModelManager.shared.stemCacheDirectory
            let cached = await Task.detached(priority: .utility) {
                Self.findCachedStems(for: track, trackKey: key, cacheRoot: cacheRoot)
            }.value
            if let cached {
                separationPhase = .ready(cached.result, cached.directory)
            } else {
                separationPhase = .idle
            }
        } else {
            separationPhase = .idle
        }
    }

    /// Searches official/existing platforms for matching instrumental versions.
    func searchOnlineAccompaniment(for track: Track) {
        onlineSearchTask?.cancel()
        isSearchingOnline = true
        onlineSearchedTrackID = track.id
        onlineSearchTask = Task {
            let results = await OnlineAccompanimentService.searchAccompaniments(for: track)
            guard !Task.isCancelled else { return }
            self.onlineCandidates = results
            self.isSearchingOnline = false
        }
    }

    /// Plays an online accompaniment candidate while binding the original vocal track's
    /// word-by-word timed lyrics AND original vocal audio (for seamless K歌 原唱/伴奏/跟唱 switching).
    func playOnlineAccompaniment(_ candidate: AccompanimentCandidate, for originalTrack: Track) {
        let player = PlayerService.shared
        let existingLyrics = (player.currentTrack?.id == originalTrack.id && !(player.lyrics?.isEmpty ?? true))
            ? player.lyrics
            : nil
        let existingLocalAudio = player.activeLocalAudioURL(for: originalTrack.id)
        let existingRemoteAudio = player.activeRemoteAudioURL(for: originalTrack.id)
        let binding = AccompanimentLyricsBinding(
            accompanimentTrackID: candidate.track.id,
            originalTrack: originalTrack,
            parsedLyrics: existingLyrics,
            resolvedSource: player.resolvedLyricsSource,
            originalLocalAudioURL: existingLocalAudio,
            originalRemoteAudioURL: existingRemoteAudio
        )
        lyricsBindingsByAccompanimentID[candidate.track.id] = binding
        activeAccompanimentBinding = binding
        player.play(tracks: [candidate.track], source: .none, startAt: candidate.track)
    }

    func lyricsBinding(for trackID: Int) -> AccompanimentLyricsBinding? {
        lyricsBindingsByAccompanimentID[trackID]
    }

    /// Best-effort download/cache for ANY track (even if not currently playing — e.g. the bound
    /// original vocal song or an online accompaniment candidate from another platform for dual-track Karaoke).
    /// Also validates that the resulting file opens cleanly as playable audio via `AVAudioFile`.
    func ensureLocalAudioURL(for track: Track, knownRemoteURL: URL? = nil, resolveRemotelyIfNeeded: Bool = false) async -> URL? {
        if let cached = await resolveCachedLocalAudioURL(for: track), Self.isReadableAudioFile(cached) {
            return cached
        }
        if let knownRemoteURL {
            if let downloaded = await downloadBackingFile(from: knownRemoteURL, for: track),
               Self.isReadableAudioFile(downloaded) {
                return downloaded
            }
        }
        if let activeRemote = PlayerService.shared.activeRemoteAudioURL(for: track.id) {
            if let downloaded = await downloadBackingFile(from: activeRemote, for: track),
               Self.isReadableAudioFile(downloaded) {
                return downloaded
            }
        }
        guard resolveRemotelyIfNeeded else { return nil }
        PlatformCatalogStore.shared.restore(track)

        let trackProvider = track.provider
        if let songData = try? await MusicProviderContext.scope(trackProvider, {
               try await MusicLibrary.preferredSongURL(
                   id: track.id,
                   quality: SettingsManager.shared.preferredPlaybackQuality,
                   alwaysHighest: SettingsManager.shared.alwaysHighestAudioQuality
               )
           }),
           let addr = songData.url,
           let url = track.playbackURL(addr),
           songData.freeTrialInfo == nil {
            if let downloaded = await downloadBackingFile(from: url, for: track),
               Self.isReadableAudioFile(downloaded) {
                return downloaded
            }
        }
        let resolution = await PlaybackSourceResolver.resolve(track)
        if let resolved = resolution.url,
           let downloaded = await downloadBackingFile(from: resolved, for: track),
           Self.isReadableAudioFile(downloaded) {
            return downloaded
        }
        if let officialAddr = resolution.official?.data?.url,
           let officialURL = track.playbackURL(officialAddr),
           resolution.official?.data?.freeTrialInfo == nil,
           let downloaded = await downloadBackingFile(from: officialURL, for: track),
           Self.isReadableAudioFile(downloaded) {
            return downloaded
        }
        return nil
    }

    static func isReadableAudioFile(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64, size > 4096,
              let file = try? AVAudioFile(forReading: url),
              file.length > 0, file.processingFormat.sampleRate > 0 else {
            return false
        }
        return true
    }

    private func downloadBackingFile(from remoteURL: URL, for track: Track) async -> URL? {
        if remoteURL.isFileURL, FileManager.default.fileExists(atPath: remoteURL.path) {
            return remoteURL
        }
        let backingDir = CodaDirectories.caches("KaraokeBacking")
        try? FileManager.default.createDirectory(at: backingDir, withIntermediateDirectories: true)
        let rawExt = remoteURL.pathExtension.lowercased()
        let ext = ["mp3", "m4a", "flac", "wav", "aac", "ogg", "caf"].contains(rawExt) ? rawExt : "mp3"
        let dest = backingDir.appendingPathComponent("\(Self.trackKey(for: track)).\(ext)")
        if FileManager.default.fileExists(atPath: dest.path) {
            if Self.isReadableAudioFile(dest) { return dest }
            try? FileManager.default.removeItem(at: dest)
        }
        do {
            var req = URLRequest(url: remoteURL, timeoutInterval: 25)
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            let (tmp, response) = try await URLSession.shared.download(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: tmp)
                return nil
            }
            if FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: tmp, to: dest)
            if !Self.isReadableAudioFile(dest) {
                try? FileManager.default.removeItem(at: dest)
                return nil
            }
            return dest
        } catch {
            Self.log.error("Failed to cache karaoke backing audio: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Starts AI stem separation for `track` using the configured method
    /// (Local CoreML HTDemucs / Replicate / HuggingFace Free Space / Custom API).
    /// Supports both automatic whole-song fetch from the stream URL (without waiting
    /// to play the full track) and an explicit local audio file chosen by the user.
    func startLocalAISeparation(for track: Track, explicitURL: URL? = nil) {
        separationTask?.cancel()
        if !SettingsManager.shared.aiStemsEnabled {
            SettingsManager.shared.aiStemsEnabled = true
        }
        let models = StemModelManager.shared
        let method = SeparationSettings.method
        let key = Self.trackKey(for: track)
        let cacheRoot = models.stemCacheDirectory

        if let cached = Self.findCachedStems(for: track, trackKey: key, cacheRoot: cacheRoot) {
            separationPhase = .ready(cached.result, cached.directory)
            return
        }

        let localModel: StemModelDescriptor? = (method == .local) ? models.activeInstalledModel : nil
        if method == .local, localModel == nil {
            separationPhase = .failed(LocalStemSeparationEngine.SeparationError.modelNotInstalled.localizedDescription)
            return
        }

        separationPhase = .running(progress: 0.01, status: explicitURL != nil ? "正在读取所选音频…" : "正在高速获取整首歌曲音频…")
        separationTask = Task {
            do {
                let localAudioURL: URL
                var scopedExplicitURL: URL?
                defer {
                    if let scopedExplicitURL {
                        scopedExplicitURL.stopAccessingSecurityScopedResource()
                    }
                }
                if let explicitURL {
                    if explicitURL.startAccessingSecurityScopedResource() {
                        scopedExplicitURL = explicitURL
                    }
                    guard Self.isReadableAudioFile(explicitURL) else {
                        throw LocalStemSeparationEngine.SeparationError.invalidAudioFile
                    }
                    localAudioURL = explicitURL
                } else {
                    guard let resolved = await self.ensureLocalAudioURL(for: track, resolveRemotelyIfNeeded: true) else {
                        throw LocalStemSeparationEngine.SeparationError.invalidAudioFile
                    }
                    localAudioURL = resolved
                }

                let separated: (result: SeparatedStemsResult, directory: URL)
                if method == .local, let model = localModel {
                    let compiledURL = models.compiledModelURL(for: model.id)
                    let modelURL = FileManager.default.fileExists(atPath: compiledURL.path)
                        ? compiledURL
                        : models.packageModelURL(for: model.id)
                    separated = try await LocalStemSeparationEngine.shared.separate(
                        audioURL: localAudioURL,
                        trackKey: key,
                        modelID: model.id,
                        modelURL: modelURL,
                        cacheRoot: cacheRoot
                    ) { progress, status in
                        Task { @MainActor in
                            self.separationPhase = .running(progress: progress, status: status)
                        }
                    }
                } else {
                    separated = try await OnlineStemSeparator.separate(
                        audioURL: localAudioURL,
                        trackKey: key,
                        cacheRoot: cacheRoot,
                        method: method
                    ) { progress, status in
                        Task { @MainActor in
                            self.separationPhase = .running(progress: progress, status: status)
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                Self.writeStemMeta(for: track, trackKey: key, in: separated.directory)
                self.separationPhase = .ready(separated.result, separated.directory)
                models.refreshStemCacheSize()
            } catch is CancellationError {
                self.separationPhase = .idle
            } catch {
                Self.log.error("AI stem separation failed: \(error.localizedDescription, privacy: .public)")
                self.separationPhase = .failed(error.localizedDescription)
            }
        }
    }

    func cancelLocalAISeparation() {
        separationTask?.cancel()
        separationTask = nil
        separationPhase = .idle
    }

    func activateSeparatedStemsPlayback(mode: StemListeningMode = .accompaniment) {
        guard case .ready(let result, let directory) = separationPhase else { return }
        let startAt = PlayerService.shared.progress
        PlayerService.shared.pause()
        do {
            StemMixerPlayer.shared.mode = mode
            try StemMixerPlayer.shared.load(result: result, in: directory, startAt: startAt)
        } catch {
            separationPhase = .failed("启动分轨播放失败：\(error.localizedDescription)")
        }
    }

    func stopSeparatedStemsAndReturnToMainPlayer() {
        let resumeAt = StemMixerPlayer.shared.currentTime
        StemMixerPlayer.shared.stop()
        if resumeAt > 0 {
            PlayerService.shared.seek(to: resumeAt)
        }
    }

    /// Best-effort lookup of an already cached or downloaded local audio file for `track`.
    func resolveCachedLocalAudioURL(for track: Track) async -> URL? {
        if let activeLocal = PlayerService.shared.activeLocalAudioURL(for: track.id),
           FileManager.default.fileExists(atPath: activeLocal.path) {
            return activeLocal
        }
        if let scope = AccountStore.shared.offlineScope,
           let lease = try? await OfflineStore.shared.acquire(
               accountScope: scope,
               trackID: track.id,
               preferredQuality: SettingsManager.shared.audioQuality.rawValue
           ) {
            let fileURL = lease.url
            try? await OfflineStore.shared.release(lease)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                return fileURL
            }
        }
        if let entry = try? await AudioCache.shared.fallbackEntry(for: track.id),
           FileManager.default.fileExists(atPath: entry.fileURL.path) {
            return entry.fileURL
        }
        let backingDir = CodaDirectories.caches("KaraokeBacking")
        let prefix = Self.trackKey(for: track)
        if let files = try? FileManager.default.contentsOfDirectory(at: backingDir, includingPropertiesForKeys: nil),
           let existing = files.first(where: { $0.deletingPathExtension().lastPathComponent == prefix }),
           FileManager.default.fileExists(atPath: existing.path) {
            return existing
        }
        return nil
    }
}
