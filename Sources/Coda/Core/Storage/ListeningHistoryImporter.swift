import CryptoKit
import Foundation

/// Imports authentic cross-platform listening history (recent plays, top-played rankings, and
/// account cumulative play totals) from all signed-in platforms AND external history files
/// (Spotify JSON, CSV, or Coda snapshots).
///
/// Design guarantees:
/// - Timestamped plays are saved into `ListeningLog` as independent virtual snapshots
///   (`import-<provider>`), so they never overwrite local listening data, deduplicate safely
///   across re-imports via deterministic UUIDs, and can be filtered or cleared per platform.
/// - Platform-level aggregates (`listenSongs`, `level`, Top 100 play counts) persist in a
///   lightweight archive file and feed directly into `AggregateRoamingService`'s `UserTasteProfile`.
@MainActor
final class ListeningHistoryImporter: ObservableObject {
    static let shared = ListeningHistoryImporter()

    struct ImportedTopSong: Codable, Hashable, Identifiable, Sendable {
        var id: String { "\(track.provider.rawValue):\(track.id)" }
        let track: Track
        let playCount: Int
        let score: Int
        let periodLabel: String
    }

    struct PlatformArchive: Codable, Identifiable, Equatable, Sendable {
        let id: String
        var providerName: String
        var importedAt: Date
        var listenSongsTotal: Int?
        var level: Int?
        var recentEventCount: Int
        var topSongs: [ImportedTopSong]
    }

    struct ImportSummary: Equatable, Sendable {
        var succeededPlatforms: [String] = []
        var skippedPlatforms: [String] = []
        var failedPlatforms: [String: String] = [:]
        var totalRecentEventsImported: Int = 0
        var totalTopSongsImported: Int = 0
    }

    @Published private(set) var archives: [PlatformArchive] = []
    @Published private(set) var isImporting = false
    @Published private(set) var activePlatformLabel: String?
    @Published private(set) var lastSummary: ImportSummary?

    private let fileURL: URL

    var hasImportedData: Bool {
        !archives.isEmpty
    }

    var totalCumulativeSongs: Int {
        archives.compactMap(\.listenSongsTotal).reduce(0, +)
    }

