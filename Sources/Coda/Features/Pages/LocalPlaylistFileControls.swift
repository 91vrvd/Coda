import SwiftUI
import UniformTypeIdentifiers

private struct DevicePlaylistDocument: FileDocument {
    static var contentType: UTType { UTType(filenameExtension: "m3u") ?? .data }
    static var readableContentTypes: [UTType] { [contentType] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LocalPlaylistFiles.Failure.invalidFile }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct LocalPlaylistImportButton: View {
    @AppStorage(HostFeature.playlistFiles.key) private var enabled = false
    @ObservedObject private var settings = SettingsManager.shared
    @State private var picking = false
    @State private var busy = false

    var body: some View {
        if enabled && settings.enhancedFeaturesEnabled && settings.localAudioLibraryEnabled && settings.localPlaylistsEnabled {
            Button {
                picking = true
            } label: {
                Label(busy ? "正在匹配本地歌曲…" : "导入 M3U / M3U8 歌单", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .disabled(busy)
            .fileImporter(isPresented: $picking, allowedContentTypes: DevicePlaylistDocument.readableContentTypes) { selection in
                do {
                    let url = try selection.get()
                    busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            let items = await LocalAudioLibraryStore.shared.fileExchangeItems()
                            let imported = try await Task.detached(priority: .userInitiated) {
                                let data = try LocalPlaylistFiles.readSelection(url, extensions: ["m3u", "m3u8"])
                                return try LocalPlaylistFiles(items: items).parse(data)
                            }.value
                            guard enabled, settings.localPlaylistsEnabled, settings.localAudioLibraryEnabled,
                                  settings.enhancedFeaturesEnabled else { return }
                            LocalPlaylistStore.shared.createPlaylist(name: url.deletingPathExtension().lastPathComponent,
                                                                    initialTracks: imported.items.map(\.track))
                            ToastCenter.shared.show("已导入 \(imported.items.count) 首，跳过重复或未匹配项 \(imported.skipped) 条")
                        } catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                } catch {
                    if (error as NSError).code != NSUserCancelledError { ToastCenter.shared.show(error.localizedDescription) }
                }
            }
        }
    }
}

struct LocalPlaylistExportMenu: View {
    let playlist: LocalPlaylist
    @AppStorage(HostFeature.playlistFiles.key) private var enabled = false
    @ObservedObject private var settings = SettingsManager.shared
    @State private var busy = false
    @State private var document: DevicePlaylistDocument?
    @State private var filename = ""
    @State private var summary = ""

    var body: some View {
        if enabled && settings.enhancedFeaturesEnabled && settings.localAudioLibraryEnabled && settings.localPlaylistsEnabled {
            Menu {
                Button("M3U8 · UTF-8") { prepare("m3u8") }
                Button("M3U · UTF-8") { prepare("m3u") }
            } label: {
                Label(busy ? "正在整理歌单…" : "导出歌单中的本地音乐", systemImage: "square.and.arrow.up")
            }
            .disabled(busy || playlist.tracks.isEmpty)
            .fileExporter(isPresented: Binding(get: { document != nil }, set: { if !$0 { document = nil } }),
                          document: document, contentType: DevicePlaylistDocument.contentType,
                          defaultFilename: filename) { result in
                switch result {
                case .success: ToastCenter.shared.show(summary)
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError { ToastCenter.shared.show(error.localizedDescription) }
                }
            }
        }
    }

    private func prepare(_ suffix: String) {
        busy = true
        let ids = playlist.tracks.map(\.id)
        Task { @MainActor in
            defer { busy = false }
            do {
                let items = await LocalAudioLibraryStore.shared.fileExchangeItems()
                let exported = try await Task.detached(priority: .userInitiated) {
                    try LocalPlaylistFiles(items: items).export(trackIDs: ids)
                }.value
                guard enabled, settings.enhancedFeaturesEnabled, settings.localPlaylistsEnabled, settings.localAudioLibraryEnabled else { return }
                let unsafe = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
                let name = playlist.name.components(separatedBy: unsafe).joined(separator: "-")
                    .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                filename = (name.isEmpty ? "本地歌单" : name) + "." + suffix
                summary = "已导出 \(exported.count) 首本地歌曲，跳过 \(exported.skipped) 条"
                document = DevicePlaylistDocument(data: exported.data)
            } catch { ToastCenter.shared.show(error.localizedDescription) }
        }
    }
}

struct LocalCueImportButton: View {
    @AppStorage(HostFeature.cueImport.key) private var enabled = false
    @ObservedObject private var settings = SettingsManager.shared
    @State private var picking = false
    @State private var busy = false

    private static var allowedTypes: [UTType] {
        var types: [UTType] = []
        if let cue = UTType(filenameExtension: "cue") { types.append(cue) }
        types.append(.plainText)
        return types
    }

    var body: some View {
        if enabled && settings.enhancedFeaturesEnabled && settings.localAudioLibraryEnabled {
            Button {
                picking = true
            } label: {
                Label(busy ? "正在拆分 CUE 分轨…" : "导入 CUE 分轨", systemImage: "scissors")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .disabled(busy)
            .fileImporter(isPresented: $picking, allowedContentTypes: Self.allowedTypes) { selection in
                do {
                    let url = try selection.get()
                    busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            let items = await LocalAudioLibraryStore.shared.fileExchangeItems()
                            let destinationRoot = LocalAudioLibraryStore.shared.managedFolderURL
                            let output = try await Task.detached(priority: .userInitiated) {
                                let data = try LocalPlaylistFiles.readSelection(url, extensions: ["cue"])
                                let sheet = try LocalPlaylistFiles.parseCue(data)
                                guard let audio = LocalPlaylistFiles(items: items).match(sheet.fileReference) else {
                                    throw LocalPlaylistFiles.Failure.missingAudio
                                }
                                return try LocalPlaylistFiles.splitCue(sheet, audio: audio, destinationRoot: destinationRoot)
                            }.value
                            guard enabled, settings.enhancedFeaturesEnabled, settings.localAudioLibraryEnabled else { return }
                            await LocalAudioLibraryStore.shared.rescan()
                            ToastCenter.shared.show("已拆分为 \(output.count) 首本地音轨，可在本地音乐库查看")
                        } catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                } catch {
                    if (error as NSError).code != NSUserCancelledError { ToastCenter.shared.show(error.localizedDescription) }
                }
            }
        }
    }
}
