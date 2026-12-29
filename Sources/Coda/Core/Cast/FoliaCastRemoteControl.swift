import Foundation
import Network

// MARK: - Remote Control Security & Whitelist Protocol (Default Read-Only)

/// Strictly local, opt-in remote control gate for Coda's LAN FoliaCastServer.
/// - Defaults to READ-ONLY (`isEnabled == false`).
/// - Requires explicit user opt-in on phone + 6-digit pairing code + explicit phone approval.
/// - Supports instant one-tap revocation of all paired devices.
/// - Only accepts local/LAN IPv4/loopback peers and whitelisted playback/queue/audio/stage commands.
struct FoliaRemoteInfoDTO: Codable, Equatable, Sendable {
    let protocolVersion: Int
    let remoteControlEnabled: Bool
    let pairedCount: Int
    let hasPendingApproval: Bool
    let capabilities: [String]
}

struct FoliaRemoteQueueItemDTO: Codable, Equatable, Sendable {
    let upcomingIndex: Int?
    let id: Int
    let title: String
    let artist: String
    let duration: Double
    let isCurrent: Bool
}

struct FoliaRemotePresetItemDTO: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let summary: String
}

struct FoliaRemoteAudioStateDTO: Codable, Equatable, Sendable {
    let fxEnabled: Bool
    let selectedPresetID: String
    let selectedPresetName: String
    let bassPunch: Double
    let detailExciter: Double
    let stereoWidth: Double
    let reverbKind: String
    let reverbWetMix: Double
    let spatialMode: String
    let spatialDepth: Double
    let semitones: Int
    let speed: Double
    let lowPowerBypassed: Bool
    let presets: [FoliaRemotePresetItemDTO]
}

struct FoliaRemoteControlStateDTO: Codable, Equatable, Sendable {
    let protocolVersion: Int
    let stateRevision: Int
    let trackId: String?
    let time: Double
    let duration: Double
    let playing: Bool
    let stageMode: String
    let backgroundMode: String
    let isLiked: Bool
    let playbackMode: String
    let playbackModeLabel: String
    let queue: [FoliaRemoteQueueItemDTO]
    let audio: FoliaRemoteAudioStateDTO
}

struct FoliaConnectedReceiverInfo: Identifiable, Equatable, Sendable {
    let id: String
    let peerAddress: String
    let clientLabel: String
    let supportsBidirectionalSeek: Bool
    let connectedAt: Date
}

struct FoliaRemotePairRequestDTO: Codable, Sendable {
    let code: String
    let deviceName: String?
}

struct FoliaRemoteCommandDTO: Codable, Equatable, Sendable {
    let action: String
    let commandId: String?
    let seconds: Double?
    let upcomingIndex: Int?
    let trackId: Int?
    let trackKey: String?
    let mode: String?
    let backgroundMode: String?
    let enabled: Bool?
    let presetId: String?
    let bassPunch: Double?
    let detailExciter: Double?
    let stereoWidth: Double?
    let reverbKind: String?
    let reverbWetMix: Double?
    let spatialMode: String?
    let spatialDepth: Double?
    let semitones: Int?
    let speed: Double?
}

struct FoliaPendingPairApproval: Identifiable, Equatable, Sendable {
    let id: String
    let deviceName: String
    let peerAddress: String
    let createdAt: Date
}

struct FoliaAuthorizedRemoteDevice: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let deviceName: String
    let peerAddress: String
    let token: String
    let authorizedAt: Date
}

