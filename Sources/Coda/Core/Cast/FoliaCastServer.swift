import Combine
import CoreImage
import Darwin
import Foundation
import Network
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Nearby Cast Device Model

struct FoliaCastDevice: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable {
        case airPlay
        case chromecast
        case dlnaTV

        var label: String {
            switch self {
            case .airPlay: return "AirPlay / 智能电视（支持屏幕镜像或浏览器投屏）"
            case .chromecast: return "Chromecast / Google TV（同网浏览器大屏同步）"
            case .dlnaTV: return "智能电视 / 局域网大屏（浏览器全屏同步）"
            }
        }

        var icon: String {
            switch self {
            case .airPlay: return "airplayvideo"
            case .chromecast: return "tv.badge.wifi"
            case .dlnaTV: return "tv"
            }
        }

        var guideText: String {
            switch self {
            case .airPlay:
                return "推荐在电视浏览器打开下方地址全屏同步动态歌词；也可下拉控制中心点「屏幕镜像」整屏投射（系统隔空播放按钮仅切音频，不投画面）"
            case .chromecast:
                return "在电视或同 Wi-Fi 设备浏览器打开下方投屏地址，点击「全屏」即可与当前歌曲 1:1 实时同步"
            case .dlnaTV:
                return "在电视内置浏览器输入或扫码打开下方投屏地址，点击「全屏」即可同步渲染 19 套动态歌词"
            }
        }
    }

    let id: String
    let name: String
    let kind: Kind
    let detail: String
}

// MARK: - Dedicated Network Engine (NWListener HTTP + SSE, Zero Overhead When Off)

