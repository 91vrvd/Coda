import Foundation

struct QishuiListeningScene: Identifiable, Codable, Hashable {
    let title: String
    let mode: String
    let sceneID: Int?

    var id: String { mode }

    static let defaultRecommendation = Self(title: String(localized: "默认推荐"), mode: "default", sceneID: nil)

    static let preferences = [
        defaultRecommendation,
        Self(title: String(localized: "熟悉模式"), mode: "familiar", sceneID: nil),
        Self(title: String(localized: "新鲜模式"), mode: "fresh", sceneID: nil)
    ]
}

/// The last known modes, shown at once while fresh ones load.
enum QishuiSceneCache {
    private static func key(_ userID: String) -> String { "qishui.scenes.v1.\(userID)" }

    static func load(userID: String, defaults: UserDefaults = .standard) -> [QishuiListeningScene] {
        guard let data = defaults.data(forKey: key(userID)) else { return [] }
        return (try? JSONDecoder().decode([QishuiListeningScene].self, from: data)) ?? []
    }

    static func save(_ scenes: [QishuiListeningScene], userID: String, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(scenes) else { return }
        defaults.set(data, forKey: key(userID))
    }
}

struct QishuiFeedState: Codable, Hashable {
    enum Kind: Codable, Hashable {
        case scene(QishuiListeningScene)
        case radio(id: String, QishuiRadioReference)
    }

    let kind: Kind
    let startedAt: Int64
    var requestCount = 0
    var cursor = ""
    var hasMore = true
}

struct QishuiFeedPage {
    let songs: [ProviderSong]
    let state: QishuiFeedState
}

struct QishuiPlayedMedia: Codable, Equatable, Sendable {
    let id: String
    let duration: Int
    let milliseconds: Int
    let recordedAt: Date

    init(id: String, duration: Int, milliseconds: Int, recordedAt: Date = Date()) {
        self.id = id
        self.duration = max(0, duration)
        self.milliseconds = max(0, milliseconds)
        self.recordedAt = recordedAt
    }

    init?(track: Track?, position: TimeInterval) {
        guard let track, let song = track.platformSong, song.source == .qishui else { return nil }
        let id = song.qishui?.trackID ?? song.platformHandle
        guard !id.isEmpty, track.duration.isFinite, position.isFinite, position > 0 else { return nil }
        self.id = id
        duration = Int(max(0, track.duration))
        milliseconds = Int(min(position, max(0, track.duration)) * 1000)
        recordedAt = Date()
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        duration = try c.decode(Int.self, forKey: .duration)
        milliseconds = try c.decode(Int.self, forKey: .milliseconds)
        recordedAt = try c.decodeIfPresent(Date.self, forKey: .recordedAt) ?? Date()
    }

    var json: JSONValue {
        ["media_id": .string(id), "type": "track",
         "duration": .number(Double(duration)), "played_mills": .number(Double(milliseconds))]
    }
}

/// Persistent cross-module store of real Qishui listening duration & taste signals shared by
/// Home Qishui feeds, Aggregate Roaming 2.0, `ScriptPlayReporter`, and `ListeningHistoryImporter`.
@MainActor
final class QishuiPlayedMediaStore: ObservableObject {
    static let shared = QishuiPlayedMediaStore()
    static let maxItems = 40

    @Published private(set) var items: [QishuiPlayedMedia] = []
    private let fileURL: URL
    private let ioQueue = DispatchQueue(label: "wow.caicai.coda.qishui-taste-io", qos: .utility)

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? CodaDirectories.applicationSupport("qishui_played_taste.json")
        if let data = try? Data(contentsOf: self.fileURL),
           let decoded = try? JSONDecoder().decode([QishuiPlayedMedia].self, from: data) {
            items = Array(decoded.prefix(Self.maxItems))
        }
    }

    func record(_ track: Track?, position: TimeInterval) {
        guard let media = QishuiPlayedMedia(track: track, position: position) else { return }
        record(media)
    }

    func record(id: String, duration: Int, milliseconds: Int) {
        guard !id.isEmpty, milliseconds > 0 else { return }
        record(QishuiPlayedMedia(id: id, duration: duration, milliseconds: milliseconds))
    }

    func record(_ media: QishuiPlayedMedia) {
        items.removeAll { $0.id == media.id }
        items.insert(media, at: 0)
        if items.count > Self.maxItems {
            items.removeLast(items.count - Self.maxItems)
        }
        persistAsync()
    }

    func recent(limit: Int = 25) -> [QishuiPlayedMedia] {
        Array(items.prefix(max(0, limit)))
    }

    func clear() {
        items = []
        persistAsync()
    }

    private func persistAsync() {
        let snapshot = items
        let url = fileURL
        ioQueue.async {
            let parent = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: [.atomic])
            }
        }
    }
}

/// Listening scenes and continuous scene/radio feeds (Qishui's home modes).
@MainActor
protocol PlatformQishuiFeed: MusicPlatform {
    func listeningScenes() async throws -> [QishuiListeningScene]
    func continueQishuiFeed(_ state: QishuiFeedState, excluding ids: Set<String>,
                            played: [QishuiPlayedMedia]) async throws -> QishuiFeedPage
}

@MainActor
final class QishuiQueueContinuation {
    private var task: Task<Void, Never>?
    private var history: [QishuiPlayedMedia] = []

    func cancel() {
        task?.cancel()
        task = nil
    }

    func reset() {
        cancel()
        history.removeAll()
    }

    func record(_ track: Track?, position: TimeInterval) {
        guard let media = QishuiPlayedMedia(track: track, position: position) else { return }
        history.removeAll { $0.id == media.id }
        history.insert(media, at: 0)
        if history.count > 20 { history.removeLast() }
        QishuiPlayedMediaStore.shared.record(media)
    }

    func load(_ state: QishuiFeedState, excluding tracks: [Track], played: [QishuiPlayedMedia]? = nil,
              replacingExisting: Bool = false,
              completion: @escaping (Result<(tracks: [Track], state: QishuiFeedState), Error>) -> Void) {
        guard let feed = MusicProvider.qishui.platform as? any PlatformQishuiFeed else {
            completion(.failure(MusicProviderError.unsupported))
            return
        }
        if replacingExisting {
            cancel()
        } else if task != nil {
            return
        }
        let ids = Set(tracks.compactMap { track -> String? in
            guard let song = track.platformSong, song.source == .qishui else { return nil }
            return song.qishui?.trackID ?? song.platformHandle
        })
        let effectivePlayed: [QishuiPlayedMedia] = {
            if let played, !played.isEmpty { return played }
            if !history.isEmpty { return history }
            return QishuiPlayedMediaStore.shared.recent(limit: 20)
        }()
        task = Task {
            defer { if !Task.isCancelled { task = nil } }
            do {
                let page = try await MusicProviderContext.scope(.qishui) {
                    try await feed.continueQishuiFeed(state, excluding: ids, played: effectivePlayed)
                }
                try Task.checkCancellation()
                completion(.success((try PlatformCatalogStore.shared.tracks(page.songs), page.state)))
            } catch {
                guard !Task.isCancelled else { return }
                completion(.failure(error))
            }
        }
    }
}
