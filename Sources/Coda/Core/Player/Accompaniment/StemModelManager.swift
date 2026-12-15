import CoreML
import Foundation
import os

struct StemModelDescriptor: Codable, Identifiable, Equatable, Sendable {
    struct RemoteFile: Codable, Equatable, Sendable {
        let relativePath: String
        let url: String
        let expectedBytes: Int64
    }

    let id: String
    let name: String
    let version: String
    let license: String
    let sourceLabel: String
    let stemCount: Int
    let stemNames: [String]
    let estimatedSizeBytes: Int64
    let deviceGuidance: String
    let performanceNote: String
    let files: [RemoteFile]
    let isImported: Bool

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: estimatedSizeBytes, countStyle: .file)
    }

    /// Official open-source CoreML HTDemucs FP16 (MIT) verified on HuggingFace.
    static let htdemucsFP16 = StemModelDescriptor(
        id: "htdemucs-coreml-fp16",
        name: "HTDemucs 4 轨分轨 (FP16)",
        version: "v4 · 10s 分段",
        license: "MIT (Meta HTDemucs + CoreML 转换)",
        sourceLabel: "huggingface.co/dexxdean/htdemucs-coreml",
        stemCount: 4,
        stemNames: ["人声", "鼓组", "贝斯", "其他乐器"],
        estimatedSizeBytes: 232_987_792,
        deviceGuidance: "Apple Silicon Mac（M1 及以上）/ iPhone 13 及以上（iOS 17+ / macOS 15+）",
        performanceNote: "原生 CoreML GPU+CPU 离线推理，3 分钟歌曲 Mac 约 15–25 秒，分离结果自动缓存",
        files: [
            RemoteFile(
                relativePath: "Manifest.json",
                url: "https://huggingface.co/dexxdean/htdemucs-coreml/resolve/main/HTDemucs_CoreML_FP16.mlpackage/Manifest.json",
                expectedBytes: 617
            ),
            RemoteFile(
                relativePath: "Data/com.apple.CoreML/model.mlmodel",
                url: "https://huggingface.co/dexxdean/htdemucs-coreml/resolve/main/HTDemucs_CoreML_FP16.mlpackage/Data/com.apple.CoreML/model.mlmodel",
                expectedBytes: 42_887_847
            ),
            RemoteFile(
                relativePath: "Data/com.apple.CoreML/weights/weight.bin",
                url: "https://huggingface.co/dexxdean/htdemucs-coreml/resolve/main/HTDemucs_CoreML_FP16.mlpackage/Data/com.apple.CoreML/weights/weight.bin",
                expectedBytes: 190_099_328
            ),
        ],
        isImported: false
    )

    static let builtInCatalog: [StemModelDescriptor] = [.htdemucsFP16]
}

/// Manages optional local CoreML stem-separation models: opt-in toggle,
/// on-demand download with progress & cancellation, local `.mlpackage`/`.mlmodelc`
/// import, compilation, deletion, and stem cache storage management.
///
/// Zero models are downloaded or loaded unless explicitly requested by the user.
@MainActor
final class StemModelManager: ObservableObject {
    static let shared = StemModelManager()

    enum DownloadState: Equatable {
        case notInstalled
        case downloading(progress: Double, downloadedBytes: Int64, totalBytes: Int64)
        case compiling
        case installed
        case failed(String)
    }

    private static let log = Logger(subsystem: "wow.caicai.coda", category: "stem-models")
    private static let enabledKey = "settings.aiStemsEnabled"
    private static let selectedModelKey = "settings.selectedStemModelID"

    @Published var aiStemsEnabled: Bool {
        didSet { UserDefaults.standard.set(aiStemsEnabled, forKey: Self.enabledKey) }
    }
    @Published var selectedModelID: String {
        didSet { UserDefaults.standard.set(selectedModelID, forKey: Self.selectedModelKey) }
    }
    @Published private(set) var importedModels: [StemModelDescriptor] = []
    @Published private(set) var states: [String: DownloadState] = [:]
    @Published private(set) var stemCacheBytes: Int64 = 0

    let modelsRootDirectory: URL
    let stemCacheDirectory: URL

    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private let importedManifestURL: URL

    var allModels: [StemModelDescriptor] {
        StemModelDescriptor.builtInCatalog + importedModels
    }

    var activeInstalledModel: StemModelDescriptor? {
        guard aiStemsEnabled else { return nil }
        if let selected = allModels.first(where: { $0.id == selectedModelID && isInstalled($0.id) }) {
            return selected
        }
        return allModels.first { isInstalled($0.id) }
    }

