import CoreText
import SwiftUI
import UniformTypeIdentifiers
import os

/// Imported files live in the application sandbox. Only fonts registered
/// by this process are removed; system fonts are never replaced or deleted.
@MainActor final class LyricFontLibrary: ObservableObject {
    static let shared = LyricFontLibrary()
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
    }
    @Published private(set) var faces: [Face] = []
    @Published private(set) var selection: String?
    private let directory: URL
    private let key = "studio.lyricFont.v1"
    private let defaults: UserDefaults

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.directory = directory ?? CodaDirectories.applicationSupport("LyricFonts")
        self.defaults = defaults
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

    private func register(_ url: URL) -> String? {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty, descriptors.count <= 128 else { return nil }
        var first: String?
        for descriptor in descriptors {
            let font = CTFontCreateWithFontDescriptor(descriptor, 24, nil)
            let graphics = CTFontCopyGraphicsFont(font, nil)
            let id = CTFontCopyPostScriptName(font) as String
            guard !id.isEmpty, !faces.contains(where: { $0.id == id }),
                  CTFontManagerRegisterGraphicsFont(graphics, nil) else { continue }
            if first == nil { first = id }
            faces.append(Face(id: id, label: CTFontCopyDisplayName(font) as String, url: url, graphics: graphics))
        }
        return first
    }

    func add(_ source: URL) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard Self.validFile(source) else { throw CocoaError(.fileReadCorruptFile) }
        let destination = directory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(source.pathExtension.lowercased())
        try FileManager.default.copyItem(at: source, to: destination)
        guard Self.validFile(destination), let id = register(destination) else {
            try? FileManager.default.removeItem(at: destination)
            throw CocoaError(.fileReadCorruptFile)
        }
        choose(id)
    }

    func choose(_ id: String?) {
        guard id == nil || faces.contains(where: { $0.id == id }) else { return }
        Self.active.withLock { $0 = id }
        defaults.set(id, forKey: key)
        selection = id
    }

    func remove(_ face: Face) throws {
        guard faces.contains(where: { $0.id == face.id && $0.url == face.url }),
              face.url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else { return }
        try FileManager.default.removeItem(at: face.url)
        let group = faces.filter { $0.url == face.url }
        if group.contains(where: { $0.id == selection }) { choose(nil) }
        for item in group { CTFontManagerUnregisterGraphicsFont(item.graphics, nil) }
        faces.removeAll { $0.url == face.url }
    }

    func font(size: CGFloat, weight: Font.Weight = .regular, rounded: Bool = false) -> Font {
        if let selection { return .custom(selection, fixedSize: size) }
        return .system(size: size, weight: weight, design: rounded ? .rounded : .default)
    }
}

struct LyricFontSettings: View {
    @ObservedObject private var library = LyricFontLibrary.shared
    @State private var importing = false
    @State private var pending: LyricFontLibrary.Face?
    @State private var message = ""
    var body: some View {
        Section("歌词自定义字体") {
            Text("今晚的风，吹过山海 · Coda")
                .font(library.font(size: 22, weight: .semibold))
                .padding(.vertical, 5)
            Button { importing = true } label: { Label("导入本地字体", systemImage: "plus.circle") }
                .buttonStyle(.borderless)
                .fileImporter(isPresented: $importing,
                              allowedContentTypes: LyricFontLibrary.extensions.compactMap { UTType(filenameExtension: $0) } + [.font]) { result in
                    do { try library.add(result.get()); message = "" }
                    catch { message = "无法导入。请检查格式、文件大小，或确认该字体尚未安装。" }
                }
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
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
            Text("支持 TTF、OTF 和 TTC，单个文件最多 64 MB。字体仅保存在本机，移除字体集将一并移除其中的字形。")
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
