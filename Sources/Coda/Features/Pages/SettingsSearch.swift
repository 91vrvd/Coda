import Foundation
import SwiftUI

/// Caches normalized raw text, full Pinyin (tone-stripped), and Pinyin initials
/// so Chinese/English/Pinyin/fuzzy settings search stays instant at 120Hz.
private enum SettingsPinyinIndex {
    struct Entry {
        let normalized: String
        let pinyin: String
        let initials: String
    }

    private static let lock = NSLock()
    private static var cache: [String: Entry] = [:]

    static func entry(for raw: String) -> Entry {
        lock.lock()
        if let hit = cache[raw] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let folded = raw.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "‑", with: "")
        let compact = folded.replacingOccurrences(of: " ", with: "")

        let hasCJK = folded.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
        }
        let pinyin: String
        let initials: String
        if hasCJK {
            let mutable = NSMutableString(string: folded) as CFMutableString
            CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
            CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
            let latin = (mutable as String)
                .folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
            let syllables = latin.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            pinyin = syllables.joined()
            initials = syllables.compactMap { $0.first.map(String.init) }.joined()
        } else {
            pinyin = compact
            initials = folded.split { !$0.isLetter && !$0.isNumber }
                .compactMap { $0.first.map(String.init) }.joined()
        }

        let built = Entry(normalized: compact, pinyin: pinyin, initials: initials)
        lock.lock()
        if cache.count < 512 { cache[raw] = built }
        lock.unlock()
        return built
    }

    static func isOrderedSubsequence(_ query: String, in target: String) -> Bool {
        guard query.count >= 2, query.count <= target.count else { return false }
        var idx = target.startIndex
        for ch in query {
            guard let found = target[idx...].firstIndex(of: ch) else { return false }
            idx = target.index(after: found)
        }
        return true
    }
}

/// Search is presentation state. A match never creates a second preference or writes defaults.
/// Supports Chinese substring, multi-word AND, English case/width-insensitive, full Pinyin,
/// Pinyin initials, and ordered Chinese subsequence matching (e.g. `胶囊搜`, `qishui`, `qs`, `cj`).
struct SettingsSearch {
    private let words: [String]

    init(_ query: String) {
        words = Self.normalize(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    var isEmpty: Bool { words.isEmpty }

    func matches(_ terms: String) -> Bool {
        if isEmpty { return true }
        let idx = SettingsPinyinIndex.entry(for: terms)
        return words.allSatisfy { token in
            if idx.normalized.contains(token) { return true }
            if idx.pinyin.contains(token) { return true }
            if token.count >= 2, idx.initials.contains(token) { return true }
            if token.count == 1, token.first?.isASCII == true, idx.initials.hasPrefix(token) { return true }
            if token.count >= 2, SettingsPinyinIndex.isOrderedSubsequence(token, in: idx.normalized) {
                return true
            }
            return false
        }
    }

    var showsAccounts: Bool {
        matches("音乐账号 音乐平台账号管理 账户 登录 切换 排序 网易云 QQ 音乐 酷狗 汽水")
    }

    var showsControlPage: Bool {
        matches("功能开关 新增扩展 重置 恢复默认 清爽")
    }

    var showsPlaybackModeControls: Bool {
        matches("播放模式 随机 循环 单曲 漫游 歌单 锁屏 实时活动")
    }

    private static func normalize(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "‑", with: "")
    }
}

/// Unified 8-category Settings taxonomy shared by iPhone/narrow-iPad (independent collapsible cards)
/// and Mac/wide-iPad (left-rail + right-detail split with in-pane subpages).
/// Ordered strictly along the natural user workflow: Accounts & Login first, core listening next,
/// immersive & hardware features below, and low-frequency storage/system/about items at the bottom.
enum SettingsCategory: String, CaseIterable, Identifiable {
    // Group 1: 上手与听歌（先登录、配音源、调播放、调界面）
    case accountsLibrary
    case sourcesPlugins
    case playbackQuality
    case appearanceLayout
    // Group 2: 沉浸、设备与系统（进阶体验往下，不重要的放最底）
    case lyricsStage
    case audioStudio
    case devicesCar
    case storageSystem

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accountsLibrary: return "账号与音乐库"
        case .sourcesPlugins: return "音源与插件"
        case .playbackQuality: return "播放与音质"
        case .appearanceLayout: return "外观与显示"
        case .lyricsStage: return "歌词与舞台"
        case .audioStudio: return "音效与 K 歌"
        case .devicesCar: return "设备与车载"
        case .storageSystem: return "存储与系统"
        }
    }

    var subtitle: String {
        switch self {
        case .accountsLibrary: return "平台账号登录、音乐库、收藏漫游、本地歌单、同步"
        case .sourcesPlugins: return "音源优选顺序、原平台优先、卡顿换源、插件管理"
        case .playbackQuality: return "分档音质、下载音质、歌曲过渡、睡眠定时、高潮速听"
        case .appearanceLayout: return "主题、功能栏、底栏、A-Z 索引、歌手页、动态封面、MV"
        case .lyricsStage: return "歌词优选顺序、逐字高亮、翻译、桌面歌词、Folia 舞台"
        case .audioStudio: return "专业音效、均衡器、AI 本地分轨、K 歌录音"
        case .devicesCar: return "蓝牙歌词、控制中心推荐卡、耳机音量、车机、CarPlay"
        case .storageSystem: return "缓存复用、缓存转本地、下载目录、省电、日志、关于"
        }
    }

    var icon: String {
        switch self {
        case .accountsLibrary: return "person.2.fill"
        case .sourcesPlugins: return "puzzlepiece.extension.fill"
        case .playbackQuality: return "waveform.circle.fill"
        case .appearanceLayout: return "paintbrush.fill"
        case .lyricsStage: return "quote.bubble.fill"
        case .audioStudio: return "slider.horizontal.3"
        case .devicesCar: return "car.fill"
        case .storageSystem: return "gearshape.fill"
        }
    }

    var tint: Color {
        switch self {
        case .accountsLibrary:
            return .blue
        case .sourcesPlugins:
            return Color(red: 0.05, green: 0.56, blue: 0.55)
        case .playbackQuality, .audioStudio, .lyricsStage, .devicesCar:
            return Theme.accent
        case .appearanceLayout:
            return .indigo
        case .storageSystem:
            return .secondary
        }
    }

    var searchTerms: String {
        switch self {
        case .accountsLibrary:
            return "账号与音乐库 音乐账号 登录 切换 网易云 QQ 酷狗 汽水 喜欢 红心 收藏 融合收藏 本地音乐 本地歌单 聚合漫游 汽水漫游 听歌时长 喜好 双向同步 同步 备份 一起听 听歌报告 动态与关注 社交"
        case .sourcesPlugins:
            return "音源与插件 自定义音源 自定义源 音源优选顺序 音源优先级 拖拽排序 原平台优先 音源仓库 更新音源 解析策略 插件管理 安装 权限 更新 单曲音源记忆"
        case .playbackQuality:
            return "播放与音质 网络音质 Wi-Fi 蜂窝 流量 下载音质 歌曲过渡 无间隙 AutoMix 混音 淡入淡出 续播 打开应用自动继续播放 清晰度 定时 睡眠定时 后台播放 高潮速听"
        case .appearanceLayout:
            return "外观与显示 布局 主题 浅色 深色 夜间 自定义背景 壁纸 模糊 底部导航栏 Safari 极简胶囊 搜索按钮 播放页功能栏 桌面小组件 多平台 MV 视频 跑马灯 封面 水波纹 动态封面 蜂窝省流 A-Z 字母索引 歌手艺术字 Logo 歌手简介 最新发布 触控板 滚轮 独立全屏空间 常亮 摇一摇"
        case .lyricsStage:
            return "歌词与舞台 歌词优选顺序 歌词顺序 歌词样式 字体 字号 翻译 逐字 高亮 对唱 Folia 沉浸 动态歌词 分享 署名 排版 桌面歌词 鼠标穿透 锁定穿透"
        case .audioStudio:
            return "音效与 K 歌 专业音效 均衡器 EQ 3段 三段 升降调 调音 AI 分轨 伴奏 K 歌 录音 混响"
        case .devicesCar:
            return "设备与车载 蓝牙 耳机 AirPods 摘戴 音量 车机 车机歌词 驾驶 CarPlay 锁屏 锁屏歌词 灵动岛 控制中心 歌单推荐卡片 Siri 热点 自动开服 实时活动"
        case .storageSystem:
            return "存储与系统 下载管理 下载偏好 自定义下载目录 迁移 跨平台缓存复用 缓存转本地 批量转存 存储空间 缓存 预缓存 清理 省电 轻量 运行模式 纯净原版 增强版 功能开关 耗电 发热 运行日志 快捷键 使用说明 帮助 赞助 爱发电 关于 版本 更新 反馈"
        }
    }

    struct GroupSpec {
        let title: String
        let categories: [SettingsCategory]
    }

    static let groups: [GroupSpec] = [
        GroupSpec(title: "上手与听歌", categories: [.accountsLibrary, .sourcesPlugins, .playbackQuality, .appearanceLayout]),
        GroupSpec(title: "沉浸、设备与系统", categories: [.lyricsStage, .audioStudio, .devicesCar, .storageSystem]),
    ]
}

