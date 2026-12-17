import Foundation
import os.log

/// One imported LX Music custom-source script.
struct CustomSource: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var summary: String
    var version: String
    var author: String
    var homepage: String
    var script: String
    /// Where an online import came from, for re-downloading.
    var sourceURL: String?
    var isEnabled: Bool
    var importedAt: Date
    /// Platforms and tiers from the last successful load, shown before loading again.
    var capabilities: [String: [String]]?
    /// Last successful end-to-end latency probe in milliseconds (persisted for speed-priority ranking).
    var lastLatencyMs: Int? = nil

    var info: [String: String] {
        ["name": name, "description": summary, "version": version, "author": author,
         "homepage": homepage, "rawScript": script]
    }
}

/// The user's imported audio sources: stored in Application Support, tried in
/// list order before the built-in platforms. Scripts are evaluated only when a
/// track needs them or the settings page is open.
@MainActor
final class CustomSourceStore: ObservableObject {
    static let shared = CustomSourceStore()

    enum Status: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    enum Latency: Equatable {
        case measuring
        case measured(milliseconds: Int)
        case failed(String)
    }

    enum ImportError: LocalizedError {
        case empty, tooLarge, notScript, invalidURL, download(Int)

        var errorDescription: String? {
            switch self {
            case .empty: return String(localized: "文件为空")
            case .tooLarge: return String(localized: "脚本超过 5 MB")
            case .notScript: return String(localized: "不是有效的音源脚本")
            case .invalidURL: return String(localized: "请输入 http 或 https 链接")
            case .download(let status): return String(localized: "下载失败（HTTP \(status)）")
            }
        }
    }

    static let maximumScriptSize = 5 * 1024 * 1024
    private static let log = Logger(subsystem: "wow.caicai.coda", category: "custom-source")

    @Published private(set) var sources: [CustomSource] = []
    @Published private(set) var statuses: [String: Status] = [:]
    @Published private(set) var updateNotices: [String: LXScriptRuntime.UpdateNotice] = [:]

    /// Last latency check of each loaded script; not stored.
    @Published private(set) var latencies: [String: Latency] = [:]

    private var measurements: [String: Task<Void, Never>] = [:]
    private var runtimes: [String: LXScriptRuntime] = [:]
    /// Finishes only once the runtime is registered, so every waiter can use it.
    private var loading: [String: (token: UUID, task: Task<LXScriptRuntime.Capabilities, Error>)] = [:]
    private var idleUnloadTask: Task<Void, Never>?
    private static let idleRuntimeTimeout: Duration = .seconds(300)
    private let fileURL: URL

    nonisolated static var bundledStudioSourcesURL: URL? {
        let bundle = Bundle.main.url(forResource: "Coda_CodaCore", withExtension: "bundle").flatMap(Bundle.init(url:)) ?? .module
        return bundle.url(forResource: "LXStudioSources", withExtension: "json")
    }

    nonisolated static var bundledFreeSourcesURL: URL? {
        let bundle = Bundle.main.url(forResource: "Coda_CodaCore", withExtension: "bundle").flatMap(Bundle.init(url:)) ?? .module
        return bundle.url(forResource: "LXFreeSources", withExtension: "json")
    }

    nonisolated static var bundledCatalogSourcesURL: URL? {
        let bundle = Bundle.main.url(forResource: "Coda_CodaCore", withExtension: "bundle").flatMap(Bundle.init(url:)) ?? .module
        return bundle.url(forResource: "LXCatalog", withExtension: "json")
    }

    struct BundledFreeCatalog: Codable {
        let sources: [CustomSource]
        let preferredNames: [String]
    }

    private convenience init() {
        let file = CodaDirectories.applicationSupport("CustomSources").appendingPathComponent("sources.json")
        self.init(
            fileURL: file,
            catalogURL: Self.bundledCatalogSourcesURL,
            freeSourcesURL: Self.bundledFreeSourcesURL,
            studioSourcesURL: Self.bundledStudioSourcesURL
        )
    }

