import Foundation

/// Persists per-track manual audio source picks (custom source pins or preferred platforms)
/// across replays so switching a song to a lossless/Hi-Res/Master source sticks automatically (#29).
@MainActor
final class TrackSourcePreferenceStore: ObservableObject {
    static let shared = TrackSourcePreferenceStore()

    struct Preference: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case customPin
            case platform
            case official
        }

        let trackKey: String
        let kind: Kind
        let pin: CustomSourcePin?
        let platformSourceIDRaw: String?
        let quality: AudioQuality?
        let savedAt: Date

        var platformSourceID: AudioSourceID? {
            platformSourceIDRaw.flatMap(AudioSourceID.init(rawValue:))
        }
    }

    @Published private(set) var entries: [String: Preference] = [:]

    private let fileURL: URL
    private let maxEntries: Int

    var count: Int { entries.count }

    init(fileURL: URL? = nil, maxEntries: Int = 500) {
        self.fileURL = fileURL ?? CodaDirectories.applicationSupport("track_source_preferences.json")
        self.maxEntries = max(20, maxEntries)
        load()
    }

    nonisolated static func key(for track: Track) -> String {
        "\(track.provider.rawValue):\(track.id)"
    }

    func preference(for track: Track) -> Preference? {
        entries[Self.key(for: track)]
    }

    func remember(track: Track, choice: PlaybackSourceChoice, servedQuality: AudioQuality?) {
        let trackKey = Self.key(for: track)
        let pref: Preference?
        switch choice {
        case .custom(let pin):
            pref = Preference(
                trackKey: trackKey,
                kind: .customPin,
                pin: pin,
                platformSourceIDRaw: nil,
                quality: servedQuality,
                savedAt: Date()
            )
        case .platform(let sourceID, let wanted):
            pref = Preference(
                trackKey: trackKey,
                kind: .platform,
                pin: nil,
                platformSourceIDRaw: sourceID.rawValue,
                quality: servedQuality ?? wanted,
                savedAt: Date()
            )
        case .official(let wanted):
            pref = Preference(
                trackKey: trackKey,
                kind: .official,
                pin: nil,
                platformSourceIDRaw: nil,
                quality: servedQuality ?? wanted,
                savedAt: Date()
            )
        case .downloaded, .cached:
            pref = nil
        }
        guard let pref else { return }
        entries[trackKey] = pref
        trimIfNeeded()
        save()
    }

    func forget(track: Track) {
        let key = Self.key(for: track)
        guard entries.removeValue(forKey: key) != nil else { return }
        save()
    }

    func clearAll() {
        entries = [:]
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func trimIfNeeded() {
        guard entries.count > maxEntries else { return }
        let sorted = entries.values.sorted { $0.savedAt < $1.savedAt }
        let overflow = entries.count - maxEntries
        for item in sorted.prefix(overflow) {
            entries.removeValue(forKey: item.trackKey)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: Preference].self, from: data) else {
            entries = [:]
            return
        }
        entries = decoded
    }

    private func save() {
        let parent = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}
