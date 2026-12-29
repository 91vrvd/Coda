import Foundation
import Testing
@testable import CodaCore

@Suite("FoliaCast Remote Control Security Gate")
struct FoliaCastRemoteControlTests {

    @Test("Default read-only mode rejects pairing and all remote commands")
    func defaultReadOnlyRejectsEverything() {
        let gate = FoliaRemoteSecurityGate()
        #expect(!gate.isEnabled)
        #expect(gate.infoSnapshot().remoteControlEnabled == false)

        let pair = gate.submitPairing(code: "123456", deviceName: "轩逸车机", peerAddress: "172.20.10.3")
        #expect(pair == .disabled)

        let auth = gate.validateAuthorized(bearerToken: "any-token", peerAddress: "172.20.10.3")
        #expect(auth == .failure(.remoteDisabled))
    }

    @Test("Explicit opt-in + 6-digit code + phone approval + revocation lifecycle")
    func fullPairingApprovalAndRevocationLifecycle() {
        let gate = FoliaRemoteSecurityGate()
        gate.setEnabled(true)
        let code = gate.currentPairingCode
        #expect(code.count == 6)

        // Non-LAN peer must be rejected even with right code
        #expect(gate.submitPairing(code: code, deviceName: "Public", peerAddress: "8.8.8.8") == .forbiddenPeer)

        // Wrong code rejected
        #expect(gate.submitPairing(code: "000000", deviceName: "轩逸车机", peerAddress: "172.20.10.3") == .invalidCode)

        // Right code enters pending approval on phone
        let submit = gate.submitPairing(code: code, deviceName: "轩逸车机", peerAddress: "172.20.10.3")
        guard case .pendingApproval(let reqId) = submit else {
            Issue.record("Expected pendingApproval, got \(submit)")
            return
        }
        #expect(gate.pollPairingStatus(requestId: reqId) == .pending)

        // Approve explicitly on phone
        let approvedDevice = gate.approvePendingRequest(id: reqId)
        #expect(approvedDevice != nil)
        #expect(gate.currentPairingCode != code || gate.currentPairingCode.count == 6)

        let poll = gate.pollPairingStatus(requestId: reqId)
        guard case .approved(let token) = poll else {
            Issue.record("Expected approved token, got \(poll)")
            return
        }

        // Authorized local peer succeeds
        if case .success(let dev) = gate.validateAuthorized(bearerToken: token, peerAddress: "172.20.10.3") {
            #expect(dev.deviceName == "轩逸车机")
        } else {
            Issue.record("Expected valid authorization for approved token")
        }

        // Revocation invalidates token immediately
        gate.revokeAllDevices()
        #expect(gate.validateAuthorized(bearerToken: token, peerAddress: "172.20.10.3") == .failure(.unauthorized))
    }

    @Test("Rejected pairing and brute-force rate limiting")
    func rejectionAndRateLimit() {
        let gate = FoliaRemoteSecurityGate()
        gate.setEnabled(true)
        let code = gate.currentPairingCode

        let submit = gate.submitPairing(code: code, deviceName: "未知设备", peerAddress: "192.168.1.50")
        guard case .pendingApproval(let reqId) = submit else {
            Issue.record("Expected pending approval")
            return
        }
        gate.rejectPendingRequest(id: reqId)
        #expect(gate.pollPairingStatus(requestId: reqId) == .rejected)

        // 5 consecutive invalid attempts trigger 60s lockout
        let now = Date()
        for _ in 0..<4 {
            #expect(gate.submitPairing(code: "999999", deviceName: "Brute", peerAddress: "172.20.10.5", now: now) == .invalidCode)
        }
        let fifth = gate.submitPairing(code: "999999", deviceName: "Brute", peerAddress: "172.20.10.5", now: now)
        guard case .rateLimited(let sec) = fifth else {
            Issue.record("Expected rateLimited on 5th bad attempt, got \(fifth)")
            return
        }
        #expect(sec == 60)
    }

