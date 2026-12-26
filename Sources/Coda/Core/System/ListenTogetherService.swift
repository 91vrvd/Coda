import Combine
import Foundation
import Network
#if os(iOS)
import UIKit
#endif

// MARK: - Sync Protocol Models

struct ListenTogetherTrackDTO: Codable, Equatable, Sendable {
    let id: Int
    let name: String
    let artists: String
    let album: String
    let coverURL: String?
    let durationMS: Int
    let providerRaw: String

    init(from track: Track) {
        self.id = track.id
        self.name = track.name
        self.artists = track.artistNames
        self.album = track.album.name
        self.coverURL = track.album.picUrl
        self.durationMS = track.durationMS
        self.providerRaw = track.provider.rawValue
    }

    func toFallbackTrack() -> Track? {
        let payload: [String: Any] = [
            "id": id,
            "name": name,
            "dt": durationMS,
            "ar": artists.split(separator: "/").map { ["id": 0, "name": $0.trimmingCharacters(in: .whitespaces)] },
            "al": ["id": 0, "name": album, "picUrl": coverURL ?? ""],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return try? JSONDecoder().decode(Track.self, from: data)
    }
}

struct ListenTogetherPacket: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case hello
        case members
        case state
        case chat
        case reaction
        case ping
    }

    let kind: Kind
    let sender: String
    let roomCode: String
    let sentAt: TimeInterval
    var track: ListenTogetherTrackDTO?
    var isPlaying: Bool?
    var position: TimeInterval?
    var text: String?
    var members: [String]?
}

struct ListenTogetherMessage: Identifiable, Equatable, Sendable {
    let id = UUID()
    let sender: String
    let text: String
    let isSystem: Bool
    let time: Date
}

struct NearbyListenRoom: Identifiable, Equatable, Sendable {
    let id: String
    let roomCode: String
    let hostName: String
    let endpoint: NWEndpoint?

    static func == (lhs: NearbyListenRoom, rhs: NearbyListenRoom) -> Bool {
        lhs.id == rhs.id && lhs.roomCode == rhs.roomCode && lhs.hostName == rhs.hostName
    }
}

// MARK: - Listen Together Service (LAN Bonjour Direct + Optional Remote WebSocket)

@MainActor
public final class ListenTogetherService: ObservableObject {
    public static let shared = ListenTogetherService()

    static let bonjourServiceType = "_coda-together._tcp"
    static let defaultDriftSeekThreshold: TimeInterval = 1.5

    enum Role: String, Equatable {
        case idle
        case host
        case guest
    }

    enum TransportMode: String, Equatable {
        case none
        case lan
        case remoteWebSocket
    }

    @Published private(set) var role: Role = .idle
    @Published private(set) var transport: TransportMode = .none
    @Published private(set) var roomCode: String = ""
    @Published private(set) var remoteServerURL: String = ""
    @Published private(set) var localAddressHint: String = ""
    @Published private(set) var statusMessage: String = "未加入房间"
    @Published private(set) var members: [String] = []
    @Published private(set) var messages: [ListenTogetherMessage] = []
    @Published private(set) var nearbyRooms: [NearbyListenRoom] = []
    @Published private(set) var isBrowsingNearby = false
    @Published private(set) var syncedTrackTitle: String = ""
    @Published private(set) var syncedIsPlaying: Bool = false
    @Published private(set) var lastReaction: (emoji: String, sender: String, id: UUID)?
    @Published var isSheetPresented = false
    @Published var nickname: String {
        didSet {
            UserDefaults.standard.set(nickname, forKey: "settings.listenTogether.nickname")
        }
    }

    var isActive: Bool { role != .idle }

    // Pure testable sync math helpers
    nonisolated static func compensatedPosition(
        position: TimeInterval,
        isPlaying: Bool,
        sentAt: TimeInterval,
        now: TimeInterval,
        duration: TimeInterval
    ) -> TimeInterval {
        let elapsed = isPlaying ? max(0, min(15.0, now - sentAt)) : 0
        let target = max(0, position + elapsed)
        return duration > 0 ? min(target, duration) : target
    }