/// Actionable setting row returned directly by top-level Settings search.
/// Uses the exact same feature IDs, dependency actions, and platform/style visibility rules
/// as normal Settings navigation — and never clears search to jump to a category top.
struct SettingsSearchItem: Identifiable {
    enum Kind {
        case toggle(ReferenceWritableKeyPath<SettingsManager, Bool>)
        case customToggle(get: () -> Bool, set: (Bool) -> Void)
        case appStorageToggle(key: String, defaultValue: Bool)
        case downloadQualityPicker
        case songTransitionPicker
        case autoPlayPicker
        case sheet(StudioSettingsPresentation.Sheet)
        case page(SettingsPage)
        case customAction(() -> Void)
    }

    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let category: SettingsCategory
    let keywords: String
    let kind: Kind

    /// FeatureControl switches already represented in `catalog()` (100% deduplicated).
    static var coveredFeatureControls: Set<FeatureControl> {
        Set(FeatureControl.allCases)
    }

    @MainActor
    static func defaultIsPhone() -> Bool {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .phone
        #else
        return false
        #endif
    }

    @MainActor
    static func catalog(
        settings: SettingsManager? = nil,
        isPhone: Bool? = nil
    ) -> [SettingsSearchItem] {
        let settings = settings ?? .shared
        let resolvedIsPhone = isPhone ?? defaultIsPhone()

        var items: [SettingsSearchItem] = [
            // 1. 播放与音质
            .init(id: "splitQuality", title: "按网络分别设置音质", subtitle: "播放与音质", icon: "antenna.radiowaves.left.and.right", category: .playbackQuality, keywords: "按网络分别设置音质 分档音质 wifi 蜂窝 流量 播放音质 无损 Hi-Res", kind: .toggle(\.splitPlaybackQuality)),
            .init(id: "downloadQuality", title: "下载音质", subtitle: "播放与音质", icon: "arrow.down.circle", category: .playbackQuality, keywords: "下载音质 无损 母带 FLAC 清晰度", kind: .downloadQualityPicker),
            .init(id: "quickQuality", title: "音质快捷浮层", subtitle: "播放与音质 › 音质显示选项", icon: "dial.medium", category: .playbackQuality, keywords: "音质快捷浮层 徽标 档位", kind: .appStorageToggle(key: PlaybackEnhancements.quickQuality, defaultValue: false)),
            .init(id: "fileSize", title: "显示音质文件大小", subtitle: "播放与音质 › 音质显示选项", icon: "doc.text", category: .playbackQuality, keywords: "显示音质文件大小 估算 MB 音源优选", kind: .appStorageToggle(key: PlaybackEnhancements.sizeLabels, defaultValue: false)),
            .init(id: "songTransition", title: "歌曲过渡（关闭 / 无间隙 / AutoMix）", subtitle: "播放与音质", icon: CodaSymbols.songTransition, category: .playbackQuality, keywords: "歌曲过渡 无间隙播放 无缝衔接 AutoMix 智能混音 淡入淡出 节拍", kind: .songTransitionPicker),
            .init(id: "autoMixParams", title: "混音参数（AutoMix）", subtitle: "播放与音质 › 混音参数", icon: "slider.horizontal.below.rectangle", category: .playbackQuality, keywords: "混音参数 节拍匹配 淡化曲线 交叉淡化 过渡长度", kind: .page(.subpage(.autoMixParameters, focusID: "autoMixMode"))),
            .init(id: "autoPlayLaunch", title: "自动播放（启动与续播）", subtitle: "播放与音质", icon: "play.circle", category: .playbackQuality, keywords: "打开应用自动继续播放 自动播放 续播 首次启动 每次打开 后台续播", kind: .autoPlayPicker),
            .init(id: "sleepTimerSheet", title: "自定义睡眠定时", subtitle: "播放与音质", icon: "moon.zzz.fill", category: .playbackQuality, keywords: "睡眠定时 定时 定时关闭 倒计时 播完本首", kind: .sheet(.customSleepTimer)),
            .init(id: "chorusPreview", title: "高潮速听连播", subtitle: "播放与音质 › 高潮速听连播", icon: "flame.fill", category: .playbackQuality, keywords: "高潮速听连播 副歌 速听 火苗 时长 范围", kind: .page(.subpage(.chorusPreview, focusID: "chorusPreview"))),
            .init(id: "backgroundPlayback", title: "后台播放策略（出错切歌与防挂起）", subtitle: "播放与音质 › 后台播放策略", icon: "arrow.triangle.2.circlepath", category: .playbackQuality, keywords: "后台播放 出错自动切下一首 防系统挂起 后台切歌", kind: .page(.subpage(.backgroundPlayback, focusID: "autoSkipUnplayable"))),

            // 2. 音效与 K 歌
            .init(id: "fxToggle", title: "专业音效", subtitle: "音效与 K 歌", icon: "slider.horizontal.3", category: .audioStudio, keywords: "专业音效 音效 DSP 调音", kind: .customToggle(
                get: { AudioStudioManager.shared.fxEnabled },
                set: { AudioStudioManager.shared.fxEnabled = $0 }
            )),
            .init(id: "simpleEQ", title: "简化 3 段均衡器视图", subtitle: "音效与 K 歌", icon: "slider.vertical.3", category: .audioStudio, keywords: "简化 3段 三段 均衡器 EQ", kind: .customToggle(
                get: { AudioStudioManager.shared.simpleEqualizer },
                set: { isOn in
                    AudioStudioManager.shared.simpleEqualizer = isOn
                    if isOn && !AudioStudioManager.shared.fxEnabled {
                        AudioStudioManager.shared.fxEnabled = true
                    }
                }
            )),
            .init(id: "audioStudioSheet", title: "均衡器与调音面板", subtitle: "音效与 K 歌", icon: "slider.horizontal.3", category: .audioStudio, keywords: "均衡器 EQ 10段 升降调 调音 混响 专业音效", kind: .sheet(.audioStudio)),
            .init(id: "aiStemsAndModels", title: "AI 分轨与模型", subtitle: "音效与 K 歌 › AI 分轨与模型", icon: "waveform.badge.mic", category: .audioStudio, keywords: "AI 分轨 本地分轨 伴奏 人声 消原音 分轨模型 下载 导入", kind: .page(.subpage(.aiStemsAndModels))),
            .init(id: "karaokeRecordingsSheet", title: "K 歌录音作品", subtitle: "音效与 K 歌", icon: "mic.fill", category: .audioStudio, keywords: "K歌 K 歌 录音 作品", kind: .sheet(.recordings)),

            // 3. 歌词与舞台
            .init(id: "customLyricsOrderToggle", title: "自定义歌词优选顺序", subtitle: "歌词与舞台", icon: "list.number", category: .lyricsStage, keywords: "歌词优选顺序 自定义歌词顺序 歌词来源 排序", kind: .toggle(\.customLyricsSourceOrderEnabled)),
            .init(id: "lyricsOrderPage", title: "歌词优选顺序（拖拽排序与开关）", subtitle: "歌词与舞台", icon: "arrow.up.arrow.down.circle", category: .lyricsStage, keywords: "歌词优选顺序 歌词排序 AMLL LRCLIB 拖拽", kind: .page(.lyricsSourcePreferences)),
            .init(id: "verbatimToggle", title: "经典歌词逐字高亮", subtitle: "歌词与舞台", icon: "text.word.spacing", category: .lyricsStage, keywords: "经典歌词 逐字高亮 逐字 卡拉OK", kind: .toggle(\.verbatimLyrics)),
            .init(id: "lyricsTrans", title: "默认显示歌词翻译", subtitle: "歌词与舞台", icon: "translate", category: .lyricsStage, keywords: "歌词翻译 默认显示歌词翻译 双语", kind: .toggle(\.showLyricsTranslation)),
            .init(id: "duetAlign", title: "对唱自动右对齐", subtitle: "歌词与舞台", icon: "text.alignright", category: .lyricsStage, keywords: "对唱 副歌 右对齐 排版", kind: .toggle(\.duetLyricsRightAligned)),
            .init(id: "foliaToggle", title: "Folia 动态歌词舞台", subtitle: "歌词与舞台", icon: "sparkles.tv", category: .lyricsStage, keywords: "Folia 动态歌词 舞台 19套 沉浸", kind: .toggle(\.foliaKineticLyricsEnabled)),
            .init(id: "foliaStageSubpage", title: "舞台与背景（Folia 默认舞台）", subtitle: "歌词与舞台 › 舞台与背景", icon: "sparkles.tv", category: .lyricsStage, keywords: "默认舞台 默认背景 全屏自动隐藏 Folia 背景", kind: .page(.subpage(.foliaStageAndBackground, focusID: "foliaStageMode"))),
            .init(id: "lyricFontSubpage", title: "歌词自定义字体", subtitle: "歌词与舞台 › 歌词字体与分享卡", icon: "textformat", category: .lyricsStage, keywords: "歌词字体 字体 导入 TTF OTF TTC", kind: .page(.subpage(.lyricsFontAndShareCard, focusID: "lyricFont"))),
            .init(id: "lyricShareSignature", title: "分享卡自定义署名", subtitle: "歌词与舞台 › 歌词字体与分享卡", icon: "signature", category: .lyricsStage, keywords: "分享卡 署名 自定义署名 歌词分享 7obu", kind: .page(.subpage(.lyricsFontAndShareCard, focusID: "lyricShareSignature"))),

            // 4. 设备与车载
            .init(id: "inAppVolume", title: "应用内显示音量控制", subtitle: "设备与车载 › 耳机与音量", icon: "speaker.wave.2", category: .devicesCar, keywords: "音量控制 音量滑块 音量", kind: .toggle(\.showInAppVolumeControl)),
            .init(id: "headphoneResume", title: "摘下耳机暂停 · 戴上自动续播", subtitle: "设备与车载 › 耳机与音量", icon: "headphones", category: .devicesCar, keywords: "耳机 AirPods 摘戴 自动续播 续播", kind: .toggle(\.autoResumeOnHeadphonesReconnect)),
            .init(id: "btLyrics", title: "蓝牙设备显示歌词", subtitle: "设备与车载", icon: "car.fill", category: .devicesCar, keywords: "蓝牙歌词 蓝牙设备显示歌词 车机歌词 车载蓝牙 AVRCP", kind: .toggle(\.bluetoothDeviceLyricsEnabled)),
            .init(id: "btLyricsOffset", title: "蓝牙歌词位置与校准（提前量）", subtitle: "设备与车载 › 歌词位置与校准", icon: "tuningfork", category: .devicesCar, keywords: "蓝牙歌词提前量 提前量 蓝牙歌词显示位置 预补偿 校准 蓝牙歌词", kind: .page(.subpage(.bluetoothLyricsCalibration, focusID: "bluetoothLyricsOffset"))),
            .init(id: "bluetoothDrivingSubpage", title: "蓝牙设备与驾驶模式", subtitle: "设备与车载 › 蓝牙设备与驾驶模式", icon: "car.fill", category: .devicesCar, keywords: "蓝牙设备 驾驶模式触发 车载 耳机 分类 切歌保护", kind: .page(.subpage(.bluetoothAndDriving, focusID: "bluetoothDrivingTriggerMode"))),
            .init(id: "drivingModeHideLyrics", title: "车载模式隐藏全屏歌词", subtitle: "设备与车载 › 蓝牙设备与驾驶模式", icon: "car", category: .devicesCar, keywords: "车载模式 隐藏全屏歌词 驾驶", kind: .toggle(\.drivingModeHideLyrics)),
            .init(id: "carAutoStart", title: "车载蓝牙 / 热点自动互联", subtitle: "设备与车载 › 车机互联与投屏", icon: "antenna.radiowaves.left.and.right", category: .devicesCar, keywords: "车机 自动开服 热点 蓝牙 互联 免配对", kind: .toggle(\.carAutoInterconnectEnabled)),
            .init(id: "foliaCastSheet", title: "无线投屏与车机互联", subtitle: "设备与车载 › 车机互联与投屏", icon: "tv.and.hifispeaker.fill", category: .devicesCar, keywords: "无线投屏 投屏 车机 FoliaCast 扫码 连接状态", kind: .page(.subpage(.carInterconnectAndCast, focusID: "foliaCast"))),

            // 5. 外观与显示
            .init(id: "actionBarPage", title: "播放页功能栏", subtitle: "外观与显示", icon: "square.grid.2x2", category: .appearanceLayout, keywords: "播放页功能栏 功能栏 自定义 按钮 顺序 方案", kind: .page(.playerActionBar)),
            .init(id: "ambientBg", title: "主界面跟随封面染色", subtitle: "外观与显示 › 背景与字号", icon: "paintpalette", category: .appearanceLayout, keywords: "封面染色 染色 强度 氛围色 背景", kind: .toggle(\.showMainWindowAmbientBackground)),
            .init(id: "readingSizeSubpage", title: "界面字号与缩放", subtitle: "外观与显示 › 背景与字号", icon: "textformat.size", category: .appearanceLayout, keywords: "界面字号 字号 缩放 比例 主题 浅色 深色", kind: .page(.subpage(.backgroundAndTypography, focusID: "readingSize"))),
            .init(id: "customBgPage", title: "自定义背景", subtitle: "外观与显示 › 背景与字号", icon: "photo.on.rectangle.angled", category: .appearanceLayout, keywords: "自定义背景 壁纸 模糊 透明度", kind: .page(.customBackground)),
            .init(id: "customNavSubpage", title: "自定义启动页与标签顺序", subtitle: "外观与显示 › 底栏与导航", icon: "dock.rectangle", category: .appearanceLayout, keywords: "启动页 标签顺序 导航 排序", kind: .page(.subpage(.bottomBarAndNavigation, focusID: "customNavigation"))),
            .init(id: "marqueeToggle", title: "长歌名与歌手平滑跑马灯", subtitle: "外观与显示 › 播放页与列表", icon: "text.line.first.and.arrowtriangle.forward", category: .appearanceLayout, keywords: "跑马灯 滚动歌名", kind: .toggle(\.titleMarqueeEnabled)),
            .init(id: "alphabetIndexToggle", title: "列表右侧 A-Z 字母索引栏", subtitle: "外观与显示 › 播放页与列表", icon: "textformat.abc", category: .appearanceLayout, keywords: "A-Z 字母索引 索引栏 歌单索引 首字母 快速跳转", kind: .toggle(\.alphabetIndexBarEnabled)),
            .init(id: "artistLogoToggle", title: "歌手页官方艺术字 Logo", subtitle: "外观与显示 › 播放页与列表", icon: "sparkles.rectangle.stack.fill", category: .appearanceLayout, keywords: "歌手艺术字 Logo 艺人Logo wordmark 头图", kind: .toggle(\.artistWordmarkLogoEnabled)),
            .init(id: "artistBioLatestToggle", title: "歌手简介与最新发布卡片", subtitle: "外观与显示 › 播放页与列表", icon: "person.text.rectangle", category: .appearanceLayout, keywords: "歌手简介 艺人简介 最新发布 新专辑 卡片", kind: .toggle(\.artistBioAndLatestReleaseEnabled)),
            .init(id: "returnToTrack", title: "封面流停留 5 秒回到当前歌", subtitle: "外观与显示 › 播放页与列表", icon: "arrow.uturn.left", category: .appearanceLayout, keywords: "封面流 归位 5秒 回到当前歌", kind: .customToggle(
                get: { UserDefaults.standard.bool(forKey: HostFeature.returnToTrack.key) },
                set: { SettingsFeatureActions.setCoverFlowReturnToTrack($0) }
            )),
            .init(id: "playOnSettle", title: "封面墙滑动停稳自动切歌", subtitle: "外观与显示 › 播放页与列表", icon: "rectangle.stack.fill", category: .appearanceLayout, keywords: "封面墙 封面流 滑动 停稳 自动切歌", kind: .customToggle(
                get: { UserDefaults.standard.bool(forKey: HostFeature.playOnSettle.key) },
                set: { SettingsFeatureActions.setCoverFlowPlayOnSettle($0) }
            )),
            .init(id: "coverMotionSubpage", title: "封面过渡与动态封面", subtitle: "外观与显示 › 封面与动效", icon: "sparkles", category: .appearanceLayout, keywords: "动态封面 视频封面 呼吸动效 水波纹 切歌封面过渡", kind: .page(.subpage(.coverAndMotion, focusID: "motionCover"))),
            .init(id: "mvPlaybackSubpage", title: "MV 播放（多平台 MV）", subtitle: "外观与显示 › MV 播放", icon: "play.rectangle.fill", category: .appearanceLayout, keywords: "多平台 MV 视频 清晰度 动态背景 声音来源", kind: .page(.subpage(.mvPlayback, focusID: "mvFeatureEnabled"))),

            // 6. 账号与音乐库
            .init(id: "accountsCategory", title: "音乐账号", subtitle: "账号与音乐库", icon: "person.2.fill", category: .accountsLibrary, keywords: "音乐账号 登录 切换 排序 网易云 QQ 酷狗 汽水", kind: .page(.accounts)),
            .init(id: "socialToggle", title: "动态与关注入口", subtitle: "账号与音乐库 · 关闭仍可搜用户", icon: "sparkles.rectangle.stack", category: .accountsLibrary, keywords: "动态与关注 社交 用户搜索 动态广场 关注 粉丝", kind: .toggle(\.socialDiscoveryEnabled)),
            .init(id: "listeningReportSheet", title: "听歌报告与时长统计", subtitle: "账号与音乐库", icon: "chart.bar.fill", category: .accountsLibrary, keywords: "听歌报告 听歌统计 报告 海报 听歌时长", kind: .sheet(.listeningStats)),
            .init(id: "listenTogetherAction", title: "一起听（实时同步房间）", subtitle: "账号与音乐库", icon: "person.2.wave.2.fill", category: .accountsLibrary, keywords: "一起听 房间 好友 同步听歌", kind: .sheet(.listenTogether)),
            .init(id: "homeDisplaySubpage", title: "首页与音乐库显示", subtitle: "账号与音乐库 › 首页与音乐库显示", icon: "eye", category: .accountsLibrary, keywords: "隐藏歌单 分区显示 恢复隐藏 播客 最近播放 小方块", kind: .page(.subpage(.homeAndLibraryDisplay, focusID: "libraryVisibility"))),
            .init(id: "localAudioToggle", title: "本地音乐库", subtitle: "账号与音乐库 › 本地音乐与自建歌单", icon: "music.note.house", category: .accountsLibrary, keywords: "本地音乐 扫描 本机音频", kind: .toggle(\.localAudioLibraryEnabled)),
            .init(id: "cueImport", title: "CUE 单文件无损分轨导入", subtitle: "账号与音乐库 › 本地音乐与自建歌单", icon: "opticaldisc", category: .accountsLibrary, keywords: "CUE 分轨 无损 导入", kind: .customToggle(
                get: { UserDefaults.standard.bool(forKey: HostFeature.cueImport.key) },
                set: { SettingsFeatureActions.setCueImport($0, settings: settings) }
            )),
            .init(id: "localPlaylistsToggle", title: "离线自建歌单", subtitle: "账号与音乐库 › 本地音乐与自建歌单", icon: "folder.badge.plus", category: .accountsLibrary, keywords: "本地歌单 离线歌单 自建歌单", kind: .toggle(\.localPlaylistsEnabled)),
            .init(id: "m3uImport", title: "M3U / M3U8 本地歌单导入导出", subtitle: "账号与音乐库 › 本地音乐与自建歌单", icon: "doc.badge.plus", category: .accountsLibrary, keywords: "M3U M3U8 本地歌单 导入导出", kind: .customToggle(
                get: { UserDefaults.standard.bool(forKey: HostFeature.playlistFiles.key) },
                set: { SettingsFeatureActions.setM3UPlaylistFiles($0, settings: settings) }
            )),
            .init(id: "likesMergedSubpage", title: "喜欢与融合收藏", subtitle: "账号与音乐库 › 喜欢与融合收藏", icon: "heart.text.square", category: .accountsLibrary, keywords: "融合收藏 全平台收藏 喜欢歌单 红心 同步喜欢 合并 去重 混排", kind: .page(.subpage(.likesAndMergedCollection, focusID: "mergedCollection"))),
            .init(id: "roamingSubpage", title: "跨平台漫游", subtitle: "账号与音乐库 › 跨平台漫游", icon: "dot.radiowaves.left.and.right", category: .accountsLibrary, keywords: "聚合漫游 跨平台漫游 汽水漫游 私人FM 推荐 口味", kind: .page(.subpage(.crossPlatformRoaming, focusID: "aggregateRoaming"))),
            .init(id: "cloudSyncToggle", title: "平台听歌时长与喜好自动双向同步", subtitle: "账号与音乐库 › 同步与备份", icon: "arrow.triangle.2.circlepath.circle", category: .accountsLibrary, keywords: "汽水音乐 网易云 听歌时长 听歌喜好 双向同步 云端同步 历史", kind: .toggle(\.platformCloudSyncEnabled)),
            .init(id: "listeningStatsToggle", title: "本机听歌时长统计", subtitle: "账号与音乐库 › 同步与备份", icon: "clock.fill", category: .accountsLibrary, keywords: "听歌时长统计 计时 统计开关", kind: .toggle(\.listeningStatsEnabled)),
            .init(id: "syncPage", title: "本地同步与备份", subtitle: "账号与音乐库 › 同步与备份", icon: "externaldrive.badge.timemachine", category: .accountsLibrary, keywords: "本地同步 备份 导出 导入 恢复 换机 iCloud", kind: .page(.sync)),

            // 7. 音源与插件
            .init(id: "customAudioOrderToggle", title: "自定义音源优选顺序", subtitle: "音源与插件", icon: "list.number", category: .sourcesPlugins, keywords: "音源优选顺序 音源排序 拖拽排序 平台开关", kind: .toggle(\.customAudioSourceOrderEnabled)),
            .init(id: "audioOrderPage", title: "音源优选顺序（拖拽排序与开关）", subtitle: "音源与插件", icon: "arrow.up.arrow.down.circle", category: .sourcesPlugins, keywords: "音源优选顺序 音源优先级 拖拽 顺序 开关", kind: .page(.audioSourcePreferences)),
            .init(id: "originSourceToggle", title: "原平台音源优先", subtitle: "音源与插件", icon: "checkmark.seal", category: .sourcesPlugins, keywords: "原平台优先 音源优先级 优先策略", kind: .toggle(\.preferOriginPlatformSource)),
            .init(id: "highestQualityToggle", title: "最高音质优先", subtitle: "音源与插件", icon: "sparkles", category: .sourcesPlugins, keywords: "最高音质优先 多源比对 单曲记忆", kind: .toggle(\.preferHighestQualityOverSpeed)),
            .init(id: "fallbackOfficial", title: "自定义源未命中时回退原平台", subtitle: "音源与插件", icon: "arrow.uturn.backward.circle", category: .sourcesPlugins, keywords: "回退原平台 官方 B站 YouTube", kind: .appStorageToggle(key: PlaybackEnhancements.customFallbackOfficial, defaultValue: true)),
            .init(id: "stallRecovery", title: "连续卡顿时自动换源或降级", subtitle: "音源与插件", icon: "arrow.triangle.swap", category: .sourcesPlugins, keywords: "卡顿 缓冲 自动换源 降级", kind: .appStorageToggle(key: PlaybackEnhancements.recovery, defaultValue: false)),
            .init(id: "autoQuerySource", title: "打开音源优选自动查询自定义源", subtitle: "音源与插件", icon: "magnifyingglass.circle", category: .sourcesPlugins, keywords: "自动查询 音源优选 额度", kind: .appStorageToggle(key: PlaybackEnhancements.automaticQueries, defaultValue: false)),
            .init(id: "sourcesPage", title: "自定义音源管理（含清除单曲音源记忆）", subtitle: "音源与插件", icon: "waveform.badge.plus", category: .sourcesPlugins, keywords: "自定义音源 自定义源 仓库 更新 导入 清除单曲音源记忆", kind: .page(.customSources)),
            .init(id: "pluginsPage", title: "插件管理", subtitle: "音源与插件", icon: "puzzlepiece.extension.fill", category: .sourcesPlugins, keywords: "插件管理 插件 安装 权限 更新 启停 插件源", kind: .page(.plugins)),

            // 8. 存储与系统
            .init(id: "crossPlatformCacheReuse", title: "跨平台音频缓存与下载复用", subtitle: "存储与系统", icon: "arrow.triangle.branch", category: .storageSystem, keywords: "跨平台缓存 跨平台下载 缓存复用 复用本地音频 省流量", kind: .toggle(\.crossPlatformCacheReuseEnabled)),
            .init(id: "cacheToLocalToggle", title: "批量「缓存转本地」并清双份缓存", subtitle: "存储与系统", icon: "arrow.down.to.line.compact", category: .storageSystem, keywords: "缓存转本地 批量转存 清理缓存 释放双份空间", kind: .toggle(\.cacheToLocalEnabled)),
            .init(id: "unifiedMP3", title: "统一 MP3 格式下载", subtitle: "存储与系统 › 下载偏好", icon: "music.note", category: .storageSystem, keywords: "MP3 下载格式 车机兼容", kind: .toggle(\.unifiedMP3Download)),
            .init(id: "embedMeta", title: "下载自动写入标签与封面", subtitle: "存储与系统 › 下载偏好", icon: "tag.fill", category: .storageSystem, keywords: "写入标签 封面 元数据 ID3 FLAC", kind: .toggle(\.embedAudioMetadataOnDownload)),
            .init(id: "downloadLyrics", title: "下载歌曲时同步保存 .lrc 歌词", subtitle: "存储与系统 › 下载偏好", icon: "doc.plaintext", category: .storageSystem, keywords: "下载歌词 lrc 同步保存歌词", kind: .appStorageToggle(key: PlaybackEnhancements.downloadLyrics, defaultValue: false)),
            .init(id: "collectionDownload", title: "歌单与专辑批量 / 多选下载", subtitle: "存储与系统 › 下载偏好", icon: "arrow.down.doc", category: .storageSystem, keywords: "批量下载 多选下载 歌单下载", kind: .appStorageToggle(key: DownloadControlKeys.collectionDownload, defaultValue: true)),
            .init(id: "batchDownload", title: "下载任务批量管理", subtitle: "存储与系统 › 下载偏好", icon: "checklist", category: .storageSystem, keywords: "下载管理 批量管理 任务", kind: .appStorageToggle(key: DownloadControlKeys.batchManagement, defaultValue: true)),
            .init(id: "storagePage", title: "存储空间与缓存清理", subtitle: "存储与系统", icon: "internaldrive.fill", category: .storageSystem, keywords: "存储空间 缓存 预缓存 清理 导出 容量", kind: .page(.storage)),
            .init(id: "lowPowerToggle", title: "轻量省电模式", subtitle: "存储与系统", icon: "leaf.fill", category: .storageSystem, keywords: "轻量省电 省电 低电量 耗电 发热 流畅 120Hz", kind: .toggle(\.lowPowerMode)),
            .init(id: "featureControlsOverview", title: "运行模式与扩展（功能开关 / 纯净原版）", subtitle: "存储与系统 › 运行模式与扩展", icon: "switch.2", category: .storageSystem, keywords: "功能开关 全部功能开关 新增扩展 恢复默认 清爽 纯净原版 运行模式", kind: .page(.subpage(.runtimeModeAndExtensions, focusID: "resetOptInExtensions"))),
            .init(id: "runLogPage", title: "运行日志", subtitle: "存储与系统", icon: "list.bullet.rectangle", category: .storageSystem, keywords: "运行日志 错误 排查 诊断", kind: .page(.runLog)),
            .init(id: "guidePage", title: "使用说明与功能百科", subtitle: "存储与系统", icon: "book.fill", category: .storageSystem, keywords: "使用说明 功能百科 教程 帮助 指南 手势", kind: .page(.featureGuide)),
            .init(id: "sponsorPage", title: "赞助与定制", subtitle: "存储与系统", icon: "heart.fill", category: .storageSystem, keywords: "赞助 定制 爱发电", kind: .page(.sponsor)),
            .init(id: "aboutPage", title: "关于 Coda", subtitle: "存储与系统", icon: "info.circle.fill", category: .storageSystem, keywords: "关于 版本 更新 开源 许可 反馈 GitHub", kind: .page(.about)),
        ]

        #if os(iOS)
        items.append(contentsOf: [
            .init(id: "mixWithOtherApps", title: "与其他应用智能切换播放（发语音后自动恢复）", subtitle: "播放与音质 › 后台播放策略", icon: "waveform.and.person.filled", category: .playbackQuality, keywords: "与其他应用智能切换播放 智能切换 发语音 微信语音 语音 后台播放 自动恢复 续播 短视频", kind: .toggle(\.mixWithOtherApps)),
            .init(id: "volumeDiagnostics", title: "三层音量诊断", subtitle: "设备与车载 › 耳机与音量", icon: "speaker.wave.2.circle", category: .devicesCar, keywords: "音量诊断 三层音量 车机音量 绝对音量", kind: .sheet(.volumeDiagnostics)),
            .init(id: "drivingModeKeepAwake", title: "车载模式保持常亮", subtitle: "设备与车载 › 蓝牙设备与驾驶模式", icon: "sun.max.fill", category: .devicesCar, keywords: "车载模式保持常亮 驾驶常亮 车载常亮 不息屏", kind: .toggle(\.drivingModeKeepAwake)),
            .init(id: "lockLyrics", title: "锁屏与灵动岛文字歌词", subtitle: "设备与车载 › 锁屏与灵动岛", icon: "lock.rectangle.fill", category: .devicesCar, keywords: "锁屏 锁屏歌词 灵动岛 文字歌词", kind: .toggle(\.lockScreenLyricsEnabled)),
            .init(id: "lockLyricsOffset", title: "锁屏歌词位置与偏移", subtitle: "设备与车载 › 锁屏与灵动岛", icon: "lock.rectangle.on.rectangle", category: .devicesCar, keywords: "锁屏歌词 锁屏歌词偏移 锁屏歌词位置 提前", kind: .page(.subpage(.lockScreenAndIsland, focusID: "lockScreenLyricsOffset"))),
            .init(id: "lockFullArtwork", title: "锁屏全屏封面（iOS 26+）", subtitle: "设备与车载 › 锁屏与灵动岛", icon: "lock.iphone", category: .devicesCar, keywords: "锁屏全屏封面 全屏封面 人脸构图", kind: .toggle(\.lockScreenFullScreenArtworkEnabled)),
            .init(id: "lockCoverLyrics", title: "锁屏封面三行歌词", subtitle: "设备与车载 › 锁屏与灵动岛", icon: "text.quote", category: .devicesCar, keywords: "锁屏封面歌词 三行歌词", kind: .toggle(\.lockScreenCoverLyricsEnabled)),
            .init(id: "carPlayLyrics", title: "CarPlay 实时歌词与「词」按钮", subtitle: "设备与车载 › CarPlay", icon: "carplay", category: .devicesCar, keywords: "CarPlay 实时歌词 词按钮", kind: .toggle(\.carPlayNowPlayingLyricsEnabled)),
            .init(id: "controlCenterSuggestions", title: "控制中心与锁屏歌单推荐卡片", subtitle: SiriCapabilityDiagnostics.shared.hasSiriEntitlement ? "设备与车载" : "设备与车载 · 当前签名不含 Siri 权限", icon: "rectangle.stack.badge.play", category: .devicesCar, keywords: "控制中心 锁屏 歌单推荐卡片 推荐卡片 蓝牙弹窗 Siri 后台起播", kind: .customToggle(
                get: { SiriCapabilityDiagnostics.shared.hasSiriEntitlement && settings.controlCenterMediaSuggestionsEnabled },
                set: { newValue in
                    guard SiriCapabilityDiagnostics.shared.hasSiriEntitlement else {
                        ToastCenter.shared.show("当前签名不含 Siri 权限，需巨魔或带 Siri 权限证书签入")
                        return
                    }
                    settings.controlCenterMediaSuggestionsEnabled = newValue
                }
            )),
            .init(id: "motionDataSaverToggle", title: "动态封面蜂窝省流模式", subtitle: "外观与显示 › 封面与动效", icon: "antenna.radiowaves.left.and.right.slash", category: .appearanceLayout, keywords: "动态封面省流 蜂窝省流 移动网络 流量 动态封面", kind: .toggle(\.motionCoverDataSaverEnabled)),
            .init(id: "siriShortcuts", title: "允许 Siri 与快捷指令控播", subtitle: "设备与车载 › 耳机与音量", icon: "waveform.and.mic", category: .devicesCar, keywords: "Siri 快捷指令 语音控播", kind: .appStorageToggle(key: HostFeature.shortcuts.key, defaultValue: true)),
            .init(id: "keepNowPlayingAwake", title: "播放页常亮", subtitle: "外观与显示 › 播放页与列表", icon: "sun.min.fill", category: .appearanceLayout, keywords: "播放页常亮 常亮 不锁屏", kind: .toggle(\.keepNowPlayingAwake)),
            .init(id: "widgetPage", title: "桌面小组件", subtitle: "外观与显示", icon: "square.grid.2x2.fill", category: .appearanceLayout, keywords: "桌面小组件 小组件 黑胶 融色 歌词", kind: .page(.widget)),
        ])

        // iPhone-only switches hidden on iPad; bottom-bar style switches gated by current style
        if resolvedIsPhone {
            items.append(.init(id: "bottomBarStyle", title: "底部导航栏样式", subtitle: "外观与显示 › 底栏与导航", icon: "dock.rectangle", category: .appearanceLayout, keywords: "底部导航栏样式 Safari 极简胶囊 Apple Music 系统原生 底栏", kind: .page(.subpage(.bottomBarAndNavigation, focusID: "bottomBarStyle"))))
            items.append(.init(id: "barLyrics", title: "底栏实时同步歌词", subtitle: "外观与显示 › 底栏与导航", icon: "captions.bubble", category: .appearanceLayout, keywords: "底栏歌词 实时歌词 迷你播放条", kind: .toggle(\.appleMusicBarLiveLyricsEnabled)))
            items.append(.init(id: "exploreFocus", title: "再点探索自动聚焦搜索框", subtitle: "外观与显示 › 底栏与导航", icon: "magnifyingglass", category: .appearanceLayout, keywords: "再点探索 聚焦搜索框", kind: .appStorageToggle(key: HostFeature.exploreFocus.key, defaultValue: false)))
            items.append(.init(id: "shakeToRotate", title: "摇一摇切换横竖屏", subtitle: "外观与显示 › 播放页与列表", icon: "iphone.radiowaves.left.and.right", category: .appearanceLayout, keywords: "摇一摇 横竖屏 封面流", kind: .toggle(\.shakeToRotate)))

            if settings.iosBottomBarStyle == .appleMusicCollapsible || settings.iosBottomBarStyle == .safariCompact {
                items.append(.init(id: "safariCollapse", title: "底栏随页面滚动自动收缩", subtitle: "外观与显示 › 底栏与导航", icon: "arrow.down.to.line.compact", category: .appearanceLayout, keywords: "底栏 滚动收缩 自动收缩 胶囊 收缩", kind: .toggle(\.safariBarScrollCollapseEnabled)))
            }
            if settings.iosBottomBarStyle == .safariCompact {
                items.append(.init(id: "safariSearch", title: "底栏显示搜索按钮", subtitle: "外观与显示 › 底栏与导航", icon: "magnifyingglass.circle", category: .appearanceLayout, keywords: "Safari 极简胶囊底栏 显示搜索按钮 胶囊 搜索 底栏", kind: .toggle(\.safariBarShowSearchButton)))
            }
            if settings.iosBottomBarStyle == .appleMusicCollapsible {
                if #available(iOS 26.0, *) {
                    items.append(.init(id: "amSymmetric", title: "收缩时保持对称三段式", subtitle: "外观与显示 › 底栏与导航", icon: "rectangle.split.3x1", category: .appearanceLayout, keywords: "对称三段式 收缩 Apple Music", kind: .toggle(\.appleMusicBarSymmetricCollapse)))
                }
                let usesCustomCollapsible: Bool = {
                    if #available(iOS 26.0, *) { return settings.appleMusicBarSymmetricCollapse }
                    return true
                }()
                if usesCustomCollapsible {
                    items.append(.init(id: "amSearchTab", title: "底栏显示独立「搜索」标签", subtitle: "外观与显示 › 底栏与导航", icon: "magnifyingglass", category: .appearanceLayout, keywords: "搜索标签 独立搜索 底栏标签", kind: .toggle(\.appleMusicBarShowSearchTab)))
                }
            }
        }
        #else
        items.append(contentsOf: [
            .init(id: "desktopLyrics", title: "桌面歌词", subtitle: "歌词与舞台", icon: "captions.bubble", category: .lyricsStage, keywords: "桌面歌词 居中 悬浮歌词", kind: .toggle(\.showDesktopLyrics)),
            .init(id: "desktopLyricsClickThrough", title: "桌面歌词锁定鼠标穿透", subtitle: "歌词与舞台", icon: "cursorarrow.click.badge.clock", category: .lyricsStage, keywords: "鼠标穿透 锁定穿透 桌面歌词 穿透", kind: .toggle(\.desktopLyricsClickThrough)),
            .init(id: "macTrackpadScroll", title: "触控板双指滑与滚轮微调", subtitle: "外观与显示 › 播放页与列表", icon: "hand.draw", category: .appearanceLayout, keywords: "触控板 双指滑动 滚轮 进度条 音量微调", kind: .toggle(\.macTrackpadScrollAdjustEnabled)),
            .init(id: "macIndependentFullScreen", title: "独立全屏播放空间（Space 2）", subtitle: "外观与显示 › 播放页与列表", icon: "macwindow.on.rectangle", category: .appearanceLayout, keywords: "独立全屏 桌面空间 Space 2 全屏播放", kind: .toggle(\.macIndependentFullScreenPlayerEnabled)),
            .init(id: "customDownloadDir", title: "自定义下载目录与迁移", subtitle: "存储与系统", icon: "folder.badge.gearshape", category: .storageSystem, keywords: "自定义下载目录 下载目录 下载路径 迁移已下载 恢复默认", kind: .customToggle(
                get: { settings.customDownloadDirectoryEnabled },
                set: { SettingsFeatureActions.setCustomDownloadDirectoryEnabled($0, settings: settings) }
            )),
            .init(id: "shortcutsPage", title: "快捷键", subtitle: "存储与系统", icon: "keyboard", category: .storageSystem, keywords: "快捷键 键盘 热键", kind: .page(.shortcuts)),
        ])
        #endif
        return items
    }
}

