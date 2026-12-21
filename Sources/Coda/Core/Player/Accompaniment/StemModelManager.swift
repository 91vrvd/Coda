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
        sourceLabel: "hf-mirror.com 镜像优先 / huggingface.co",
        stemCount: 4,
        stemNames: ["人声", "鼓组", "贝斯", "其他乐器"],
        estimatedSizeBytes: 232_987_792,
        deviceGuidance: "Apple Silicon Mac（M1 及以上）/ iPhone 13 及以上（iOS 17+ / macOS 15+）",
        performanceNote: "原生 CoreML ANE+GPU+CPU 离线推理，6 连接断点续传下载，分离结果跨平台自动缓存复用",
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

/// Manages optional local CoreML stem-separation models (upgraded natively with
/// Linwf2004/Coda CodaAIStems v1.0.2): 6-connection Range `SegmentedDownloader`,
/// `hf-mirror.com` mirror-first + HuggingFace fallback, resumable `.part` files,
/// exact byte verification, live speed/ETA, local `.mlpackage`/`.mlmodelc` import,
/// and stem cache storage management.
///
/// Zero models are downloaded or loaded unless explicitly requested by the user.
@MainActor
final class StemModelManager: ObservableObject {
    static let shared = StemModelManager()

    enum DownloadState: Equatable {
        case notInstalled
        case downloading(
            progress: Double,
            downloadedBytes: Int64,
            totalBytes: Int64,
            speedBytesPerSecond: Double,
            sourceLabel: String
        )
        case compiling
        case installed
        case failed(String)
    }

    private nonisolated static let log = Logger(subsystem: "wow.caicai.coda", category: "stem-models")
    private static let selectedModelKey = "studio.selectedStemModelID"

    /// Mirrors `SettingsManager.shared.aiStemsEnabled` so existing Views bind seamlessly.
    var aiStemsEnabled: Bool {
        get { SettingsManager.shared.aiStemsEnabled }
        set {
            SettingsManager.shared.aiStemsEnabled = newValue
            if !newValue { cancelAllDownloads() }
            objectWillChange.send()
        }
    }

    @Published var selectedModelID: String {
        didSet { UserDefaults.standard.set(selectedModelID, forKey: Self.selectedModelKey) }
    }
    @Published private(set) var importedModels: [StemModelDescriptor] = []
    @Published private(set) var states: [String: DownloadState] = [:]
    @Published private(set) var stemCacheBytes: Int64 = 0
    @Published private(set) var stemCacheCount: Int = 0
    /// Resumable partial-download bytes per model id kept in `StemModelDownloads/`.
    @Published private(set) var unfinishedBytes: [String: Int64] = [:]

