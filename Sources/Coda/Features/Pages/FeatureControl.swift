import SwiftUI

/// The same indexed rows are used in the directory search and the full controls page.
/// Keep aliases next to the feature, not on an entire section.
enum FeatureControl: String, CaseIterable {
    case enhanced = "增强版功能总开关 纯净原版 模式"
    case power = "轻量省电模式 低电量 耗电 发热"
    case quickQuality = "音质快捷浮层 徽标 档位"
    case fileSize = "显示音质文件大小 估算 MB 音源优选"
    case network = "Wi-Fi 与蜂窝分档音质 分网络 流量"
    case autoQuery = "打开音源优选自动查询自定义源 额度"
    case recovery = "连续卡顿时自动换源或降级 缓冲"
    case fallback = "自定义源未命中时回退原平台 官方"
    case effects = "专业音效与均衡器 EQ 预设"
    case simpleEQ = "简化 3 段均衡器视图 3段 EQ 三段"
    case stems = "AI 本地分轨 伴奏"
    case gapless = "无间隙播放 无缝衔接 歌曲过渡"
    case autoMix = "AutoMix 自动过渡 歌曲过渡 智能混音"
    case chorus = "高潮速听连播"
    case verbatim = "经典歌词逐字高亮"
    case folia = "Folia 动态歌词 舞台"
    case bluetoothLyrics = "蓝牙设备显示歌词 车载蓝牙 AVRCP"
    case mv = "多平台 MV 视频"
    case localMusic = "本地音乐库"
    case playlists = "本地歌单"
    case merge = "跨平台融合收藏"
    case roaming = "聚合漫游"
    case playlistFiles = "M3U M3U8 本地歌单导入导出"
    case cue = "CUE 单文件无损分轨导入"
    case podcast = "长按网易云播客节目加入待播 插队"
    case downloadLyrics = "下载歌曲时同步保存 .lrc 歌词 翻译"
    case collectionDownload = "歌单与专辑批量 多选下载"
    case batch = "下载任务批量管理"
    case ambient = "主界面跟随封面染色 强度 氛围色"
    case recenter = "封面流停留 5 秒回到当前歌 归位"
    case navigation = "导航 自定义启动页与标签顺序 底栏 排序"
    case reading = "阅读 布局 单独调整界面字号 文字大小 字体"
    #if os(macOS)
    case scale = "缩放主窗口内容 界面比例"
    case desktop = "桌面歌词"
    #else
    case resume = "从后台回来也自动续播 启动时继续播放"
    case focus = "再点探索自动聚焦搜索框 底栏"
    case artwork = "锁屏全屏动态封面"
    case lockLyrics = "锁屏文字歌词"
    case siri = "允许 Siri 和快捷指令控制播放"
    #endif

    struct Group {
        let title: String
        let symbol: String
        let summary: String
        let items: [FeatureControl]
    }

    static let modes: [Self] = [.enhanced, .power]
    static let groups: [Group] = {
        var sound: [Self] = [.gapless, .autoMix, .chorus, .effects, .simpleEQ, .stems]
        var lyrics: [Self] = [.verbatim, .folia, .bluetoothLyrics, .mv]
        var layout: [Self] = [.navigation, .reading, .ambient, .recenter]
        #if os(macOS)
        lyrics.insert(.desktop, at: 2)
        layout.insert(.scale, at: 2)
        #else
        sound += [.resume, .siri]
        lyrics += [.artwork, .lockLyrics]
        layout.append(.focus)
        #endif
        return [
            Group(title: "播放与音效", symbol: "waveform", summary: "歌曲过渡、均衡器、AI 分轨", items: sound),
            Group(title: "音质与音源", symbol: "headphones", summary: "分档音质、卡顿换源", items: [.quickQuality, .fileSize, .network, .recovery, .autoQuery, .fallback]),
            Group(title: "歌词与视频", symbol: "quote.bubble.fill", summary: "逐字歌词、Folia、MV", items: lyrics),
            Group(title: "界面与导航", symbol: "rectangle.3.group", summary: "启动页、字号、封面染色", items: layout),
            Group(title: "音乐库与歌单", symbol: "music.note.list", summary: "本地导入、收藏、漫游、播客", items: [.localMusic, .playlists, .playlistFiles, .cue, .merge, .roaming, .podcast]),
            Group(title: "下载管理", symbol: "arrow.down.circle.fill", summary: "批量下载、同步保存歌词", items: [.collectionDownload, .batch, .downloadLyrics])
        ]
    }()

    static func hasMatch(_ search: SettingsSearch, excluding: Set<FeatureControl> = []) -> Bool {
        allCases.contains { !excluding.contains($0) && search.matches($0.rawValue) }
    }
}