    init(
        modelsRootDirectory: URL = CodaDirectories.applicationSupport("Models").appendingPathComponent("Stems", isDirectory: true),
        stemCacheDirectory: URL = CodaDirectories.caches("Stems")
    ) {
        self.modelsRootDirectory = modelsRootDirectory
        self.stemCacheDirectory = stemCacheDirectory
        self.importedManifestURL = modelsRootDirectory.appendingPathComponent("imported-models.json")
        self.aiStemsEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        self.selectedModelID = UserDefaults.standard.string(forKey: Self.selectedModelKey) ?? StemModelDescriptor.htdemucsFP16.id
        loadImportedModels()
        refreshStates()
    }

    func modelDirectory(for id: String) -> URL {
        modelsRootDirectory.appendingPathComponent(id, isDirectory: true)
    }

    func compiledModelURL(for id: String) -> URL {
        modelDirectory(for: id).appendingPathComponent("Model.mlmodelc", isDirectory: true)
    }

    func packageModelURL(for id: String) -> URL {
        modelDirectory(for: id).appendingPathComponent("Model.mlpackage", isDirectory: true)
    }

    func isInstalled(_ id: String) -> Bool {
        let compiled = compiledModelURL(for: id)
        if FileManager.default.fileExists(atPath: compiled.path) { return true }
        let pkg = packageModelURL(for: id)
        return FileManager.default.fileExists(atPath: pkg.appendingPathComponent("Manifest.json").path)
    }

    func refreshStates() {
        for model in allModels {
            if case .downloading = states[model.id] { continue }
            if case .compiling = states[model.id] { continue }
            states[model.id] = isInstalled(model.id) ? .installed : .notInstalled
        }
        refreshStemCacheSize()
    }

    func refreshStemCacheSize() {
        let dir = stemCacheDirectory
        Task.detached(priority: .utility) {
            let size = Self.directorySize(at: dir)
            await MainActor.run {
                self.stemCacheBytes = size
            }
        }
    }

    func clearStemCache() {
        try? FileManager.default.removeItem(at: stemCacheDirectory)
        try? FileManager.default.createDirectory(at: stemCacheDirectory, withIntermediateDirectories: true)
        stemCacheBytes = 0
    }