    let modelsRootDirectory: URL
    let stemCacheDirectory: URL
    let downloadsRootDirectory: URL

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
        modelsRootDirectory: URL = CodaDirectories.applicationSupport("StemModels"),
        stemCacheDirectory: URL = CodaDirectories.caches("StemCache"),
        downloadsRootDirectory: URL = CodaDirectories.caches("StemModelDownloads")
    ) {
        self.modelsRootDirectory = modelsRootDirectory
        self.stemCacheDirectory = stemCacheDirectory
        self.downloadsRootDirectory = downloadsRootDirectory
        self.importedManifestURL = modelsRootDirectory.appendingPathComponent("imported-models.json")
        self.selectedModelID = UserDefaults.standard.string(forKey: Self.selectedModelKey) ?? StemModelDescriptor.htdemucsFP16.id
        loadImportedModels()
        refreshStates()
    }

    nonisolated func modelDirectory(for id: String) -> URL {
        modelsRootDirectory.appendingPathComponent(id, isDirectory: true)
    }

    nonisolated func compiledModelURL(for id: String) -> URL {
        modelDirectory(for: id).appendingPathComponent("Model.mlmodelc", isDirectory: true)
    }

    nonisolated func packageModelURL(for id: String) -> URL {
        modelDirectory(for: id).appendingPathComponent("Model.mlpackage", isDirectory: true)
    }

    nonisolated func downloadsDirectory(for id: String) -> URL {
        downloadsRootDirectory.appendingPathComponent(id, isDirectory: true)
    }

    nonisolated func isInstalled(_ id: String) -> Bool {
        let compiled = compiledModelURL(for: id)
        if FileManager.default.fileExists(atPath: compiled.path) { return true }
        let pkg = packageModelURL(for: id)
        return FileManager.default.fileExists(atPath: pkg.appendingPathComponent("Manifest.json").path)
    }

    /// Generates mirror-first download source list (`hf-mirror.com` first, then `huggingface.co`).
    nonisolated static func mirrorFirstSources(for rawURL: String) -> [(label: String, url: URL)] {
        guard let official = URL(string: rawURL), official.scheme == "https" else { return [] }
        var sources: [(label: String, url: URL)] = []
        if var components = URLComponents(url: official, resolvingAgainstBaseURL: false),
           components.host == "huggingface.co" {
            components.host = "hf-mirror.com"
            if let mirror = components.url {
                sources.append((label: "镜像 hf-mirror.com", url: mirror))
            }
        }
        sources.append((label: "官方 huggingface.co", url: official))
        return sources
    }

    func refreshStates() {
        for model in allModels {
            if case .downloading = states[model.id] { continue }
            if case .compiling = states[model.id] { continue }
            states[model.id] = isInstalled(model.id) ? .installed : .notInstalled
        }
        refreshStemCacheSize()
        refreshUnfinished()
    }

    func refreshUnfinished() {
        var result: [String: Int64] = [:]
        for model in allModels where !model.files.isEmpty {
            var total: Int64 = 0
            for file in model.files {
                let part = downloadsDirectory(for: model.id).appendingPathComponent(file.relativePath + ".part")
                total += SegmentedDownloader.existingReceived(partURL: part, expectedBytes: file.expectedBytes)
            }
            if total > 0 { result[model.id] = total }
        }
        unfinishedBytes = result
    }

    func clearUnfinishedDownloads(for id: String) {
        guard downloadTasks[id] == nil else { return }
        try? FileManager.default.removeItem(at: downloadsDirectory(for: id))
        refreshUnfinished()
    }

    func refreshStemCacheSize() {
        let dir = stemCacheDirectory
        Task.detached(priority: .utility) {
            let size = Self.directorySize(at: dir)
            let entries = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            let count = entries.filter {
                FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest.json").path)
            }.count
            await MainActor.run {
                self.stemCacheBytes = size
                self.stemCacheCount = count
            }
        }
    }

    func clearStemCache() {
        try? FileManager.default.removeItem(at: stemCacheDirectory)
        try? FileManager.default.createDirectory(at: stemCacheDirectory, withIntermediateDirectories: true)
        stemCacheBytes = 0
        stemCacheCount = 0
    }

    func startDownload(for model: StemModelDescriptor) {
        guard !model.files.isEmpty else { return }
        if downloadTasks[model.id] != nil { return }
        if !aiStemsEnabled {
            aiStemsEnabled = true
        }

        let totalExpected = model.files.reduce(Int64(0)) { $0 + $1.expectedBytes }
        states[model.id] = .downloading(
            progress: 0,
            downloadedBytes: 0,
            totalBytes: totalExpected,
            speedBytesPerSecond: 0,
            sourceLabel: "镜像 hf-mirror.com"
        )

        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.performDownload(model: model, totalExpected: totalExpected)
        }
        downloadTasks[model.id] = task
    }

    nonisolated private func performDownload(model: StemModelDescriptor, totalExpected: Int64) async {
        let destinationDir = modelDirectory(for: model.id)
        let pkgDir = packageModelURL(for: model.id)
        let compiledDest = compiledModelURL(for: model.id)
        let downloadsDir = downloadsDirectory(for: model.id)
        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("coda-stem-dl-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stagingDir) }

        let tracker = DownloadSpeedTracker()
        var completedBytes: Int64 = 0

        do {
            try FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

            for file in model.files {
                try Task.checkCancellation()
                let partURL = downloadsDir.appendingPathComponent(file.relativePath + ".part")
                try FileManager.default.createDirectory(at: partURL.deletingLastPathComponent(), withIntermediateDirectories: true)

                let already = SegmentedDownloader.existingReceived(partURL: partURL, expectedBytes: file.expectedBytes)
                if already >= file.expectedBytes, Self.fileSize(at: partURL) == file.expectedBytes {
                    completedBytes += file.expectedBytes
                    continue
                }
                let base = completedBytes
                tracker.resetBaseline(totalDownloaded: base + already)
                try await Self.downloadFile(file: file, partURL: partURL) { fileReceived, sourceLabel in
                    let current = base + fileReceived
                    let speed = tracker.update(totalDownloaded: current)
                    let fraction = totalExpected > 0 ? min(0.99, Double(current) / Double(totalExpected)) : 0
                    Task { @MainActor in
                        self.states[model.id] = .downloading(
                            progress: fraction,
                            downloadedBytes: current,
                            totalBytes: totalExpected,
                            speedBytesPerSecond: speed,
                            sourceLabel: sourceLabel
                        )
                    }
                }
                guard Self.fileSize(at: partURL) == file.expectedBytes else {
                    throw NSError(
                        domain: "StemModelManager",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "模型文件大小校验失败（\(file.relativePath)），已保留进度，可清除未完成下载后重试"]
                    )
                }
                completedBytes += file.expectedBytes
            }

            try Task.checkCancellation()
            await MainActor.run { self.states[model.id] = .compiling }

            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            for file in model.files {
                let partURL = downloadsDir.appendingPathComponent(file.relativePath + ".part")
                let target = stagingDir.appendingPathComponent(file.relativePath)
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: partURL, to: target)
            }

            try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: pkgDir.path) {
                try FileManager.default.removeItem(at: pkgDir)
            }
            try FileManager.default.moveItem(at: stagingDir, to: pkgDir)

            let tempCompiled = try await Task.detached(priority: .utility) {
                try MLModel.compileModel(at: pkgDir)
            }.value
            if FileManager.default.fileExists(atPath: compiledDest.path) {
                try FileManager.default.removeItem(at: compiledDest)
            }
            try FileManager.default.moveItem(at: tempCompiled, to: compiledDest)
            try? FileManager.default.removeItem(at: pkgDir)
            try? FileManager.default.removeItem(at: downloadsDir)

            await MainActor.run {
                self.downloadTasks[model.id] = nil
                self.states[model.id] = .installed
                self.selectedModelID = model.id
                self.refreshUnfinished()
            }
        } catch is CancellationError {
            await MainActor.run {
                self.downloadTasks[model.id] = nil
                self.states[model.id] = self.isInstalled(model.id) ? .installed : .notInstalled
                self.refreshUnfinished()
            }
        } catch {
            Self.log.error("Stem model download failed: \(error.localizedDescription, privacy: .public)")
            await MainActor.run {
                self.downloadTasks[model.id] = nil
                self.states[model.id] = .failed(error.localizedDescription)
                self.refreshUnfinished()
            }
        }
    }

    nonisolated private static func downloadFile(
        file: StemModelDescriptor.RemoteFile,
        partURL: URL,
        onProgress: @escaping @Sendable (Int64, String) -> Void
    ) async throws {
        let sources = mirrorFirstSources(for: file.url)
        guard !sources.isEmpty else { throw URLError(.badURL) }

        let segmentCount = file.expectedBytes >= 16 * 1024 * 1024 ? 6 : 1
        var lastError: Error = URLError(.unknown)
        for source in sources {
            do {
                try await SegmentedDownloader(
                    url: source.url,
                    partURL: partURL,
                    expectedBytes: file.expectedBytes,
                    segmentCount: segmentCount
                ) { received in
                    onProgress(received, source.label)
                }.start()
                return
            } catch SegmentedDownloader.Failure.rangeUnsupported {
                SegmentedDownloader.discardPartial(partURL: partURL)
                do {
                    try await SegmentedDownloader(
                        url: source.url,
                        partURL: partURL,
                        expectedBytes: file.expectedBytes,
                        segmentCount: 1
                    ) { received in
                        onProgress(received, source.label)
                    }.start()
                    return
                } catch SegmentedDownloader.Failure.cancelled {
                    throw CancellationError()
                } catch {
                    lastError = error
                }
            } catch SegmentedDownloader.Failure.cancelled {
                throw CancellationError()
            } catch {
                lastError = error
            }
            try Task.checkCancellation()
        }
        throw lastError
    }

    nonisolated private static func fileSize(at url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? -1
    }

    func cancelDownload(for id: String) {
        downloadTasks[id]?.cancel()
        states[id] = isInstalled(id) ? .installed : .notInstalled
    }

    func cancelAllDownloads() {
        for id in Array(downloadTasks.keys) { cancelDownload(for: id) }
    }

    func deleteModel(_ id: String) {
        cancelDownload(for: id)
        try? FileManager.default.removeItem(at: modelDirectory(for: id))
        try? FileManager.default.removeItem(at: downloadsDirectory(for: id))
        refreshUnfinished()
        if importedModels.contains(where: { $0.id == id }) {
            importedModels.removeAll { $0.id == id }
            saveImportedModels()
            states[id] = nil
        } else {
            states[id] = .notInstalled
        }
    }

    /// Imports a user-supplied `.mlpackage`, `.mlmodelc`, `.mlmodel`, or a folder containing one.
    func importLocalModel(from url: URL) async throws -> StemModelDescriptor {
        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

        let resolvedURL: URL = {
            let ext = url.pathExtension.lowercased()
            if ext == "mlpackage" || ext == "mlmodelc" || ext == "mlmodel" {
                return url
            }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
               let enumerator = FileManager.default.enumerator(
                   at: url,
                   includingPropertiesForKeys: [.isDirectoryKey],
                   options: [.skipsHiddenFiles]
               ) {
                for case let child as URL in enumerator {
                    let childExt = child.pathExtension.lowercased()
                    if childExt == "mlmodelc" || childExt == "mlpackage" || childExt == "mlmodel" {
                        return child
                    }
                }
            }
            return url
        }()

        let ext = resolvedURL.pathExtension.lowercased()
        guard ext == "mlpackage" || ext == "mlmodelc" || ext == "mlmodel" else {
            throw NSError(
                domain: "StemModelManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "请选择 .mlpackage、.mlmodelc、.mlmodel 格式文件，或包含该模型的解压文件夹"]
            )
        }
        let id = "imported.\(UUID().uuidString.prefix(8).lowercased())"
        let destDir = modelDirectory(for: id)
        let compiledDest = compiledModelURL(for: id)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        let finalSize: Int64 = try await Task.detached(priority: .utility) {
            if ext == "mlmodelc" {
                try FileManager.default.copyItem(at: resolvedURL, to: compiledDest)
            } else {
                let compiledTemp = try MLModel.compileModel(at: resolvedURL)
                try FileManager.default.moveItem(at: compiledTemp, to: compiledDest)
            }
            return Self.directorySize(at: compiledDest)
        }.value

        let descriptor = StemModelDescriptor(
            id: id,
            name: resolvedURL.deletingPathExtension().lastPathComponent,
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
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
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

// MARK: - Segmented resumable downloader (ported from Linwf2004/Coda CodaAIStems v1.0.2)

final class DownloadSpeedTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var lastBytes: Int64 = 0
    private var lastTime = Date()
    private var ema: Double = 0

    func resetBaseline(totalDownloaded: Int64) {
        lock.lock(); defer { lock.unlock() }
        lastBytes = totalDownloaded
        lastTime = Date()
        ema = 0
    }

    func update(totalDownloaded: Int64) -> Double {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        let dt = now.timeIntervalSince(lastTime)
        if dt >= 0.4 {
            let instant = Double(max(0, totalDownloaded - lastBytes)) / dt
            ema = ema == 0 ? instant : ema * 0.6 + instant * 0.4
            lastBytes = totalDownloaded
            lastTime = now
        }
        return ema
    }
}

/// Downloads one file into a preallocated `.part` file using parallel HTTP Range segments,
/// persisting segment progress in a `.json` sidecar for reliable resume across cancel/retry/relaunch.
final class SegmentedDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Failure: Error {
        case rangeUnsupported
        case http(Int)
        case incomplete
        case cancelled
    }

    private struct Sidecar: Codable {
        var expectedBytes: Int64
        var segmentStarts: [Int64]
        var segmentEnds: [Int64]
        var segmentReceived: [Int64]
        var totalReceived: Int64 { segmentReceived.reduce(0, +) }
    }

    private struct Segment {
        let index: Int
        let start: Int64
        let end: Int64
        var received: Int64
        var handle: FileHandle?
        var done: Bool { start + received > end }
        var offset: Int64 { start + received }
    }

    private let url: URL
    private let partURL: URL
    private let sidecarURL: URL
    private let expectedBytes: Int64
    private let requestedSegments: Int
    private let headers: [String: String]
    private let onProgress: @Sendable (Int64) -> Void

    private var segments: [Segment] = []
    private var session: URLSession?
    private var taskSegment: [Int: Int] = [:]
    private var continuation: CheckedContinuation<Void, Error>?
    private var finished = false
    private var cancelled = false
    private var lastProgressReport = Date.distantPast
    private var lastSidecarSave = Date.distantPast
    private let lock = NSLock()

    init(
        url: URL,
        partURL: URL,
        expectedBytes: Int64,
        segmentCount: Int,
        headers: [String: String] = [:],
        onProgress: @escaping @Sendable (Int64) -> Void
    ) {
        self.url = url
        self.partURL = partURL
        self.sidecarURL = URL(fileURLWithPath: partURL.path + ".json")
        self.expectedBytes = expectedBytes
        self.requestedSegments = max(1, segmentCount)
        self.headers = headers
        self.onProgress = onProgress
        super.init()
    }

    static func sidecarURL(for partURL: URL) -> URL {
        URL(fileURLWithPath: partURL.path + ".json")
    }

    static func existingReceived(partURL: URL, expectedBytes: Int64) -> Int64 {
        guard let sidecar = loadSidecar(partURL: partURL),
              sidecar.expectedBytes == expectedBytes,
              FileManager.default.fileExists(atPath: partURL.path) else { return 0 }
        return min(sidecar.totalReceived, expectedBytes)
    }

    static func discardPartial(partURL: URL) {
        try? FileManager.default.removeItem(at: partURL)
        try? FileManager.default.removeItem(at: sidecarURL(for: partURL))
    }

    private static func loadSidecar(partURL: URL) -> Sidecar? {
        guard let data = try? Data(contentsOf: sidecarURL(for: partURL)),
              let sidecar = try? JSONDecoder().decode(Sidecar.self, from: data),
              sidecar.segmentStarts.count == sidecar.segmentEnds.count,
              sidecar.segmentStarts.count == sidecar.segmentReceived.count,
              !sidecar.segmentStarts.isEmpty else { return nil }
        return sidecar
    }

    func start() async throws {
        try prepare()
        if segments.allSatisfy({ $0.done }) {
            saveSidecar()
            onProgress(expectedBytes)
            return
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                continuation = cont
                let wasCancelled = cancelled
                lock.unlock()
                if wasCancelled {
                    finish(.failure(Failure.cancelled))
                    return
                }
                startTasks()
            }
        } onCancel: {
            self.cancel()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let session = self.session
        lock.unlock()
        session?.invalidateAndCancel()
        finish(.failure(Failure.cancelled))
    }

    private func prepare() throws {
        let fm = FileManager.default
        var sidecar = Self.loadSidecar(partURL: partURL)
        if let existing = sidecar, existing.expectedBytes != expectedBytes {
            sidecar = nil
        }
        let partSize = (try? fm.attributesOfItem(atPath: partURL.path))?[.size] as? NSNumber
        if partSize?.int64Value != expectedBytes {
            sidecar = nil
            if fm.fileExists(atPath: partURL.path) {
                try fm.removeItem(at: partURL)
            }
            fm.createFile(atPath: partURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: partURL)
            try handle.truncate(atOffset: UInt64(expectedBytes))
            try handle.close()
        }
        if sidecar == nil {
            let count = requestedSegments
            let segmentSize = (expectedBytes + Int64(count) - 1) / Int64(count)
            var starts: [Int64] = []
            var ends: [Int64] = []
            for i in 0..<count {
                let start = Int64(i) * segmentSize
                if start >= expectedBytes { break }
                starts.append(start)
                ends.append(min(expectedBytes, start + segmentSize) - 1)
            }
            sidecar = Sidecar(
                expectedBytes: expectedBytes,
                segmentStarts: starts,
                segmentEnds: ends,
                segmentReceived: Array(repeating: 0, count: starts.count)
            )
        }
        guard let resolved = sidecar else { throw Failure.incomplete }
        segments = resolved.segmentStarts.indices.map { i in
            let capacity = resolved.segmentEnds[i] - resolved.segmentStarts[i] + 1
            let received = min(max(0, resolved.segmentReceived[i]), capacity)
            return Segment(
                index: i,
                start: resolved.segmentStarts[i],
                end: resolved.segmentEnds[i],
                received: received,
                handle: nil
            )
        }
        saveSidecar()
    }

    private func startTasks() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        config.httpMaximumConnectionsPerHost = 8
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "coda.aistems.downloader.delegate"
        let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
        lock.lock()
        self.session = session
        let wasCancelled = cancelled
        lock.unlock()
        if wasCancelled {
            session.invalidateAndCancel()
            finish(.failure(Failure.cancelled))
            return
        }

        onProgress(segments.reduce(Int64(0)) { $0 + $1.received })
        for i in segments.indices where !segments[i].done {
            do {
                let handle = try FileHandle(forWritingTo: partURL)
                try handle.seek(toOffset: UInt64(segments[i].offset))
                segments[i].handle = handle
            } catch {
                finish(.failure(error))
                return
            }
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            for (field, value) in headers {
                request.setValue(value, forHTTPHeaderField: field)
            }
            request.setValue("bytes=\(segments[i].offset)-\(segments[i].end)", forHTTPHeaderField: "Range")
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            let task = session.dataTask(with: request)
            taskSegment[task.taskIdentifier] = i
            task.resume()
        }
    }

    private func saveSidecar() {
        let sidecar = Sidecar(
            expectedBytes: expectedBytes,
            segmentStarts: segments.map { $0.start },
            segmentEnds: segments.map { $0.end },
            segmentReceived: segments.map { $0.received }
        )
        if let data = try? JSONEncoder().encode(sidecar) {
            try? data.write(to: sidecarURL, options: .atomic)
        }
        lastSidecarSave = Date()
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let cont = continuation
        continuation = nil
        let session = self.session
        lock.unlock()

        lock.lock()
        saveSidecar()
        for i in segments.indices {
            try? segments[i].handle?.close()
            segments[i].handle = nil
        }
        lock.unlock()
        switch result {
        case .success:
            session?.finishTasksAndInvalidate()
        case .failure:
            session?.invalidateAndCancel()
        }
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        let index = taskSegment[dataTask.taskIdentifier]
        let segment = index.map { segments[$0] }
        let segmentCount = segments.count
        lock.unlock()
        guard let segment, let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            return
        }
        switch http.statusCode {
        case 206:
            completionHandler(.allow)
        case 200 where segmentCount == 1 && segment.received == 0:
            completionHandler(.allow)
        case 200:
            completionHandler(.cancel)
            finish(.failure(Failure.rangeUnsupported))
        case 416 where segment.done:
            completionHandler(.cancel)
        default:
            completionHandler(.cancel)
            finish(.failure(Failure.http(http.statusCode)))
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var reportTotal: Int64?
        var writeError: Error?
        lock.lock()
        if !finished, let index = taskSegment[dataTask.taskIdentifier],
           !segments[index].done, let handle = segments[index].handle {
            let remaining = segments[index].end - segments[index].offset + 1
            let chunk = data.count > remaining ? data.prefix(Int(remaining)) : data
            do {
                try handle.write(contentsOf: chunk)
                segments[index].received += Int64(chunk.count)
                let now = Date()
                if now.timeIntervalSince(lastSidecarSave) >= 1 {
                    saveSidecar()
                }
                if now.timeIntervalSince(lastProgressReport) >= 0.25 {
                    lastProgressReport = now
                    reportTotal = segments.reduce(Int64(0)) { $0 + $1.received }
                }
            } catch {
                writeError = error
            }
        }
        lock.unlock()
        if let writeError {
            finish(.failure(writeError))
        } else if let reportTotal {
            onProgress(reportTotal)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard let index = taskSegment.removeValue(forKey: task.taskIdentifier) else {
            lock.unlock()
            return
        }
        let wasCancelled = cancelled
        let segmentDone = segments[index].done
        let allDone = segments.allSatisfy { $0.done }
        let total = segments.reduce(Int64(0)) { $0 + $1.received }
        lock.unlock()

        if let error {
            if wasCancelled || (error as? URLError)?.code == .cancelled {
                finish(.failure(Failure.cancelled))
            } else {
                finish(.failure(error))
            }
            return
        }
        guard segmentDone else {
            finish(.failure(Failure.incomplete))
            return
        }
        if allDone {
            guard total == expectedBytes else {
                finish(.failure(Failure.incomplete))
                return
            }
            onProgress(expectedBytes)
            finish(.success(()))
        }
    }
}
