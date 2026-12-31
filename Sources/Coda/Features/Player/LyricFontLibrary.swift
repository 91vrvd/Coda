import CoreText
import SwiftUI
import UniformTypeIdentifiers
import os

/// Imported files live in the application sandbox. Only fonts registered
/// by this process are removed; system fonts are never replaced or deleted.
@MainActor final class LyricFontLibrary: ObservableObject {
    static let shared = LyricFontLibrary(updatesGlobalActive: true)
    nonisolated private static let active = OSAllocatedUnfairLock<String?>(initialState: nil)
    nonisolated static var fontName: String? { active.withLock { $0 } }
    nonisolated static let extensions = ["ttf", "otf", "ttc"]
    nonisolated static func accepts(ext: String, bytes: Int) -> Bool {
        extensions.contains(ext.lowercased()) && bytes > 0 && bytes <= 64 * 1024 * 1024
    }
    struct Face: Identifiable {
        let id: String
        let label: String
        let url: URL
        let graphics: CGFont
        let registeredByURL: Bool
    }
    @Published private(set) var faces: [Face] = []
    @Published private(set) var selection: String?
    private let directory: URL
    private let key = "studio.lyricFont.v1"
    private let defaults: UserDefaults
    private let updatesGlobalActive: Bool

    init(directory: URL? = nil, defaults: UserDefaults = .standard, updatesGlobalActive: Bool = false) {
        self.directory = directory ?? CodaDirectories.applicationSupport("LyricFonts")
        self.defaults = defaults
        self.updatesGlobalActive = updatesGlobalActive
        let files = (try? FileManager.default.contentsOfDirectory(
            at: self.directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles])) ?? []
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if Self.validFile(file) { _ = register(file) }
        }
        if let id = defaults.string(forKey: key), faces.contains(where: { $0.id == id }) { choose(id) }
    }

    private static func validFile(_ url: URL) -> Bool {
        guard url.isFileURL, let properties = try? url.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              properties.isRegularFile == true, properties.isSymbolicLink != true else { return false }
        return accepts(ext: url.pathExtension, bytes: properties.fileSize ?? 0)
    }

    enum ImportError: LocalizedError {
        case unsupportedFormat(String)
        case tooLarge
        case unreadable
        case invalidFontFile

        var errorDescription: String? {
            switch self {
            case .unsupportedFormat(let ext):
                let shown = ext.isEmpty ? "未知格式" : ".\(ext)"
                return "不支持的字体格式（\(shown)），请选择 TTF、OTF 或 TTC 字体文件。"
            case .tooLarge:
                return "字体文件超过 64 MB 上限，无法导入。"
            case .unreadable:
                return "无法读取所选字体文件，请确认文件已下载到本机后重试。"
            case .invalidFontFile:
                return "该文件不是有效的 TTF/OTF/TTC 字体，无法注册使用。"
            }
        }
    }

    private func register(_ url: URL) -> (id: String, label: String, alreadyInstalled: Bool)? {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty, descriptors.count <= 128 else { return nil }
        let urlRegistered = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        var firstAdded: (String, String)?
        var existingMatch: Face?
        for descriptor in descriptors {
            let font = CTFontCreateWithFontDescriptor(descriptor, 24, nil)
            let graphics = CTFontCopyGraphicsFont(font, nil)
            let id = CTFontCopyPostScriptName(font) as String
            let label = CTFontCopyDisplayName(font) as String
            guard !id.isEmpty else { continue }
            if let existing = faces.first(where: { $0.id == id }) {
                if existingMatch == nil { existingMatch = existing }
                continue
            }
            if !urlRegistered {
                guard CTFontManagerRegisterGraphicsFont(graphics, nil) else { continue }
            }
            if firstAdded == nil { firstAdded = (id, label.isEmpty ? id : label) }
            faces.append(Face(id: id, label: label.isEmpty ? id : label, url: url, graphics: graphics, registeredByURL: urlRegistered))
        }
        if let firstAdded {
            return (firstAdded.0, firstAdded.1, false)
        }
        if urlRegistered {
            CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
        }
        if let existingMatch {
            return (existingMatch.id, existingMatch.label, true)
        }
        return nil
    }

    @discardableResult
    func add(_ source: URL) throws -> String {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ImportError.unsupportedFormat(ext)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext)
        // Copy via Data fallback when `copyItem` fails across iCloud/FileProvider or symlinked sources.
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            guard let data = try? Data(contentsOf: source), !data.isEmpty else {
                throw ImportError.unreadable
            }
            guard Self.accepts(ext: ext, bytes: data.count) else {
                throw ImportError.tooLarge
            }
            try data.write(to: destination, options: .atomic)
        }
        guard let values = try? destination.resourceValues(forKeys: [.fileSizeKey]),
              let byteSize = values.fileSize, byteSize > 0 else {
            try? FileManager.default.removeItem(at: destination)
            throw ImportError.unreadable
        }
        guard Self.accepts(ext: ext, bytes: byteSize) else {
            try? FileManager.default.removeItem(at: destination)
            throw ImportError.tooLarge
        }
        guard let result = register(destination) else {
            try? FileManager.default.removeItem(at: destination)
            throw ImportError.invalidFontFile
        }
        if result.alreadyInstalled {
            try? FileManager.default.removeItem(at: destination)
        }
        choose(result.id)
        return result.label
    }

    func choose(_ id: String?) {
        guard id == nil || faces.contains(where: { $0.id == id }) else { return }
        if updatesGlobalActive {
            Self.active.withLock { $0 = id }
        }
        defaults.set(id, forKey: key)
        selection = id
    }

    func remove(_ face: Face) throws {
        guard faces.contains(where: { $0.id == face.id && $0.url == face.url }),
              face.url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else { return }
        try FileManager.default.removeItem(at: face.url)
        let group = faces.filter { $0.url == face.url }
        if group.contains(where: { $0.id == selection }) { choose(nil) }
        if group.contains(where: { $0.registeredByURL }) {
            CTFontManagerUnregisterFontsForURL(face.url as CFURL, .process, nil)
        }
        for item in group where !item.registeredByURL {
            CTFontManagerUnregisterGraphicsFont(item.graphics, nil)
        }
        faces.removeAll { $0.url == face.url }
    }

    func font(size: CGFloat, weight: Font.Weight = .regular, rounded: Bool = false) -> Font {
        if let selection { return .custom(selection, fixedSize: size) }
        return .system(size: size, weight: weight, design: rounded ? .rounded : .default)
    }
}