    func startDownload(for model: StemModelDescriptor) {
        guard !model.files.isEmpty else { return }
        if downloadTasks[model.id] != nil { return }

        let totalExpected = model.files.reduce(Int64(0)) { $0 + $1.expectedBytes }
        states[model.id] = .downloading(progress: 0, downloadedBytes: 0, totalBytes: totalExpected)

        let destinationDir = modelDirectory(for: model.id)
        let pkgDir = packageModelURL(for: model.id)
        let compiledDest = compiledModelURL(for: model.id)

        let task = Task {
            let stagingDir = FileManager.default.temporaryDirectory.appendingPathComponent("coda-stem-dl-\(UUID().uuidString)", isDirectory: true)
            defer {
                try? FileManager.default.removeItem(at: stagingDir)
                Task { @MainActor in self.downloadTasks[model.id] = nil }
            }
            do {
                try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
                var completedBytes: Int64 = 0

                let sessionConfig = URLSessionConfiguration.ephemeral
                sessionConfig.timeoutIntervalForRequest = 60
                sessionConfig.timeoutIntervalForResource = 1800
                let session = URLSession(configuration: sessionConfig)
                defer { session.invalidateAndCancel() }

                for file in model.files {
                    try Task.checkCancellation()
                    guard let url = URL(string: file.url), url.scheme == "https" else {
                        throw URLError(.badURL)
                    }
                    let target = stagingDir.appendingPathComponent(file.relativePath)
                    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

                    let (bytesStream, response) = try await session.bytes(from: url)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                        throw NSError(domain: "StemModelManager", code: code,
                                      userInfo: [NSLocalizedDescriptionKey: "模型下载失败（HTTP \(code)），请检查网络连接"])
                    }

                    FileManager.default.createFile(atPath: target.path, contents: nil)
                    let handle = try FileHandle(forWritingTo: target)
                    defer { try? handle.close() }

                    var chunk = Data()
                    chunk.reserveCapacity(262_144)
                    var fileBytes: Int64 = 0
                    var lastReport = Date.distantPast

                    for try await byte in bytesStream {
                        try Task.checkCancellation()
                        chunk.append(byte)
                        fileBytes += 1
                        if chunk.count >= 262_144 {
                            try handle.write(contentsOf: chunk)
                            chunk.removeAll(keepingCapacity: true)
                            let now = Date()
                            if now.timeIntervalSince(lastReport) >= 0.25 {
                                lastReport = now
                                let current = completedBytes + fileBytes
                                let fraction = totalExpected > 0 ? min(0.99, Double(current) / Double(totalExpected)) : 0
                                await MainActor.run {
                                    self.states[model.id] = .downloading(progress: fraction, downloadedBytes: current, totalBytes: totalExpected)
                                }
                            }
                        }
                    }
                    if !chunk.isEmpty {
                        try handle.write(contentsOf: chunk)
                    }
                    completedBytes += fileBytes
                    let fraction = totalExpected > 0 ? min(0.99, Double(completedBytes) / Double(totalExpected)) : 0
                    await MainActor.run {
                        self.states[model.id] = .downloading(progress: fraction, downloadedBytes: completedBytes, totalBytes: totalExpected)
                    }
                }

                try Task.checkCancellation()
                await MainActor.run { self.states[model.id] = .compiling }

                try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: pkgDir.path) {
                    try FileManager.default.removeItem(at: pkgDir)
                }
                try FileManager.default.moveItem(at: stagingDir, to: pkgDir)

                // Compile once into `.mlmodelc` for fast offline loading on macOS & iOS.
                let tempCompiled = try await Task.detached(priority: .utility) {
                    try MLModel.compileModel(at: pkgDir)
                }.value
                if FileManager.default.fileExists(atPath: compiledDest.path) {
                    try FileManager.default.removeItem(at: compiledDest)
                }
                try FileManager.default.moveItem(at: tempCompiled, to: compiledDest)
                // Remove uncompiled package to halve disk usage once compiled successfully.
                try? FileManager.default.removeItem(at: pkgDir)

                await MainActor.run {
                    self.states[model.id] = .installed
                    self.selectedModelID = model.id
                    self.aiStemsEnabled = true
                }
            } catch is CancellationError {
                await MainActor.run { self.states[model.id] = .notInstalled }
            } catch {
                Self.log.error("Stem model download failed: \(error.localizedDescription, privacy: .public)")
                await MainActor.run { self.states[model.id] = .failed(error.localizedDescription) }
            }
        }
        downloadTasks[model.id] = task
    }

    func cancelDownload(for id: String) {
        downloadTasks[id]?.cancel()
        downloadTasks[id] = nil
        states[id] = isInstalled(id) ? .installed : .notInstalled
    }

    func deleteModel(_ id: String) {
        cancelDownload(for: id)
        try? FileManager.default.removeItem(at: modelDirectory(for: id))
        if importedModels.contains(where: { $0.id == id }) {
            importedModels.removeAll { $0.id == id }
            saveImportedModels()
            states[id] = nil
        } else {
            states[id] = .notInstalled
        }
    }

    /// Imports a user-supplied `.mlpackage` or `.mlmodelc` CoreML model locally.
    func importLocalModel(from url: URL) async throws -> StemModelDescriptor {
        let ext = url.pathExtension.lowercased()
        guard ext == "mlpackage" || ext == "mlmodelc" else {
            throw NSError(domain: "StemModelManager", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "请选择 .mlpackage 或 .mlmodelc 格式的 CoreML 分轨模型"])
        }
        let id = "imported.\(UUID().uuidString.prefix(8).lowercased())"
        let destDir = modelDirectory(for: id)
        let compiledDest = compiledModelURL(for: id)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

        let finalSize: Int64 = try await Task.detached(priority: .utility) {
            if ext == "mlmodelc" {
                try FileManager.default.copyItem(at: url, to: compiledDest)
            } else {
                let compiledTemp = try MLModel.compileModel(at: url)
                try FileManager.default.moveItem(at: compiledTemp, to: compiledDest)
            }
            return Self.directorySize(at: compiledDest)
        }.value

        let descriptor = StemModelDescriptor(
            id: id,
            name: url.deletingPathExtension().lastPathComponent,
            version: "本地导入",
            license: "用户导入 CoreML 模型",
            sourceLabel: "本地文件",
            stemCount: 4,
            stemNames: ["人声", "鼓组", "贝斯", "其他乐器"],
            estimatedSizeBytes: finalSize,
            deviceGuidance: "支持 CoreML 的本机设备",
            performanceNote: "已编译为本机 .mlmodelc，支持离线推理",
            files: [],
            isImported: true
        )
        importedModels.append(descriptor)
        saveImportedModels()
        states[id] = .installed
        selectedModelID = id
        aiStemsEnabled = true
        return descriptor
    }

    private func loadImportedModels() {
        guard let data = try? Data(contentsOf: importedManifestURL),
              let decoded = try? JSONDecoder().decode([StemModelDescriptor].self, from: data) else { return }
        importedModels = decoded
    }

    private func saveImportedModels() {
        do {
            try FileManager.default.createDirectory(at: modelsRootDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(importedModels)
            try data.write(to: importedManifestURL, options: .atomic)
        } catch {
            Self.log.error("Failed to save imported stem models: \(error.localizedDescription, privacy: .public)")
        }
    }

    nonisolated static func directorySize(at url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}
