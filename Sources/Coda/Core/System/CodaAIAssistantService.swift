import Foundation
import Security
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Single Easy-Swap AI Configuration (ZERO Secrets in Git!)

enum CodaAIConfig {
    /// Overridable at build time via Info.plist key `CodaAIEndpointURL` (from `AI.local.xcconfig` or env var).
    static let defaultEndpointURL = ""
    /// Overridable at build time via Info.plist key `CodaAIAPIKey`. Leave empty in git!
    static let defaultAPIKey = ""
    /// MegaSeek exact model ID is lowercase `deepseek-v4.1-flash`.
    static let defaultModel = "deepseek-v4.1-flash"
    static let megaseekBaseURL = "https://api.megaseek.dev/v1"

    /// Daily AI quota per device on the public free tier (resets UTC 00:00 = 08:00 BJT).
    static let dailyLimitPerUser = 7
    /// Client cooldown between consecutive free-tier AI requests to protect the 10 RPM / concurrency 3 ceiling.
    static let cooldownSeconds: TimeInterval = 15
    static let maxInputChars = 220
    static let maxOutputTokens = 700

    static let issueRepository = "91vrvd/Coda"
    static let authorGitHubURL = "https://github.com/91vrvd"

    static func normalizeEndpointURL(_ raw: String) -> String {
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasSuffix("/") { clean.removeLast() }
        guard !clean.isEmpty else { return "" }
        let lower = clean.lowercased()
        if lower.hasSuffix("/ask") || lower.hasSuffix("/chat/completions") {
            return clean
        }
        if lower.hasSuffix("/v1") {
            return clean + "/chat/completions"
        }
        if lower.contains("workers.dev") {
            return clean + "/ask"
        }
        return clean + "/v1/chat/completions"
    }