    nonisolated static func shouldSeek(
        localPosition: TimeInterval,
        targetPosition: TimeInterval,
        threshold: TimeInterval = defaultDriftSeekThreshold
    ) -> Bool {
        abs(localPosition - targetPosition) > threshold
    }

    nonisolated static func makeInviteURL(serverURL: String, roomCode: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = "coda"
        comps.host = "listen-together"
        var items = [URLQueryItem(name: "room", value: roomCode)]
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "server", value: trimmed))
        }
        comps.queryItems = items
        return comps.url
    }

    nonisolated static func generateRoomCode() -> String {
        String(format: "%06d", Int.random(in: 100_000...999_999))
    }

    // Internal networking state (strictly nil/stopped when idle)
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var lanConnections: [ObjectIdentifier: NWConnection] = [:]
    private var guestLANConnection: NWConnection?
    private var receiveBuffers: [ObjectIdentifier: Data] = [:]
    private var webSocketTask: URLSessionWebSocketTask?
    private var wsReceiveTask: Task<Void, Never>?
    private var heartbeatTimer: Timer?
    private var playerCancellables: Set<AnyCancellable> = []
    private var isApplyingRemoteState = false
    private var lastSyncedTrackID: Int?

    private init() {
        let savedName = UserDefaults.standard.string(forKey: "settings.listenTogether.nickname")
        #if os(iOS)
        self.nickname = savedName ?? UIDevice.current.name
        #else
        self.nickname = savedName ?? (Host.current().localizedName ?? "Mac")
        #endif
        self.remoteServerURL = UserDefaults.standard.string(forKey: "settings.listenTogether.serverURL") ?? ""
    }

    // MARK: - Invite Link Handling

    public func handleInviteURL(_ url: URL) {
        guard url.scheme?.lowercased() == "coda",
              url.host?.lowercased() == "listen-together" else { return }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let code = comps?.queryItems?.first(where: { $0.name == "room" })?.value ?? ""
        let server = comps?.queryItems?.first(where: { $0.name == "server" })?.value ?? ""
        isSheetPresented = true
        if !server.isEmpty, !code.isEmpty {
            joinRemoteRoom(serverURL: server, roomCode: code)
        } else if !code.isEmpty {
            startBrowsingNearby()
            statusMessage = "正在局域网寻找房间 \(code)…"
        }
    }

    // MARK: - Nearby LAN Discovery

    func startBrowsingNearby() {
        stopBrowsingNearby()
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let newBrowser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.bonjourServiceType, domain: nil), using: params)
        newBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            let parsed: [NearbyListenRoom] = results.compactMap { result in
                guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                var code = ""
                var host = name
                if case .bonjour(let txt) = result.metadata {
                    if let c = txt.dictionary["room"], !c.isEmpty { code = c }
                    if let h = txt.dictionary["host"], !h.isEmpty { host = h }
                }
                return NearbyListenRoom(id: name, roomCode: code.isEmpty ? "------" : code, hostName: host, endpoint: result.endpoint)
            }
            Task { @MainActor [weak self] in
                self?.nearbyRooms = parsed
            }
        }
        newBrowser.start(queue: .main)
        browser = newBrowser
        isBrowsingNearby = true
    }

    func stopBrowsingNearby() {
        browser?.cancel()
        browser = nil
        isBrowsingNearby = false
        nearbyRooms = []
    }

    // MARK: - Create / Join Rooms

    func hostLANRoom() {
        leaveRoom()
        let code = Self.generateRoomCode()
        do {
            let params = NWParameters.tcp
            params.includePeerToPeer = true
            let nwListener = try NWListener(using: params)
            let txt = NWTXTRecord(["room": code, "host": nickname])
            nwListener.service = NWListener.Service(name: "Coda-\(code)", type: Self.bonjourServiceType, txtRecord: txt)
            nwListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        let port = nwListener.port?.rawValue ?? 0
                        self.localAddressHint = port > 0 ? "端口 \(port)（同 Wi-Fi 自动发现）" : "同 Wi-Fi 自动发现"
                        self.statusMessage = "局域网房间已开启，等待好友加入"
                    case .failed(let error):
                        self.statusMessage = "局域网房间启动失败：\(error.localizedDescription)"
                        self.leaveRoom()
                    default:
                        break
                    }
                }
            }
            nwListener.newConnectionHandler = { [weak self] conn in
                Task { @MainActor [weak self] in
                    self?.acceptLANConnection(conn)
                }
            }
            nwListener.start(queue: .main)
            listener = nwListener
            role = .host
            transport = .lan
            roomCode = code
            members = [nickname]
            messages = [ListenTogetherMessage(sender: "系统", text: "已创建局域网房间 \(code)，同一 Wi-Fi 的设备可直接加入。", isSystem: true, time: Date())]
            observeHostPlayer()
            startHeartbeat()
        } catch {
            statusMessage = "创建房间失败：\(error.localizedDescription)"
        }
    }

    func joinLANRoom(_ room: NearbyListenRoom) {
        guard let endpoint = room.endpoint else { return }
        leaveRoom()
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let conn = NWConnection(to: endpoint, using: params)
        setupGuestLANConnection(conn, roomCode: room.roomCode, label: room.hostName)
    }

    func joinLANRoom(address: String) {
        let parts = address.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2, let port = NWEndpoint.Port(String(parts[1])) else {
            statusMessage = "请输入正确的 IP:端口（如 192.168.1.10:54321）"
            return
        }
        leaveRoom()
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let conn = NWConnection(host: NWEndpoint.Host(String(parts[0])), port: port, using: params)
        setupGuestLANConnection(conn, roomCode: "LAN", label: String(parts[0]))
    }

    func hostOrJoinRemoteRoom(serverURL: String, roomCode inputCode: String, asHost: Bool) {
        let cleanServer = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanServer.isEmpty else {
            statusMessage = "请先填写远程 WebSocket 房间服务地址"
            return
        }
        UserDefaults.standard.set(cleanServer, forKey: "settings.listenTogether.serverURL")
        self.remoteServerURL = cleanServer
        let code = inputCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.generateRoomCode()
            : inputCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if asHost {
            connectRemoteWebSocket(serverURL: cleanServer, roomCode: code, role: .host)
        } else {
            connectRemoteWebSocket(serverURL: cleanServer, roomCode: code, role: .guest)
        }
    }

    func joinRemoteRoom(serverURL: String, roomCode: String) {
        hostOrJoinRemoteRoom(serverURL: serverURL, roomCode: roomCode, asHost: false)
    }

    private func connectRemoteWebSocket(serverURL: String, roomCode: String, role: Role) {
        leaveRoom()
        var base = serverURL
        if base.hasPrefix("https://") { base = "wss://" + base.dropFirst(8) }
        else if base.hasPrefix("http://") { base = "ws://" + base.dropFirst(7) }
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: "\(base)/room/\(roomCode)") else {
            statusMessage = "服务器地址格式无效"
            return
        }
        let task = URLSession.shared.webSocketTask(with: url)
        webSocketTask = task
        self.role = role
        self.transport = .remoteWebSocket
        self.roomCode = roomCode
        self.members = [nickname]
        self.statusMessage = role == .host ? "已连接远程房间（房主）" : "已连接远程房间（听众）"
        self.messages = [ListenTogetherMessage(sender: "系统", text: "已加入远程房间 \(roomCode)。", isSystem: true, time: Date())]
        task.resume()
        sendPacket(ListenTogetherPacket(kind: .hello, sender: nickname, roomCode: roomCode, sentAt: Date().timeIntervalSince1970))
        if role == .host {
            observeHostPlayer()
            startHeartbeat()
            broadcastCurrentState()
        }
        wsReceiveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let ws = self.webSocketTask else { break }
                do {
                    let msg = try await ws.receive()
                    if case .string(let text) = msg, let data = text.data(using: .utf8) {
                        self.handleIncomingData(data, fromConnection: nil)
                    } else if case .data(let data) = msg {
                        self.handleIncomingData(data, fromConnection: nil)
                    }
                } catch {
                    self.statusMessage = "远程连接已断开"
                    break
                }
            }
        }
    }

    func leaveRoom() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        playerCancellables.removeAll()
        listener?.cancel()
        listener = nil
        for (_, conn) in lanConnections { conn.cancel() }
        lanConnections.removeAll()
        guestLANConnection?.cancel()
        guestLANConnection = nil
        receiveBuffers.removeAll()
        wsReceiveTask?.cancel()
        wsReceiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        role = .idle
        transport = .none
        roomCode = ""
        localAddressHint = ""
        members = []
        statusMessage = "未加入房间"
        lastSyncedTrackID = nil
        syncedTrackTitle = ""
        syncedIsPlaying = false
    }

    // MARK: - Chat & Reactions

    func sendChat(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isActive, !trimmed.isEmpty else { return }
        let pkt = ListenTogetherPacket(kind: .chat, sender: nickname, roomCode: roomCode, sentAt: Date().timeIntervalSince1970, text: trimmed)
        sendPacket(pkt)
        messages.append(ListenTogetherMessage(sender: nickname, text: trimmed, isSystem: false, time: Date()))
    }

    func sendReaction(_ emoji: String) {
        guard isActive else { return }
        let pkt = ListenTogetherPacket(kind: .reaction, sender: nickname, roomCode: roomCode, sentAt: Date().timeIntervalSince1970, text: emoji)
        sendPacket(pkt)
        lastReaction = (emoji, nickname, UUID())
    }

    func broadcastCurrentState() {
        guard role == .host, isActive else { return }
        let player = PlayerService.shared
        let dto = player.currentTrack.map { ListenTogetherTrackDTO(from: $0) }
        let pkt = ListenTogetherPacket(
            kind: .state,
            sender: nickname,
            roomCode: roomCode,
            sentAt: Date().timeIntervalSince1970,
            track: dto,
            isPlaying: player.isPlaying,
            position: player.progress
        )
        syncedTrackTitle = dto?.name ?? ""
        syncedIsPlaying = player.isPlaying
        sendPacket(pkt)
    }

    // MARK: - LAN Connection Management

    private func acceptLANConnection(_ conn: NWConnection) {
        let id = ObjectIdentifier(conn)
        lanConnections[id] = conn
        conn.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    self.broadcastCurrentState()
                case .failed, .cancelled:
                    self.lanConnections.removeValue(forKey: id)
                    self.receiveBuffers.removeValue(forKey: id)
                default:
                    break
                }
            }
        }
        conn.start(queue: .main)
        receiveLoop(on: conn)
    }

    private func setupGuestLANConnection(_ conn: NWConnection, roomCode: String, label: String) {
        guestLANConnection = conn
        role = .guest
        transport = .lan
        self.roomCode = roomCode
        members = [label, nickname]
        statusMessage = "正在连接 \(label)…"
        conn.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    self.statusMessage = "已连接 \(label)，正在同步播放"
                    self.messages.append(ListenTogetherMessage(sender: "系统", text: "已加入 \(label) 的房间。", isSystem: true, time: Date()))
                    self.sendPacket(ListenTogetherPacket(kind: .hello, sender: self.nickname, roomCode: self.roomCode, sentAt: Date().timeIntervalSince1970))
                case .failed(let error):
                    self.statusMessage = "连接失败：\(error.localizedDescription)"
                    self.leaveRoom()
                case .cancelled:
                    break
                default:
                    break
                }
            }
        }
        conn.start(queue: .main)
        receiveLoop(on: conn)
    }

    private func receiveLoop(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let id = ObjectIdentifier(conn)
                if let data, !data.isEmpty {
                    var buf = self.receiveBuffers[id] ?? Data()
                    buf.append(data)
                    while let nl = buf.firstIndex(of: 0x0A) {
                        let line = buf.prefix(upTo: nl)
                        buf.removeSubrange(...nl)
                        if !line.isEmpty {
                            self.handleIncomingData(Data(line), fromConnection: conn)
                        }
                    }
                    self.receiveBuffers[id] = buf
                }
                if error == nil && !isComplete {
                    self.receiveLoop(on: conn)
                } else {
                    self.lanConnections.removeValue(forKey: id)
                    self.receiveBuffers.removeValue(forKey: id)
                }
            }
        }
    }

    private func sendPacket(_ packet: ListenTogetherPacket, excluding: NWConnection? = nil) {
        guard let json = try? JSONEncoder().encode(packet) else { return }
        if transport == .remoteWebSocket {
            if let str = String(data: json, encoding: .utf8) {
                webSocketTask?.send(.string(str)) { _ in }
            }
            return
        }
        var framed = json
        framed.append(0x0A)
        if role == .host {
            for (_, conn) in lanConnections {
                if let excluding, conn === excluding { continue }
                conn.send(content: framed, completion: .contentProcessed { _ in })
            }
        } else if let conn = guestLANConnection {
            conn.send(content: framed, completion: .contentProcessed { _ in })
        }
    }

    private func handleIncomingData(_ data: Data, fromConnection sourceConn: NWConnection?) {
        guard let pkt = try? JSONDecoder().decode(ListenTogetherPacket.self, from: data) else { return }
        switch pkt.kind {
        case .hello:
            if !members.contains(pkt.sender) {
                members.append(pkt.sender)
            }
            messages.append(ListenTogetherMessage(sender: "系统", text: "\(pkt.sender) 加入了房间", isSystem: true, time: Date()))
            if role == .host {
                let memberPkt = ListenTogetherPacket(kind: .members, sender: nickname, roomCode: roomCode, sentAt: Date().timeIntervalSince1970, members: members)
                sendPacket(memberPkt)
                broadcastCurrentState()
            }
        case .members:
            if let list = pkt.members, !list.isEmpty {
                members = list
            }
        case .chat:
            if let text = pkt.text, !text.isEmpty {
                messages.append(ListenTogetherMessage(sender: pkt.sender, text: text, isSystem: false, time: Date()))
            }
            if role == .host, let sourceConn {
                sendPacket(pkt, excluding: sourceConn)
            }
        case .reaction:
            if let emoji = pkt.text, !emoji.isEmpty {
                lastReaction = (emoji, pkt.sender, UUID())
            }
            if role == .host, let sourceConn {
                sendPacket(pkt, excluding: sourceConn)
            }
        case .state:
            if role == .guest {
                applyRemoteState(pkt)
            }
        case .ping:
            break
        }
    }

    // MARK: - Playback Sync

    private func observeHostPlayer() {
        playerCancellables.removeAll()
        let player = PlayerService.shared
        player.$currentTrack
            .removeDuplicates { $0?.id == $1?.id }
            .sink { [weak self] _ in self?.broadcastCurrentState() }
            .store(in: &playerCancellables)
        player.$isPlaying
            .removeDuplicates()
            .sink { [weak self] _ in self?.broadcastCurrentState() }
            .store(in: &playerCancellables)
    }

    private func startHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.role == .host, self.isActive else { return }
                self.broadcastCurrentState()
            }
        }
    }

    private func applyRemoteState(_ pkt: ListenTogetherPacket) {
        guard !isApplyingRemoteState else { return }
        isApplyingRemoteState = true
        defer { isApplyingRemoteState = false }

        let player = PlayerService.shared
        let now = Date().timeIntervalSince1970
        let targetPlaying = pkt.isPlaying ?? false
        let rawPos = pkt.position ?? 0
        syncedTrackTitle = pkt.track?.name ?? ""
        syncedIsPlaying = targetPlaying

        if let dto = pkt.track {
            let needsTrackSwitch = player.currentTrack?.id != dto.id && lastSyncedTrackID != dto.id
            if needsTrackSwitch {
                lastSyncedTrackID = dto.id
                if let fallback = dto.toFallbackTrack() {
                    player.play(tracks: [fallback], source: .none, startAt: fallback)
                    if !targetPlaying {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            player.pause()
                        }
                    }
                    return
                }
            }
        }

        let duration = player.duration > 0 ? player.duration : Double(pkt.track?.durationMS ?? 0) / 1000.0
        let targetPos = Self.compensatedPosition(
            position: rawPos,
            isPlaying: targetPlaying,
            sentAt: pkt.sentAt,
            now: now,
            duration: duration
        )

        if targetPlaying && !player.isPlaying && player.hasCurrentTrack {
            player.resumePlaybackReliably(reason: "listen-together-sync")
        } else if !targetPlaying && player.isPlaying {
            player.pause()
        }

        if Self.shouldSeek(localPosition: player.progress, targetPosition: targetPos) {
            player.seek(to: targetPos)
        }
    }
}