    var allTopSongs: [ImportedTopSong] {
        var bestByKey: [String: ImportedTopSong] = [:]
        for archive in archives {
            for item in archive.topSongs {
                let key = "\(item.track.name.lowercased())|\(item.track.artistNames.lowercased())"
                if let existing = bestByKey[key] {
                    if item.playCount > existing.playCount || item.score > existing.score {
                        bestByKey[key] = item
                    }
                } else {
                    bestByKey[key] = item
                }
            }
        }
        return bestByKey.values.sorted { lhs, rhs in
            if lhs.playCount != rhs.playCount { return lhs.playCount > rhs.playCount }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.track.name < rhs.track.name
        }
    }

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? CodaDirectories.applicationSupport("imported_listening_archives.json")
        load()
    }

    // MARK: - Deterministic Event ID (Zero Duplicate Imports)

    nonisolated static func deterministicEventID(source: String, trackID: Int, playedAtSeconds: Int64) -> UUID {
        let seed = Data("coda-import-v1|\(source)|\(trackID)|\(playedAtSeconds)".utf8)
        let digest = Array(SHA256.hash(data: seed))
        var bytes: [UInt8] = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    nonisolated static func syntheticTrackID(title: String, artist: String) -> Int {
        let seed = Data("coda-file-track|\(title.lowercased())|\(artist.lowercased())".utf8)
        let digest = Array(SHA256.hash(data: seed))
        var raw: UInt32 = 0
        for i in 0..<4 {
            raw = (raw << 8) | UInt32(digest[i])
        }
        // Negative high-range synthetic IDs never collide with real positive platform song IDs.
        let positive = Int(raw & 0x3FFF_FFFF) + 100_000
        return -positive
    }

    // MARK: - Live Multi-Platform Import

    func signedInImportableProviders() -> [MusicProvider] {
        let account = AccountStore.shared
        return MusicProvider.allCases.filter { provider in
            account.isLoggedIn(on: provider) && (
                provider.supports(.recentPlays)
                || provider.supports(.playRanking)
                || provider.supports(.profileStatistics)
            )
        }
    }

    @discardableResult
    func importAllSignedInPlatforms(log: ListeningLog? = nil) async -> ImportSummary {
        let targetLog = log ?? .shared
        guard !isImporting else { return lastSummary ?? ImportSummary() }
        isImporting = true
        defer {
            isImporting = false
            activePlatformLabel = nil
        }

        let providers = signedInImportableProviders()
        var summary = ImportSummary()

        for provider in providers {
            activePlatformLabel = provider.name
            do {
                let result = try await importPlatform(provider, into: targetLog)
                if result.recentCount > 0 || result.topCount > 0 || result.listenSongs != nil {
                    summary.succeededPlatforms.append(provider.name)
                    summary.totalRecentEventsImported += result.recentCount
                    summary.totalTopSongsImported += result.topCount
                } else {
                    summary.skippedPlatforms.append(provider.name)
                }
            } catch {
                summary.failedPlatforms[provider.name] = error.localizedDescription
            }
        }

        lastSummary = summary
        return summary
    }

    @discardableResult
    func importSinglePlatform(_ provider: MusicProvider, into log: ListeningLog? = nil) async -> String {
        let targetLog = log ?? .shared
        guard !isImporting else { return "正在导入其他平台，请稍候" }
        isImporting = true
        activePlatformLabel = provider.name
        defer {
            isImporting = false
            activePlatformLabel = nil
        }
        do {
            let res = try await importPlatform(provider, into: targetLog)
            if res.recentCount == 0 && res.topCount == 0 && res.listenSongs == nil {
                return "\(provider.name)暂无可拉取的历史听歌数据"
            }
            var parts: [String] = []
            if res.recentCount > 0 { parts.append("最近播放 \(res.recentCount) 条") }
            if res.topCount > 0 { parts.append("常听榜 \(res.topCount) 首") }
            if let total = res.listenSongs, total > 0 { parts.append("累计听歌 \(total) 首") }
            return "已从\(provider.name)同步：\(parts.joined(separator: " · "))"
        } catch {
            return "\(provider.name)导入失败：\(error.localizedDescription)"
        }
    }

    private struct SinglePlatformOutcome {
        let recentCount: Int
        let topCount: Int
        let listenSongs: Int?
    }

    private func importPlatform(_ provider: MusicProvider, into log: ListeningLog) async throws -> SinglePlatformOutcome {
        let uid = AggregateMode.shared.userID(of: provider).flatMap(Int.init) ?? 0
        var recentRecords: [RecentSongPlayRecord] = []
        var topItems: [ImportedTopSong] = []
        var listenSongsTotal: Int?
        var level: Int?

        await MusicProviderContext.scope(provider) {
            if provider.supports(.recentPlays) {
                if let fetched = try? await MusicLibrary.recentSongs(limit: 300) {
                    recentRecords = fetched
                }
            }

            if provider.supports(.playRanking) {
                if let rankingCap = provider.platform as? any PlatformPlayRanking {
                    if let allTime = try? await rankingCap.playRanking(uid: uid, week: false), !allTime.isEmpty {
                        topItems = allTime.prefix(100).map {
                            ImportedTopSong(track: $0.song, playCount: $0.playCount, score: $0.score, periodLabel: "全部时间")
                        }
                    } else if let periodCap = provider.platform as? any PlatformRankingPeriods,
                              let yearly = try? await periodCap.listeningRank(period: 4), !yearly.isEmpty {
                        topItems = yearly.prefix(100).map {
                            ImportedTopSong(track: $0.song, playCount: $0.playCount, score: $0.score, periodLabel: "年度听歌榜")
                        }
                    } else if let weekly = try? await rankingCap.playRanking(uid: uid, week: true), !weekly.isEmpty {
                        topItems = weekly.prefix(100).map {
                            ImportedTopSong(track: $0.song, playCount: $0.playCount, score: $0.score, periodLabel: "近一周")
                        }
                    }
                }
            }

            if provider.supports(.profileStatistics) {
                if let statsCap = provider.platform as? any PlatformProfileStatistics,
                   let stats = try? await statsCap.profileStatistics(uid: uid) {
                    listenSongsTotal = stats.listenSongs
                    level = stats.level
                }
            }

            // Pull Qishui liked playlist as taste signals so Qishui likes feed into Listening Report & Roaming.
            if provider == .qishui, topItems.isEmpty {
                let playlists = (try? await MusicLibrary.userPlaylists(uid: uid)) ?? []
                if let likedList = playlists.first(where: \.isLikedSongsList),
                   let detail = try? await MusicLibrary.playlistDetail(id: likedList.id) {
                    topItems = detail.playlist.tracks.prefix(150).map {
                        ImportedTopSong(track: $0, playCount: 3, score: 80, periodLabel: "汽水红心喜好")
                    }
                }
            }
        }

        // Seed persistent Qishui played_media taste store from imported recent plays.
        if provider == .qishui {
            for record in recentRecords.prefix(25) {
                let dur = max(60.0, record.song.duration)
                QishuiPlayedMediaStore.shared.record(record.song, position: min(dur, 180.0))
            }
        }

        let deviceID = "\(ListeningLog.importedDevicePrefix)\(provider.rawValue)"
        var snapshotTracks: [Track] = []
        var snapshotEvents: [ListeningEvent] = []
        var seenTrackIDs = Set<Int>()

        for record in recentRecords {
            let track = record.song
            if seenTrackIDs.insert(track.id).inserted {
                snapshotTracks.append(track)
            }
            let duration = track.duration > 10 ? track.duration : 210
            let heard = max(35, min(duration, 210))
            let epoch = Int64(record.playedAt.timeIntervalSince1970.rounded())
            let eventID = Self.deterministicEventID(source: provider.rawValue, trackID: track.id, playedAtSeconds: epoch)
            snapshotEvents.append(ListeningEvent(
                id: eventID,
                trackID: track.id,
                startedAt: record.playedAt,
                seconds: heard,
                duration: duration
            ))
        }

        if !snapshotEvents.isEmpty {
            let virtualDevice = ListeningDevice(
                id: deviceID,
                name: "\(provider.name)（导入）",
                kind: .other
            )
            let snapshot = ListeningLogSnapshot(
                device: virtualDevice,
                updatedAt: Date(),
                tracks: snapshotTracks,
                events: snapshotEvents
            )
            await log.upsertExternalSnapshot(snapshot)
        }

        if !snapshotEvents.isEmpty || !topItems.isEmpty || listenSongsTotal != nil {
            let archive = PlatformArchive(
                id: provider.rawValue,
                providerName: provider.name,
                importedAt: Date(),
                listenSongsTotal: listenSongsTotal,
                level: level,
                recentEventCount: snapshotEvents.count,
                topSongs: topItems
            )
            upsertArchive(archive)
        }

        return SinglePlatformOutcome(
            recentCount: snapshotEvents.count,
            topCount: topItems.count,
            listenSongs: listenSongsTotal
        )
    }

    // MARK: - External File Import (Spotify JSON / CSV / Coda Snapshot)

    func importFile(at url: URL, into log: ListeningLog? = nil) async throws -> Int {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        return try await importExternalFileData(data, fileName: url.lastPathComponent, into: log)
    }

    /// Exportable v2 backup bundle containing all devices' snapshots and imported platform archives.
    struct BackupBundleV2: Codable, Sendable {
        static let currentFormat = 2
        var format: Int = currentFormat
        var exportedAt: Date = Date()
        var snapshots: [ListeningLogSnapshot]
        var archives: [PlatformArchive]
    }

    func importExternalFileData(_ data: Data, fileName: String, into log: ListeningLog? = nil) async throws -> Int {
        let targetLog = log ?? .shared
        // 0. Coda Listening Backup Bundle v2 (multi-device snapshots + platform archives)
        if let bundle = try? JSONDecoder().decode(BackupBundleV2.self, from: data),
           bundle.format == BackupBundleV2.currentFormat,
           (!bundle.snapshots.isEmpty || !bundle.archives.isEmpty) {
            var count = 0
            for snapshot in bundle.snapshots {
                var imported = snapshot
                if snapshot.device.id == targetLog.device.id {
                    let safeID = "\(ListeningLog.importedDevicePrefix)coda-restore-\(snapshot.device.id)"
                    imported.device = ListeningDevice(id: safeID, name: "\(snapshot.device.name)（恢复）", kind: snapshot.device.kind)
                }
                await targetLog.upsertExternalSnapshot(imported)
                count += imported.events.count
            }
            for archive in bundle.archives {
                upsertArchive(archive)
            }
            return count
        }

        // 1. Native Coda ListeningLogSnapshot JSON
        if let snapshot = try? ListeningLogSnapshot.decode(data) {
            var imported = snapshot
            let safeID = snapshot.device.id.hasPrefix(ListeningLog.importedDevicePrefix)
                ? snapshot.device.id
                : "\(ListeningLog.importedDevicePrefix)coda-\(snapshot.device.id)"
            imported.device = ListeningDevice(id: safeID, name: "\(snapshot.device.name)（导入）", kind: .other)
            await targetLog.upsertExternalSnapshot(imported)
            upsertArchive(PlatformArchive(
                id: safeID,
                providerName: "Coda 备份（\(snapshot.device.name)）",
                importedAt: Date(),
                listenSongsTotal: imported.events.count,
                level: nil,
                recentEventCount: imported.events.count,
                topSongs: []
            ))
            return imported.events.count
        }

        // 2. Spotify Streaming History JSON (Account or Extended History)
        if let parsed = Self.parseSpotifyHistoryJSON(data), !parsed.events.isEmpty {
            let virtualDevice = ListeningDevice(
                id: "\(ListeningLog.importedDevicePrefix)spotify-file",
                name: "Spotify 历史（导入）",
                kind: .other
            )
            let snapshot = ListeningLogSnapshot(
                device: virtualDevice,
                updatedAt: Date(),
                tracks: parsed.tracks,
                events: parsed.events
            )
            await targetLog.upsertExternalSnapshot(snapshot)
            upsertArchive(PlatformArchive(
                id: "spotify-file",
                providerName: "Spotify 导出文件",
                importedAt: Date(),
                listenSongsTotal: parsed.events.count,
                level: nil,
                recentEventCount: parsed.events.count,
                topSongs: Self.summarizeTopSongs(from: parsed.events, tracks: parsed.tracks, label: "Spotify 历史")
            ))
            return parsed.events.count
        }

        // 3. Generic CSV / TSV listening log
        if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .unicode),
           let parsed = Self.parseCSVHistory(text), !parsed.events.isEmpty {
            let virtualDevice = ListeningDevice(
                id: "\(ListeningLog.importedDevicePrefix)csv-file",
                name: "外部表格（导入）",
                kind: .other
            )
            let snapshot = ListeningLogSnapshot(
                device: virtualDevice,
                updatedAt: Date(),
                tracks: parsed.tracks,
                events: parsed.events
            )
            await targetLog.upsertExternalSnapshot(snapshot)
            upsertArchive(PlatformArchive(
                id: "csv-file",
                providerName: fileName,
                importedAt: Date(),
                listenSongsTotal: parsed.events.count,
                level: nil,
                recentEventCount: parsed.events.count,
                topSongs: Self.summarizeTopSongs(from: parsed.events, tracks: parsed.tracks, label: "文件导入")
            ))
            return parsed.events.count
        }

        throw NSError(
            domain: "ListeningHistoryImporter",
            code: 400,
            userInfo: [NSLocalizedDescriptionKey: "未识别的文件格式。支持 Spotify 官方听歌历史 JSON、Coda 听歌备份 JSON，或含「歌名,歌手」列的 CSV 文件。"]
        )
    }

    func removeArchive(_ archive: PlatformArchive, from log: ListeningLog? = nil) async {
        let targetLog = log ?? .shared
        archives.removeAll { $0.id == archive.id }
        save()
        let deviceID = archive.id.hasPrefix(ListeningLog.importedDevicePrefix)
            ? archive.id
            : "\(ListeningLog.importedDevicePrefix)\(archive.id)"
        await targetLog.removeExternalSnapshot(deviceID: deviceID)
    }

    func clearAllArchives(from log: ListeningLog? = nil) async {
        let targetLog = log ?? .shared
        let existing = archives
        archives = []
        save()
        for item in existing {
            let deviceID = item.id.hasPrefix(ListeningLog.importedDevicePrefix)
                ? item.id
                : "\(ListeningLog.importedDevicePrefix)\(item.id)"
            await targetLog.removeExternalSnapshot(deviceID: deviceID)
        }
    }

    // MARK: - Feed Imported Taste into Aggregate Roaming

    func tasteBoostSamples(now: Date = Date()) -> [UserTasteProfile.ListeningSample] {
        // Place archive top songs outside the 4-hour novelty cooldown (e.g. 7 days ago) so they
        // strongly boost positive artist affinity in `UserTasteProfile` without triggering recency penalty.
        let historicalDate = now.addingTimeInterval(-7 * 86_400)
        var samples: [UserTasteProfile.ListeningSample] = []
        for item in allTopSongs.prefix(120) {
            let duration = item.track.duration > 10 ? item.track.duration : 210
            let repeats = min(4, max(1, item.playCount / 15 + 1))
            for _ in 0..<repeats {
                samples.append(UserTasteProfile.ListeningSample(
                    track: item.track,
                    listenedSeconds: duration,
                    duration: duration,
                    playedAt: historicalDate
                ))
            }
        }
        return samples
    }

    // MARK: - Parsers (Pure & Unit-Testable)

    struct ParsedExternalHistory: Sendable {
        let tracks: [Track]
        let events: [ListeningEvent]
    }

    nonisolated static func parseSpotifyHistoryJSON(_ data: Data) -> ParsedExternalHistory? {
        guard let rawArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !rawArray.isEmpty else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        let simpleDate = DateFormatter()
        simpleDate.locale = Locale(identifier: "en_US_POSIX")
        simpleDate.timeZone = TimeZone(secondsFromGMT: 0)
        simpleDate.dateFormat = "yyyy-MM-dd HH:mm"

        var tracksByID: [Int: Track] = [:]
        var events: [ListeningEvent] = []

        for entry in rawArray {
            let title = (entry["trackName"] as? String)
                ?? (entry["master_metadata_track_name"] as? String)
                ?? ""
            let artist = (entry["artistName"] as? String)
                ?? (entry["master_metadata_album_artist_name"] as? String)
                ?? ""
            let album = (entry["master_metadata_album_album_name"] as? String) ?? "Spotify 导入"
            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanTitle.isEmpty else { continue }

            let msPlayed = (entry["msPlayed"] as? Int)
                ?? (entry["ms_played"] as? Int)
                ?? 0
            let seconds = TimeInterval(msPlayed) / 1000.0
            guard seconds >= ListeningLog.minimumSeconds else { continue }

            let date: Date
            if let ts = entry["ts"] as? String, let parsed = iso.date(from: ts) {
                date = parsed
            } else if let endTime = entry["endTime"] as? String, let parsed = simpleDate.date(from: endTime) {
                date = parsed
            } else {
                date = Date()
            }

            let tid = syntheticTrackID(title: cleanTitle, artist: artist)
            if tracksByID[tid] == nil {
                tracksByID[tid] = Track.localAudioFile(
                    id: tid,
                    name: cleanTitle,
                    artist: artist,
                    album: album,
                    durationMS: max(Int(seconds * 1000), 180_000),
                    artworkFileURL: nil
                )
            }
            let eventID = deterministicEventID(source: "spotify-file", trackID: tid, playedAtSeconds: Int64(date.timeIntervalSince1970))
            events.append(ListeningEvent(
                id: eventID,
                trackID: tid,
                startedAt: date,
                seconds: seconds,
                duration: max(seconds, 180)
            ))
        }

        return ParsedExternalHistory(tracks: Array(tracksByID.values), events: events)
    }

    nonisolated static func parseCSVHistory(_ text: String) -> ParsedExternalHistory? {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }
        let delimiter: Character = lines[0].contains("\t") ? "\t" : ","
        let header = splitCSVLine(lines[0], delimiter: delimiter).map { $0.lowercased() }

        let titleIdx = header.firstIndex { $0.contains("title") || $0.contains("track") || $0.contains("song") || $0.contains("歌名") || $0.contains("歌曲") } ?? 0
        let artistIdx = header.firstIndex { $0.contains("artist") || $0.contains("singer") || $0.contains("歌手") || $0.contains("艺人") } ?? 1
        let albumIdx = header.firstIndex { $0.contains("album") || $0.contains("专辑") }
        let dateIdx = header.firstIndex { $0.contains("date") || $0.contains("time") || $0.contains("played") || $0.contains("时间") }
        let secIdx = header.firstIndex { $0.contains("sec") || $0.contains("duration") || $0.contains("时长") }

        let iso = ISO8601DateFormatter()
        let fallbackFmt = DateFormatter()
        fallbackFmt.locale = Locale(identifier: "en_US_POSIX")
        fallbackFmt.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var tracksByID: [Int: Track] = [:]
        var events: [ListeningEvent] = []
        let baseDate = Date()

        for (offset, line) in lines.dropFirst().enumerated() {
            let cols = splitCSVLine(line, delimiter: delimiter)
            guard cols.indices.contains(titleIdx) else { continue }
            let title = cols[titleIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let artist = cols.indices.contains(artistIdx) ? cols[artistIdx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let album = albumIdx.flatMap { cols.indices.contains($0) ? cols[$0] : nil } ?? "外部导入"
            let seconds: TimeInterval = {
                if let secIdx, cols.indices.contains(secIdx), let parsed = Double(cols[secIdx]), parsed >= 5 {
                    return parsed
                }
                return 210
            }()
            let date: Date = {
                if let dateIdx, cols.indices.contains(dateIdx) {
                    let raw = cols[dateIdx]
                    if let d = iso.date(from: raw) ?? fallbackFmt.date(from: raw) { return d }
                    if let ts = Double(raw), ts > 1_000_000_000 {
                        return Date(timeIntervalSince1970: ts > 1_000_000_000_000 ? ts / 1000 : ts)
                    }
                }
                return baseDate.addingTimeInterval(TimeInterval(-offset * 240))
            }()

            let tid = syntheticTrackID(title: title, artist: artist)
            if tracksByID[tid] == nil {
                tracksByID[tid] = Track.localAudioFile(
                    id: tid,
                    name: title,
                    artist: artist,
                    album: album,
                    durationMS: Int(max(seconds, 180) * 1000),
                    artworkFileURL: nil
                )
            }
            let eventID = deterministicEventID(source: "csv-file", trackID: tid, playedAtSeconds: Int64(date.timeIntervalSince1970))
            events.append(ListeningEvent(
                id: eventID,
                trackID: tid,
                startedAt: date,
                seconds: seconds,
                duration: max(seconds, 180)
            ))
        }
        return ParsedExternalHistory(tracks: Array(tracksByID.values), events: events)
    }

    private nonisolated static func splitCSVLine(_ line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == delimiter && !inQuotes {
                result.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        return result
    }

    private nonisolated static func summarizeTopSongs(from events: [ListeningEvent], tracks: [Track], label: String) -> [ImportedTopSong] {
        let trackMap = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        var counts: [Int: Int] = [:]
        for event in events where event.countsAsPlay {
            counts[event.trackID, default: 0] += 1
        }
        return counts.sorted { $0.value > $1.value }.prefix(50).compactMap { tid, count in
            guard let track = trackMap[tid] else { return nil }
            return ImportedTopSong(track: track, playCount: count, score: min(100, count * 5), periodLabel: label)
        }
    }

    // MARK: - Persistence

    private func upsertArchive(_ archive: PlatformArchive) {
        if let idx = archives.firstIndex(where: { $0.id == archive.id }) {
            archives[idx] = archive
        } else {
            archives.append(archive)
        }
        archives.sort { $0.importedAt > $1.importedAt }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([PlatformArchive].self, from: data) else {
            archives = []
            return
        }
        archives = decoded.sorted { $0.importedAt > $1.importedAt }
    }

    private func save() {
        let parent = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(archives) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}

/// Encodes multi-device listening logs + imported platform archives into a portable v2 JSON bundle.
@MainActor
enum ListeningReportBackupCodec {
    static func encode(log: ListeningLog, archives: [ListeningHistoryImporter.PlatformArchive]) throws -> Data {
        var snapshotsByDevice: [String: ListeningLogSnapshot] = [:]
        for event in log.events {
            let devID = log.eventDevices[event.id] ?? log.device.id
            let device = log.devices.first(where: { $0.id == devID }) ?? log.device
            var snap = snapshotsByDevice[devID] ?? ListeningLogSnapshot(
                device: device,
                updatedAt: Date(),
                tracks: [],
                events: []
            )
            snap.events.append(event)
            if let track = log.tracks[event.trackID], !snap.tracks.contains(where: { $0.id == track.id }) {
                snap.tracks.append(track)
            }
            snapshotsByDevice[devID] = snap
        }
        let bundle = ListeningHistoryImporter.BackupBundleV2(
            snapshots: Array(snapshotsByDevice.values),
            archives: archives
        )
        return try JSONEncoder().encode(bundle)
    }
}
