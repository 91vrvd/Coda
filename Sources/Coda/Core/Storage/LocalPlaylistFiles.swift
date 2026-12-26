import AVFoundation
import CryptoKit
import Foundation

/// Playlist text is untrusted. It is never resolved to a URL and never opened.
/// All matches come from the device's already indexed, authorized local library.
struct LocalPlaylistFiles {
    enum Failure: LocalizedError, Equatable {
        case invalidFile, tooLarge, notText, streaming, noMatches, invalidCue, missingAudio, notLocal, noSpace, alreadyImported

        var errorDescription: String? {
            switch self {
            case .invalidFile: String(localized: "请选择本机上的歌单或 CUE 文件。")
            case .tooLarge: String(localized: "文件过大。请使用不超过 2 MB、2 万条记录的文件。")
            case .notText: String(localized: "无法识别文本，请另存为 UTF-8 再试。")
            case .streaming: String(localized: "这是 HLS 流媒体清单，只支持本地音乐歌单。")
            case .noMatches: String(localized: "没有能唯一匹配的本地歌曲。请先导入音频，重名文件需指定相对目录。")
            case .invalidCue: String(localized: "CUE 的音轨类型、序号、时间或分轨边界不受支持。")
            case .missingAudio: String(localized: "请先把 CUE 引用的音频导入本地音乐库，确保文件名或相对目录唯一。")
            case .notLocal: String(localized: "音频不在已授权的本机目录内，或文件已变更。请重新扫描。")
            case .noSpace: String(localized: "可用空间不足，无法安全生成分轨副本。")
            case .alreadyImported: String(localized: "这些分轨已经导入，原文件和已有分轨均已保留。")
            }
        }
    }

    static let byteLimit = 2 * 1024 * 1024
    static let entryLimit = 20_000

    static func readSelection(_ url: URL, extensions: Set<String>) throws -> Data {
        guard url.isFileURL, extensions.contains(url.pathExtension.lowercased()) else { throw Failure.invalidFile }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .volumeIsLocalKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true,
              attributes.volumeIsLocal == true else { throw Failure.invalidFile }
        guard (attributes.fileSize ?? 0) <= byteLimit else { throw Failure.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: byteLimit + 1), !data.isEmpty else { throw Failure.notText }
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        return data
    }

