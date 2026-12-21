import Foundation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Exports cached audio files (歌曲缓存) and cached AI stem audio files (伴奏与分轨缓存)
/// with clean human-readable filenames via Finder folder picker on macOS or Share Sheet + Files on iOS (#31).
@MainActor
enum CacheExportService {
    struct ExportOutcome: Sendable {
        let exportedCount: Int
        let folderURL: URL
        let fileURLs: [URL]
    }

    enum ExportError: LocalizedError {
        case empty
        case cancelled

        var errorDescription: String? {
            switch self {
            case .empty: return "没有可导出的缓存音频文件"
            case .cancelled: return "已取消导出"
            }
        }
    }

    nonisolated static func sanitizedFilename(_ raw: String, fallback: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t")
        let parts = raw.components(separatedBy: forbidden)
        let joined = parts.joined(separator: " ")
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let clipped = String(joined.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
        return clipped.isEmpty ? fallback : clipped
    }

    nonisolated static func uniqueDestinationURL(in directory: URL, baseName: String, ext: String) -> URL {
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        let finalExt = cleanExt.isEmpty ? "m4a" : cleanExt
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension(finalExt)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) (\(counter))").appendingPathExtension(finalExt)
            counter += 1
        }
        return candidate
    }

    nonisolated static func stemRoleDisplayName(for filename: String) -> String {
        let lower = (filename as NSString).deletingPathExtension.lowercased()
        if lower.contains("vocal") { return "人声" }
        if lower.contains("accompaniment") || lower.contains("inst") || lower.contains("no_vocals") { return "伴奏" }
        if lower.contains("drum") { return "鼓组" }
        if lower.contains("bass") { return "贝斯" }
        if lower.contains("other") { return "其他乐器" }
        return sanitizedFilename(lower, fallback: "分轨")
    }

    static func exportAudioCacheInteractive() async {
        do {
            let entries = try await AudioCache.shared.allCompletedEntries()
            guard !entries.isEmpty else {
                ToastCenter.shared.show("当前没有可导出的歌曲缓存")
                return
            }
            guard let targetDir = await chooseExportDirectory(folderName: exportFolderName(prefix: "Coda 歌曲缓存")) else {
                return
            }
            let trackNameLookup = buildTrackNameLookup()
            let outcome = try copyAudioCacheEntries(entries, trackNames: trackNameLookup, to: targetDir)
            presentExportCompletion(outcome, kindLabel: "歌曲缓存")
        } catch {
            ToastCenter.shared.show("导出失败：\(error.localizedDescription)")
        }
    }

    static func exportStemCacheInteractive() async {
        do {
            let root = StemModelManager.shared.stemCacheDirectory
            let items = collectStemCacheFiles(in: root)
            guard !items.isEmpty else {
                ToastCenter.shared.show("当前没有可导出的分轨伴奏缓存")
                return
            }
            guard let targetDir = await chooseExportDirectory(folderName: exportFolderName(prefix: "Coda AI分轨缓存")) else {
                return
            }
            let outcome = try copyStemCacheFiles(items, to: targetDir)
            presentExportCompletion(outcome, kindLabel: "伴奏与分轨音频")
        } catch {
            ToastCenter.shared.show("导出失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Core File Copy Helpers (Testable)

    struct StemExportItem: Sendable {
        let sourceURL: URL
        let suggestedBaseName: String
        let ext: String
    }

    nonisolated static func collectStemCacheFiles(in rootDirectory: URL) -> [StemExportItem] {
        let fm = FileManager.default
        guard let subdirs = try? fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        let audioExts: Set<String> = ["m4a", "wav", "mp3", "flac", "aac", "caf", "aiff", "ogg"]
        var items: [StemExportItem] = []

        for subdir in subdirs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let isDir = (try? subdir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { continue }
            var title = subdir.lastPathComponent
            var artist = ""
            let metaURL = subdir.appendingPathComponent("meta.json")
            if let data = try? Data(contentsOf: metaURL),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let t = json["title"] as? String, !t.isEmpty { title = t }
                if let a = json["artist"] as? String, !a.isEmpty { artist = a }
            }
            guard let files = try? fm.contentsOfDirectory(
                at: subdir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let ext = file.pathExtension.lowercased()
                guard audioExts.contains(ext) else { continue }
                let role = stemRoleDisplayName(for: file.lastPathComponent)
                let label = artist.isEmpty ? "\(title) - \(role)" : "\(title) - \(artist) - \(role)"
                items.append(StemExportItem(
                    sourceURL: file,
                    suggestedBaseName: sanitizedFilename(label, fallback: "stem-\(role)"),
                    ext: ext
                ))
            }
        }
        return items
    }

    nonisolated static func copyAudioCacheEntries(
        _ entries: [AudioCacheEntry],
        trackNames: [Int: (title: String, artist: String)],
        to directory: URL
    ) throws -> ExportOutcome {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var exported: [URL] = []
        for entry in entries {
            guard fm.fileExists(atPath: entry.fileURL.path) else { continue }
            let qualityLabel = (entry.metadata.servedQuality ?? entry.metadata.requestedQuality)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawName: String
            if let info = trackNames[entry.metadata.trackID] {
                let artistPart = info.artist.isEmpty ? "" : " - \(info.artist)"
                rawName = qualityLabel.isEmpty
                    ? "\(info.title)\(artistPart)"
                    : "\(info.title)\(artistPart) [\(qualityLabel)]"
            } else {
                rawName = qualityLabel.isEmpty
                    ? "Track-\(entry.metadata.trackID)"
                    : "Track-\(entry.metadata.trackID) [\(qualityLabel)]"
            }
            let base = sanitizedFilename(rawName, fallback: "Track-\(entry.metadata.trackID)")
            let ext = entry.fileURL.pathExtension.isEmpty ? "m4a" : entry.fileURL.pathExtension
            let dest = uniqueDestinationURL(in: directory, baseName: base, ext: ext)
            try fm.copyItem(at: entry.fileURL, to: dest)
            exported.append(dest)
        }
        guard !exported.isEmpty else { throw ExportError.empty }
        return ExportOutcome(exportedCount: exported.count, folderURL: directory, fileURLs: exported)
    }

    nonisolated static func copyStemCacheFiles(
        _ items: [StemExportItem],
        to directory: URL
    ) throws -> ExportOutcome {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var exported: [URL] = []
        for item in items {
            guard fm.fileExists(atPath: item.sourceURL.path) else { continue }
            let dest = uniqueDestinationURL(in: directory, baseName: item.suggestedBaseName, ext: item.ext)
            try fm.copyItem(at: item.sourceURL, to: dest)
            exported.append(dest)
        }
        guard !exported.isEmpty else { throw ExportError.empty }
        return ExportOutcome(exportedCount: exported.count, folderURL: directory, fileURLs: exported)
    }

    // MARK: - Helpers

    private static func buildTrackNameLookup() -> [Int: (title: String, artist: String)] {
        var map: [Int: (String, String)] = [:]
        for track in PlayerService.shared.queue {
            map[track.id] = (track.name, track.artistNames)
        }
        if let current = PlayerService.shared.currentTrack {
            map[current.id] = (current.name, current.artistNames)
        }
        for (trackID, track) in ListeningLog.shared.tracks {
            if map[trackID] == nil {
                map[trackID] = (track.name, track.artistNames)
            }
        }
        return map
    }

    private static func exportFolderName(prefix: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "\(prefix) \(formatter.string(from: Date()))"
    }

    private static func chooseExportDirectory(folderName: String) async -> URL? {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "导出到此处"
        panel.message = "选择要导出缓存音频的目标文件夹（将自动新建子目录「\(folderName)」）"
        guard panel.runModal() == .OK, let picked = panel.url else { return nil }
        return picked.appendingPathComponent(folderName, isDirectory: true)
        #else
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs
            .appendingPathComponent("Coda 导出", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
        #endif
    }

    private static func presentExportCompletion(_ outcome: ExportOutcome, kindLabel: String) {
        #if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([outcome.folderURL])
        ToastCenter.shared.show("已导出 \(outcome.exportedCount) 个\(kindLabel)文件")
        #elseif os(iOS)
        ToastCenter.shared.show("已导出 \(outcome.exportedCount) 个文件到「文件 → Coda → Coda 导出」")
        let itemsToShare: [Any] = outcome.fileURLs.count <= 20 ? outcome.fileURLs : [outcome.folderURL]
        let activity = UIActivityViewController(activityItems: itemsToShare, applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            return
        }
        var presenter = root
        while let next = presenter.presentedViewController { presenter = next }
        if let popover = activity.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        presenter.present(activity, animated: true)
        #endif
    }
}