    @Test("Whitelist command actions and HTTP POST/GET parsing")
    func whitelistAndHTTPParsing() {
        #expect(FoliaRemoteSecurityGate.isAllowedCommandAction("togglePlayPause"))
        #expect(FoliaRemoteSecurityGate.isAllowedCommandAction("playQueueIndex"))
        #expect(FoliaRemoteSecurityGate.isAllowedCommandAction("selectAudioPreset"))
        #expect(FoliaRemoteSecurityGate.isAllowedCommandAction("setAudioParams"))
        #expect(!FoliaRemoteSecurityGate.isAllowedCommandAction("execShell"))
        #expect(!FoliaRemoteSecurityGate.isAllowedCommandAction("deleteLibrary"))

        #expect(FoliaRemoteSecurityGate.isLocalPeerAddress("172.20.10.3"))
        #expect(FoliaRemoteSecurityGate.isLocalPeerAddress("192.168.31.20"))
        #expect(FoliaRemoteSecurityGate.isLocalPeerAddress("::ffff:127.0.0.1"))
        #expect(!FoliaRemoteSecurityGate.isLocalPeerAddress("1.1.1.1"))

        let raw = Data("POST /api/remote/command HTTP/1.1\r\nHost: 172.20.10.1:18765\r\nAuthorization: Bearer abc123\r\nContent-Length: 27\r\n\r\n{\"action\":\"togglePlayPause\"}".utf8)
        let req = FoliaHTTPRequest.parse(from: raw)
        #expect(req?.method == "POST")
        #expect(req?.path == "/api/remote/command")
        #expect(req?.bearerToken == "abc123")
        #expect(String(decoding: req?.body ?? Data(), as: UTF8.self) == "{\"action\":\"togglePlayPause\"}")
    }

    @Test("Session intent survives sheet dismissal, lock/background & transient drops until explicit stop")
    func sessionPersistenceAndRecoveryPolicy() {
        let policy = FoliaCastSessionIntentPolicy()
        #expect(!policy.isUserCastingIntentActive)

        policy.markUserStarted()
        policy.markListenerReady()
        #expect(policy.isUserCastingIntentActive)
        #expect(!policy.shouldRecoverListener)

        // Closing cast sheet or having 0 clients must NOT end explicit session
        #expect(policy.handleSheetClosedOrIdleZeroClients() == true)
        #expect(policy.isUserCastingIntentActive)

        // Transient hotspot drop or iOS suspension marks recovery without erasing user intent
        policy.markTransientInterruption()
        #expect(policy.isUserCastingIntentActive)
        #expect(policy.shouldRecoverListener)

        // Listener recovers cleanly when foreground/network returns
        policy.markListenerReady()
        #expect(!policy.shouldRecoverListener)

        // Explicit stop ends session intent permanently until user starts again
        policy.markUserStopped()
        #expect(!policy.isUserCastingIntentActive)
        #expect(!policy.shouldRecoverListener)
    }

    @Test("Diagnostic log rate-limits repeats and redacts bearer tokens")
    func diagnosticLogSanitizationAndRateLimit() {
        let log = FoliaCastDiagnosticLog(maxEntries: 5, rateLimitSeconds: 5.0)
        let t0 = Date()
        log.record(category: "sse_disconnected", detail: "peer_eof", now: t0)
        log.record(category: "sse_disconnected", detail: "peer_eof", now: t0.addingTimeInterval(1.0))
        log.record(category: "auth_warn", detail: "Authorization: Bearer secret-token-999", now: t0.addingTimeInterval(2.0))

        let lines = log.recentFormattedLines()
        #expect(lines.count == 2)
        #expect(lines.contains { $0.contains("×2") })
        #expect(lines.allSatisfy { !$0.contains("secret-token-999") })
        #expect(lines.contains { $0.contains("Bearer [REDACTED]") })
    }
}