struct LyricFontSettingsRows: View {
    @ObservedObject private var library = LyricFontLibrary.shared
    @EnvironmentObject private var fileImporter: FilePicker
    @State private var pending: LyricFontLibrary.Face?
    @State private var message = ""

    var body: some View {
        Group {
            Text("今晚的风，吹过山海 · Coda")
                .font(library.font(size: 22, weight: .semibold))
                .padding(.vertical, 5)
            Button {
                fileImporter.present(LyricFontSettings.importContentTypes, asCopy: true, allowsMultipleSelection: false) { result in
                    do {
                        guard let url = try result.get().first else { return }
                        let label = try library.add(url)
                        message = ""
                        ToastCenter.shared.show("已导入并启用歌词字体：\(label)")
                    } catch {
                        let detail = (error as? LocalizedError)?.errorDescription
                            ?? "无法导入。请检查格式（TTF/OTF/TTC）、文件大小（≤ 64 MB）后重试。"
                        message = detail
                        ToastCenter.shared.show(detail)
                    }
                }
            } label: { Label("导入本地字体", systemImage: "plus.circle") }
                .buttonStyle(.borderless)
            Button("恢复系统字体") { library.choose(nil) }.disabled(library.selection == nil)
            ForEach(library.faces) { face in
                HStack {
                    Button { library.choose(face.id) } label: {
                        HStack {
                            Text(face.label).font(.custom(face.id, size: 17)).lineLimit(2)
                            Spacer()
                            if library.selection == face.id { Image(systemName: "checkmark") }
                        }
                    }
                    .buttonStyle(.borderless)
                    Button(role: .destructive) { pending = face } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).accessibilityLabel("移除字体文件")
                }
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.red) }
            Text("支持 TTF、OTF 和 TTC，单文件 ≤ 64 MB，仅保存在本机。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .confirmationDialog("移除此字体文件及其包含的字形？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { face in
            Button("移除", role: .destructive) {
                do { try library.remove(face) } catch { message = "未能移除该字体文件。" }
            }
            Button("取消", role: .cancel) {}
        }
    }
}

struct LyricFontSettings: View {
    /// On iOS, `.item` with `asCopy: true` via `UIDocumentPickerViewController` ensures `.ttf`/`.otf`/`.ttc`
    /// downloaded from WeChat/QQ/Safari/Files are never greyed out or dropped by SwiftUI `.fileImporter` inside `Form`.
    static var importContentTypes: [UTType] {
        #if os(iOS)
        return [.item]
        #else
        return [.font] + LyricFontLibrary.extensions.compactMap { UTType(filenameExtension: $0) }
        #endif
    }

    var body: some View {
        Section("歌词自定义字体") {
            LyricFontSettingsRows()
        }
    }
}