    static func lines(in data: Data) throws -> [String] {
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        let decoded: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            decoded = String(data: data, encoding: .utf16)
        } else {
            let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .init(rawValue: gb))
        }
        guard var text = decoded, !text.contains("\0") else { throw Failure.notText }
        if text.first == "\u{feff}" { text.removeFirst() }
        let lines = text.split(maxSplits: entryLimit * 3, whereSeparator: \.isNewline)
        guard lines.count <= entryLimit * 3 else { throw Failure.tooLarge }
        return lines.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private let byName: [String: [LocalAudioItem]]
    private let byID: [Int: LocalAudioItem]

    init(items: [LocalAudioItem]) {
        byName = Dictionary(grouping: items) { $0.fileName.lowercased() }
        byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Path suffixes can disambiguate two library entries but cannot authorize a file.
    func match(_ reference: String) -> LocalAudioItem? {
        guard !reference.isEmpty, reference.utf8.count <= 4096,
              !reference.hasPrefix("~"), !reference.hasPrefix("#"),
              !reference.contains(":"), !reference.contains("%"),
              !reference.contains("?"), reference.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let path = reference.replacingOccurrences(of: "\\", with: "/")
        var parts = path.components(separatedBy: "/")
        if parts.first == "." { parts.removeFirst() }
        guard !parts.isEmpty, parts.count <= 64, !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") }),
              let file = parts.last, let group = byName[file.lowercased()] else { return nil }
        if parts.count == 1 { return group.count == 1 ? group[0] : nil }
        let suffix = parts.map { $0.lowercased() }
        let hits = group.lazy.filter { item in
            item.fileURL.pathComponents.suffix(parts.count).map { $0.lowercased() } == suffix
        }.prefix(2)
        return hits.count == 1 ? hits.first : nil
    }

    struct Imported {
        let items: [LocalAudioItem]
        let skipped: Int
    }

    func parse(_ data: Data) throws -> Imported {
        var result: [LocalAudioItem] = []
        var seen = Set<Int>()
        var count = 0
        for line in try Self.lines(in: data) where !line.isEmpty {
            if line.hasPrefix("#") {
                if line.prefix(7).uppercased() == "#EXT-X-" { throw Failure.streaming }
                continue
            }
            count += 1
            guard count <= Self.entryLimit else { throw Failure.tooLarge }
            if let item = match(line), seen.insert(item.id).inserted { result.append(item) }
        }
        guard !result.isEmpty else { throw Failure.noMatches }
        return Imported(items: result, skipped: count - result.count)
    }

    struct Exported {
        let data: Data
        let count: Int
        let skipped: Int
    }

    /// Never export an absolute path, service URL, account, or remote track.
    func export(trackIDs: [Int]) throws -> Exported {
        var lines = ["#EXTM3U"]
        var count = 0
        var seen = Set<Int>()
        for id in trackIDs {
            guard let item = byID[id], seen.insert(id).inserted else { continue }
            let name = item.fileName
            let reference = (byName[name.lowercased()]?.count == 1)
                ? name : item.fileURL.deletingLastPathComponent().lastPathComponent + "/" + name
            guard reference == reference.trimmingCharacters(in: .whitespacesAndNewlines),
                  match(reference)?.id == id else { continue }
            let label = (item.artist + " - " + item.title).components(separatedBy: .controlCharacters).joined(separator: " ")
            lines.append("#EXTINF:\(max(0, item.durationMS / 1000)),\(label.prefix(300))")
            lines.append(reference)
            count += 1
            guard count <= Self.entryLimit else { throw Failure.tooLarge }
        }
        guard count > 0 else { throw Failure.noMatches }
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        guard data.count <= Self.byteLimit else { throw Failure.tooLarge }
        return Exported(data: data, count: count, skipped: trackIDs.count - count)
    }
}