/// Dedicated LAN HTTP + SSE + Opt-in Car Remote Control network engine.
/// Internal visibility enables real localhost TCP integration testing against the Android Folia client.
final class FoliaCastNetworkEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "wow.caicai.coda.folia-cast-server", qos: .userInitiated)
    private var listener: NWListener?
    private var sseClients: [ObjectIdentifier: NWConnection] = [:]
    private var sseReceiverInfo: [ObjectIdentifier: FoliaConnectedReceiverInfo] = [:]
    private var heartbeatTimer: DispatchSourceTimer?

    private var stateJSON: String = "{}"
    private var controlStateJSON: String = "{}"
    private var lastClockJSON: String = "{\"time\":0,\"playing\":false,\"rate\":1,\"duration\":0,\"bands\":[0,0,0,0,0,0]}"
    private var coverJPEG: Data?
    private var fontData: Data?
    private var fontMime: String = "font/ttf"

    let remoteGate: FoliaRemoteSecurityGate
    let diagnosticLog = FoliaCastDiagnosticLog()

    init(remoteGate: FoliaRemoteSecurityGate = FoliaRemoteSecurityGate()) {
        self.remoteGate = remoteGate
    }

    var onReady: ((UInt16) -> Void)?
    var onInterrupted: ((String) -> Void)?
    var onFailed: ((String) -> Void)?
    var onClientCountChanged: ((Int) -> Void)?
    var onReceiversChanged: (([FoliaConnectedReceiverInfo]) -> Void)?
    var onClientConnected: (() -> Void)?
    var onRemoteGateUpdated: (() -> Void)?
    var onRemoteCommand: ((FoliaRemoteCommandDTO, @escaping @Sendable (Bool, String, String?, String?) -> Void) -> Void)?
    var onDiagnosticsUpdated: (() -> Void)?

    func start(preferredPort: UInt16 = 18765) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopLocked()
            self.startListenerLocked(port: NWEndpoint.Port(rawValue: preferredPort), allowFallback: true)
        }
    }

    func stop(notifySessionEnded: Bool = false, reason: String = "user_stopped") {
        queue.async { [weak self] in
            guard let self else { return }
            if notifySessionEnded && !self.sseClients.isEmpty {
                let payload = "{\"reason\":\"\(FoliaCastDiagnosticLog.sanitize(reason))\"}"
                let frame = FoliaCastServer.formatSSEEvent(event: "session_ended", data: payload)
                self.stopWithFinalSSEFrameLocked(frame)
                return
            }
            self.stopLocked()
        }
    }

    private func stopWithFinalSSEFrameLocked(_ frame: Data) {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil

        let clients = Array(sseClients.values)
        sseClients.removeAll()
        sseReceiverInfo.removeAll()
        if !clients.isEmpty {
            onClientCountChanged?(0)
            onReceiversChanged?([])
        }
        for conn in clients {
            conn.stateUpdateHandler = nil
            conn.send(content: frame, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                conn.cancel()
            })
            // Safety cap if peer socket is half-open and never ACKs final frame
            queue.asyncAfter(deadline: .now() + 0.45) {
                conn.cancel()
            }
        }
    }

    func updateAssets(coverJPEG: Data?, fontData: Data?, fontMime: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.coverJPEG = coverJPEG
            self.fontData = fontData
            self.fontMime = fontMime
        }
    }

    func broadcastState(_ json: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stateJSON = json
            self.sendSSELocked(event: "state", data: json)
        }
    }

    func broadcastMode(_ modeRaw: String, revision: Int = 0) {
        queue.async { [weak self] in
            guard let self else { return }
            let payload = "{\"mode\":\"\(modeRaw)\",\"rev\":\(revision)}"
            self.sendSSELocked(event: "mode", data: payload)
        }
    }

    func broadcastBackground(_ bgRaw: String, revision: Int = 0) {
        queue.async { [weak self] in
            guard let self else { return }
            let payload = "{\"backgroundMode\":\"\(bgRaw)\",\"rev\":\(revision)}"
            self.sendSSELocked(event: "bg", data: payload)
        }
    }

    func broadcastControlState(_ json: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.controlStateJSON = json
            guard self.remoteGate.isEnabled, !self.remoteGate.authorizedDevicesSnapshot.isEmpty else { return }
            self.sendSSELocked(event: "control", data: json)
        }
    }

    func broadcastClock(_ json: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.lastClockJSON = json
            guard !self.sseClients.isEmpty else { return }
            self.sendSSELocked(event: "clock", data: json)
        }
    }

    // MARK: - Internal Serialized State (Always Called on `queue`)

    private func startListenerLocked(port: NWEndpoint.Port?, allowFallback: Bool) {
        do {
            let tcpOptions = NWProtocolTCP.Options()
            tcpOptions.enableKeepalive = true
            tcpOptions.keepaliveIdle = 10
            tcpOptions.keepaliveInterval = 5
            tcpOptions.keepaliveCount = 3
            let params = NWParameters(tls: nil, tcp: tcpOptions)
            params.allowLocalEndpointReuse = true
            let listener: NWListener
            if let port {
                listener = try NWListener(using: params, on: port)
            } else {
                listener = try NWListener(using: params)
            }
            self.listener = listener
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, self.listener === listener else { return }
                switch state {
                case .ready:
                    let boundPort = listener.port?.rawValue ?? 0
                    self.startHeartbeatLocked()
                    self.diagnosticLog.record(category: "listener_ready", detail: "port=\(boundPort)")
                    self.onDiagnosticsUpdated?()
                    self.onReady?(boundPort)
                case .waiting(let error):
                    self.diagnosticLog.record(category: "listener_waiting", detail: "\(type(of: error))")
                    self.onDiagnosticsUpdated?()
                case .failed(let error):
                    self.diagnosticLog.record(category: "listener_failed", detail: "\(type(of: error))")
                    self.onDiagnosticsUpdated?()
                    if allowFallback, port != nil {
                        listener.cancel()
                        self.listener = nil
                        self.startListenerLocked(port: nil, allowFallback: false)
                    } else {
                        listener.cancel()
                        self.listener = nil
                        self.onInterrupted?("监听中断，条件恢复后将自动重启")
                    }
                case .cancelled:
                    self.diagnosticLog.record(category: "listener_cancelled", detail: "stopped")
                    self.onDiagnosticsUpdated?()
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handleIncomingConnectionLocked(connection)
            }
            listener.start(queue: queue)
        } catch {
            if allowFallback, port != nil {
                startListenerLocked(port: nil, allowFallback: false)
            } else {
                diagnosticLog.record(category: "listener_create_error", detail: "\(type(of: error))")
                onDiagnosticsUpdated?()
                onFailed?("无法创建局域网投屏端口：\(error.localizedDescription)")
            }
        }
    }

    private func stopLocked() {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        let hadClients = !sseClients.isEmpty
        for client in sseClients.values {
            client.cancel()
        }
        sseClients.removeAll()
        sseReceiverInfo.removeAll()
        if hadClients {
            onClientCountChanged?(0)
            onReceiversChanged?([])
        }
    }

    private func startHeartbeatLocked() {
        heartbeatTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // 8s keepalive prevents iPhone hotspot / Android 7.1.1 NAT idle half-open drops.
        timer.schedule(deadline: .now() + 8, repeating: 8)
        timer.setEventHandler { [weak self] in
            guard let self, !self.sseClients.isEmpty else { return }
            let ping = Data(": keepalive\n\n".utf8)
            for (id, conn) in self.sseClients {
                conn.send(content: ping, completion: .contentProcessed { [weak self] error in
                    if error != nil {
                        self?.diagnosticLog.record(category: "sse_keepalive_err", detail: "clients=\(self?.sseClients.count ?? 0)")
                        self?.onDiagnosticsUpdated?()
                        self?.removeSSEClientLocked(id: id)
                    }
                })
            }
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func handleIncomingConnectionLocked(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequestLocked(connection: connection, buffer: Data())
    }

    private func receiveHTTPRequestLocked(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }
            var nextBuffer = buffer
            if let data, !data.isEmpty {
                nextBuffer.append(data)
            }
            let headerEnd = Data("\r\n\r\n".utf8)
            if let range = nextBuffer.range(of: headerEnd) {
                let expectedBodyLen = FoliaHTTPRequest.expectedContentLength(in: nextBuffer)
                let actualBodyLen = nextBuffer.count - range.upperBound
                if actualBodyLen >= expectedBodyLen || nextBuffer.count >= 24_576 || isComplete {
                    self.routeHTTPRequestLocked(rawData: nextBuffer, connection: connection)
                    return
                }
            }
            if nextBuffer.count >= 24_576 || isComplete {
                self.routeHTTPRequestLocked(rawData: nextBuffer, connection: connection)
            } else {
                self.receiveHTTPRequestLocked(connection: connection, buffer: nextBuffer)
            }
        }
    }

    private func routeHTTPRequestLocked(rawData: Data, connection: NWConnection) {
        guard let request = FoliaHTTPRequest.parse(from: rawData) else {
            sendHTTPResponseLocked(connection: connection, status: "400 Bad Request", contentType: "text/plain; charset=utf-8", body: Data("Bad Request".utf8))
            return
        }

        if request.method == "OPTIONS" {
            sendHTTPResponseLocked(connection: connection, status: "204 No Content", contentType: "text/plain; charset=utf-8", body: Data())
            return
        }

        let cleanPath = request.path.hasPrefix("/") ? String(request.path.dropFirst()) : request.path
        let peerIP = FoliaRemoteSecurityGate.extractPeerIP(from: connection.endpoint)

        // 0. Opt-in LAN car remote control endpoints (default read-only; backward compatible)
        if cleanPath == "api/remote/info" && request.method == "GET" {
            let info = remoteGate.infoSnapshot()
            let data = (try? JSONEncoder().encode(info)) ?? Data("{}".utf8)
            sendHTTPResponseLocked(connection: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: data)
            return
        }

        if cleanPath == "api/remote/pair" && request.method == "POST" {
            guard let req = try? JSONDecoder().decode(FoliaRemotePairRequestDTO.self, from: request.body) else {
                sendJSONErrorLocked(connection: connection, status: "400 Bad Request", code: "BAD_JSON", message: "配对请求格式错误")
                return
            }
            let result = remoteGate.submitPairing(code: req.code, deviceName: req.deviceName, peerAddress: peerIP)
            onRemoteGateUpdated?()
            switch result {
            case .disabled:
                sendJSONErrorLocked(connection: connection, status: "403 Forbidden", code: "REMOTE_DISABLED", message: "手机端 Coda 处于只读模式，未开启车机反控")
            case .forbiddenPeer:
                sendJSONErrorLocked(connection: connection, status: "403 Forbidden", code: "FORBIDDEN_PEER", message: "仅允许本地局域网或热点设备配对")
            case .rateLimited(let retry):
                sendJSONErrorLocked(connection: connection, status: "429 Too Many Requests", code: "RATE_LIMITED", message: "配对码错误次数过多，请 \(retry) 秒后重试")
            case .invalidCode:
                sendJSONErrorLocked(connection: connection, status: "401 Unauthorized", code: "INVALID_PAIR_CODE", message: "6 位配对码不正确")
            case .pendingApproval(let requestId):
                let body = Data("{\"status\":\"pending\",\"requestId\":\"\(requestId)\",\"message\":\"请在手机 Coda 投屏页点击同意配对\"}".utf8)
                sendHTTPResponseLocked(connection: connection, status: "202 Accepted", contentType: "application/json; charset=utf-8", body: body)
            case .approved(let token):
                let body = Data("{\"status\":\"approved\",\"token\":\"\(token)\",\"protocolVersion\":1}".utf8)
                sendHTTPResponseLocked(connection: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: body)
            }
            return
        }

        if cleanPath == "api/remote/pair-status" && request.method == "GET" {
            guard FoliaRemoteSecurityGate.isLocalPeerAddress(peerIP) else {
                sendJSONErrorLocked(connection: connection, status: "403 Forbidden", code: "FORBIDDEN_PEER", message: "仅允许本地设备查询")
                return
            }
            guard let reqId = request.queryItems["requestId"], !reqId.isEmpty else {
                sendJSONErrorLocked(connection: connection, status: "400 Bad Request", code: "MISSING_REQUEST_ID", message: "缺少 requestId")
                return
            }
            switch remoteGate.pollPairingStatus(requestId: reqId) {
            case .disabled:
                sendJSONErrorLocked(connection: connection, status: "403 Forbidden", code: "REMOTE_DISABLED", message: "手机端已关闭车机反控")
            case .notFound:
                sendJSONErrorLocked(connection: connection, status: "404 Not Found", code: "NOT_FOUND", message: "配对请求不存在或已过期")
            case .pending:
                let body = Data("{\"status\":\"pending\"}".utf8)
                sendHTTPResponseLocked(connection: connection, status: "202 Accepted", contentType: "application/json; charset=utf-8", body: body)
            case .rejected:
                sendJSONErrorLocked(connection: connection, status: "403 Forbidden", code: "PAIR_REJECTED", message: "手机端已拒绝此次配对请求")
            case .approved(let token):
                let body = Data("{\"status\":\"approved\",\"token\":\"\(token)\",\"protocolVersion\":1}".utf8)
                sendHTTPResponseLocked(connection: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: body)
            }
            return
        }

        if cleanPath == "api/remote/control-state" && request.method == "GET" {
            switch remoteGate.validateAuthorized(bearerToken: request.bearerToken, peerAddress: peerIP) {
            case .failure(let err):
                sendAuthErrorLocked(connection: connection, err: err)
            case .success:
                sendHTTPResponseLocked(connection: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: Data(controlStateJSON.utf8))
            }
            return
        }

        if cleanPath == "api/remote/command" && request.method == "POST" {
            switch remoteGate.validateAuthorized(bearerToken: request.bearerToken, peerAddress: peerIP) {
            case .failure(let err):
                sendAuthErrorLocked(connection: connection, err: err)
                return
            case .success:
                break
            }
            guard let cmd = try? JSONDecoder().decode(FoliaRemoteCommandDTO.self, from: request.body) else {
                sendJSONErrorLocked(connection: connection, status: "400 Bad Request", code: "BAD_JSON", message: "控制指令格式无效")
                return
            }
            guard FoliaRemoteSecurityGate.isAllowedCommandAction(cmd.action) else {
                sendJSONErrorLocked(connection: connection, status: "400 Bad Request", code: "UNKNOWN_COMMAND", message: "不支持的控制指令：\(cmd.action)")
                return
            }
            if !remoteGate.shouldExecuteCommand(commandId: cmd.commandId) {
                diagnosticLog.record(category: "cmd_dedup", detail: cmd.action)
                onDiagnosticsUpdated?()
                let body = Data(controlStateJSON.utf8)
                sendHTTPResponseLocked(connection: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: body)
                return
            }
            guard let handler = onRemoteCommand else {
                sendJSONErrorLocked(connection: connection, status: "503 Service Unavailable", code: "UNAVAILABLE", message: "控制通道暂不可用")
                return
            }
            handler(cmd) { [weak self] ok, message, errorCode, updatedJSON in
                self?.queue.async { [weak self] in
                    guard let self else { return }
                    if let updatedJSON {
                        self.controlStateJSON = updatedJSON
                    }
                    if ok {
                        let body = Data(self.controlStateJSON.utf8)
                        self.sendHTTPResponseLocked(connection: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: body)
                    } else {
                        let code = errorCode ?? "COMMAND_FAILED"
                        let status = code == "STALE_TRACK" ? "409 Conflict" : "400 Bad Request"
                        self.sendJSONErrorLocked(connection: connection, status: status, code: code, message: message)
                    }
                }
            }
            return
        }

        // Standard read-only Folia cast routes require GET
        guard request.method == "GET" else {
            sendHTTPResponseLocked(connection: connection, status: "405 Method Not Allowed", contentType: "text/plain; charset=utf-8", body: Data("Method Not Allowed".utf8))
            return
        }

        // 1. Live SSE stream
        if cleanPath == "events" {
            registerSSEClientLocked(connection, peerIP: peerIP, userAgent: request.headers["user-agent"])
            return
        }

        // 2. Cast client bridge script
        if cleanPath == "cast-client.js" {
            sendHTTPResponseLocked(
                connection: connection,
                status: "200 OK",
                contentType: "text/javascript; charset=utf-8",
                body: Data(Self.castClientScript.utf8),
                cacheControl: "no-cache"
            )
            return
        }

        // 3. Snapshot JSON
        if cleanPath == "state.json" {
            sendHTTPResponseLocked(
                connection: connection,
                status: "200 OK",
                contentType: "application/json; charset=utf-8",
                body: Data(stateJSON.utf8),
                cacheControl: "no-cache"
            )
            return
        }

        // 4. Same-origin live album artwork
        if cleanPath.hasPrefix("__cover/") {
            if let coverJPEG {
                sendHTTPResponseLocked(
                    connection: connection,
                    status: "200 OK",
                    contentType: "image/jpeg",
                    body: coverJPEG,
                    cacheControl: "no-cache"
                )
            } else {
                sendHTTPResponseLocked(connection: connection, status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data())
            }
            return
        }

        // 5. Same-origin custom lyric font
        if cleanPath.hasPrefix("__font/") {
            if let fontData {
                sendHTTPResponseLocked(
                    connection: connection,
                    status: "200 OK",
                    contentType: fontMime,
                    body: fontData,
                    cacheControl: "no-cache"
                )
            } else {
                sendHTTPResponseLocked(connection: connection, status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data())
            }
            return
        }

        // 6. Entry HTML (`/` or `/cast` or `/coda-stage.html`)
        if cleanPath.isEmpty || cleanPath == "cast" || cleanPath == "index.html" || cleanPath == "coda-stage.html" {
            if let htmlURL = FoliaBundleSchemeHandler.entryHTMLFileURL,
               let html = try? String(contentsOf: htmlURL, encoding: .utf8) {
                let injected = FoliaCastServer.injectCastClient(into: html)
                sendHTTPResponseLocked(
                    connection: connection,
                    status: "200 OK",
                    contentType: "text/html; charset=utf-8",
                    body: Data(injected.utf8),
                    cacheControl: "no-cache"
                )
            } else {
                sendHTTPResponseLocked(
                    connection: connection,
                    status: "503 Service Unavailable",
                    contentType: "text/plain; charset=utf-8",
                    body: Data("Folia Stage Bundle unavailable".utf8)
                )
            }
            return
        }

        // 7. Static bundle assets (`assets/...`)
        guard let rootDir = FoliaBundleSchemeHandler.bundleDirectoryURL?.standardizedFileURL else {
            sendHTTPResponseLocked(connection: connection, status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data())
            return
        }
        let targetURL = rootDir.appendingPathComponent(cleanPath).standardizedFileURL
        guard targetURL.path.hasPrefix(rootDir.path + "/"),
              let data = try? Data(contentsOf: targetURL) else {
            sendHTTPResponseLocked(connection: connection, status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data())
            return
        }
        let mime = FoliaBundleSchemeHandler.mimeType(forPathExtension: targetURL.pathExtension)
        sendHTTPResponseLocked(
            connection: connection,
            status: "200 OK",
            contentType: mime,
            body: data,
            cacheControl: "public, max-age=3600"
        )
    }

    private func sendAuthErrorLocked(connection: NWConnection, err: FoliaRemoteAuthError) {
        switch err {
        case .remoteDisabled:
            sendJSONErrorLocked(connection: connection, status: "403 Forbidden", code: err.rawValue, message: "手机端 Coda 当前为只读模式，未开启车机反控")
        case .forbiddenPeer:
            sendJSONErrorLocked(connection: connection, status: "403 Forbidden", code: err.rawValue, message: "仅允许本地局域网或热点设备访问")
        case .unauthorized:
            sendJSONErrorLocked(connection: connection, status: "401 Unauthorized", code: err.rawValue, message: "未配对或授权已撤销，请重新配对")
        }
    }

    private func sendJSONErrorLocked(connection: NWConnection, status: String, code: String, message: String) {
        let escapedMsg = message.replacingOccurrences(of: "\"", with: "\\\"")
        let payload = "{\"error\":\"\(code)\",\"message\":\"\(escapedMsg)\"}"
        sendHTTPResponseLocked(connection: connection, status: status, contentType: "application/json; charset=utf-8", body: Data(payload.utf8))
    }

    private func sendHTTPResponseLocked(
        connection: NWConnection,
        status: String,
        contentType: String,
        body: Data,
        cacheControl: String = "no-cache"
    ) {
        let header =
            "HTTP/1.1 \(status)\r\n" +
            "Content-Type: \(contentType)\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Cache-Control: \(cacheControl)\r\n" +
            "Access-Control-Allow-Origin: *\r\n" +
            "Access-Control-Allow-Headers: Content-Type, Authorization\r\n" +
            "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n" +
            "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func registerSSEClientLocked(_ connection: NWConnection, peerIP: String, userAgent: String?) {
        let id = ObjectIdentifier(connection)
        let header =
            "HTTP/1.1 200 OK\r\n" +
            "Content-Type: text/event-stream; charset=utf-8\r\n" +
            "Cache-Control: no-cache\r\n" +
            "Connection: keep-alive\r\n" +
            "Access-Control-Allow-Origin: *\r\n" +
            "X-Accel-Buffering: no\r\n\r\n"
        var initial = Data(header.utf8)
        initial.append(FoliaCastServer.formatSSEEvent(event: "state", data: stateJSON))
        initial.append(FoliaCastServer.formatSSEEvent(event: "clock", data: lastClockJSON))
        if remoteGate.isEnabled, !remoteGate.authorizedDevicesSnapshot.isEmpty, controlStateJSON.count > 2 {
            initial.append(FoliaCastServer.formatSSEEvent(event: "control", data: controlStateJSON))
        }

        let classified = FoliaRemoteSecurityGate.classifyReceiverUserAgent(userAgent)
        let receiverInfo = FoliaConnectedReceiverInfo(
            id: "\(UInt(bitPattern: id))",
            peerAddress: peerIP.isEmpty ? "LAN" : peerIP,
            clientLabel: classified.label,
            supportsBidirectionalSeek: classified.supportsBidirectionalSeek,
            connectedAt: Date()
        )
        sseClients[id] = connection
        sseReceiverInfo[id] = receiverInfo
        onClientCountChanged?(sseClients.count)
        onReceiversChanged?(Array(sseReceiverInfo.values).sorted { $0.connectedAt < $1.connectedAt })
        onClientConnected?()

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed(let err):
                self?.diagnosticLog.record(category: "sse_conn_failed", detail: "\(type(of: err))")
                self?.onDiagnosticsUpdated?()
                self?.removeSSEClientLocked(id: id)
            case .cancelled:
                self?.removeSSEClientLocked(id: id)
            default:
                break
            }
        }
        connection.send(content: initial, completion: .contentProcessed { [weak self] error in
            if error != nil {
                self?.diagnosticLog.record(category: "sse_initial_err", detail: "send_failed")
                self?.onDiagnosticsUpdated?()
                self?.removeSSEClientLocked(id: id)
            }
        })
        diagnosticLog.record(category: "sse_connected", detail: "clients=\(sseClients.count)")
        onDiagnosticsUpdated?()
        watchSSEDisconnectLocked(id: id, connection: connection)
    }

    private func watchSSEDisconnectLocked(id: ObjectIdentifier, connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256) { [weak self] _, _, isComplete, error in
            guard let self else { return }
            if isComplete || error != nil {
                let reason = error != nil ? "recv_error" : "peer_eof"
                self.diagnosticLog.record(category: "sse_disconnected", detail: reason)
                self.onDiagnosticsUpdated?()
                self.removeSSEClientLocked(id: id)
            } else if self.sseClients[id] != nil {
                self.watchSSEDisconnectLocked(id: id, connection: connection)
            }
        }
    }

    private func removeSSEClientLocked(id: ObjectIdentifier) {
        guard let conn = sseClients.removeValue(forKey: id) else { return }
        sseReceiverInfo.removeValue(forKey: id)
        conn.stateUpdateHandler = nil
        conn.cancel()
        onClientCountChanged?(sseClients.count)
        onReceiversChanged?(Array(sseReceiverInfo.values).sorted { $0.connectedAt < $1.connectedAt })
    }

    private func sendSSELocked(event: String, data: String) {
        guard !sseClients.isEmpty else { return }
        let frame = FoliaCastServer.formatSSEEvent(event: event, data: data)
        for (id, conn) in sseClients {
            conn.send(content: frame, completion: .contentProcessed { [weak self] error in
                if error != nil {
                    self?.removeSSEClientLocked(id: id)
                }
            })
        }
    }

    private static let castClientScript = #"""