    init(
        fileURL: URL,
        catalogURL: URL? = nil,
        freeSourcesURL: URL? = nil,
        studioSourcesURL: URL? = nil
    ) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([CustomSource].self, from: data) {
            sources = Self.enabledFirst(stored)
        }
        importBundledCatalogIfNeeded(studioSourcesURL, markerName: "lx-studio-20261214.installed")
        importBundledFreeCatalogIfNeeded(freeSourcesURL, markerName: "lx-free-restore-20261215.installed")
        importBundledCatalogIfNeeded(catalogURL, markerName: "lx-catalog-restore-20261215.installed")
    }

    private func importBundledFreeCatalogIfNeeded(_ catalogURL: URL?, markerName: String) {
        let marker = fileURL.deletingLastPathComponent().appendingPathComponent(markerName)
        guard let catalogURL, !FileManager.default.fileExists(atPath: marker.path) else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let payload = try JSONDecoder().decode(BundledFreeCatalog.self, from: Data(contentsOf: catalogURL))
            for item in payload.sources where !sources.contains(where: { $0.id == item.id || $0.name == item.name }) {
                sources.append(item)
            }
            sources = Self.enabledFirst(sources)
            try JSONEncoder().encode(sources).write(to: fileURL, options: .atomic)
            try Data().write(to: marker, options: .atomic)
        } catch {
            Self.log.error("free catalog import failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func importBundledCatalogIfNeeded(_ catalogURL: URL?, markerName: String) {
        let marker = fileURL.deletingLastPathComponent().appendingPathComponent(markerName)
        guard let catalogURL, !FileManager.default.fileExists(atPath: marker.path) else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let catalog = try JSONDecoder().decode([CustomSource].self, from: Data(contentsOf: catalogURL))
            for item in catalog where !sources.contains(where: { $0.id == item.id || $0.name == item.name }) {
                sources.append(item)
            }
            sources = Self.enabledFirst(sources)
            try JSONEncoder().encode(sources).write(to: fileURL, options: .atomic)
            try Data().write(to: marker, options: .atomic)
        } catch {
            Self.log.error("studio catalog import failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Enabled sources first, each group keeping its relative order.
    private static func enabledFirst(_ sources: [CustomSource]) -> [CustomSource] {
        sources.filter(\.isEnabled) + sources.filter { !$0.isEnabled }
    }

    var enabledSources: [CustomSource] { sources.filter(\.isEnabled) }
    var hasEnabledSources: Bool { sources.contains(where: \.isEnabled) }

    // MARK: - Import

    /// Imports a script file; an existing source with the same name is replaced.
    @discardableResult
    func importScript(_ data: Data, fileName: String, sourceURL: String? = nil) async throws -> CustomSource {
        guard !data.isEmpty else { throw ImportError.empty }
        guard data.count <= Self.maximumScriptSize else { throw ImportError.tooLarge }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw ImportError.notScript
        }
        let source = try upsert(script: text, fallbackName: (fileName as NSString).deletingPathExtension, sourceURL: sourceURL)
        RunLog.info(.source, "导入音源 \(source.name) \(source.version)（\(sourceURL == nil ? "本地文件" : "在线链接")）")
        _ = try? await capabilities(of: source.id)
        return source
    }

    /// Adds or replaces (by name) a source without loading it.
    @discardableResult
    private func upsert(script text: String, fallbackName: String, sourceURL: String?,
                        isEnabled: Bool? = nil, matchingID: String? = nil) throws -> CustomSource {
        guard !text.isEmpty else { throw ImportError.empty }
        guard text.utf8.count <= Self.maximumScriptSize else { throw ImportError.tooLarge }
        guard text.contains("lx") else { throw ImportError.notScript }
        let header = Self.header(of: text)
        let name = header["name"].flatMap { $0.isEmpty ? nil : $0 } ?? (fallbackName.isEmpty ? String(localized: "未命名音源") : fallbackName)
        let existing = sources.firstIndex { item in
            matchingID.map { $0 == item.id } ?? (item.name == String(name.prefix(48)))
        }
        let source = CustomSource(
            id: existing.map { sources[$0].id } ?? UUID().uuidString,
            name: String(name.prefix(48)),
            summary: String((header["description"] ?? "").prefix(200)),
            version: String((header["version"] ?? "").prefix(24)),
            author: String((header["author"] ?? "").prefix(48)),
            homepage: String((header["homepage"] ?? "").prefix(200)),
            script: text,
            sourceURL: sourceURL,
            isEnabled: isEnabled ?? existing.map { sources[$0].isEnabled } ?? true,
            importedAt: Date(),
            capabilities: nil,
            lastLatencyMs: existing.flatMap { sources[$0].lastLatencyMs })
        if let existing {
            sources[existing] = source
        } else {
            sources.append(source)
        }
        sources = Self.enabledFirst(sources)
        unload(source.id)
        save()
        return source
    }

    func repositorySource(repo: String, path: String) -> CustomSource? {
        sources.first { item in
            guard let address = item.sourceURL, let url = URL(string: address),
                  url.host?.lowercased() == "raw.githubusercontent.com" else { return false }
            let parts = url.pathComponents.dropFirst()
            return parts.count >= 4 && parts.prefix(2).joined(separator: "/").lowercased() == repo &&
                parts.dropFirst(3).joined(separator: "/") == path
        }
    }

    @discardableResult
    func applyRepositoryScript(_ script: String, repo: String, path: String, url: URL) throws -> Bool {
        let header = Self.header(of: script)
        guard let name = header["name"], !name.isEmpty, script.contains("lx") else { return false }
        let previous = repositorySource(repo: repo, path: path)
        if sources.contains(where: { $0.name == String(name.prefix(48)) && $0.id != previous?.id }) { return false }
        try upsert(script: script, fallbackName: name, sourceURL: url.absoluteString,
                   isEnabled: previous?.isEnabled ?? false, matchingID: previous?.id)
        return true
    }

    func importOnline(_ address: String) async throws -> CustomSource {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { throw ImportError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ImportError.download(http.statusCode)
        }
        return try await importScript(data, fileName: url.lastPathComponent, sourceURL: url.absoluteString)
    }

    /// Reads `@name`, `@version` and similar tags from the leading comment block.
    nonisolated static func header(of script: String) -> [String: String] {
        guard let start = script.range(of: "/*"), let end = script.range(of: "*/", range: start.upperBound..<script.endIndex),
              script[script.startIndex..<start.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return [:] }
        var fields: [String: String] = [:]
        for line in script[start.upperBound..<end.lowerBound].split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "* \t!"))
            guard trimmed.hasPrefix("@") else { continue }
            let parts = trimmed.dropFirst().split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let key = parts.first, fields[String(key)] == nil else { continue }
            fields[String(key)] = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
        }
        return fields
    }

    // MARK: - Editing

    func setEnabled(_ id: String, _ enabled: Bool) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        RunLog.info(.source, "\(enabled ? "启用" : "停用")音源 \(sources[index].name)")
        sources[index].isEnabled = enabled
        sources = Self.enabledFirst(sources)
        if !enabled { unload(id) }
        save()
    }

    func rename(_ id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[index].name = String(trimmed.prefix(48))
        save()
    }

    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        sources.move(fromOffsets: offsets, toOffset: destination)
        save()
    }

    func remove(_ id: String) {
        if let source = sources.first(where: { $0.id == id }) { RunLog.info(.source, "删除音源 \(source.name)") }
        unload(id)
        sources.removeAll { $0.id == id }
        statuses[id] = nil
        updateNotices[id] = nil
        save()
    }

    func reload(_ id: String) async {
        if let source = sources.first(where: { $0.id == id }) { RunLog.info(.source, "重新载入音源 \(source.name)") }
        unload(id)
        _ = try? await capabilities(of: id)
    }

    /// Loads every enabled script so the settings page can show what each offers.
    func loadEnabled() async {
        await withTaskGroup(of: Void.self) { group in
            for source in enabledSources where runtimes[source.id] == nil && loading[source.id] == nil {
                group.addTask { _ = try? await self.capabilities(of: source.id) }
            }
        }
    }

    // MARK: - Latency & Speed-Priority Sorting

    var isMeasuringLatency: Bool { latencies.values.contains(.measuring) }

    /// Whether any enabled source has a live or persisted latency reading that can be sorted on.
    var hasSortableLatencies: Bool {
        enabledSources.contains { source in
            if case .measured = latencies[source.id] { return true }
            if case .failed = latencies[source.id] { return true }
            return source.lastLatencyMs != nil
        }
    }

    /// The ID of the fastest successfully measured enabled source (for UI badge highlighting).
    var fastestEnabledSourceID: String? {
        var best: (id: String, ms: Int)?
        for source in enabledSources {
            guard let ms = effectiveLatencyMs(for: source) else { continue }
            if best == nil || ms < best!.ms {
                best = (source.id, ms)
            }
        }
        return best?.id
    }

    /// Returns the live measured latency, or persisted `lastLatencyMs` when not currently failed.
    func effectiveLatencyMs(for source: CustomSource) -> Int? {
        switch latencies[source.id] {
        case .measured(let ms): return ms
        case .failed: return nil
        case .measuring, nil: return source.lastLatencyMs
        }
    }

    /// Playback ranking bonus so lower-latency verified sources genuinely win priority.
    func speedPriorityBonus(for id: String) -> Double {
        if let live = latencies[id] {
            switch live {
            case .measured(let ms):
                return Self.latencyScoreBonus(milliseconds: ms)
            case .failed:
                return -15
            case .measuring:
                break
            }
        }
        if let persisted = sources.first(where: { $0.id == id })?.lastLatencyMs {
            return Self.latencyScoreBonus(milliseconds: persisted)
        }
        return 0
    }

    nonisolated static func latencyScoreBonus(milliseconds: Int) -> Double {
        switch milliseconds {
        case ..<300: return 12
        case ..<700: return 8
        case ..<1500: return 4
        default: return 0
        }
    }

    /// Pure deterministic speed-priority sort:
    /// Enabled sources first (fastest live/persisted latency ascending -> unmeasured -> failed),
    /// followed by disabled sources in their original relative order.
    nonisolated static func sortedByLatency(
        _ sources: [CustomSource],
        latencies: [String: Latency]
    ) -> [CustomSource] {
        let indexed = Array(sources.enumerated())
        let enabled = indexed.filter { $0.element.isEnabled }
        let disabled = indexed.filter { !$0.element.isEnabled }.map(\.element)

        func rankKey(for item: (offset: Int, element: CustomSource)) -> (Int, Int, Int) {
            let source = item.element
            if let live = latencies[source.id] {
                switch live {
                case .measured(let ms):
                    return (0, ms, item.offset)
                case .failed:
                    return (3, Int.max, item.offset)
                case .measuring:
                    if let saved = source.lastLatencyMs {
                        return (1, saved, item.offset)
                    }
                    return (2, Int.max, item.offset)
                }
            }
            if let saved = source.lastLatencyMs {
                return (1, saved, item.offset)
            }
            return (2, Int.max, item.offset)
        }

        let orderedEnabled = enabled
            .sorted { rankKey(for: $0) < rankKey(for: $1) }
            .map(\.element)
        return orderedEnabled + disabled
    }

    /// Reorders enabled sources fastest-first using current/persisted latencies and persists the new priority.
    @discardableResult
    func sortByLatency(notify: Bool = true) -> Int {
        let reordered = Self.sortedByLatency(sources, latencies: latencies)
        let measuredCount = enabledSources.filter { effectiveLatencyMs(for: $0) != nil }.count
        if reordered.map(\.id) != sources.map(\.id) {
            sources = reordered
            save()
        }
        if notify {
            if let fastest = enabledSources.first, let ms = effectiveLatencyMs(for: fastest) {
                RunLog.info(.source, "已按延迟排序 \(measuredCount) 个音源，当前最快：\(fastest.name)（\(ms) ms）")
                ToastCenter.shared.show("已按延迟排序 · 最快「\(fastest.name)」\(ms) ms")
            } else {
                ToastCenter.shared.show("未检测到可用音源，请检查网络或音源脚本")
            }
        }
        return measuredCount
    }

    /// Measures every enabled script. Only runs when the user asks: each check
    /// is a real request to the script's service.
    func measureLatencies() {
        for source in enabledSources { measureLatency(source.id) }
    }

    /// Concurrently probes all enabled sources and automatically sorts them fastest-first upon completion.
    func measureLatenciesAndSort() {
        let targets = enabledSources.map(\.id)
        guard !targets.isEmpty else { return }
        let tasks = targets.compactMap { measureLatency($0) }
        Task { @MainActor [weak self] in
            for task in tasks {
                await task.value
            }
            guard let self else { return }
            self.sortByLatency(notify: true)
        }
    }

    @discardableResult
    func measureLatency(_ id: String) -> Task<Void, Never>? {
        if let running = measurements[id] { return running }
        guard sources.contains(where: { $0.id == id && $0.isEnabled }) else { return nil }
        latencies[id] = .measuring
        let task = Task {
            let result: Latency
            do {
                let (runtime, capabilities) = try await runtime(for: id)
                result = .measured(milliseconds: try await CustomAudioSource.measureLatency(runtime: runtime, capabilities: capabilities))
            } catch {
                result = .failed(PlaybackFailure.describe(error))
            }
            // Cancelled when the script was unloaded, so the result is stale.
            guard !Task.isCancelled else { return }
            measurements[id] = nil
            latencies[id] = result
            if let idx = sources.firstIndex(where: { $0.id == id }) {
                switch result {
                case .measured(let ms):
                    sources[idx].lastLatencyMs = ms
                    save()
                case .failed:
                    if sources[idx].lastLatencyMs != nil {
                        sources[idx].lastLatencyMs = nil
                        save()
                    }
                case .measuring:
                    break
                }
            }
        }
        measurements[id] = task
        return task
    }

    // MARK: - Runtimes

    /// The loaded runtime and its declared platforms, loading the script on first use.
    func runtime(for id: String) async throws -> (LXScriptRuntime, LXScriptRuntime.Capabilities) {
        scheduleIdleUnload()
        let capabilities = try await capabilities(of: id)
        guard let runtime = runtimes[id] else { throw LXScriptRuntime.RuntimeError.notLoaded }
        scheduleIdleUnload()
        return (runtime, capabilities)
    }

    private func scheduleIdleUnload() {
        idleUnloadTask?.cancel()
        idleUnloadTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.idleRuntimeTimeout) }
            catch { return }
            guard !Task.isCancelled, let self else { return }
            self.idleUnloadTask = nil
            guard self.loading.isEmpty, self.measurements.isEmpty else {
                self.scheduleIdleUnload()
                return
            }
            for id in Array(self.runtimes.keys) {
                self.runtimes.removeValue(forKey: id)?.close()
                if self.statuses[id] == .ready {
                    self.statuses[id] = .idle
                }
            }
        }
    }

    @discardableResult
    private func capabilities(of id: String) async throws -> LXScriptRuntime.Capabilities {
        if let pending = loading[id] { return try await pending.task.value }
        guard let source = sources.first(where: { $0.id == id }) else { throw LXScriptRuntime.RuntimeError.notLoaded }
        if runtimes[id] != nil { return source.capabilities ?? [:] }

        let runtime = LXScriptRuntime(name: source.name)
        runtime.onUpdateNotice = { [weak self] notice in
            Task { @MainActor in self?.updateNotices[id] = notice }
        }
        statuses[id] = .loading
        let token = UUID()
        let task = Task { try await self.load(source, into: runtime, token: token) }
        loading[id] = (token, task)
        return try await task.value
    }

    private func load(_ source: CustomSource, into runtime: LXScriptRuntime, token: UUID) async throws -> LXScriptRuntime.Capabilities {
        let id = source.id
        do {
            let capabilities = try await runtime.load(script: source.script, info: source.info)
            // A newer import, reload or removal replaced this load while it ran.
            guard loading[id]?.token == token else { throw LXScriptRuntime.RuntimeError.notLoaded }
            loading[id] = nil
            runtimes[id] = runtime
            statuses[id] = capabilities.isEmpty ? .failed(String(localized: "脚本没有声明可用的平台")) : .ready
            if capabilities.isEmpty {
                RunLog.warning(.source, "音源 \(source.name) 已加载，但没有声明可用的平台")
            } else {
                RunLog.info(.source, "音源 \(source.name) 已加载：\(capabilities.keys.sorted().joined(separator: "、"))")
                // Tiers in words Coda does not know are never asked: say which, to add them.
                let unknown = Set(capabilities.values.flatMap(LXQualityToken.unknown)).sorted()
                if !unknown.isEmpty {
                    RunLog.info(.source, "音源 \(source.name) 声明了未识别的音质：\(unknown.joined(separator: "、"))")
                }
            }
            if let index = sources.firstIndex(where: { $0.id == id }), sources[index].capabilities != capabilities {
                sources[index].capabilities = capabilities
                save()
            }
            return capabilities
        } catch {
            runtime.close()
            if loading[id]?.token == token {
                loading[id] = nil
                statuses[id] = .failed(error.localizedDescription)
            }
            Self.log.error("load script=\(source.name, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            RunLog.error(.source, "音源 \(source.name) 加载失败：\(RunLog.describe(error))")
            throw error
        }
    }

    private func unload(_ id: String) {
        measurements.removeValue(forKey: id)?.cancel()
        latencies[id] = nil
        loading[id]?.task.cancel()
        loading[id] = nil
        runtimes.removeValue(forKey: id)?.close()
        statuses[id] = .idle
        updateNotices[id] = nil
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(sources)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Self.log.error("save error=\(error.localizedDescription, privacy: .public)")
        }
    }
}