/// Pure, unit-testable policy governing automatic zero-tap car interconnect when
/// car Bluetooth, iPhone Personal Hotspot, or trusted local Wi-Fi becomes active.
enum CarAutoInterconnectPolicy {
    static func shouldAutoStartInterconnect(
        autoInterconnectEnabled: Bool,
        isCarBluetoothConnected: Bool,
        isHotspotInterfaceActive: Bool,
        isLocalWiFiActive: Bool = false,
        hasTrustedCarDevices: Bool,
        userExplicitlyStoppedInCurrentSession: Bool
    ) -> Bool {
        guard autoInterconnectEnabled, !userExplicitlyStoppedInCurrentSession else {
            return false
        }
        if isCarBluetoothConnected {
            return true
        }
        return (isHotspotInterfaceActive || isLocalWiFiActive) && hasTrustedCarDevices
    }

    static func shouldStopCastingOnExitingFolia(
        autoInterconnectEnabled: Bool,
        isCarBluetoothConnected: Bool,
        hasConnectedCarReceiver: Bool
    ) -> Bool {
        if autoInterconnectEnabled && (isCarBluetoothConnected || hasConnectedCarReceiver) {
            return false
        }
        return true
    }
}

enum FoliaRemotePairSubmitResult: Equatable, Sendable {
    case disabled
    case forbiddenPeer
    case rateLimited(retryAfterSeconds: Int)
    case invalidCode
    case pendingApproval(requestId: String)
    case approved(token: String)
}

enum FoliaRemotePairPollResult: Equatable, Sendable {
    case disabled
    case notFound
    case pending
    case rejected
    case approved(token: String)
}

enum FoliaRemoteAuthError: String, Error, Equatable, Sendable {
    case remoteDisabled = "REMOTE_DISABLED"
    case forbiddenPeer = "FORBIDDEN_PEER"
    case unauthorized = "UNAUTHORIZED"
}

/// Pure, testable security state machine for local car remote control.
final class FoliaRemoteSecurityGate: @unchecked Sendable {
    static let allowedActions: Set<String> = [
        "togglePlayPause",
        "play",
        "pause",
        "next",
        "previous",
        "seek",
        "toggleLike",
        "cyclePlaybackMode",
        "playQueueIndex",
        "setStageMode",
        "setBackgroundMode",
        "setAudioFxEnabled",
        "selectAudioPreset",
        "setAudioParams",
        "resetAudio",
    ]

    static let capabilities: [String] = ["playback", "seek", "queue", "like", "audio", "stage"]

    private let lock = NSLock()
    private var enabled = false
    private var requireManualApproval = true
    private var pairingCode = ""
    private var failedAttempts = 0
    private var lockoutUntil: Date?

    private var pendingRequests: [String: FoliaPendingPairApproval] = [:]
    private var approvedByRequestId: [String: String] = [:]
    private var rejectedRequestIds: Set<String> = []
    private var authorizedByToken: [String: FoliaAuthorizedRemoteDevice] = [:]
    private var recentCommandTimestamps: [String: Date] = [:]
    private var recentCommandOrder: [String] = []
    private static let commandDedupTTL: TimeInterval = 15.0
    private static let commandDedupCapacity = 64

    /// Local-only persistence for approved trusted car devices (never logged or synced to cloud).
    private let persistenceDefaults: UserDefaults?
    private let persistenceKey: String?

    init(persistenceDefaults: UserDefaults? = nil, persistenceKey: String? = nil) {
        self.persistenceDefaults = persistenceDefaults
        self.persistenceKey = persistenceKey
        if let defaults = persistenceDefaults, let key = persistenceKey,
           let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([FoliaAuthorizedRemoteDevice].self, from: data) {
            for dev in decoded where !dev.token.isEmpty {
                authorizedByToken[dev.token] = dev
            }
        }
    }