(function(){
  if (window.__codaCastInstalled) return;
  window.__codaCastInstalled = true;

  var latestState = null;
  var latestClock = null;
  var latestMode = null;
  var latestBg = null;
  var source = null;

  var hud = document.createElement('div');
  hud.id = 'coda-cast-hud';
  hud.style.cssText = 'position:fixed;right:18px;bottom:18px;z-index:99999;display:flex;align-items:center;gap:8px;padding:7px 12px;border-radius:999px;background:rgba(12,13,18,0.68);backdrop-filter:blur(12px);-webkit-backdrop-filter:blur(12px);border:1px solid rgba(255,255,255,0.18);color:#fff;font:600 12px -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;transition:opacity 0.35s ease;opacity:0.95;';

  var dot = document.createElement('span');
  dot.style.cssText = 'width:8px;height:8px;border-radius:50%;background:#34d399;display:inline-block;';
  var label = document.createElement('span');
  label.textContent = 'Coda 投屏已连接';

  var fsBtn = document.createElement('button');
  fsBtn.textContent = '全屏';
  fsBtn.style.cssText = 'margin-left:4px;padding:3px 9px;border-radius:999px;border:1px solid rgba(255,255,255,0.24);background:rgba(255,255,255,0.12);color:#fff;font:600 11px inherit;cursor:pointer;';
  fsBtn.onclick = function(e){
    e.stopPropagation();
    toggleFullscreen();
  };

  hud.appendChild(dot);
  hud.appendChild(label);
  hud.appendChild(fsBtn);

  function mountHud(){
    if (!document.body || document.getElementById('coda-cast-hud')) return;
    document.body.appendChild(hud);
  }

  var hideTimer = null;
  function bumpHud(){
    hud.style.opacity = '0.94';
    document.documentElement.style.cursor = 'auto';
    if (hideTimer) clearTimeout(hideTimer);
    hideTimer = setTimeout(function(){
      hud.style.opacity = '0';
      document.documentElement.style.cursor = 'none';
    }, 3500);
  }

  function toggleFullscreen(){
    try {
      if (!document.fullscreenElement) {
        (document.documentElement.requestFullscreen || document.documentElement.webkitRequestFullscreen || function(){}).call(document.documentElement);
      } else {
        (document.exitFullscreen || document.webkitExitFullscreen || function(){}).call(document);
      }
    } catch(_){}
  }

  document.addEventListener('mousemove', bumpHud, { passive: true });
  document.addEventListener('touchstart', bumpHud, { passive: true });
  document.addEventListener('dblclick', toggleFullscreen);
  document.addEventListener('keydown', function(e){
    if (e.key === 'f' || e.key === 'F') toggleFullscreen();
  });

  function applyPending(){
    var b = window.CodaFoliaBridge;
    if (!b) return false;
    if (latestState) {
      b.setState(latestState);
      latestState = null;
    }
    if (latestMode) {
      b.setMode(latestMode);
      latestMode = null;
    }
    if (latestBg) {
      b.setBackgroundMode(latestBg);
      latestBg = null;
    }
    if (latestClock) {
      b.syncClock(latestClock);
      latestClock = null;
    }
    return true;
  }

  var bridgePoll = setInterval(function(){
    mountHud();
    if (applyPending()) {
      clearInterval(bridgePoll);
      bumpHud();
    }
  }, 60);

  function connect(){
    if (source) { try { source.close(); } catch(_){} }
    source = new EventSource('/events');
    source.onopen = function(){
      dot.style.background = '#34d399';
      label.textContent = 'Coda 投屏同步中';
      bumpHud();
    };
    source.onerror = function(){
      dot.style.background = '#f59e0b';
      label.textContent = '正在重连 Coda…';
      hud.style.opacity = '0.95';
    };
    source.addEventListener('state', function(ev){
      try {
        var obj = JSON.parse(ev.data);
        if (window.CodaFoliaBridge) {
          window.CodaFoliaBridge.setState(obj);
        } else {
          latestState = obj;
        }
      } catch(_){}
    });
    source.addEventListener('mode', function(ev){
      try {
        var obj = JSON.parse(ev.data);
        if (obj && obj.mode) {
          if (window.CodaFoliaBridge) window.CodaFoliaBridge.setMode(obj.mode);
          else latestMode = obj.mode;
        }
      } catch(_){}
    });
    source.addEventListener('bg', function(ev){
      try {
        var obj = JSON.parse(ev.data);
        if (obj && obj.backgroundMode) {
          if (window.CodaFoliaBridge) window.CodaFoliaBridge.setBackgroundMode(obj.backgroundMode);
          else latestBg = obj.backgroundMode;
        }
      } catch(_){}
    });
    source.addEventListener('clock', function(ev){
      try {
        var obj = JSON.parse(ev.data);
        if (window.CodaFoliaBridge) window.CodaFoliaBridge.syncClock(obj);
        else latestClock = obj;
      } catch(_){}
    });
  }

  document.addEventListener('visibilitychange', function(){
    if (!document.hidden && (!source || source.readyState === 2)) connect();
  });

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function(){ mountHud(); connect(); });
  } else {
    mountHud();
    connect();
  }
})();
"""#
}

// MARK: - MainActor Coordinator & Nearby Device Discovery

/// On-demand LAN Folia Dynamic Lyrics Casting Server + Nearby Device Discovery.
/// Zero sockets, zero timers, and zero background CPU/battery when inactive.
@MainActor
final class FoliaCastServer: ObservableObject {
    static let shared = FoliaCastServer()

    @Published private(set) var isRunning = false
    @Published private(set) var castURLString: String?
    @Published private(set) var hotspotCastURLString: String?
    @Published private(set) var port: UInt16 = 0
    @Published private(set) var connectedClientsCount: Int = 0
    @Published private(set) var connectedReceivers: [FoliaConnectedReceiverInfo] = []
    @Published private(set) var isExternalScreenConnected = false
    @Published private(set) var lastError: String?
    @Published private(set) var discoveredDevices: [FoliaCastDevice] = []
    @Published private(set) var isScanningDevices = false
    @Published private(set) var remoteControlEnabled = false
    @Published private(set) var remotePairingCode = ""
    @Published private(set) var pendingPairApprovals: [FoliaPendingPairApproval] = []
    @Published private(set) var authorizedRemoteDevices: [FoliaAuthorizedRemoteDevice] = []
    @Published private(set) var isListenerWaitingRecovery = false
    @Published private(set) var diagnosticSummaryLines: [String] = []

    /// True ONLY when a real TV/browser/headunit client has opened the stage SSE stream
    /// OR iOS has an actual external screen / AirPlay Screen Mirroring display attached.
    var hasActiveProjection: Bool {
        connectedClientsCount > 0 || isExternalScreenConnected
    }

    /// UI sheet visibility is decoupled from user casting session intent:
    /// closing the sheet NEVER destroys an active user-requested casting session.
    var isCastSheetOpen = false

    private let engine = FoliaCastNetworkEngine(
        remoteGate: FoliaRemoteSecurityGate(
            persistenceDefaults: .standard,
            persistenceKey: "folia.car.trustedDevices.v1"
        )
    )
    private let sessionPolicy = FoliaCastSessionIntentPolicy()
    private var stateRevision: Int = 0
    private var audioControlCoalesceTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var autoInterconnectCancellables = Set<AnyCancellable>()
    private var userExplicitlyStoppedCarSessionID: String?
    private var userExplicitlyStoppedWhileOffBT = false
    private var autoInterconnectActivated = false
    private var cancellables = Set<AnyCancellable>()
    private var clockTimer: Timer?
    private var idleStopTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var cachedCoverTrackID: Int?
    private var cachedCoverKey: String = ""
    private var cachedCoverJPEG: Data?
    private var cachedPalette: ArtworkColors = .fallback
    private var screenObservers: [NSObjectProtocol] = []

    private let discoveryQueue = DispatchQueue(label: "wow.caicai.coda.folia-cast-discovery", qos: .utility)
    private var browsers: [NWBrowser] = []
    private var discoveredByKey: [String: FoliaCastDevice] = [:]
    private var ssdpScanTask: Task<Void, Never>?

    private init() {
        #if os(iOS)
        refreshExternalScreenState()
        let center = NotificationCenter.default
        let screenNotifications: [Notification.Name] = [
            UIScreen.didConnectNotification,
            UIScreen.didDisconnectNotification,
        ]
        for name in screenNotifications {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshExternalScreenState()
                }
            }
            screenObservers.append(token)
        }
        #endif

        engine.onReady = { [weak self] boundPort in
            Task { @MainActor [weak self] in
                guard let self, self.sessionPolicy.isUserCastingIntentActive else { return }
                self.sessionPolicy.markListenerReady()
                self.isListenerWaitingRecovery = false
                self.isRunning = true
                self.port = boundPort
                self.refreshPublishedCastURLs(boundPort: boundPort)
                self.lastError = nil
                self.pushFullState(forceReloadCover: true)
                self.updateClockTimer()
                RunLog.info(.playback, "Folia 投屏舞台服务已启动：\(self.castURLString ?? "")")
            }
        }
        engine.onInterrupted = { [weak self] message in
            Task { @MainActor [weak self] in
                guard let self, self.sessionPolicy.isUserCastingIntentActive else { return }
                self.sessionPolicy.markTransientInterruption()
                self.isListenerWaitingRecovery = true
                self.lastError = message
                self.clockTimer?.invalidate()
                self.clockTimer = nil
                // Schedule gentle auto-recovery if app is active or once network/foreground returns.
                self.scheduleAutoRecoveryIfEligible(delaySeconds: 1.5)
            }
        }
        engine.onFailed = { [weak self] message in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastError = message
                if self.sessionPolicy.isUserCastingIntentActive {
                    self.sessionPolicy.markTransientInterruption()
                    self.isListenerWaitingRecovery = true
                    self.scheduleAutoRecoveryIfEligible(delaySeconds: 2.5)
                } else {
                    self.isRunning = false
                    self.castURLString = nil
                    self.port = 0
                    self.teardownObservers()
                }
                RunLog.warning(.playback, message)
            }
        }
        engine.onClientCountChanged = { [weak self] count in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.connectedClientsCount = count
                self.updateClockTimer()
            }
        }
        engine.onReceiversChanged = { [weak self] receivers in
            Task { @MainActor [weak self] in
                self?.connectedReceivers = receivers
            }
        }
        engine.onClientConnected = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.bumpRevision()
                self.pushFullState(forceReloadCover: false)
                self.pushClockSample(isSeek: true)
                self.pushControlState()
            }
        }
        engine.onDiagnosticsUpdated = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.diagnosticSummaryLines = self.engine.diagnosticLog.recentFormattedLines()
            }
        }
        installLifecycleAndNetworkMonitors()
        syncRemoteGatePublishedState()
        // Defer observer activation past `FoliaCastServer.shared` init to prevent
        // synchronous `PlayerService.shared` <-> `FoliaCastServer.shared` deadlock (#79).
        DispatchQueue.main.async { [weak self] in
            self?.activateCarAutoInterconnectObserver()
        }
        engine.onRemoteGateUpdated = { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncRemoteGatePublishedState()
            }
        }
        engine.onRemoteCommand = { [weak self] command, completion in
            Task { @MainActor [weak self] in
                guard let self else {
                    completion(false, "服务不可用", "UNAVAILABLE", nil)
                    return
                }
                let result = await self.executeWhitelistedRemoteCommand(command)
                let updated = self.buildControlStateJSON()
                completion(result.ok, result.message, result.errorCode, updated)
            }
        }
    }

    // MARK: - Opt-in Local Remote Control Management (Default Read-Only)

    func setRemoteControlEnabled(_ enabled: Bool) {
        engine.remoteGate.setEnabled(enabled)
        syncRemoteGatePublishedState()
        if enabled {
            pushControlState()
        }
    }

    func regenerateRemotePairingCode() {
        _ = engine.remoteGate.regeneratePairingCode()
        syncRemoteGatePublishedState()
    }

    func approveRemotePairing(id: String) {
        if engine.remoteGate.approvePendingRequest(id: id) != nil {
            syncRemoteGatePublishedState()
            pushControlState()
        }
    }

    func rejectRemotePairing(id: String) {
        engine.remoteGate.rejectPendingRequest(id: id)
        syncRemoteGatePublishedState()
    }

    func revokeAllRemoteDevices() {
        engine.remoteGate.revokeAllDevices()
        syncRemoteGatePublishedState()
    }

    private func syncRemoteGatePublishedState() {
        remoteControlEnabled = engine.remoteGate.isEnabled
        remotePairingCode = engine.remoteGate.currentPairingCode
        pendingPairApprovals = engine.remoteGate.pendingApprovalsSnapshot
        authorizedRemoteDevices = engine.remoteGate.authorizedDevicesSnapshot
    }

    #if os(iOS)
    private func refreshExternalScreenState() {
        let hasExternalScene = UIApplication.shared.connectedScenes.contains { scene in
            guard let ws = scene as? UIWindowScene else { return false }
            return ws.session.role == .windowExternalDisplayNonInteractive
        }
        isExternalScreenConnected = hasExternalScene || UIScreen.screens.count > 1
    }
    #endif

    /// Called by `FoliaExternalDisplayController` when a dedicated TV / AirPlay Display
    /// full-screen Folia stage window connects or disconnects.
    func syncExternalDisplayProjection(connected: Bool) {
        if isExternalScreenConnected != connected {
            isExternalScreenConnected = connected
        }
    }

    /// Starts observing car Bluetooth & iPhone Personal Hotspot changes so Coda automatically
    /// launches the LAN interconnect + trusted-car remote channel with zero manual second-step taps.
    func activateCarAutoInterconnectObserver() {
        guard !autoInterconnectActivated else { return }
        autoInterconnectActivated = true
        let bt = BluetoothAudioMonitor.shared
        bt.$currentConnectionSessionID
            .combineLatest(bt.$isBluetoothConnected, bt.$isCarAudioConnected)
            .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sessionID, _, _ in
                guard let self else { return }
                // A brand-new Bluetooth connection session clears any prior manual-stop suppression.
                if sessionID != self.userExplicitlyStoppedCarSessionID {
                    self.userExplicitlyStoppedCarSessionID = nil
                }
                if sessionID != nil {
                    self.userExplicitlyStoppedWhileOffBT = false
                }
                self.evaluateCarAutoInterconnect(trigger: "bluetooth_route")
            }
            .store(in: &autoInterconnectCancellables)

        evaluateCarAutoInterconnect(trigger: "launch")
    }

    func evaluateCarAutoInterconnect(trigger: String) {
        let settings = SettingsManager.shared
        let bt = BluetoothAudioMonitor.shared
        let isCarBT = bt.isRouteBluetoothOrCar && (bt.isCarAudioConnected || bt.activeDeviceKind == .car)
        let addresses = Self.resolveLocalIPv4Addresses()
        let hasHotspot = addresses.hotspot != nil
        let hasLocalWiFi = addresses.lan != nil
        let hasTrusted = engine.remoteGate.hasTrustedDevices
        let suppressedInThisSession: Bool = {
            if let curSession = bt.currentConnectionSessionID {
                return userExplicitlyStoppedCarSessionID == curSession
            }
            return userExplicitlyStoppedWhileOffBT
        }()

        guard CarAutoInterconnectPolicy.shouldAutoStartInterconnect(
            autoInterconnectEnabled: settings.carAutoInterconnectEnabled,
            isCarBluetoothConnected: isCarBT,
            isHotspotInterfaceActive: hasHotspot,
            isLocalWiFiActive: hasLocalWiFi,
            hasTrustedCarDevices: hasTrusted,
            userExplicitlyStoppedInCurrentSession: suppressedInThisSession
        ) else {
            return
        }

        if !engine.remoteGate.isEnabled {
            engine.remoteGate.setEnabled(true)
            syncRemoteGatePublishedState()
        }
        if !isRunning || isListenerWaitingRecovery {
            engine.diagnosticLog.record(category: "auto_interconnect", detail: trigger)
            diagnosticSummaryLines = engine.diagnosticLog.recentFormattedLines()
            startCasting()
        }
    }

    /// Called when the user switches back from Folia stage to Classic/Normal layout on the phone.
    /// Keeps car interconnect alive when connected to car Bluetooth or an active car receiver.
    func handleExitedFoliaView() {
        guard isRunning || port != 0 || isListenerWaitingRecovery else { return }
        let bt = BluetoothAudioMonitor.shared
        let isCarBT = bt.isRouteBluetoothOrCar && (bt.isCarAudioConnected || bt.activeDeviceKind == .car)
        let shouldStop = CarAutoInterconnectPolicy.shouldStopCastingOnExitingFolia(
            autoInterconnectEnabled: SettingsManager.shared.carAutoInterconnectEnabled,
            isCarBluetoothConnected: isCarBT,
            hasConnectedCarReceiver: connectedClientsCount > 0
        )
        if shouldStop {
            stopCasting(reason: "exited_folia")
        }
    }

    // MARK: - Server Lifecycle

    func toggleCasting() {
        if isRunning {
            stopCasting()
        } else {
            startCasting()
        }
    }

    func startCasting() {
        userExplicitlyStoppedCarSessionID = nil
        userExplicitlyStoppedWhileOffBT = false
        sessionPolicy.markUserStarted()
        if isRunning && !isListenerWaitingRecovery {
            return
        }
        idleStopTask?.cancel()
        idleStopTask = nil
        lastError = nil
        isRunning = true
        isListenerWaitingRecovery = false
        installObservers()
        pushFullState(forceReloadCover: true)
        engine.diagnosticLog.record(category: "session_started", detail: "user_requested")
        diagnosticSummaryLines = engine.diagnosticLog.recentFormattedLines()
        engine.start(preferredPort: 18765)
    }

    /// Starts the LAN Folia stage server if needed and waits briefly until its LAN URL is bound.
    func ensureStartedAndURL() async -> String? {
        if !isRunning || isListenerWaitingRecovery {
            startCasting()
        }
        if let url = castURLString {
            return url
        }
        for _ in 0..<75 {
            if let url = castURLString {
                return url
            }
            if !isRunning {
                return nil
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        return castURLString
    }

    func stopCasting(reason: String = "user_stopped") {
        if reason == "user_stopped" {
            if let curSession = BluetoothAudioMonitor.shared.currentConnectionSessionID {
                userExplicitlyStoppedCarSessionID = curSession
            } else {
                userExplicitlyStoppedWhileOffBT = true
            }
        }
        sessionPolicy.markUserStopped()
        idleStopTask?.cancel()
        idleStopTask = nil
        guard isRunning || port != 0 || isListenerWaitingRecovery else { return }
        isRunning = false
        isListenerWaitingRecovery = false
        port = 0
        castURLString = nil
        hotspotCastURLString = nil
        connectedClientsCount = 0
        connectedReceivers = []
        audioControlCoalesceTask?.cancel()
        audioControlCoalesceTask = nil
        teardownObservers()
        engine.diagnosticLog.record(category: "session_stopped", detail: reason)
        diagnosticSummaryLines = engine.diagnosticLog.recentFormattedLines()
        engine.stop(notifySessionEnded: true, reason: reason)
        RunLog.info(.playback, "Folia 投屏舞台服务已主动关闭（\(reason)）")
    }

    private func installLifecycleAndNetworkMonitors() {
        let center = NotificationCenter.default
        #if os(iOS)
        let bgToken = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.sessionPolicy.isUserCastingIntentActive else { return }
                self.engine.diagnosticLog.record(category: "app_backgrounded", detail: "intent_kept clients=\(self.connectedClientsCount)")
                self.diagnosticSummaryLines = self.engine.diagnosticLog.recentFormattedLines()
            }
        }
        let fgToken = center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recoverSessionIfNeeded(trigger: "foreground")
                self?.evaluateCarAutoInterconnect(trigger: "foreground")
            }
        }
        let activeToken = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recoverSessionIfNeeded(trigger: "become_active")
                self?.evaluateCarAutoInterconnect(trigger: "become_active")
            }
        }
        lifecycleObservers.append(contentsOf: [bgToken, fgToken, activeToken])
        #endif

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if path.status == .satisfied {
                    if self.sessionPolicy.isUserCastingIntentActive {
                        if self.port != 0 {
                            let beforePrimary = self.castURLString
                            let beforeHotspot = self.hotspotCastURLString
                            self.refreshPublishedCastURLs(boundPort: self.port)
                            if beforePrimary != self.castURLString || beforeHotspot != self.hotspotCastURLString {
                                self.engine.diagnosticLog.record(category: "network_ip_updated", detail: "port=\(self.port)")
                                self.diagnosticSummaryLines = self.engine.diagnosticLog.recentFormattedLines()
                            }
                        }
                        self.recoverSessionIfNeeded(trigger: "network_satisfied")
                    } else {
                        self.evaluateCarAutoInterconnect(trigger: "network_satisfied")
                    }
                } else if self.sessionPolicy.isUserCastingIntentActive {
                    self.engine.diagnosticLog.record(category: "network_unsatisfied", detail: "waiting_recovery")
                    self.diagnosticSummaryLines = self.engine.diagnosticLog.recentFormattedLines()
                }
            }
        }
        monitor.start(queue: discoveryQueue)
        pathMonitor = monitor
    }

    private func scheduleAutoRecoveryIfEligible(delaySeconds: Double) {
        idleStopTask?.cancel()
        idleStopTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delaySeconds * 1000)))
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                self?.recoverSessionIfNeeded(trigger: "auto_retry")
            }
        }
    }

    private func recoverSessionIfNeeded(trigger: String) {
        guard sessionPolicy.shouldRecoverListener else { return }
        engine.diagnosticLog.record(category: "listener_recover", detail: trigger)
        diagnosticSummaryLines = engine.diagnosticLog.recentFormattedLines()
        isRunning = true
        installObservers()
        engine.start(preferredPort: 18765)
    }

    // MARK: - Nearby Device Discovery (Bonjour AirPlay / Chromecast + SSDP Smart TV)

    func startDeviceDiscovery() {
        stopDeviceDiscovery()
        isScanningDevices = true
        discoveredByKey.removeAll()
        discoveredDevices = []

        let serviceTypes: [(type: String, kind: FoliaCastDevice.Kind)] = [
            ("_airplay._tcp", .airPlay),
            ("_googlecast._tcp", .chromecast),
            ("_raop._tcp", .airPlay),
        ]

        for entry in serviceTypes {
            let descriptor = NWBrowser.Descriptor.bonjour(type: entry.type, domain: "local.")
            let params = NWParameters()
            params.includePeerToPeer = true
            let browser = NWBrowser(for: descriptor, using: params)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                var found: [FoliaCastDevice] = []
                for result in results {
                    if case .service(let name, let type, _, _) = result.endpoint {
                        let cleanedName = Self.cleanBonjourDeviceName(name, type: type)
                        guard !cleanedName.isEmpty else { continue }
                        let id = "\(entry.kind.rawValue):\(cleanedName.lowercased())"
                        found.append(FoliaCastDevice(
                            id: id,
                            name: cleanedName,
                            kind: entry.kind,
                            detail: entry.kind.label
                        ))
                    }
                }
                Task { @MainActor [weak self] in
                    self?.mergeDiscoveredDevices(found)
                }
            }
            browser.start(queue: discoveryQueue)
            browsers.append(browser)
        }

        // Also run a short 2.2s non-blocking SSDP M-SEARCH for Smart TVs / DLNA renderers,
        // then fetch each TV's UPnP `<friendlyName>` so real TV names appear instead of raw OS headers.
        ssdpScanTask = Task.detached(priority: .utility) { [weak self] in
            let candidates = Self.performLightweightSSDPScan(timeoutSeconds: 2.2)
            let resolved = await Self.resolveSSDPDeviceNames(candidates)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.mergeDiscoveredDevices(resolved)
                self.isScanningDevices = false
            }
        }
    }

    func stopDeviceDiscovery() {
        ssdpScanTask?.cancel()
        ssdpScanTask = nil
        for browser in browsers {
            browser.browseResultsChangedHandler = nil
            browser.cancel()
        }
        browsers.removeAll()
        isScanningDevices = false
    }

    private func mergeDiscoveredDevices(_ batch: [FoliaCastDevice]) {
        for device in batch {
            // Prefer AirPlay over generic DLNA when names collide.
            if let existing = discoveredByKey[device.id], existing.kind == .airPlay {
                continue
            }
            discoveredByKey[device.id] = device
        }
        discoveredDevices = discoveredByKey.values.sorted { lhs, rhs in
            if lhs.kind != rhs.kind {
                return kindOrder(lhs.kind) < kindOrder(rhs.kind)
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func kindOrder(_ kind: FoliaCastDevice.Kind) -> Int {
        switch kind {
        case .airPlay: return 0
        case .chromecast: return 1
        case .dlnaTV: return 2
        }
    }

    // MARK: - Live State & Clock Synchronization

    private func installObservers() {
        cancellables.removeAll()
        let player = PlayerService.shared
        let settings = SettingsManager.shared
        let fonts = LyricFontLibrary.shared

        player.$currentTrack
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pushFullState(forceReloadCover: true)
                }
            }
            .store(in: &cancellables)

        player.$lyrics
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pushFullState(forceReloadCover: false)
                }
            }
            .store(in: &cancellables)

        player.$isPlaying
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                    self?.pushClockSample(isSeek: false)
                    self?.pushControlState()
                    self?.updateClockTimer()
                }
            }
            .store(in: &cancellables)

        player.$lyricsTimingSteps
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                    self?.pushClockSample(isSeek: true)
                }
            }
            .store(in: &cancellables)

        player.lyricsCursor.$seekRevision
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                    self?.pushClockSample(isSeek: true)
                    self?.pushControlState()
                }
            }
            .store(in: &cancellables)

        settings.$foliaStageModeRaw
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] modeRaw in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let rev = self.bumpRevision()
                    let resolved = FoliaStageMode.resolve(modeRaw).rawValue
                    self.engine.broadcastMode(resolved, revision: rev)
                    self.pushFullState(forceReloadCover: false)
                    self.pushClockSample(isSeek: false)
                }
            }
            .store(in: &cancellables)

        settings.$foliaBackgroundModeRaw
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] bgRaw in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let rev = self.bumpRevision()
                    let resolved = FoliaBackgroundMode.resolve(bgRaw).rawValue
                    self.engine.broadcastBackground(resolved, revision: rev)
                    self.pushFullState(forceReloadCover: false)
                }
            }
            .store(in: &cancellables)

        // Exiting Folia back to Classic/Normal mode stops casting when NOT in an active car
        // interconnect session; during car Bluetooth / active car receiver sync, keep the car
        // seamlessly interconnected even while browsing normal Coda views on the phone.
        settings.$foliaKineticLyricsEnabled
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] enabled in
                guard !enabled else { return }
                Task { @MainActor [weak self] in
                    self?.handleExitedFoliaView()
                }
            }
            .store(in: &cancellables)

        settings.$showLyricsTranslation
            .merge(with: settings.$lowPowerMode)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pushFullState(forceReloadCover: false)
                }
            }
            .store(in: &cancellables)

        settings.$lyricsAnnotation
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pushFullState(forceReloadCover: false)
                }
            }
            .store(in: &cancellables)

        fonts.$selection
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pushFullState(forceReloadCover: false)
                }
            }
            .store(in: &cancellables)

        // Sync queue / index / playbackMode / like / AudioStudio changes when opt-in remote control is enabled.
        player.$queue
            .merge(with: player.$playNextList)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                    self?.pushControlState()
                }
            }
            .store(in: &cancellables)

        player.$currentIndex
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                    self?.pushControlState()
                }
            }
            .store(in: &cancellables)

        player.$playbackMode
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                    self?.pushControlState()
                }
            }
            .store(in: &cancellables)

        let studio = AudioStudioManager.shared
        studio.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleCoalescedAudioControlPush()
                }
            }
            .store(in: &cancellables)

        AccountStore.shared.$likedTrackIDs
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                    self?.pushControlState()
                }
            }
            .store(in: &cancellables)
    }

    private func teardownObservers() {
        cancellables.removeAll()
        artworkTask?.cancel()
        artworkTask = nil
        clockTimer?.invalidate()
        clockTimer = nil
    }

    private func updateClockTimer() {
        let shouldRun = isRunning && connectedClientsCount > 0 && PlayerService.shared.isPlaying
        if shouldRun {
            guard clockTimer == nil else { return }
            // 10 Hz LAN clock + FFT anchor; receiving browser extrapolates at 60/120fps smoothly.
            let timer = Timer(timeInterval: 0.10, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pushClockSample()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            clockTimer = timer
        } else {
            clockTimer?.invalidate()
            clockTimer = nil
            if isRunning {
                pushClockSample()
            }
        }
    }

    private func pushFullState(forceReloadCover: Bool) {
        guard isRunning else { return }
        let player = PlayerService.shared
        let settings = SettingsManager.shared
        let fonts = LyricFontLibrary.shared
        let track = player.currentTrack

        if forceReloadCover, track?.id != cachedCoverTrackID {
            cachedCoverTrackID = track?.id
            cachedCoverKey = ""
            cachedCoverJPEG = nil
            cachedPalette = .fallback
            artworkTask?.cancel()
            if let track, let coverURL = track.album.picUrl?.resizedImageURL(800) {
                let targetID = track.id
                artworkTask = Task { [weak self] in
                    guard let image = await ImageCache.shared.image(for: coverURL),
                          !Task.isCancelled else { return }
                    let palette = ArtworkPalette.extract(from: image, cacheKey: coverURL.absoluteString)
                    let jpeg = FoliaImageBridge.encodedCoverJPEG(from: image, maxDimension: 640)
                    await MainActor.run { [weak self] in
                        guard let self, self.isRunning, self.cachedCoverTrackID == targetID else { return }
                        self.cachedPalette = palette
                        self.cachedCoverJPEG = jpeg
                        self.cachedCoverKey = "\(targetID)-\(coverURL.absoluteString.hashValue)"
                        self.pushFullState(forceReloadCover: false)
                    }
                }
            }
        }

        let activeFont: LyricFontLibrary.Face? = fonts.selection.flatMap { id in
            fonts.faces.first { $0.id == id }
        }
        let fontData = activeFont.flatMap { try? Data(contentsOf: $0.url) }
        let fontMime = activeFont.map { FoliaBundleSchemeHandler.mimeType(forPathExtension: $0.url.pathExtension) } ?? "font/ttf"
        engine.updateAssets(coverJPEG: cachedCoverJPEG, fontData: fontData, fontMime: fontMime)

        let mode = FoliaStageMode.resolve(settings.foliaStageModeRaw)
        let bg = FoliaBackgroundMode.resolve(settings.foliaBackgroundModeRaw)
        let duration = player.duration > 0 ? player.duration : Double(track?.duration ?? 0) / 1000.0
        let liveTime = max(0, player.livePlaybackTime + player.lyricsTimeOffset)
        let rate = max(0.25, Double(AudioStudioManager.shared.tuning.effectivePlaybackRate))

        let coverURLString: String? = cachedCoverKey.isEmpty ? nil : "/__cover/\(cachedCoverKey).jpg"
        let fontURLString: String? = activeFont.map { "/__font/\(abs($0.id.hashValue))" }
        let fontFamilyString: String? = activeFont == nil ? nil : "CodaCustomLyricFont"

        let trackDTO: FoliaStageTrackDTO? = track.map { t in
            FoliaStageTrackDTO(
                id: String(t.id),
                title: t.name,
                artist: t.artistNames,
                album: t.album.name.isEmpty ? nil : t.album.name,
                duration: duration,
                coverUrl: coverURLString,
                seed: "\(t.id)-\(t.name)"
            )
        }

        let lineDTOs = FoliaLyricPayloadBuilder.buildLines(from: player.lyrics, duration: duration)
        let paletteHex = [
            FoliaImageBridge.hexString(from: cachedPalette.primary),
            FoliaImageBridge.hexString(from: cachedPalette.secondary),
        ]

        let dto = FoliaStageStateDTO(
            mode: mode.rawValue,
            backgroundMode: bg == .transparent ? FoliaBackgroundMode.latent.rawValue : bg.rawValue,
            track: trackDTO,
            lines: lineDTOs,
            paletteColors: paletteHex,
            showTranslation: settings.showLyricsTranslation,
            showRomaji: settings.lyricsAnnotation == .romaji,
            customFontUrl: fontURLString,
            customFontFamily: fontFamilyString,
            staticMode: false,
            lowPower: settings.lowPowerMode,
            isDaylight: false,
            playing: player.isPlaying,
            time: liveTime,
            rate: rate,
            duration: duration
        )

        if let data = try? JSONEncoder().encode(dto),
           let rawJSON = String(data: data, encoding: .utf8) {
            let rev = bumpRevision()
            let json = Self.injectRevision(rev, intoJSONObject: rawJSON)
            engine.broadcastState(json)
        }
        pushControlState()
    }

    @discardableResult
    private func bumpRevision() -> Int {
        stateRevision &+= 1
        return stateRevision
    }

    nonisolated static func injectRevision(_ rev: Int, intoJSONObject json: String) -> String {
        guard json.hasPrefix("{") else { return json }
        return "{\"rev\":\(rev)," + json.dropFirst()
    }

    private func scheduleCoalescedAudioControlPush() {
        audioControlCoalesceTask?.cancel()
        audioControlCoalesceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(35))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.bumpRevision()
            self.pushControlState()
        }
    }

    private func refreshPublishedCastURLs(boundPort: UInt16) {
        let addresses = Self.resolveLocalIPv4Addresses()
        let primaryHost = addresses.lan ?? addresses.hotspot ?? addresses.fallback ?? "127.0.0.1"
        castURLString = "http://\(primaryHost):\(boundPort)/"
        if let hotspot = addresses.hotspot {
            hotspotCastURLString = "http://\(hotspot):\(boundPort)/"
        } else {
            hotspotCastURLString = nil
        }
    }

    private func buildControlStateJSON() -> String? {
        let player = PlayerService.shared
        let account = AccountStore.shared
        let studio = AudioStudioManager.shared
        let settings = SettingsManager.shared

        var items: [FoliaRemoteQueueItemDTO] = []
        if let current = player.currentTrack {
            items.append(FoliaRemoteQueueItemDTO(
                upcomingIndex: nil,
                id: current.id,
                title: current.name,
                artist: current.artistNames,
                duration: player.duration > 0 ? player.duration : Double(current.duration) / 1000.0,
                isCurrent: true
            ))
        }
        for (idx, track) in player.upcomingTracks.prefix(60).enumerated() {
            items.append(FoliaRemoteQueueItemDTO(
                upcomingIndex: idx,
                id: track.id,
                title: track.name,
                artist: track.artistNames,
                duration: Double(track.duration) / 1000.0,
                isCurrent: false
            ))
        }

        let presets = studio.allPresets.prefix(32).map { p in
            FoliaRemotePresetItemDTO(id: p.id, name: p.name, category: p.category.rawValue, summary: p.summary)
        }
        let activePresetName = studio.fxEnabled
            ? (studio.allPresets.first(where: { $0.id == studio.selectedPresetID })?.name ?? "自定义音效")
            : "原声直通"

        let audioDTO = FoliaRemoteAudioStateDTO(
            fxEnabled: studio.fxEnabled,
            selectedPresetID: studio.selectedPresetID,
            selectedPresetName: activePresetName,
            bassPunch: Double(studio.bassPunch),
            detailExciter: Double(studio.detailExciter),
            stereoWidth: Double(studio.effectStereoWidth),
            reverbKind: studio.reverbKind.rawValue,
            reverbWetMix: Double(studio.reverbWetMix),
            spatialMode: studio.spatialMode.rawValue,
            spatialDepth: Double(studio.spatialDepth),
            semitones: studio.tuning.semitones,
            speed: studio.tuning.speed,
            lowPowerBypassed: settings.lowPowerMode,
            presets: presets
        )

        let duration = player.duration > 0 ? player.duration : Double(player.currentTrack?.duration ?? 0) / 1000.0
        let rawTime = max(0, player.livePlaybackTime + player.lyricsTimeOffset)
        let clampedTime = duration > 0 ? min(rawTime, duration) : rawTime
        let liked = player.currentTrack.map { account.isLiked($0.id) } ?? false
        let stageMode = FoliaStageMode.resolve(settings.foliaStageModeRaw).rawValue
        let bgMode = FoliaBackgroundMode.resolve(settings.foliaBackgroundModeRaw).rawValue
        let dto = FoliaRemoteControlStateDTO(
            protocolVersion: 1,
            stateRevision: stateRevision,
            trackId: player.currentTrack.map { String($0.id) },
            time: clampedTime,
            duration: duration,
            playing: player.isPlaying,
            stageMode: stageMode,
            backgroundMode: bgMode,
            isLiked: liked,
            playbackMode: player.playbackMode.rawValue,
            playbackModeLabel: player.playbackMode.shortTitle,
            queue: items,
            audio: audioDTO
        )
        guard let data = try? JSONEncoder().encode(dto) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func pushControlState() {
        guard isRunning, remoteControlEnabled, let json = buildControlStateJSON() else { return }
        engine.broadcastControlState(json)
    }

    private func executeWhitelistedRemoteCommand(_ cmd: FoliaRemoteCommandDTO) async -> (ok: Bool, message: String, errorCode: String?) {
        let player = PlayerService.shared
        let settings = SettingsManager.shared
        let studio = AudioStudioManager.shared
        let account = AccountStore.shared

        switch cmd.action {
        case "togglePlayPause":
            player.togglePlayPause()
            bumpRevision()
            pushClockSample(isSeek: false)
            pushControlState()
            return (true, "ok", nil)
        case "play":
            if !player.isPlaying {
                if player.hasCurrentTrack {
                    player.resumePlaybackReliably(reason: "folia-remote-play")
                } else {
                    player.togglePlayPause()
                }
            }
            bumpRevision()
            pushClockSample(isSeek: false)
            pushControlState()
            return (true, "ok", nil)
        case "pause":
            if player.isPlaying { player.pause() }
            bumpRevision()
            pushClockSample(isSeek: false)
            pushControlState()
            return (true, "ok", nil)
        case "next":
            player.next()
            bumpRevision()
            return (true, "ok", nil)
        case "previous":
            player.previous()
            bumpRevision()
            return (true, "ok", nil)
        case "seek":
            guard let sec = cmd.seconds, sec.isFinite, sec >= 0 else {
                return (false, "无效的进度值", "INVALID_SEEK")
            }
            guard let currentTrack = player.currentTrack else {
                return (false, "当前无正在播放歌曲", "NO_TRACK")
            }
            if let expectedID = cmd.trackId, expectedID != currentTrack.id {
                return (false, "歌曲已切换，已忽略旧歌进度跳转", "STALE_TRACK")
            }
            if let expectedKey = cmd.trackKey, !expectedKey.isEmpty, expectedKey != String(currentTrack.id) {
                return (false, "歌曲已切换，已忽略旧歌进度跳转", "STALE_TRACK")
            }
            let maxDuration = player.duration > 0 ? player.duration : Double(currentTrack.duration) / 1000.0
            let clampedTarget = maxDuration > 0 ? min(max(0, sec), maxDuration) : max(0, sec)
            player.seek(to: clampedTarget)
            bumpRevision()
            pushClockSample(isSeek: true)
            pushControlState()
            return (true, "ok", nil)
        case "toggleLike":
            guard let track = player.currentTrack else {
                return (false, "当前无正在播放歌曲", "NO_TRACK")
            }
            await account.toggleLike(track: track)
            bumpRevision()
            pushControlState()
            return (true, "ok", nil)
        case "cyclePlaybackMode":
            player.cyclePlaybackModeForExternalControl()
            bumpRevision()
            pushControlState()
            return (true, "ok", nil)
        case "playQueueIndex":
            guard let idx = cmd.upcomingIndex, let trackID = cmd.trackId, idx >= 0 else {
                return (false, "队列参数无效", "INVALID_QUEUE")
            }
            player.jumpToUpcoming(at: idx, matching: trackID)
            bumpRevision()
            pushControlState()
            return (true, "ok", nil)
        case "setStageMode":
            guard let raw = cmd.mode, let resolved = FoliaStageMode(rawValue: raw) else {
                return (false, "未知舞台模式", "INVALID_STAGE")
            }
            settings.foliaStageModeRaw = resolved.rawValue
            bumpRevision()
            return (true, "ok", nil)
        case "setBackgroundMode":
            guard let raw = cmd.backgroundMode, let resolved = FoliaBackgroundMode(rawValue: raw) else {
                return (false, "未知背景模式", "INVALID_BG")
            }
            settings.foliaBackgroundModeRaw = resolved.rawValue
            bumpRevision()
            return (true, "ok", nil)
        case "setAudioFxEnabled":
            guard let enabled = cmd.enabled else { return (false, "缺少开关参数", "INVALID_PARAM") }
            if enabled && settings.lowPowerMode { settings.lowPowerMode = false }
            studio.fxEnabled = enabled
            bumpRevision()
            pushControlState()
            return (true, "ok", nil)
        case "selectAudioPreset":
            guard let id = cmd.presetId, let preset = studio.allPresets.first(where: { $0.id == id }) else {
                return (false, "未找到对应音效预设", "INVALID_PRESET")
            }
            if id != AudioEffectPreset.flat.id && settings.lowPowerMode { settings.lowPowerMode = false }
            studio.selectPreset(preset)
            bumpRevision()
            pushControlState()
            return (true, "ok", nil)
        case "setAudioParams":
            if settings.lowPowerMode { settings.lowPowerMode = false }
            var touchedFx = false
            if let v = cmd.bassPunch, v.isFinite {
                studio.bassPunch = Float(max(0, min(1, v)))
                touchedFx = true
            }
            if let v = cmd.detailExciter, v.isFinite {
                studio.detailExciter = Float(max(0, min(1, v)))
                touchedFx = true
            }
            if let v = cmd.stereoWidth, v.isFinite {
                studio.effectStereoWidth = Float(max(0.5, min(1.8, v)))
                touchedFx = true
            }
            if let raw = cmd.reverbKind, let kind = AudioReverbKind(rawValue: raw) {
                studio.reverbKind = kind
                touchedFx = true
            }
            if let v = cmd.reverbWetMix, v.isFinite {
                studio.reverbWetMix = Float(max(0, min(100, v)))
                touchedFx = true
            }
            if let raw = cmd.spatialMode, let mode = AudioSpatialMode(rawValue: raw) {
                studio.spatialMode = mode
                touchedFx = true
            }
            if let v = cmd.spatialDepth, v.isFinite {
                studio.spatialDepth = Float(max(0, min(1, v)))
                touchedFx = true
            }
            if touchedFx && !studio.fxEnabled {
                studio.fxEnabled = true
            }
            if let semi = cmd.semitones {
                studio.tuning.semitones = max(-6, min(6, semi))
            }
            if let spd = cmd.speed, spd.isFinite {
                studio.tuning.speed = max(0.75, min(1.5, spd))
            }
            bumpRevision()
            pushControlState()
            return (true, "ok", nil)
        case "resetAudio":
            studio.resetEffectsToFlat()
            studio.resetTuningToDefault()
            bumpRevision()
            pushControlState()
            return (true, "ok", nil)
        default:
            return (false, "不允许的控制命令", "UNKNOWN_COMMAND")
        }
    }

    private func pushClockSample(isSeek: Bool = false) {
        guard isRunning else { return }
        let player = PlayerService.shared
        let settings = SettingsManager.shared
        let playing = player.isPlaying
        let duration = max(0, player.duration > 0 ? player.duration : Double(player.currentTrack?.duration ?? 0) / 1000.0)
        let rawTime = max(0, player.livePlaybackTime + player.lyricsTimeOffset)
        let time = duration > 0 ? min(rawTime, duration) : rawTime
        let rate = max(0.25, Double(AudioStudioManager.shared.tuning.effectivePlaybackRate))
        let trackIdStr = player.currentTrack.map { String($0.id) } ?? ""

        let spectrum = AudioSpectrum.shared
        let b0, b1, b2, b3, b4, b5: Float
        if spectrum.isLive && !settings.lowPowerMode && playing {
            b0 = spectrum.backgroundLevel(at: 0)
            b1 = spectrum.backgroundLevel(at: 1)
            b2 = spectrum.backgroundLevel(at: 2)
            b3 = spectrum.backgroundLevel(at: 3)
            b4 = spectrum.backgroundLevel(at: 4)
            b5 = spectrum.backgroundLevel(at: 5)
        } else {
            b0 = 0; b1 = 0; b2 = 0; b3 = 0; b4 = 0; b5 = 0
        }

        let json = String(
            format: "{\"time\":%.4f,\"playing\":%@,\"rate\":%.3f,\"duration\":%.3f,\"trackId\":\"%@\",\"rev\":%d,\"seek\":%@,\"bands\":[%.3f,%.3f,%.3f,%.3f,%.3f,%.3f]}",
            time,
            playing ? "true" : "false",
            rate,
            duration,
            trackIdStr,
            stateRevision,
            isSeek ? "true" : "false",
            b0, b1, b2, b3, b4, b5
        )
        engine.broadcastClock(json)
    }

    // MARK: - Pure Testable Protocol & QR Helpers

    nonisolated static func injectCastClient(into html: String) -> String {
        let baseStyle = "<style>html,body{background:#08090e !important;}</style>"
        let scriptTag = "<script src=\"/cast-client.js\" defer></script>"
        var out = html
        if let headClose = out.range(of: "</head>", options: .caseInsensitive) {
            out.insert(contentsOf: baseStyle, at: headClose.lowerBound)
        }
        if let bodyClose = out.range(of: "</body>", options: .caseInsensitive) {
            out.insert(contentsOf: scriptTag, at: bodyClose.lowerBound)
        } else {
            out.append(scriptTag)
        }
        return out
    }

    nonisolated static func formatSSEEvent(event: String, data: String) -> Data {
        let safeData = data.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "\ndata: ")
        return Data("event: \(event)\ndata: \(safeData)\n\n".utf8)
    }

    nonisolated static func parseHTTPRequestPath(from rawRequest: String) -> String? {
        guard let firstLine = rawRequest.split(whereSeparator: { $0 == "\r" || $0 == "\n" }).first else {
            return nil
        }
        let parts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0].uppercased() == "GET" else { return nil }
        let rawTarget = String(parts[1])
        let withoutQuery = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget
        guard let decoded = withoutQuery.removingPercentEncoding else { return nil }
        guard !decoded.contains("..") else { return nil }
        return decoded
    }

    nonisolated static func cleanBonjourDeviceName(_ raw: String, type: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // RAOP services are often formatted as "<MAC>@<Display Name>".
        if type.contains("_raop"), let at = name.firstIndex(of: "@") {
            name = String(name[name.index(after: at)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return name
    }

    nonisolated static func makeQRCodeImage(from string: String, scale: CGFloat = 8) -> PlatformImage? {
        guard let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        #if os(iOS)
        return UIImage(cgImage: cgImage)
        #else
        return NSImage(cgImage: cgImage, size: NSSize(width: transformed.extent.width, height: transformed.extent.height))
        #endif
    }

    /// Resolves both primary Wi-Fi/LAN IPv4 and iPhone Personal Hotspot (`bridge*`) IPv4 addresses.
    nonisolated static func resolveLocalIPv4Addresses() -> (lan: String?, hotspot: String?, fallback: String?) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return (nil, nil, nil) }
        defer { freeifaddrs(ifaddr) }

        var preferred: String?
        var hotspotBridge: String?
        var fallback: String?

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && isRunning && !isLoopback,
               let addr = interface.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let res = getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if res == 0 {
                    let ip = String(cString: hostname)
                    if !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") {
                        let name = String(cString: interface.ifa_name)
                        if name == "en0" || name == "en1" {
                            preferred = ip
                        } else if name.hasPrefix("bridge") {
                            hotspotBridge = ip
                        } else if !name.hasPrefix("pdp_ip") && !name.hasPrefix("utun") && fallback == nil {
                            fallback = ip
                        }
                    }
                }
            }
            ptr = interface.ifa_next
        }
        return (preferred, hotspotBridge, fallback)
    }

    /// Resolves the device's primary Wi-Fi / Ethernet LAN IPv4 address (prefers `en0`, skips loopback & link-local).
    nonisolated static func resolveLocalIPv4Address() -> String? {
        let addresses = resolveLocalIPv4Addresses()
        return addresses.lan ?? addresses.hotspot ?? addresses.fallback
    }

    private struct SSDPCandidate: Sendable {
        let hostIP: String
        let serverHeader: String?
        let locationURL: URL?
    }

    /// Parses `<friendlyName>...</friendlyName>` from a UPnP device description XML document.
    nonisolated static func extractUPnPFriendlyName(from xml: String) -> String? {
        let lower = xml.lowercased()
        guard let openRange = lower.range(of: "<friendlyname>"),
              let closeRange = lower.range(of: "</friendlyname>", range: openRange.upperBound..<lower.endIndex) else {
            return nil
        }
        let rawSlice = xml[openRange.upperBound..<closeRange.lowerBound]
        let decoded = rawSlice
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return decoded.isEmpty ? nil : decoded
    }

    /// Short non-blocking UDP SSDP M-SEARCH to spot DLNA/UPnP Smart TVs on the LAN.
    nonisolated private static func performLightweightSSDPScan(timeoutSeconds: Double) -> [SSDPCandidate] {
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { Darwin.close(fd) }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: 0, tv_usec: 350_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = CFSwapInt16HostToBig(1900)
        inet_pton(AF_INET, "239.255.255.250", &dest.sin_addr)

        let query =
            "M-SEARCH * HTTP/1.1\r\n" +
            "HOST: 239.255.255.250:1900\r\n" +
            "MAN: \"ssdp:discover\"\r\n" +
            "MX: 2\r\n" +
            "ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n"

        _ = query.withCString { cstr in
            withUnsafePointer(to: &dest) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.sendto(fd, cstr, strlen(cstr), 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        var seenHosts = Set<String>()
        var candidates: [SSDPCandidate] = []
        var buffer = [UInt8](repeating: 0, count: 2048)

        while Date() < deadline {
            var sender = sockaddr_in()
            var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &sender) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.recvfrom(fd, &buffer, buffer.count, 0, sockPtr, &senderLen)
                }
            }
            if n <= 0 { continue }
            let text = String(decoding: buffer[0..<n], as: UTF8.self)
            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var addrCopy = sender.sin_addr
            inet_ntop(AF_INET, &addrCopy, &ipBuf, socklen_t(INET_ADDRSTRLEN))
            let hostIP = String(cString: ipBuf)
            guard !hostIP.isEmpty, seenHosts.insert(hostIP).inserted else { continue }

            let serverHeader = extractHeader("SERVER", from: text)
            let locationURL = extractHeader("LOCATION", from: text).flatMap { URL(string: $0) }
            candidates.append(SSDPCandidate(hostIP: hostIP, serverHeader: serverHeader, locationURL: locationURL))
        }
        return candidates
    }

    nonisolated private static func resolveSSDPDeviceNames(_ candidates: [SSDPCandidate]) async -> [FoliaCastDevice] {
        guard !candidates.isEmpty else { return [] }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 1.2
        config.timeoutIntervalForResource = 1.5
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let limited = Array(candidates.prefix(6))
        return await withTaskGroup(of: FoliaCastDevice.self) { group in
            for candidate in limited {
                group.addTask {
                    var friendlyName: String?
                    if let url = candidate.locationURL {
                        if let (data, response) = try? await session.data(from: url),
                           let http = response as? HTTPURLResponse,
                           (200..<300).contains(http.statusCode) {
                            let xml = String(decoding: data.prefix(32_768), as: UTF8.self)
                            friendlyName = extractUPnPFriendlyName(from: xml)
                        }
                    }

                    let displayName: String
                    if let friendlyName {
                        displayName = friendlyName
                    } else if let serverHeader = candidate.serverHeader, !serverHeader.isEmpty {
                        let firstToken = serverHeader.split(separator: " ").first.map(String.init) ?? serverHeader
                        displayName = "\(firstToken) (\(candidate.hostIP))"
                    } else {
                        displayName = "局域网智能电视 (\(candidate.hostIP))"
                    }

                    return FoliaCastDevice(
                        id: "dlna:\(candidate.hostIP)",
                        name: displayName,
                        kind: .dlnaTV,
                        detail: "智能电视 · \(candidate.hostIP)"
                    )
                }
            }
            var resolved: [FoliaCastDevice] = []
            for await device in group {
                resolved.append(device)
            }
            return resolved
        }
    }

    nonisolated private static func extractHeader(_ key: String, from raw: String) -> String? {
        let target = key.lowercased() + ":"
        for line in raw.split(whereSeparator: { $0 == "\r" || $0 == "\n" }) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix(target) {
                return String(trimmed.dropFirst(target.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