    static var resolvedEndpointURL: String {
        let plist = (Bundle.main.infoDictionary?["CodaAIEndpointURL"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let raw = plist.isEmpty ? defaultEndpointURL : plist
        return normalizeEndpointURL(raw)
    }

    static var resolvedAPIKey: String {
        let plist = (Bundle.main.infoDictionary?["CodaAIAPIKey"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return plist.isEmpty ? defaultAPIKey : plist
    }

    static var resolvedModel: String {
        let plist = (Bundle.main.infoDictionary?["CodaAIModel"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return plist.isEmpty ? defaultModel : plist
    }

    static var isBuiltInUnlimited: Bool {
        if let b = Bundle.main.infoDictionary?["CodaAIUnlimited"] as? Bool { return b }
        if let s = Bundle.main.infoDictionary?["CodaAIUnlimited"] as? String {
            return ["yes", "true", "1"].contains(s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        return false
    }

    static var isBuiltInConfigured: Bool {
        !resolvedEndpointURL.isEmpty
    }
}

// MARK: - Keychain Storage for User BYOK API Key (Never exported in backups!)

enum CodaAIKeychainStore {
    private static let account = "custom-api-key"
    private static var service: String { CodaIdentity.keychainService("ai-custom-key") }
    private nonisolated(unsafe) static var testMemoryKey: String?

    static func load() -> String? {
        if CodaIdentity.isRunningUnderUnitTests { return testMemoryKey }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data,
              let text = String(data: data, encoding: .utf8),
              !text.isEmpty else { return nil }
        return text
    }

    static func save(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            clear()
            return
        }
        if CodaIdentity.isRunningUnderUnitTests {
            testMemoryKey = clean
            return
        }
        clear()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(clean.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func clear() {
        if CodaIdentity.isRunningUnderUnitTests {
            testMemoryKey = nil
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Navigable Action Targets

enum CodaAIActionID: String, CaseIterable, Codable, Sendable, Identifiable {
    case openCustomBackground
    case openSongRecognition
    case openDevices
    case openLocalSync
    case openListenTogether
    case openAudioStudio
    case openLyricsStage
    case openWidget
    case openFeatureControls
    case openPlugins
    case openCustomSources
    case openStorage
    case openListeningReport
    case openGitHubIssue
    case openAuthorGitHub

    var id: String { rawValue }

    var label: String {
        switch self {
        case .openCustomBackground: "打开自定义背景（含高斯模糊）"
        case .openSongRecognition: "打开听歌识曲"
        case .openDevices: "打开锁屏封面与蓝牙设置"
        case .openLocalSync: "打开本地同步与备份导入"
        case .openListenTogether: "打开一起听房间"
        case .openAudioStudio: "打开音效 / 升降调 / K 歌"
        case .openLyricsStage: "打开歌词与 Folia 舞台"
        case .openWidget: "打开桌面小组件设置"
        case .openFeatureControls: "打开功能开关总览"
        case .openPlugins: "打开插件管理"
        case .openCustomSources: "打开自定义音源管理"
        case .openStorage: "打开存储与缓存导出"
        case .openListeningReport: "打开听歌报告"
        case .openGitHubIssue: "去 GitHub 提交 Bug / 建议"
        case .openAuthorGitHub: "关注作者 GitHub (91vrvd)"
        }
    }

    var systemImage: String {
        switch self {
        case .openCustomBackground: "photo.on.rectangle.angled"
        case .openSongRecognition: "waveform.and.mic"
        case .openDevices: "lock.iphone"
        case .openLocalSync: "externaldrive.badge.timemachine"
        case .openListenTogether: "person.2.wave.2"
        case .openAudioStudio: "slider.vertical.3"
        case .openLyricsStage: "quote.bubble"
        case .openWidget: "rectangle.3.group"
        case .openFeatureControls: "switch.2"
        case .openPlugins: "puzzlepiece.extension"
        case .openCustomSources: "antenna.radiowaves.left.and.right"
        case .openStorage: "internaldrive"
        case .openListeningReport: "chart.pie"
        case .openGitHubIssue: "exclamationmark.bubble"
        case .openAuthorGitHub: "star.circle"
        }
    }
}

// MARK: - Structured Built-In Knowledge Base

struct CodaAIKnowledgeItem: Identifiable, Sendable {
    let id: String
    let title: String
    let answer: String
    let keywords: [String]
    let actions: [CodaAIActionID]
}

struct CodaAIChatMessage: Identifiable, Equatable, Sendable {
    let id = UUID()
    let isUser: Bool
    let text: String
    let isOfflineFallback: Bool
    let actions: [CodaAIActionID]
    let time: Date = Date()
}

struct ResolvedAIConnection: Equatable, Sendable {
    let endpointURL: String
    let apiKey: String
    let model: String
    let isCustomBYOK: Bool
    let isUnlimited: Bool
}

// MARK: - 7obuAI助手 Service

@MainActor
final class CodaAIAssistantService: ObservableObject {
    static let shared = CodaAIAssistantService()

    private enum Keys {
        static let dayKey = "coda.ai.quotaDayUTC"
        static let usedCount = "coda.ai.quotaUsed"
        static let lastAskTimestamp = "coda.ai.lastAskTimestamp"
        static let customBaseURL = "coda.ai.customBaseURL"
        static let customModel = "coda.ai.customModel"
    }

    nonisolated static let hotQuestions: [String] = [
        "高斯模糊和自定义背景怎么开？",
        "有没有听歌识曲？",
        "锁屏动态封面怎么开启？",
        "换机免重新登录怎么导出导入？",
        "提新功能 / 反馈 Bug",
    ]

    nonisolated static let knowledgeBase: [CodaAIKnowledgeItem] = [
        CodaAIKnowledgeItem(
            id: "custom-bg",
            title: "自定义背景与高斯模糊",
            answer: "在「设置 → 自定义背景」开启开关并选图即可，下方可直接调节透明度、高斯模糊强度、缩放与位置，主界面（推荐/探索/音乐库/列表/导航栏）会实时生效；如文字看不清，可降低透明度或提高模糊度。",
            keywords: ["自定义背景", "壁纸", "背景图", "高斯模糊", "模糊", "透明度", "换背景", "相册"],
            actions: [.openCustomBackground]
        ),
        CodaAIKnowledgeItem(
            id: "song-recognition",
            title: "听歌识曲",
            answer: "有的！App 内置双引擎听歌识曲（网易云声纹 + Apple Shazam 并行），支持外放、哼唱与 Mac 系统音频内录。点搜索栏右侧麦克风图标或下方按钮即可立即开始识别。",
            keywords: ["听歌识曲", "识曲", "识别歌曲", "哼唱", "shazam", "麦克风", "听音辨曲"],
            actions: [.openSongRecognition]
        ),
        CodaAIKnowledgeItem(
            id: "lockscreen-dynamic",
            title: "锁屏全屏动态封面与灵动岛",
            answer: "支持！在「设置 → 蓝牙、车载与锁屏」可开启「锁屏全屏动态封面」与「锁屏文字歌词」，配合 iOS 26+ 与动态封面曲目可呈现全屏动态封面；日常可同时开启「智能共存」避让微信/QQ 语音。",
            keywords: ["锁屏", "动态封面", "锁屏播放", "动态界面", "灵动岛", "carplay", "车载", "蓝牙", "耳机"],
            actions: [.openDevices]
        ),
        CodaAIKnowledgeItem(
            id: "local-sync",
            title: "本地同步与免重登迁移",
            answer: "打开「设置 → 本地同步」，点「导出到本地文件夹」或「导出为单个备份文件 (.codabackup)」，再在新装 App 里点导入即可一次性恢复全部平台账号登录、设置、歌单、听歌记录与壁纸，无需重新扫码登录！",
            keywords: ["本地同步", "icloud", "同步", "备份", "导入", "导出", "换机", "重装", "免登录", "livecontainer", "转移数据", "迁移"],
            actions: [.openLocalSync]
        ),
        CodaAIKnowledgeItem(
            id: "listen-together",
            title: "一起听房间",
            answer: "支持！可与朋友在局域网直连（Bonjour 自动发现）或通过远程 WebSocket Relay 建房实时同步切歌、进度（1.5 秒误差自动校准）、表情与聊天，支持 Mac / iPhone / iPad / Windows / Android 互通。",
            keywords: ["一起听", "同步听歌", "房间", "联机", "好友", "远程", "局域网"],
            actions: [.openListenTogether]
        ),
        CodaAIKnowledgeItem(
            id: "widgets",
            title: "桌面小组件（小 / 中 / 大号 & iPad）",
            answer: "在 iPhone/iPad「设置 → 桌面小组件」可配置融色模式/方形封面、黑胶转动速度（关闭/常规/较快）与实时歌词显示。长按桌面添加 Coda 小组件即可；侧载签名时请勿开启「移除 embedded」。",
            keywords: ["小组件", "桌面组件", "widget", "大号组件", "黑胶", "转动", "ipad"],
            actions: [.openWidget]
        ),
        CodaAIKnowledgeItem(
            id: "lyrics-folia",
            title: "Folia 动态歌词与自定义字体",
            answer: "在「设置 → 歌词与舞台」可开启 Folia 19 套动态歌词舞台、调整自动全屏时间、导入本地 .ttf/.otf/.ttc 字体，还支持长按歌词多选生成高清分享卡片。",
            keywords: ["歌词", "folia", "动态歌词", "舞台", "字体", "逐字", "翻译", "分享卡片", "自动全屏"],
            actions: [.openLyricsStage]
        ),
        CodaAIKnowledgeItem(
            id: "audio-studio",
            title: "10 段 EQ 音效、升降调、AI 分轨与 K 歌",
            answer: "在「设置 → 音效、分轨与 K 歌」或播放页快捷入口可开启 38 套音效预设、10 段 EQ（可切换简化 3 段视图）、半音升降调/变速无极补偿、在线/本地 AI 伴奏分轨与 48kHz K 歌房。",
            keywords: ["音效", "eq", "均衡器", "升降调", "变速", "k歌", "伴奏", "分轨", "ai分轨", "低音", "环绕"],
            actions: [.openAudioStudio]
        ),
        CodaAIKnowledgeItem(
            id: "listening-report",
            title: "听歌报告（全部 / 本机 / 云端）",
            answer: "在「听歌报告」页面可一键切换「全部 / 本机 / 云端」三维度时长统计与筛选，并支持导入网易云、汽水、酷狗历史记录与 Spotify JSON / CSV 备份，自动赋能聚合漫游 2.0。",
            keywords: ["听歌报告", "时长", "统计", "云端", "本机", "全部", "导入历史", "常听歌手"],
            actions: [.openListeningReport]
        ),
        CodaAIKnowledgeItem(
            id: "plugins-sources",
            title: "插件与自定义音源管理",
            answer: "公开版不含内置音源与插件。可在「设置 → 插件」导入 `.codaplugin` 或添加插件源，在「设置 → 自定义音源」配置音源与 GitHub Token（防 HTTP 403 限流），也支持测速排序与未命中回退原平台。",
            keywords: ["插件", "音源", "自定义源", "codaplugin", "403", "token", "测速", "回退", "无损", "音质"],
            actions: [.openPlugins, .openCustomSources]
        ),
        CodaAIKnowledgeItem(
            id: "storage-export",
            title: "缓存空间上限与离线下载导出",
            answer: "在「设置 → 下载与存储」可查看空间占用、设置自动缓存预算上限，并支持一键导出音频缓存与已下载离线歌曲到本地或分享给其他应用。",
            keywords: ["缓存", "下载", "导出", "存储", "空间", "清理", "离线", "flacs", "mp3"],
            actions: [.openStorage]
        ),
        CodaAIKnowledgeItem(
            id: "feature-controls",
            title: "功能开关总览、高潮速听与省电模式",
            answer: "在「设置 → 功能开关」可集中搜开关（无间隙、AutoMix、MV、高潮速听连播、聚合漫游、轻量省电模式等）；默认关闭高耗电项更省电，也可在关于页连点 3 次版本号切换纯净原版模式。",
            keywords: ["开关", "功能开关", "mv", "高潮", "速听", "无间隙", "automix", "省电", "发热", "卡顿", "漫游", "自动播放", "彩蛋"],
            actions: [.openFeatureControls]
        ),
        CodaAIKnowledgeItem(
            id: "bug-feedback",
            title: "反馈 Bug、闪退或提新功能建议",
            answer: "遇到 Bug、闪退或有想加的新功能，欢迎直接前往 GitHub Issues 提交反馈，作者会逐条查看并安排修复！顺手也欢迎关注作者 GitHub 主页（91vrvd），持续更新好玩实用的小工具、App 和效率工具箱。",
            keywords: ["bug", "报错", "闪退", "崩溃", "问题", "建议", "新功能", "加功能", "反馈", "github", "issue", "提交", "作者"],
            actions: [.openGitHubIssue, .openAuthorGitHub]
        ),
        CodaAIKnowledgeItem(
            id: "author-ecosystem",
            title: "作者 91vrvd 与更多好玩工具",
            answer: "本版本由 91vrvd 持续开源维护（基于 Wow-CaiCai/Coda）。欢迎点击下方关注作者 GitHub 主页，里面会持续更新各种好玩有趣的小工具、跨平台 App 和实用工具箱！",
            keywords: ["作者", "主页", "91vrvd", "工具", "工具箱", "其他app", "关注", "star", "开源", "项目"],
            actions: [.openAuthorGitHub, .openGitHubIssue]
        ),
    ]

    nonisolated static let systemPrompt: String = """
    你是「7obuAI助手」，本音乐客户端内置的产品知识库客服。
    严格规则：
    1. 只回答与本 App 功能、设置开关、手势、报错排查、换机同步及作者 91vrvd 开源工具生态相关的问题。
    2. 遇到无关闲聊、写代码、数学题或新闻，礼貌拒绝并引导回 App 使用问题。
    3. 回复大白话、直接给操作路径，不超过 180 个汉字。
    4. 若对应可直达页面，请在末尾附带 1～2 个标签：[ACTION:openCustomBackground] [ACTION:openSongRecognition] [ACTION:openDevices] [ACTION:openLocalSync] [ACTION:openListenTogether] [ACTION:openAudioStudio] [ACTION:openLyricsStage] [ACTION:openWidget] [ACTION:openFeatureControls] [ACTION:openPlugins] [ACTION:openCustomSources] [ACTION:openStorage] [ACTION:openListeningReport] [ACTION:openGitHubIssue] [ACTION:openAuthorGitHub]。
    5. 当用户反馈 Bug、闪退、想加新功能或询问其他工具时，教他去 GitHub Issues 提交（附 [ACTION:openGitHubIssue]），并推荐关注作者 GitHub 主页 91vrvd（附 [ACTION:openAuthorGitHub]），说明会持续更新好玩实用的小工具与工具箱。
    """

    @Published var isSheetPresented = false
    @Published var messages: [CodaAIChatMessage] = []
    @Published var isAsking = false
    @Published var remainingDailyQuota: Int = CodaAIConfig.dailyLimitPerUser
    @Published var cooldownRemaining: Int = 0
    @Published var customBaseURL: String = ""
    @Published var customModel: String = ""
    @Published var hasCustomAPIKey: Bool = false

    private let defaults: UserDefaults

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.customBaseURL = defaults.string(forKey: Keys.customBaseURL) ?? ""
        self.customModel = defaults.string(forKey: Keys.customModel) ?? ""
        self.hasCustomAPIKey = CodaAIKeychainStore.load() != nil
        self.remainingDailyQuota = Self.remainingQuota(defaults: defaults)
        if messages.isEmpty {
            messages.append(
                CodaAIChatMessage(
                    isUser: false,
                    text: "你好！我是 7obuAI助手。你可以问我本 App 任何功能怎么开、设置在哪里找（例如：高斯模糊、听歌识曲、锁屏动态封面、换机免重登迁移），命中功能我会直接给你「一键打开」按钮！\n\n点右上角 ⚙️ 还可以填入你自己的 API Key 无限畅用。",
                    isOfflineFallback: true,
                    actions: [.openAuthorGitHub]
                )
            )
        }
    }

    // MARK: - Effective Connection Resolution (BYOK -> Built-In)

    nonisolated static func resolveConnection(
        customBaseURL: String,
        customAPIKey: String?,
        customModel: String,
        builtInEndpoint: String = CodaAIConfig.resolvedEndpointURL,
        builtInKey: String = CodaAIConfig.resolvedAPIKey,
        builtInModel: String = CodaAIConfig.resolvedModel,
        builtInUnlimited: Bool = CodaAIConfig.isBuiltInUnlimited
    ) -> ResolvedAIConnection {
        let trimmedCustomKey = customAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedCustomKey.isEmpty {
            let normCustom = CodaAIConfig.normalizeEndpointURL(customBaseURL)
            let fallbackURL = builtInEndpoint.isEmpty ? CodaAIConfig.normalizeEndpointURL(CodaAIConfig.megaseekBaseURL) : builtInEndpoint
            let finalURL = normCustom.isEmpty ? fallbackURL : normCustom
            let trimmedModel = customModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return ResolvedAIConnection(
                endpointURL: finalURL,
                apiKey: trimmedCustomKey,
                model: trimmedModel.isEmpty ? builtInModel : trimmedModel,
                isCustomBYOK: true,
                isUnlimited: true
            )
        }
        return ResolvedAIConnection(
            endpointURL: builtInEndpoint,
            apiKey: builtInKey,
            model: builtInModel,
            isCustomBYOK: false,
            isUnlimited: builtInUnlimited
        )
    }

    var activeConnection: ResolvedAIConnection {
        Self.resolveConnection(
            customBaseURL: customBaseURL,
            customAPIKey: CodaAIKeychainStore.load(),
            customModel: customModel
        )
    }

    func saveCustomConfig(baseURL: String, apiKey: String, model: String) {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(cleanBase, forKey: Keys.customBaseURL)
        defaults.set(cleanModel, forKey: Keys.customModel)
        customBaseURL = cleanBase
        customModel = cleanModel
        if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            CodaAIKeychainStore.save(apiKey)
        }
        hasCustomAPIKey = CodaAIKeychainStore.load() != nil
        refreshQuota()
    }

    func clearCustomConfig() {
        defaults.removeObject(forKey: Keys.customBaseURL)
        defaults.removeObject(forKey: Keys.customModel)
        CodaAIKeychainStore.clear()
        customBaseURL = ""
        customModel = ""
        hasCustomAPIKey = false
        refreshQuota()
    }

    // MARK: - Pure Quota & Reset Helpers (UTC 00:00 = 08:00 BJT)

    nonisolated static func utcDayString(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    nonisolated static func remainingQuota(defaults: UserDefaults, now: Date = Date()) -> Int {
        let today = utcDayString(for: now)
        let storedDay = defaults.string(forKey: Keys.dayKey)
        guard storedDay == today else { return CodaAIConfig.dailyLimitPerUser }
        let used = defaults.integer(forKey: Keys.usedCount)
        return max(0, CodaAIConfig.dailyLimitPerUser - used)
    }

    nonisolated static func consumeOneQuota(defaults: UserDefaults, now: Date = Date()) -> Int {
        let today = utcDayString(for: now)
        let storedDay = defaults.string(forKey: Keys.dayKey)
        let used = (storedDay == today) ? defaults.integer(forKey: Keys.usedCount) : 0
        let nextUsed = min(CodaAIConfig.dailyLimitPerUser, used + 1)
        defaults.set(today, forKey: Keys.dayKey)
        defaults.set(nextUsed, forKey: Keys.usedCount)
        defaults.set(now.timeIntervalSince1970, forKey: Keys.lastAskTimestamp)
        return max(0, CodaAIConfig.dailyLimitPerUser - nextUsed)
    }

    nonisolated static func cooldownSecondsLeft(defaults: UserDefaults, now: Date = Date()) -> Int {
        let last = defaults.double(forKey: Keys.lastAskTimestamp)
        guard last > 0 else { return 0 }
        let elapsed = now.timeIntervalSince1970 - last
        if elapsed >= CodaAIConfig.cooldownSeconds { return 0 }
        return Int(ceil(CodaAIConfig.cooldownSeconds - elapsed))
    }

    // MARK: - Pure Knowledge Search & Action Tag Parser

    nonisolated static func searchKnowledge(query: String, limit: Int = 3) -> [CodaAIKnowledgeItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        let scored = knowledgeBase.compactMap { item -> (item: CodaAIKnowledgeItem, score: Int)? in
            var score = 0
            let titleLower = item.title.lowercased()
            if titleLower.contains(q) { score += 12 }
            for kw in item.keywords {
                let k = kw.lowercased()
                if q.contains(k) { score += 8 }
                else if k.contains(q) && q.count >= 2 { score += 5 }
            }
            if score == 0 && item.answer.lowercased().contains(q) && q.count >= 2 {
                score += 3
            }
            return score > 0 ? (item, score) : nil
        }
        return scored
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .map(\.item)
    }

    nonisolated static func parseActions(from raw: String) -> (cleanText: String, actions: [CodaAIActionID]) {
        let pattern = #"\[ACTION:([A-Za-z0-9_]+)\]"#
        var found: [CodaAIActionID] = []
        var clean = raw
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            for match in matches where match.numberOfRanges >= 2 {
                let token = ns.substring(with: match.range(at: 1))
                if let action = CodaAIActionID(rawValue: token), !found.contains(action) {
                    found.append(action)
                }
            }
            clean = regex.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        return (clean.trimmingCharacters(in: .whitespacesAndNewlines), found)
    }

    nonisolated static func buildOfflineAnswer(for query: String) -> CodaAIChatMessage {
        let matches = searchKnowledge(query: query, limit: 2)
        if let best = matches.first {
            var actions = best.actions
            if !actions.contains(.openAuthorGitHub) && (query.lowercased().contains("bug") || query.contains("建议") || query.contains("加功能")) {
                actions.append(.openGitHubIssue)
                actions.append(.openAuthorGitHub)
            }
            let text = matches.count > 1
                ? "\(best.answer)\n\n相关推荐：\(matches[1].title) — \(matches[1].answer)"
                : best.answer
            return CodaAIChatMessage(isUser: false, text: text, isOfflineFallback: true, actions: Array(Set(actions)).sorted { $0.rawValue < $1.rawValue })
        }
        return CodaAIChatMessage(
            isUser: false,
            text: "我主要解答本 App 的功能开关、设置位置与故障排查问题。你可以试试问「高斯模糊」「听歌识曲」「锁屏动态封面」「本地同步」「一起听」，或者去 GitHub 提交反馈与新功能建议（也欢迎关注作者 91vrvd 主页，持续更新好玩实用的小工具和工具箱）。",
            isOfflineFallback: true,
            actions: [.openFeatureControls, .openGitHubIssue, .openAuthorGitHub]
        )
    }

    // MARK: - Ask Flow

    func refreshQuota() {
        remainingDailyQuota = Self.remainingQuota(defaults: defaults)
        cooldownRemaining = activeConnection.isUnlimited ? 0 : Self.cooldownSecondsLeft(defaults: defaults)
    }

    func clearHistory() {
        messages.removeAll()
        messages.append(
            CodaAIChatMessage(
                isUser: false,
                text: "对话已清空。请问想了解哪个功能或设置？",
                isOfflineFallback: true,
                actions: []
            )
        )
    }

    func ask(_ rawQuestion: String) async {
        let question = String(rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).prefix(CodaAIConfig.maxInputChars))
        guard !question.isEmpty, !isAsking else { return }

        messages.append(CodaAIChatMessage(isUser: true, text: question, isOfflineFallback: false, actions: []))
        refreshQuota()

        let conn = activeConnection
        let matches = Self.searchKnowledge(query: question, limit: 3)
        let quotaOK = conn.isUnlimited || (remainingDailyQuota > 0 && cooldownRemaining == 0)
        let canCallRemote = !conn.endpointURL.isEmpty && quotaOK

        if !canCallRemote {
            var offline = Self.buildOfflineAnswer(for: question)
            if !conn.endpointURL.isEmpty && !conn.isUnlimited && remainingDailyQuota == 0 {
                offline = CodaAIChatMessage(
                    isUser: false,
                    text: "今日 \(CodaAIConfig.dailyLimitPerUser) 次免费 AI 问答已用完（北京时间 08:00 重置，或点右上角 ⚙️ 填自己的 API Key 无限用）。已为你即时匹配内置知识库：\n\n\(offline.text)",
                    isOfflineFallback: true,
                    actions: offline.actions
                )
            }
            messages.append(offline)
            return
        }

        isAsking = true
        defer { isAsking = false }

        do {
            let context = matches.map { "【\($0.title)】\($0.answer) 可用按钮：\($0.actions.map { "[ACTION:\($0.rawValue)]" }.joined(separator: " "))" }
                .joined(separator: "\n")
            let rawAnswer = try await requestRemoteAI(question: question, context: context, connection: conn)
            let parsed = Self.parseActions(from: rawAnswer)
            var actions = parsed.actions
            if actions.isEmpty, let top = matches.first {
                actions = top.actions
            }
            if !conn.isUnlimited {
                remainingDailyQuota = Self.consumeOneQuota(defaults: defaults)
                cooldownRemaining = Int(CodaAIConfig.cooldownSeconds)
            }
            messages.append(CodaAIChatMessage(isUser: false, text: parsed.cleanText, isOfflineFallback: false, actions: actions))
        } catch {
            let fallback = Self.buildOfflineAnswer(for: question)
            messages.append(
                CodaAIChatMessage(
                    isUser: false,
                    text: "（7obuAI助手暂忙，已为你切换内置知识库解答，未扣次数）\n\n\(fallback.text)",
                    isOfflineFallback: true,
                    actions: fallback.actions
                )
            )
        }
    }

    private func requestRemoteAI(question: String, context: String, connection: ResolvedAIConnection) async throws -> String {
        guard let url = URL(string: connection.endpointURL) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Coda/1.6.0", forHTTPHeaderField: "User-Agent")

        #if os(iOS)
        let platformName = "iOS/iPadOS"
        #else
        let platformName = "macOS"
        #endif

        let isWorkerMode = url.path.hasSuffix("/ask") || url.host?.contains("workers.dev") == true
        let payload: [String: Any]
        if isWorkerMode {
            payload = [
                "question": question,
                "context": context,
                "platform": platformName,
            ]
        } else {
            if !connection.apiKey.isEmpty {
                req.setValue("Bearer \(connection.apiKey)", forHTTPHeaderField: "Authorization")
            }
            payload = [
                "model": connection.model,
                "temperature": 0.3,
                "max_tokens": CodaAIConfig.maxOutputTokens,
                "messages": [
                    ["role": "system", "content": Self.systemPrompt],
                    ["role": "user", "content": "客户端平台：\(platformName)\n内置知识参考：\n\(context)\n\n用户问题：\(question)"],
                ],
            ]
        }

        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        if let workerAnswer = json["answer"] as? String, !workerAnswer.isEmpty {
            return workerAnswer
        }
        if let choices = json["choices"] as? [[String: Any]],
           let msg = choices.first?["message"] as? [String: Any],
           let content = msg["content"] as? String, !content.isEmpty {
            return content
        }
        throw URLError(.cannotParseResponse)
    }

    // MARK: - Action Execution Helpers

    static func openGitHubIssuePage() {
        guard let url = URL(string: "https://github.com/\(CodaAIConfig.issueRepository)/issues/new") else { return }
        openExternalURL(url)
    }

    static func openAuthorGitHubPage() {
        guard let url = URL(string: CodaAIConfig.authorGitHubURL) else { return }
        openExternalURL(url)
    }

    private static func openExternalURL(_ url: URL) {
        #if os(iOS)
        UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.open(url)
        #endif
    }
}
