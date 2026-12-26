import Foundation
import Testing
@testable import CodaCore

@Suite("Coda AI Product Knowledge Assistant")
struct CodaAIAssistantTests {
    @Test func dailyQuotaResetsAtUTC00AndEnforcesCooldown() {
        let suite = "coda.test.ai.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let beforeReset = ISO8601DateFormatter().date(from: "2026-12-26T23:59:00Z")!
        let afterReset = ISO8601DateFormatter().date(from: "2026-12-27T00:01:00Z")!

        #expect(CodaAIAssistantService.remainingQuota(defaults: defaults, now: beforeReset) == 7)
        for _ in 0..<7 {
            _ = CodaAIAssistantService.consumeOneQuota(defaults: defaults, now: beforeReset)
        }
        #expect(CodaAIAssistantService.remainingQuota(defaults: defaults, now: beforeReset) == 0)
        #expect(CodaAIAssistantService.cooldownSecondsLeft(defaults: defaults, now: beforeReset.addingTimeInterval(5)) > 0)
        #expect(CodaAIAssistantService.cooldownSecondsLeft(defaults: defaults, now: beforeReset.addingTimeInterval(20)) == 0)

        // After UTC 00:00 (08:00 BJT), quota automatically resets to 7.
        #expect(CodaAIAssistantService.remainingQuota(defaults: defaults, now: afterReset) == 7)
    }

    @Test func knowledgeSearchMatchesCoreProductQueries() {
        #expect(CodaAIAssistantService.searchKnowledge(query: "高斯模糊").first?.id == "custom-bg")
        #expect(CodaAIAssistantService.searchKnowledge(query: "听歌识曲").first?.id == "song-recognition")
        #expect(CodaAIAssistantService.searchKnowledge(query: "锁屏动态封面").first?.id == "lockscreen-dynamic")
        #expect(CodaAIAssistantService.searchKnowledge(query: "免登录").first?.id == "local-sync")
        #expect(CodaAIAssistantService.searchKnowledge(query: "反馈bug").first?.actions.contains(.openGitHubIssue) == true)
    }

    @Test func actionTagParserExtractsAndCleansReply() {
        let raw = "你可以在设置开启自定义背景并调节高斯模糊。\n[ACTION:openCustomBackground] [ACTION:openAuthorGitHub] [ACTION:openCustomBackground]"
        let parsed = CodaAIAssistantService.parseActions(from: raw)
        #expect(!parsed.cleanText.contains("[ACTION:"))
        #expect(parsed.actions == [.openCustomBackground, .openAuthorGitHub])
    }

    @Test func offlineFallbackIncludesActionableButtons() {
        let msg = CodaAIAssistantService.buildOfflineAnswer(for: "怎么把 LiveContainer 数据导出来")
        #expect(msg.isOfflineFallback)
        #expect(msg.actions.contains(.openLocalSync))
    }

    @Test func endpointNormalizationAndBYOKResolutionWork() {
        #expect(CodaAIConfig.normalizeEndpointURL("https://api.megaseek.dev/v1") == "https://api.megaseek.dev/v1/chat/completions")
        #expect(CodaAIConfig.normalizeEndpointURL("https://api.megaseek.dev/v1/") == "https://api.megaseek.dev/v1/chat/completions")
        #expect(CodaAIConfig.normalizeEndpointURL("https://demo.workers.dev/ask") == "https://demo.workers.dev/ask")

        let builtInFree = CodaAIAssistantService.resolveConnection(
            customBaseURL: "", customAPIKey: nil, customModel: "",
            builtInEndpoint: "https://api.megaseek.dev/v1/chat/completions",
            builtInKey: "placeholder", builtInModel: "deepseek-v4.1-flash", builtInUnlimited: false
        )
        #expect(!builtInFree.isCustomBYOK && !builtInFree.isUnlimited)

        let byok = CodaAIAssistantService.resolveConnection(
            customBaseURL: "https://api.megaseek.dev/v1", customAPIKey: "user-own-key", customModel: "",
            builtInEndpoint: "https://api.megaseek.dev/v1/chat/completions",
            builtInKey: "placeholder", builtInModel: "deepseek-v4.1-flash", builtInUnlimited: false
        )
        #expect(byok.isCustomBYOK && byok.isUnlimited)
        #expect(byok.endpointURL == "https://api.megaseek.dev/v1/chat/completions")
        #expect(byok.model == "deepseek-v4.1-flash")
    }
}