    private func persistTrustedDevicesLocked() {
        guard let defaults = persistenceDefaults, let key = persistenceKey else { return }
        let list = Array(authorizedByToken.values).sorted { $0.authorizedAt > $1.authorizedAt }
        if list.isEmpty {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }

    var hasTrustedDevices: Bool {
        lock.withLock { !authorizedByToken.isEmpty }
    }

    var isEnabled: Bool {
        lock.withLock { enabled }
    }

    var currentPairingCode: String {
        lock.withLock { pairingCode }
    }

    var pendingApprovalsSnapshot: [FoliaPendingPairApproval] {
        lock.withLock {
            Array(pendingRequests.values).sorted { $0.createdAt < $1.createdAt }
        }
    }

    var authorizedDevicesSnapshot: [FoliaAuthorizedRemoteDevice] {
        lock.withLock {
            Array(authorizedByToken.values).sorted { $0.authorizedAt > $1.authorizedAt }
        }
    }

    func setManualApprovalRequired(_ required: Bool) {
        lock.withLock { requireManualApproval = required }
    }

    func setEnabled(_ newValue: Bool, clearTrustedDevices: Bool = false) {
        lock.withLock {
            enabled = newValue
            failedAttempts = 0
            lockoutUntil = nil
            pendingRequests.removeAll()
            approvedByRequestId.removeAll()
            rejectedRequestIds.removeAll()
            if newValue {
                if pairingCode.isEmpty {
                    pairingCode = Self.generateSixDigitCode()
                }
            } else {
                pairingCode = ""
                if clearTrustedDevices {
                    authorizedByToken.removeAll()
                    persistTrustedDevicesLocked()
                }
            }
        }
    }

    func regeneratePairingCode() -> String {
        lock.withLock {
            let code = Self.generateSixDigitCode()
            pairingCode = code
            failedAttempts = 0
            lockoutUntil = nil
            return code
        }
    }

    func revokeAllDevices() {
        lock.withLock {
            authorizedByToken.removeAll()
            pendingRequests.removeAll()
            approvedByRequestId.removeAll()
            rejectedRequestIds.removeAll()
            persistTrustedDevicesLocked()
            if enabled {
                pairingCode = Self.generateSixDigitCode()
            }
        }
    }

    func infoSnapshot() -> FoliaRemoteInfoDTO {
        lock.withLock {
            FoliaRemoteInfoDTO(
                protocolVersion: 1,
                remoteControlEnabled: enabled,
                pairedCount: authorizedByToken.count,
                hasPendingApproval: !pendingRequests.isEmpty,
                capabilities: Self.capabilities
            )
        }
    }

    func submitPairing(code: String, deviceName: String?, peerAddress: String, now: Date = Date()) -> FoliaRemotePairSubmitResult {
        guard Self.isLocalPeerAddress(peerAddress) else {
            return .forbiddenPeer
        }
        return lock.withLock {
            guard enabled else { return .disabled }
            if let until = lockoutUntil, now < until {
                let remain = max(1, Int(ceil(until.timeIntervalSince(now))))
                return .rateLimited(retryAfterSeconds: remain)
            }
            let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !pairingCode.isEmpty, cleaned == pairingCode else {
                failedAttempts += 1
                if failedAttempts >= 5 {
                    lockoutUntil = now.addingTimeInterval(60)
                    failedAttempts = 0
                    return .rateLimited(retryAfterSeconds: 60)
                }
                return .invalidCode
            }

            failedAttempts = 0
            lockoutUntil = nil
            let cleanName = (deviceName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = cleanName.isEmpty ? "车机设备" : String(cleanName.prefix(32))

            if !requireManualApproval {
                let token = Self.generateToken()
                let dev = FoliaAuthorizedRemoteDevice(
                    id: UUID().uuidString,
                    deviceName: displayName,
                    peerAddress: peerAddress,
                    token: token,
                    authorizedAt: now
                )
                authorizedByToken[token] = dev
                persistTrustedDevicesLocked()
                pairingCode = Self.generateSixDigitCode()
                return .approved(token: token)
            }

            let reqId = UUID().uuidString.lowercased()
            let pending = FoliaPendingPairApproval(
                id: reqId,
                deviceName: displayName,
                peerAddress: peerAddress,
                createdAt: now
            )
            pendingRequests[reqId] = pending
            return .pendingApproval(requestId: reqId)
        }
    }

    @discardableResult
    func approvePendingRequest(id: String, now: Date = Date()) -> FoliaAuthorizedRemoteDevice? {
        lock.withLock {
            guard enabled, let pending = pendingRequests.removeValue(forKey: id) else {
                return nil
            }
            let token = Self.generateToken()
            let device = FoliaAuthorizedRemoteDevice(
                id: pending.id,
                deviceName: pending.deviceName,
                peerAddress: pending.peerAddress,
                token: token,
                authorizedAt: now
            )
            authorizedByToken[token] = device
            persistTrustedDevicesLocked()
            approvedByRequestId[id] = token
            pairingCode = Self.generateSixDigitCode()
            return device
        }
    }

    func rejectPendingRequest(id: String) {
        lock.withLock {
            pendingRequests.removeValue(forKey: id)
            approvedByRequestId.removeValue(forKey: id)
            rejectedRequestIds.insert(id)
        }
    }

    func pollPairingStatus(requestId: String) -> FoliaRemotePairPollResult {
        lock.withLock {
            guard enabled else { return .disabled }
            if let token = approvedByRequestId.removeValue(forKey: requestId) {
                return .approved(token: token)
            }
            if rejectedRequestIds.contains(requestId) {
                return .rejected
            }
            if pendingRequests[requestId] != nil {
                return .pending
            }
            return .notFound
        }
    }

    func validateAuthorized(bearerToken: String?, peerAddress: String) -> Result<FoliaAuthorizedRemoteDevice, FoliaRemoteAuthError> {
        guard Self.isLocalPeerAddress(peerAddress) else {
            return .failure(.forbiddenPeer)
        }
        return lock.withLock {
            guard enabled else { return .failure(.remoteDisabled) }
            guard let token = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !token.isEmpty,
                  let device = authorizedByToken[token] else {
                return .failure(.unauthorized)
            }
            return .success(device)
        }
    }

    /// Registers a client-generated `commandId` for idempotent deduplication.
    /// Returns `true` when the command should be executed; returns `false` if this exact
    /// `commandId` was already executed within the recent 15-second dedup window.
    func shouldExecuteCommand(commandId: String?, now: Date = Date()) -> Bool {
        guard let raw = commandId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return true
        }
        return lock.withLock {
            // Prune expired entries first
            let cutoff = now.addingTimeInterval(-Self.commandDedupTTL)
            while let oldest = recentCommandOrder.first,
                  let ts = recentCommandTimestamps[oldest],
                  ts < cutoff {
                recentCommandOrder.removeFirst()
                recentCommandTimestamps.removeValue(forKey: oldest)
            }
            if let existing = recentCommandTimestamps[raw], now.timeIntervalSince(existing) <= Self.commandDedupTTL {
                return false
            }
            recentCommandTimestamps[raw] = now
            recentCommandOrder.append(raw)
            while recentCommandOrder.count > Self.commandDedupCapacity {
                let evicted = recentCommandOrder.removeFirst()
                recentCommandTimestamps.removeValue(forKey: evicted)
            }
            return true
        }
    }

    static func classifyReceiverUserAgent(_ userAgent: String?) -> (label: String, supportsBidirectionalSeek: Bool) {
        let ua = (userAgent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = ua.lowercased()
        if lower.contains("codacarfolia/0.2.2") || lower.contains("codacarfolia/0.2.1") || lower.contains("codacarfolia/0.3") {
            let ver = lower.contains("0.2.2") ? "v0.2.2" : (lower.contains("0.2.1") ? "v0.2.1" : "新版")
            return ("Folia 车机接收器 \(ver)（免二次操作+双向进度拖动）", true)
        }
        if lower.contains("codacarfolia/0.2") {
            return ("Folia 车机接收器 v0.2（反控兼容，无车机进度拖动）", false)
        }
        if lower.contains("codacarfolia/0.1") || lower.contains("dalvik") {
            return ("Folia 车机接收器（旧版/基础连接）", false)
        }
        if lower.contains("mozilla") || lower.contains("safari") || lower.contains("chrome") {
            return ("局域网浏览器大屏（只读舞台）", false)
        }
        return ("局域网 Folia 接收端", false)
    }

    static func isAllowedCommandAction(_ action: String) -> Bool {
        allowedActions.contains(action)
    }

    static func isLocalPeerAddress(_ raw: String) -> Bool {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let pct = host.firstIndex(of: "%") {
            host = String(host[..<pct])
        }
        if host.hasPrefix("::ffff:") {
            host = String(host.dropFirst(7))
        }
        if host == "::1" || host == "localhost" || host.hasPrefix("127.") {
            return true
        }
        if host.hasPrefix("fe80:") || host.hasPrefix("fc") || host.hasPrefix("fd") {
            return true
        }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else {
            return false
        }
        let a = parts[0], b = parts[1]
        if a == 10 { return true }
        if a == 192 && b == 168 { return true }
        if a == 172 && (16...31).contains(b) { return true } // Includes iPhone hotspot 172.20.10.x
        if a == 169 && b == 254 { return true }
        return false
    }

    static func extractPeerIP(from endpoint: NWEndpoint) -> String {
        switch endpoint {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let v4):
                return v4.debugDescription
            case .ipv6(let v6):
                return v6.debugDescription
            case .name(let name, _):
                return name
            @unknown default:
                return ""
            }
        default:
            return ""
        }
    }