extension LocalPlaylistFiles {
    /// Resolve aliases before checking the folder boundary, including the separator.
    static func isAuthorized(_ item: LocalAudioItem, roots: [URL]) -> Bool {
        let url = item.fileURL
        guard LocalAudioFileMatcher.isSupportedAudioFile(url), url.lastPathComponent == item.fileName,
              roots.contains(where: { url.resolvingSymlinksInPath().path.hasPrefix($0.path + "/") }),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .volumeIsLocalKey,
                                                              .fileSizeKey, .contentModificationDateKey]),
              values.isRegularFile == true, values.isSymbolicLink != true, values.volumeIsLocal == true,
              let size = values.fileSize, Int64(size) == item.fileSize, let modified = values.contentModificationDate,
              abs(modified.timeIntervalSince(item.modifiedAt)) < 1 else { return false }
        return true
    }

    struct CueTrack: Equatable, Sendable {
        let number: Int
        let title: String
        let performer: String?
        let startSeconds: TimeInterval
        let endSeconds: TimeInterval?
    }

    struct CueSheet: Equatable, Sendable {
        let albumTitle: String?
        let albumPerformer: String?
        let fileReference: String
        let tracks: [CueTrack]
    }

    /// Parses a single-file CUE sheet strictly. Rejects multi-file CUE sheets,
    /// non-AUDIO tracks, out-of-range timestamps, missing INDEX 01, or non-increasing times.
    static func parseCue(_ data: Data) throws -> CueSheet {
        let rawLines = try lines(in: data)
        var albumTitle: String?
        var albumPerformer: String?
        var fileReference: String?
        var currentNumber: Int?
        var currentTitle: String?
        var currentPerformer: String?
        var currentStart: TimeInterval?
        var parsed: [(number: Int, title: String, performer: String?, start: TimeInterval)] = []

        func finalizeTrack() throws {
            guard let number = currentNumber else { return }
            guard let start = currentStart else { throw Failure.invalidCue }
            let trimmedTitle = (currentTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            parsed.append((
                number: number,
                title: trimmedTitle.isEmpty ? "Track \(number)" : trimmedTitle,
                performer: currentPerformer?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? albumPerformer,
                start: start
            ))
            currentNumber = nil
            currentTitle = nil
            currentPerformer = nil
            currentStart = nil
        }

        for line in rawLines where !line.isEmpty {
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let first = parts.first else { continue }
            let command = first.uppercased()
            let rest = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""

            switch command {
            case "FILE":
                guard fileReference == nil, let ref = parseCueValue(rest), !ref.isEmpty else {
                    throw Failure.invalidCue
                }
                fileReference = ref
            case "TITLE":
                guard let value = parseCueValue(rest) else { throw Failure.invalidCue }
                if currentNumber == nil {
                    albumTitle = value
                } else {
                    currentTitle = value
                }
            case "PERFORMER":
                guard let value = parseCueValue(rest) else { throw Failure.invalidCue }
                if currentNumber == nil {
                    albumPerformer = value
                } else {
                    currentPerformer = value
                }
            case "TRACK":
                try finalizeTrack()
                let fields = rest.split(whereSeparator: \.isWhitespace)
                guard fields.count == 2,
                      fields[1].uppercased() == "AUDIO",
                      let number = Int(fields[0]), (1...99).contains(number) else {
                    throw Failure.invalidCue
                }
                currentNumber = number
            case "INDEX":
                guard currentNumber != nil else { continue }
                let fields = rest.split(whereSeparator: \.isWhitespace)
                guard fields.count >= 2 else { throw Failure.invalidCue }
                guard fields[0] == "01" else { continue }
                guard currentStart == nil, let seconds = parseCueTimestamp(String(fields[1])) else {
                    throw Failure.invalidCue
                }
                currentStart = seconds
            default:
                continue
            }
        }
        try finalizeTrack()

        guard let fileReference, !parsed.isEmpty else { throw Failure.invalidCue }
        for index in 1..<parsed.count where parsed[index].start <= parsed[index - 1].start {
            throw Failure.invalidCue
        }
        let tracks = parsed.enumerated().map { index, entry in
            CueTrack(
                number: entry.number,
                title: entry.title,
                performer: entry.performer,
                startSeconds: entry.start,
                endSeconds: index + 1 < parsed.count ? parsed[index + 1].start : nil
            )
        }
        return CueSheet(
            albumTitle: albumTitle?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            albumPerformer: albumPerformer?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            fileReference: fileReference,
            tracks: tracks
        )
    }

    /// Splits a pre-authorized local audio file according to a validated CueSheet.
    /// Writes into a deterministic subdirectory under `destinationRoot/CUE/<hash>`
    /// via a same-volume staging folder, using bounded-memory chunked reads/writes.
    static func splitCue(
        _ sheet: CueSheet,
        audio: LocalAudioItem,
        destinationRoot: URL,
        minimumFreeBytes: Int64? = nil
    ) throws -> [URL] {
        guard !sheet.tracks.isEmpty, audio.fileURL.isFileURL else { throw Failure.invalidCue }
        let fm = FileManager.default
        guard fm.fileExists(atPath: audio.fileURL.path) else { throw Failure.notLocal }

        let seed = "\(audio.filePath)|\(audio.fileSize)|\(sheet.tracks.count)|\(sheet.tracks.first?.startSeconds ?? 0)|\(sheet.tracks.last?.startSeconds ?? 0)"
        let shortHash = SHA256.hash(data: Data(seed.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        let cueParent = destinationRoot.appendingPathComponent("CUE", isDirectory: true)
        let targetDir = cueParent.appendingPathComponent(shortHash, isDirectory: true)

        if fm.fileExists(atPath: targetDir.path) {
            let existing = (try? fm.contentsOfDirectory(at: targetDir, includingPropertiesForKeys: nil)) ?? []
            if existing.contains(where: { LocalAudioFileMatcher.isSupportedAudioFile($0) }) {
                throw Failure.alreadyImported
            }
        }

        // Verify disk space before reading or writing audio frames.
        let requiredBytes = max(audio.fileSize * 2, minimumFreeBytes ?? 16_777_216)
        if let available = availableVolumeBytes(near: destinationRoot), available < requiredBytes {
            throw Failure.noSpace
        }

        let reader: AVAudioFile
        do {
            reader = try AVAudioFile(forReading: audio.fileURL)
        } catch {
            throw Failure.notLocal
        }
        let readFormat = reader.processingFormat
        let sampleRate = readFormat.sampleRate
        let totalFrames = reader.length
        guard sampleRate.isFinite, sampleRate > 0, totalFrames > 0 else { throw Failure.invalidCue }

        var ranges: [(track: CueTrack, start: AVAudioFramePosition, end: AVAudioFramePosition)] = []
        ranges.reserveCapacity(sheet.tracks.count)
        for track in sheet.tracks {
            let start = AVAudioFramePosition((track.startSeconds * sampleRate).rounded())
            let end = track.endSeconds.map { AVAudioFramePosition(($0 * sampleRate).rounded()) } ?? totalFrames
            guard start >= 0, start < totalFrames, end > start, end <= totalFrames else {
                throw Failure.invalidCue
            }
            ranges.append((track: track, start: start, end: end))
        }

        try fm.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        let stagingDir = destinationRoot.appendingPathComponent(".cue-staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let chunkSize: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: readFormat, frameCapacity: chunkSize) else {
            throw Failure.invalidCue
        }
        let unsafeChars = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
        var outputNames: [String] = []
        outputNames.reserveCapacity(ranges.count)

        for entry in ranges {
            let safeTitle = entry.track.title
                .components(separatedBy: unsafeChars)
                .joined(separator: "-")
                .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            let baseName = String(format: "%02d - %@", entry.track.number, safeTitle.isEmpty ? "Track \(entry.track.number)" : String(safeTitle.prefix(80)))

            let (writer, fileName) = try makeCueWriter(
                baseName: baseName,
                directory: stagingDir,
                format: readFormat
            )
            reader.framePosition = entry.start
            var remaining = entry.end - entry.start
            while remaining > 0 {
                let toRead = AVAudioFrameCount(min(Int64(chunkSize), remaining))
                buffer.frameLength = 0
                try reader.read(into: buffer, frameCount: toRead)
                guard buffer.frameLength > 0 else { break }
                try writer.write(from: buffer)
                remaining -= Int64(buffer.frameLength)
            }
            outputNames.append(fileName)
        }

        try fm.createDirectory(at: cueParent, withIntermediateDirectories: true)
        if fm.fileExists(atPath: targetDir.path) {
            try? fm.removeItem(at: targetDir)
        }
        try fm.moveItem(at: stagingDir, to: targetDir)
        return outputNames.map { targetDir.appendingPathComponent($0) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func makeCueWriter(
        baseName: String,
        directory: URL,
        format: AVAudioFormat
    ) throws -> (AVAudioFile, String) {
        let alacName = baseName + ".m4a"
        let alacURL = directory.appendingPathComponent(alacName)
        let alacSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatAppleLossless,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitDepthHintKey: 16
        ]
        if let file = try? AVAudioFile(
            forWriting: alacURL,
            settings: alacSettings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        ) {
            return (file, alacName)
        }
        try? FileManager.default.removeItem(at: alacURL)

        let wavName = baseName + ".wav"
        let wavURL = directory.appendingPathComponent(wavName)
        let wavSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: !format.isInterleaved
        ]
        let file = try AVAudioFile(
            forWriting: wavURL,
            settings: wavSettings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )
        return (file, wavName)
    }

    private static func parseCueValue(_ raw: String) -> String? {
        if raw.hasPrefix("\"") {
            guard let closing = raw.dropFirst().firstIndex(of: "\"") else { return nil }
            return String(raw[raw.index(after: raw.startIndex)..<closing])
        }
        return raw.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    private static func parseCueTimestamp(_ text: String) -> TimeInterval? {
        let fields = text.split(separator: ":")
        guard fields.count == 3,
              let minutes = Int(fields[0]), minutes >= 0,
              let seconds = Int(fields[1]), (0..<60).contains(seconds),
              let frames = Int(fields[2]), (0..<75).contains(frames) else {
            return nil
        }
        return Double(minutes * 60 + seconds) + Double(frames) / 75.0
    }

    private static func availableVolumeBytes(near url: URL) -> Int64? {
        var probe = url
        let fm = FileManager.default
        while !fm.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { break }
            probe = parent
        }
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