struct SettingsSearchField: View {
    let placeholder: LocalizedStringKey
    @Binding var query: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.search)
                .accessibilityIdentifier("settingsSearch")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("清除搜索")
            }
        }
        .frame(minHeight: 32)
    }
}

struct SettingsNoResults: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("没有找到相关设置").font(.headline)
            Text("试试汉字、全拼或首字母，例如「汽水」「qishui」「cj」「EQ」")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

/// Same icon column for links, disclosure buttons and switches.
struct SettingsIconStyle: LabelStyle {
    let tint: Color
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 26

    init(_ tint: Color) { self.tint = tint }

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 11) {
            configuration.icon
                .font(.system(size: size * 0.54, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.27))
                .accessibilityHidden(true)
            configuration.title
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Legacy topic enum kept intact for directory tests and external search aliases.
enum SettingsTopic: String, CaseIterable {
    case general = "外观与通用 通用、底栏与显示 外观、布局与交互 主题 浅色 深色 夜间模式 布局 显示 底栏 手势 导航 打开应用自动继续播放 续播 动态封面 MV 背景 清晰度 同步 歌词 喜欢 红心 收藏 推荐 进度条 跑马灯 最近播放 胶囊 精简 字幕 搜索 自动全屏"
    case lyrics = "歌词与舞台 字体 字号 翻译 逐字 分享 签名 署名 排版 同步 Folia 沉浸"
    case actionBar = "播放页功能栏自定义 播放页底栏 按钮 位置 顺序"
    case customBackground = "自定义背景 壁纸 模糊 透明度 相册 缩放 背景图"
    #if os(iOS)
    case widget = "桌面小组件 小组件 黑胶 转动 融色 方形封面 小组件歌词"
    #endif
    case mv = "多平台 MV"
    case transition = "歌曲过渡 无间隙播放 无缝衔接 AutoMix 混音 淡入淡出 节拍"
    case studio = "音效、分轨与 K 歌 专业音效 AI 分轨 伴奏 K 歌 K歌 录音 均衡器 EQ 调音"
    case library = "本地歌单与漫游 本地音乐库 融合收藏 聚合漫游 高潮速听连播 导入 汽水 听歌时长 双向同步"
    case listenTogether = "一起听 同步听歌 房间 局域网 好友 远程听歌"
    #if os(macOS)
    case devices = "蓝牙、耳机与车载 车机 驾驶 AirPods 摘戴 音量 听歌时长 统计 定时"
    #else
    case devices = "蓝牙、车载与锁屏 车机 驾驶 耳机 AirPods 摘戴 音量 听歌时长 统计 定时 锁屏 CarPlay 灵动岛"
    #endif
    case sources = "自定义音源 自定义源 音源优先级 原平台优先 音源仓库 解析策略"
    case plugins = "插件 安装 权限 登录 更新 插件源"
    case storage = "下载与存储 存储空间 占用 容量 清理 清空 导出 预缓存 上限 离线"
    case sync = "本地同步 本地备份 导出 导入 恢复 换机 免登录 同步 文件夹 接续播放 iCloud"
    case power = "性能省电与运行模式 诊断 轻量 增强版 纯净原版 耗电 发热"
    case log = "运行日志 错误 排查"
    case guide = "使用说明与功能百科 教程 帮助 手势 指南"
    case sponsor = "赞助与定制 赞助支持与专属定制 爱发电"
    case about = "关于 版本 更新 开源 许可 反馈 GitHub"
    #if os(macOS)
    case shortcuts = "快捷键 键盘 热键"
    case quickHub = "快捷插件面板 极简控制面板 播放工具"
    #endif

    struct Group {
        let title: String
        let tint: Color
        var items: [SettingsTopic]
    }

    static func groups(matching search: SettingsSearch) -> [Group] {
        var appearance: [SettingsTopic] = [.general, .customBackground, .lyrics, .actionBar]
        #if os(iOS)
        appearance.append(.widget)
        #endif
        var library: [SettingsTopic] = [.sources, .plugins]
        var system: [SettingsTopic] = [.power]
        if search.isEmpty { appearance.append(.mv) }
        #if os(macOS)
        library.append(.quickHub)
        system.append(.shortcuts)
        #endif
        let groups = [
            Group(title: "听歌与播放", tint: Theme.accent, items: [.transition, .studio, .library, .listenTogether, .devices]),
            Group(title: "外观与视频", tint: .indigo, items: appearance),
            Group(title: "音源与数据", tint: Color(red: 0.05, green: 0.56, blue: 0.55), items: library + [.storage, .sync]),
            Group(title: "系统与支持", tint: .secondary, items: system + [.log, .guide, .sponsor, .about])
        ]
        guard !search.isEmpty else { return groups }
        return groups.compactMap { group in
            var filtered = group
            filtered.items = group.items.filter { search.matches($0.rawValue) }
            return filtered.items.isEmpty ? nil : filtered
        }
    }
}