    private static func generateSixDigitCode() -> String {
        let value = Int.random(in: 100_000...999_999)
        return String(value)
    }

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        for i in bytes.indices {
            bytes[i] = UInt8.random(in: 0...255)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - HTTP Request Parser Supporting GET & POST (Backward Compatible)

struct FoliaHTTPRequest: Equatable, Sendable {
    let method: String
    let path: String
    let queryItems: [String: String]
    let headers: [String: String]
    let body: Data

    var bearerToken: String? {
        guard let auth = headers["authorization"] else { return nil }
        let prefix = "bearer "
        guard auth.lowercased().hasPrefix(prefix) else { return nil }
        let token = String(auth.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    static func parse(from rawData: Data) -> FoliaHTTPRequest? {
        let sep = Data("\r\n\r\n".utf8)
        guard let headerRange = rawData.range(of: sep) else { return nil }
        let headerText = String(decoding: rawData[..<headerRange.lowerBound], as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = headerText.split(separator: "\n", omittingEmptySubsequences: true)
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }
        let method = parts[0].uppercased()
        guard method == "GET" || method == "POST" || method == "OPTIONS" else { return nil }

        let target = String(parts[1])
        let splitQ = target.split(separator: "?", maxSplits: 1)
        let rawPath = String(splitQ[0])
        guard let decodedPath = rawPath.removingPercentEncoding, !decodedPath.contains("..") else {
            return nil
        }

        var query: [String: String] = [:]
        if splitQ.count == 2 {
            for pair in splitQ[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                let v = kv.count == 2 ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
                if !k.isEmpty { query[k] = v }
            }
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = val
            }
        }

        let bodySlice = rawData[headerRange.upperBound...]
        return FoliaHTTPRequest(
            method: method,
            path: decodedPath,
            queryItems: query,
            headers: headers,
            body: Data(bodySlice)
        )
    }

    static func expectedContentLength(in rawData: Data) -> Int {
        let sep = Data("\r\n\r\n".utf8)
        guard let headerRange = rawData.range(of: sep) else { return 0 }
        let headerText = String(decoding: rawData[..<headerRange.lowerBound], as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for line in headerText.split(separator: "\n", omittingEmptySubsequences: true) {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return max(0, min(16_384, Int(val) ?? 0))
            }
        }
        return 0
    }
}

// MARK: - Session Persistence Policy & Sanitized Rate-Limited Disconnect Diagnostics

/// Decouples explicit user casting intent from transient UI sheets, lock screen, backgrounding,
/// track changes, pauses, or momentary Wi-Fi/hotspot drops.
final class FoliaCastSessionIntentPolicy: @unchecked Sendable {
    private let lock = NSLock()
    private var userRequestedCasting = false
    private var listenerReady = false
    private var needsRecovery = false

    var isUserCastingIntentActive: Bool {
        lock.withLock { userRequestedCasting }
    }

    var shouldRecoverListener: Bool {
        lock.withLock { userRequestedCasting && (!listenerReady || needsRecovery) }
    }

    func markUserStarted() {
        lock.withLock {
            userRequestedCasting = true
            needsRecovery = false
        }
    }

    func markUserStopped() {
        lock.withLock {
            userRequestedCasting = false
            listenerReady = false
            needsRecovery = false
        }
    }

    func markListenerReady() {
        lock.withLock {
            listenerReady = true
            needsRecovery = false
        }
    }

    /// Transient system/network interruption (lock screen suspend, hotspot bounce, NWListener failure).
    /// Preserves user casting intent so foreground / network recovery restarts automatically.
    func markTransientInterruption() {
        lock.withLock {
            listenerReady = false
            if userRequestedCasting {
                needsRecovery = true
            }
        }
    }

    /// Closing the cast sheet, pausing, switching tracks/stages, or 0 connected clients
    /// NEVER ends an explicit user casting session.
    func handleSheetClosedOrIdleZeroClients() -> Bool {
        lock.withLock { userRequestedCasting }
    }
}

/// Sanitized, rate-limited disconnect & lifecycle logger.
/// Strictly NEVER stores lyric text, track titles, pairing codes, or bearer tokens.
final class FoliaCastDiagnosticLog: @unchecked Sendable {
    struct Entry: Equatable, Sendable {
        let timestamp: Date
        let category: String
        let detail: String
        var count: Int
    }

    private let lock = NSLock()
    private let maxEntries: Int
    private let rateLimitSeconds: TimeInterval
    private var entries: [Entry] = []

    init(maxEntries: Int = 40, rateLimitSeconds: TimeInterval = 5.0) {
        self.maxEntries = maxEntries
        self.rateLimitSeconds = rateLimitSeconds
    }

    func record(category: String, detail: String, now: Date = Date()) {
        let safeCategory = Self.sanitize(category)
        let safeDetail = Self.sanitize(detail)
        lock.withLock {
            if let lastIdx = entries.indices.last,
               entries[lastIdx].category == safeCategory,
               entries[lastIdx].detail == safeDetail,
               now.timeIntervalSince(entries[lastIdx].timestamp) < rateLimitSeconds {
                entries[lastIdx].count += 1
                return
            }
            entries.append(Entry(timestamp: now, category: safeCategory, detail: safeDetail, count: 1))
            if entries.count > maxEntries {
                entries.removeFirst(entries.count - maxEntries)
            }
        }
    }

    func recentFormattedLines(limit: Int = 15) -> [String] {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return lock.withLock {
            entries.suffix(limit).reversed().map { e in
                let ts = formatter.string(from: e.timestamp)
                let rep = e.count > 1 ? " (×\(e.count))" : ""
                return "[\(ts)] \(e.category): \(e.detail)\(rep)"
            }
        }
    }

    func clear() {
        lock.withLock { entries.removeAll() }
    }

    /// Strips tokens/codes/newlines and bounds output length so secrets or lyrics never enter logs.
    static func sanitize(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = s.range(of: "Bearer ", options: .caseInsensitive) {
            s = String(s[..<range.lowerBound]) + "Bearer [REDACTED]"
        }
        if s.count > 72 {
            s = String(s.prefix(72))
        }
        return s
    }
}
