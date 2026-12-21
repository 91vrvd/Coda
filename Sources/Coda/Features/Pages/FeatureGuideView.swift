import SwiftUI

/// Lightweight, zero-overhead searchable in-app guide & feature encyclopedia.
/// Pure static metadata (~35 KB) with zero background timers, network calls, or cached media;
/// mounted only while the user opens Settings -> 使用说明与功能百科.
struct FeatureGuideItem: Identifiable, Hashable {
    enum Category: String, CaseIterable, Identifiable {
        case all = "全部"
        case whatsNew = "v1.5.0 新增"
        case mvAndPlayback = "播放与 MV"
        case hiddenGestures = "隐藏手势与彩蛋"
        case lyricsAndVisuals = "歌词与视觉"
        case playlistsAndRoaming = "数据与漫游"
        case audioAndKaraoke = "音效与 K 歌"
        case carAndHardware = "车载与硬件"
        case powerAndSources = "音源与省电"

        var id: String { rawValue }
    }

    let id: String
    let title: String
    let summary: String
    let category: Category
    let icon: String
    let badge: String?
    let settingsPath: String
    let steps: [String]
    let tips: [String]
    let keywords: [String]

    var isWhatsNew: Bool {
        badge == "v1.5.0" || category == .whatsNew
    }

    func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let tokens = trimmed
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "、" || $0 == "," || $0 == "，" })
            .map(String.init)
        guard !tokens.isEmpty else { return true }

        let haystack = (
            [title, summary, category.rawValue, settingsPath, badge ?? ""]
            + steps
            + tips
            + keywords
        ).joined(separator: " ").lowercased()

        return tokens.allSatisfy { haystack.contains($0) }
    }
}

enum FeatureGuideCatalog {
    static let quickKeywords: [String] = [
        "MV", "长按", "横屏", "高潮", "听歌导入", "漫游", "Folia", "分轨", "车载", "省电", "彩蛋", "音源",
    ]

    static let items: [FeatureGuideItem] = [
        FeatureGuideItem(
            id: "mv-engine",
            title: "多平台高清 MV（竖屏歌词 / 纯享 & 横屏全幅影院）",
            summary: "跨网易云、QQ 音乐、酷狗精准匹配高清 MV；默认关闭省电，按需一键开启。",
            category: .mvAndPlayback,
            icon: "film.stack",
            badge: "v1.5.0",
            settingsPath: "设置 › 外观、歌词与交互 › 开启多平台 MV 视频功能（性能/省电总开关）",
            steps: [
                "先在设置主页面打开「开启多平台 MV 视频功能」（默认关闭，保护续航与低发热）。",
                "打开播放页后，底部功能栏会出现无框等比的「MV」按钮；轻点即可为当前歌曲匹配并打开 MV。",
                "横屏 / iPad / Mac：点开 MV 直接全幅铺满主界面（无红边、无黑框、无歌词干扰），顶栏可一键切换「铺满 / 原比例」、换源、清晰度、AirPlay 投屏与退出；底部悬浮液态玻璃播控条 2.5 秒自动隐藏，轻点屏幕或移动鼠标唤出。",
                "竖屏（iPhone）：默认 MV 全幅垫底 + 实时滚动歌词；点击底部 [❞] 按钮去掉歌词后，大专辑封面自动隐去，变身「竖屏纯享全幅 MV」，顶栏支持「铺满 / 原比例」与「横屏全屏」，轻点视频可隐藏/唤出播控条。",
                "长按底部「MV」按钮（Mac 右键）：弹出隐藏快捷菜单，可一键开关 MV、全屏独立播放、在「跟随歌曲高音质音源」与「直接使用 MV 原声音轨」之间切换、微调 MV 画面时间（±0.5s / ±2.0s）及切换多平台 MV 版本。",
            ],
            tips: [
                "切歌默认自动关闭 MV 并立即销毁底层 AVPlayer 释放全部显存（想每首都连播 MV 可在「外观、布局与交互」开启「切歌时自动跟随播放下一首 MV」）。",
                "不点 MV 时全程零网络请求、零视频预缓冲，绝不拖慢正常切歌速度。",
            ],
            keywords: ["mv", "视频", "横屏", "竖屏", "铺满", "原比例", "投屏", "airplay", "长按", "原声", "微调", "换源", "全屏", "纯享", "去歌词"]
        ),
        FeatureGuideItem(
            id: "listening-import",
            title: "全平台真实听歌数据导入与档案",
            summary: "一键导入网易云、汽水音乐、酷狗真实听歌记录及外部备份，并自动喂养聚合漫游。",
            category: .playlistsAndRoaming,
            icon: "square.and.arrow.down.on.square",
            badge: "v1.5.0",
            settingsPath: "听歌报告页右上角「导入数据」图标",
            steps: [
                "从首页或我的页面进入「听歌报告」，点击右上角「导入数据」按钮。",
                "点击「一键同步全部已登录平台听歌数据」，即可拉取网易云、汽水、酷狗的最近播放与历史常听 Top 100。",
                "也可点击「导入外部历史文件」导入 Spotify JSON / CSV 或 Coda 备份文件。",
                "导入数据以独立快照合并展示并自动去重，绝不覆盖本机听歌统计，可随时单平台移除。",
            ],
            tips: [
                "导入后的听歌历史与常听 Top 100 会立即融入「跨平台聚合漫游 2.0」的口味画像与网易云心动/相似抽种，听歌数据越全，推荐越懂你。",
            ],
            keywords: ["导入", "听歌数据", "听歌报告", "网易云", "汽水", "酷狗", "spotify", "csv", "历史记录", "常听榜"]
        ),
        FeatureGuideItem(
            id: "aggregate-roaming",
            title: "跨平台聚合漫游 2.0（多通道口味引擎）",
            summary: "多平台自由勾选频道、调 1–3 档频次权重，结合红心/完播/导入历史越听越准。",
            category: .playlistsAndRoaming,
            icon: "dot.radiowaves.left.and.right",
            badge: "v1.5.0",
            settingsPath: "推荐页「跨平台聚合漫游」卡片右侧设置按钮 / 设置 › 本地歌单、融合与聚合漫游",
            steps: [
                "在推荐页点击「跨平台聚合漫游」卡片直接开播，点右侧齿轮可自定义频道组合。",
                "支持同时勾选已登录平台的多条频道（网易云心动/私人漫游/日推/红心相似、汽水默认/熟悉/新鲜发现/场景、QQ 私人漫游/日推/个性/相似等）。",
                "可为每条频道设置 1x / 2x / 3x 出现权重，系统自动并发拉取、尾部无缝换一批并避开 4 小时内刚听过的重复曲目。",
            ],
            tips: [
                "完播（≥65% 或 ≥90s）、点红心与外部导入的常听 Top 100 会持续提升同类歌曲加分；18 秒内秒切会自动降低权重。",
            ],
            keywords: ["漫游", "聚合漫游", "推荐", "口味", "算法", "频道", "权重", "心动", "汽水", "网易云", "qq"]
        ),
        FeatureGuideItem(
            id: "chorus-and-flame",
            title: "音乐高潮直达、高潮速听连播与「长按火苗」隐藏菜单",
            summary: "4 层高精度定位副歌高潮，支持一键跳高潮与推荐流 30s/60s 自动高潮连播。",
            category: .hiddenGestures,
            icon: "flame.fill",
            badge: nil,
            settingsPath: "设置 › 本地歌单、融合与聚合漫游 › 音乐高潮与速听",
            steps: [
                "短按播放页或车载界面的「火苗 🔥」按钮：一键直接跳到当前歌曲高潮副歌。",
                "长按播放页「火苗 🔥」按钮：弹出隐藏高潮菜单，可直接开关「高潮速听连播」、快速切换高潮试听时长（30 秒 / 45 秒 / 60 秒 / 90 秒）及调整高亮样式。",
                "开启「高潮速听连播」后，切歌会自动直奔高潮，唱完设定时长后自动切下一首并直接从下一首高潮开播，刷推荐歌单超高效率。",
            ],
            tips: [
                "采用 4 层精准定位：优先读取网易云官方锁定副歌并跨平台映射 → 歌词远距重复结构分析 → 1 秒音频能量峰值分析 → 兜底比例。",
                "进度条高潮段支持经典红、暖阳琥珀、微光紫与低调雾白 4 种高亮样式。",
            ],
            keywords: ["高潮", "火苗", "长按", "副歌", "速听", "连播", "30秒", "一分钟", "进度条", "隐藏", "推荐"]
        ),
        FeatureGuideItem(
            id: "auto-play-on-launch",
            title: "打开应用自动继续播放",
            summary: "冷启动 App 自动续播上次未听完的歌曲与进度；默认关闭，按需开启。",
            category: .mvAndPlayback,
            icon: "play.circle.fill",
            badge: "v1.5.0",
            settingsPath: "设置 › 通用、底栏与显示（Mac：外观、布局与交互）› 打开应用自动继续播放",
            steps: [
                "默认关闭，避免在办公室、地铁或通话中误放声音。",
                "开启后，每次重新打开 Coda 会自动恢复上次歌单与播放进度并直接开播。",
            ],
            tips: [
                "内置安全避让：如果当前正在通话、发微信/QQ 语音或使用麦克风录音，将自动跳过续播绝不打断。",
            ],
            keywords: ["自动播放", "启动播放", "继续播放", "冷启动", "默认关闭"]
        ),
        FeatureGuideItem(
            id: "song-transitions",
            title: "歌曲过渡（无间隙 0ms / AutoMix 智能混音）",
            summary: "默认关闭更省电；按需可选 0ms 专辑真无间隙或 BPM 智能无缝混音。",
            category: .mvAndPlayback,
            icon: "point.topleft.down.to.point.bottomright.curvepath",
            badge: nil,
            settingsPath: "设置 › 播放、音效与歌单 › 歌曲过渡（无间隙 / AutoMix）",
            steps: [
                "默认关闭：切歌轻快省电、不额外预解码下一首。",
                "开启「无间隙播放」：适合 Live 现场与概念专辑，实现 0ms 无缝衔接。",
                "开启「AutoMix」：自动分析曲目节奏与响度实现自然交叉混音（与无间隙互斥）。",
            ],
            tips: [
                "开启「轻量省电模式」时会自动暂挂高耗电混音分析，保证续航与清凉。",
            ],
            keywords: ["过渡", "歌曲过渡", "无间隙", "gapless", "automix", "混音", "默认关闭", "省电"]
        ),
        FeatureGuideItem(
            id: "action-bar-custom",
            title: "播放页底部功能栏自由自定义",
            summary: "自由勾选并拖拽排序播放页底栏小图标，超过 6 个自动横向滑动。",
            category: .mvAndPlayback,
            icon: "square.grid.2x2",
            badge: nil,
            settingsPath: "设置 › 外观、歌词与交互 › 播放页功能栏自定义",
            steps: [
                "进入「播放页功能栏自定义」，自由增删高潮火苗、Folia 舞台、车载模式、评论、队列、歌词、MV、专业音效、K 歌房、睡眠定时、相似歌曲、歌词分享、倍速、A-B 循环、一键下载、收藏歌单等快捷按钮。",
                "支持拖拽调整按钮前后顺序，也可以一键「恢复默认排序」。",
            ],
            tips: [
                "竖屏超出 6 个图标时自动变成流畅横向滑动条，所有常用工具单手可达。",
            ],
            keywords: ["功能栏", "自定义", "底栏", "图标", "排序", "按钮", "播放页", "滑动"]
        ),
        FeatureGuideItem(
            id: "bottom-bar-styles",
            title: "iOS 底部导航栏样式（含 Safari 极简胶囊与 AM 对称收缩）",
            summary: "支持经典、Apple Music 对称收缩底栏与 Safari 极简胶囊底栏，可选底栏实时歌词。",
            category: .lyricsAndVisuals,
            icon: "dock.rectangle",
            badge: "v1.5.0",
            settingsPath: "设置 › 通用、底栏与显示 › 底部导航与交互",
            steps: [
                "可在「经典」、「Apple Music 收缩底栏」、「Safari 极简胶囊」间自由切换。",
                "开启「AM 滚动收缩三段对称显示」可在向下滑动时保持左导航、中迷你播控、右搜索/切换的对称胶囊观感。",
                "开启「底栏播控实时显示同步歌词」，无需点开全屏播放页即可在底部胶囊看实时滚动歌词（经典/AM/Safari 全样式支持）。",
                "还可按需开启「独立探索 / 搜索底栏标签」，把搜索提到主导航栏。",
            ],
            tips: [
                "针对 iOS 16–27 全系统与 iPhone 17 Pro Max 做了独立触控与液态玻璃兼容，彻底消除底栏误触与穿透。",
            ],
            keywords: ["底栏", "导航栏", "safari", "胶囊", "apple music", "收缩", "对称", "实时歌词", "搜索栏", "液态玻璃"]
        ),
        FeatureGuideItem(
            id: "folia-stage",
            title: "Folia 19 种动态歌词舞台（含一键切下个主题）",
            summary: "内置 19 套沉浸式特效歌词舞台，关闭即彻底释放渲染零后台发热。",
            category: .lyricsAndVisuals,
            icon: "sparkles.tv",
            badge: nil,
            settingsPath: "播放页点 [✨📺] 图标 / 设置 › 歌词舞台、字体与分享",
            steps: [
                "点击播放页功能栏的「Folia 动态歌词」图标即可进入特效舞台。",
                "顶栏点击「下一个主题（»）」按钮可一键顺序切换 19 套主题，无需每次进菜单翻选；点主题名胶囊仍可展开完整列表。",
                "支持背景模式切换（隐现 / 透明 / 纯色）、沉浸模式与老机型降帧保护。",
            ],
            tips: [
                "已做彻底省电闭环：只有点开 Folia 舞台时才启动引擎；切回经典歌词列表、切到后台或关掉开关，立即销毁进程释放 GPU，彻底杜绝后台发热。",
            ],
            keywords: ["folia", "动态歌词", "特效", "舞台", "主题", "花火", "下一个主题", "发热", "省电", "老机型"]
        ),
        FeatureGuideItem(
            id: "ripple-and-motion-cover",
            title: "切歌水波纹过渡（1.0 / 2.0）与动态封面呼吸兜底",
            summary: "Metal 硬件加速水波纹切歌过渡，支持 4 项精细参数自定义与无官方动态封面轻呼吸兜底。",
            category: .lyricsAndVisuals,
            icon: "drop.halffull",
            badge: nil,
            settingsPath: "设置 › 歌词舞台、字体与分享 › 封面过渡与动态封面",
            steps: [
                "切歌过渡可选「默认 / 水波纹 / 水波纹 2.0」，水波纹 2.0 支持独立调节波纹强度、密度、时长与边缘柔和度。",
                "开启「动态封面」后自动播放官方高清动态封面；遇到暂无官方动态封面的歌曲时，开启「呼吸动效兜底」仍可呈现柔和细腻的封面微动质感。",
            ],
            tips: [
                "开启「轻量省电模式」或系统「减弱动态效果」时自动平滑回退静态切换以省电。",
            ],
            keywords: ["水波纹", "ripple", "过渡", "动态封面", "呼吸", "专辑封面", "metal", "特效"]
        ),
        FeatureGuideItem(
            id: "portrait-lyrics-gestures",
            title: "竖屏歌词自动全屏时间、锁定播控栏与轻点小封面返回",
            summary: "自定义几秒后自动收起播控进入全屏歌词，也可永久锁定播控栏不自动收起。",
            category: .hiddenGestures,
            icon: "hand.tap.fill",
            badge: nil,
            settingsPath: "设置 › 歌词舞台、字体与分享",
            steps: [
                "可在设置里把「歌词自动全屏等待时间」调为 5 秒 / 10 秒 / 15 秒 / 20 秒 / 30 秒或关闭自动收起。",
                "想一直保留底部进度条和按钮不自动隐藏，可直接打开「锁定竖屏歌词播控栏」。",
                "在竖屏歌词页轻点左上角 72pt 小专辑封面，可秒切回大封面视图；轻点大专辑封面则直接跳转到所属专辑详情页。",
                "在歌词空白处轻点一下，可手动即时收起或唤出底部播控栏。",
            ],
            tips: [
                "长按横竖屏歌名可开启或体验平滑跑马灯滚动，超长歌名不再截断。",
            ],
            keywords: ["全屏时间", "自动全屏", "10秒", "20秒", "30秒", "锁定", "播控栏", "小封面", "大封面", "专辑", "跑马灯", "手势"]
        ),
        FeatureGuideItem(
            id: "locate-playing-and-collections",
            title: "歌单定位当前播放（🎯）与专辑/歌单整张收藏",
            summary: "万首歌单右下角一键定位正在播放的曲目；专辑与歌单页一键整张收藏。",
            category: .playlistsAndRoaming,
            icon: "scope",
            badge: "v1.5.0",
            settingsPath: "任意歌单/专辑详情页顶部「收藏」按钮 & 列表右下角「🎯」悬浮按钮",
            steps: [
                "在任意长歌单、专辑或融合喜欢列表里滑动翻歌后，点击右下角悬浮的「瞄准定位 🎯」按钮，列表会瞬间滚动居中到当前正在播放的那一首。",
                "进入任意专辑或歌单详情页，点击顶部「收藏 / 已收藏」按钮即可直接收藏整张专辑或整个歌单。",
                "在设置开启「全平台同步点红心」后，给歌曲点喜欢会自动同步尝试收藏到你已登录的所有支持平台。",
            ],
            tips: [
                "全平台红心融合歌单（默认包含全部已登录平台的我喜欢）会在歌单列表自动同步跟随，也可在「设置 › 本地歌单、融合与聚合漫游」里自定义融入哪些歌单。",
            ],
            keywords: ["定位", "瞄准", "当前播放", "专辑收藏", "歌单收藏", "红心", "同步喜欢", "融合歌单", "全平台收藏"]
        ),
        FeatureGuideItem(
            id: "local-music-and-playlists",
            title: "本地音乐扫描与本地离线歌单（默认关闭）",
            summary: "支持导入本地 MP3 / FLAC / WAV / M4A 等音频文件并自建离线歌单，默认隐藏不打扰。",
            category: .playlistsAndRoaming,
            icon: "folder.fill.badge.plus",
            badge: nil,
            settingsPath: "设置 › 本地歌单、融合与聚合漫游",
            steps: [
                "「本地音乐文件库」与「本地自定义歌单」默认均为关闭隐藏状态，需要时在设置打开即可在资料库显示。",
                "开启本地音乐后可添加手机或电脑上的音乐文件夹 / 音频文件，自动解析标题、歌手、封面与时长并直接离线播放。",
            ],
            tips: [
                "不需要本地文件功能时保持关闭，资料库界面更简洁清爽。",
            ],
            keywords: ["本地音乐", "本地歌单", "mp3", "flac", "离线", "导入文件", "扫描"]
        ),
        FeatureGuideItem(
            id: "ai-stems-and-karaoke",
            title: "新一代 AI 本地/云端分轨伴奏 & K 歌房",
            summary: "支持 CoreML 本地 4 轨人声分离、云端分轨与伴奏提取，实时独立调人声/伴奏音量。",
            category: .audioAndKaraoke,
            icon: "mic.fill",
            badge: "v1.5.0",
            settingsPath: "设置 › 播放、音效与歌单 › 专业音效、AI 分轨与 K 歌",
            steps: [
                "AI 本地分轨默认关闭零耗电；需要消原唱或 K 歌时先在「AI 伴奏与分轨引擎」打开总开关。",
                "可一键下载内置 CoreML 模型（自动走国内镜像加速）或点击「导入模型文件 / 文件夹」导入本地模型；也可配置云端 API 分轨，或直接免模型免费使用「在线伴奏搜索」。",
                "分离完成后，人声/鼓/贝斯/伴奏独立混音并自动跨平台模糊缓存复用，下次再唱同一首歌秒开不重算。",
                "可开启播放页「AI 伴奏悬浮胶囊」（支持拖拽位置）或从功能栏直接进入「K 歌房」录唱与回放。",
            ],
            tips: [
                "v1.5.0 修复了 iOS 17–27 / LiveContainer 下导入本地模型文件选不上档案的问题，拆分提供「导入模型压缩包/单文件」与「导入已解压文件夹」两个入口。",
            ],
            keywords: ["ai", "分轨", "伴奏", "消原唱", "k歌", "唱歌", "coreml", "模型", "导入模型", "悬浮按钮", "人声"]
        ),
        FeatureGuideItem(
            id: "audio-studio-eq-pitch",
            title: "专业 10 段 EQ 音效、真实升降调、倍速与 A-B 循环",
            summary: "专业级音频 DSP 调音台：10 段均衡器、对称保真升降调、响度均衡、倍速与练歌 A-B 循环。",
            category: .audioAndKaraoke,
            icon: "slider.horizontal.3",
            badge: nil,
            settingsPath: "播放页功能栏 [调音图标] / 设置 › 专业音效、AI 分轨与 K 歌",
            steps: [
                "点开专业调音台可切换流行、摇滚、人声、超重低音、演唱会等多种 EQ 预设，或手动微调 10 段频点。",
                "支持真实对称保真升降调（±12 半音不变速），K 歌或练唱降 2 个 Key 依然自然不发闷。",
                "倍速调节支持 0.75x – 1.5x；A-B 片段循环按第 1 次定 A 点、第 2 次定 B 点自动循环、第 3 次关闭。",
            ],
            tips: [
                "支持独立保存单曲调音或全局音效，开启「原声直通 / 省电模式」时零额外 DSP 功耗。",
            ],
            keywords: ["音效", "eq", "均衡器", "升降调", "升调", "降调", "调音", "倍速", "ab循环", "a-b", "响度"]
        ),
        FeatureGuideItem(
            id: "song-recognition",
            title: "双引擎听歌识曲（网易云 WASM 声纹 + Apple Shazam）",
            summary: "双引擎并行哼唱/环境识曲，命中率翻倍并直接匹配 Coda 内全平台音源开播。",
            category: .audioAndKaraoke,
            icon: "shazam.logo.fill",
            badge: nil,
            settingsPath: "搜索页顶部听歌识曲按钮 / 快捷插件面板",
            steps: [
                "点击搜索页「听歌识曲」按钮，允许麦克风权限即可开始听音识别。",
                "后台同时并发调用网易云本地 WASM 声纹算法与 Apple Shazam，哪路先命中立刻展示结果并支持一键在 Coda 内跨平台搜索播放。",
            ],
            tips: [
                "识别完成立即释放麦克风会话，不会影响微信/QQ 语音。",
            ],
            keywords: ["识曲", "听歌识曲", "shazam", "声纹", "搜歌", "麦克风"]
        ),
        FeatureGuideItem(
            id: "bluetooth-and-driving",
            title: "蓝牙分级识别、车载驾驶模式与耳机摘戴续播",
            summary: "区分「汽车蓝牙」与「耳机蓝牙」，仅连车机才弹车载大屏；完美避让微信/QQ 语音。",
            category: .carAndHardware,
            icon: "car.fill",
            badge: nil,
            settingsPath: "设置 › 车载、耳机与锁屏 › 蓝牙分级、CarPlay 与锁屏",
            steps: [
                "进入「蓝牙分级、CarPlay 与锁屏」，把已连接过的蓝牙设备标记为「汽车车机」或「普通耳机/音箱」。",
                "车载触发模式默认「仅车载蓝牙自动开启」：戴 AirPods 等耳机绝不会乱弹车载界面；连上标记的汽车蓝牙才会进入超大按钮车载模式（随时可关闭或改为全手动）。",
                "支持车载大屏「一键高潮 🔥」、极简大号切歌与防息屏，同时支持车机蓝牙歌词与 CarPlay 实时歌词。",
            ],
            tips: [
                "已修复摘下耳机再戴上不自动恢复播放，以及微信/QQ 发语音或语音输入时麦克风被占用的问题（发完语音自动平滑续播）。",
            ],
            keywords: ["蓝牙", "车载", "车机", "驾驶模式", "carplay", "耳机", "airpods", "微信语音", "麦克风", "摘戴"]
        ),
        FeatureGuideItem(
            id: "lockscreen-and-island",
            title: "锁屏全屏封面、灵动岛歌词与点击返回 App",
            summary: "锁屏高清全屏封面（支持 Vision 人脸智能构图）与灵动岛/锁屏实时歌词，点按直返应用。",
            category: .carAndHardware,
            icon: "lock.iphone",
            badge: "v1.5.0",
            settingsPath: "设置 › 车载、耳机与锁屏 › 蓝牙分级、CarPlay 与锁屏",
            steps: [
                "开启「锁屏全屏封面」可在锁屏获得满屏专辑视觉，配合「人像智能构图」自动避免歌手脸部被时间遮挡。",
                "开启「锁屏与灵动岛文字歌词」即可在锁屏与灵动岛实时滚动显示当前歌词。",
                "v1.5.0 已通过深链 URL Scheme 强化锁屏/灵动岛点击返回 Coda 播放页；支持动态封面的专辑现也在锁屏实时同步刷新高清封面帧。",
            ],
            tips: [
                "注：在 LiveContainer 等容器环境下，点击系统锁屏组件拉起主 App 的能力受容器自身 URL 路由限制，属容器机制本身约束。",
            ],
            keywords: ["锁屏", "灵动岛", "全屏封面", "人脸", "返回", "动态封面", "实时活动", "live activity"]
        ),
        FeatureGuideItem(
            id: "custom-sources-and-token",
            title: "自定义音源延迟测速排序、GitHub Token 订阅与原平台优先",
            summary: "一键全源测速并按速度自动优先排序；填入 GitHub Token 根治音源订阅 403 限流。",
            category: .powerAndSources,
            icon: "waveform.badge.plus",
            badge: "v1.5.0",
            settingsPath: "设置 › 音源、存储与系统 › 自定义源与原平台优先",
            steps: [
                "公开开源版遵循最高合规标准不预装音源；进入「自定义源与原平台优先」可本地导入、在线导入或添加 GitHub 音源仓库定时自动更新。",
                "点击「检测延迟并按速度优先排序」，自动对全部启用音源并发测速，最快最稳的排在最前面。",
                "若更新 GitHub 音源仓库遇到「HTTP 403 限流」，在下方「GitHub 访问令牌（Token）」填入你的 Personal Access Token（安全存于系统钥匙串，仅用于突破每小时 60 次匿名限流），点击立即更新即可秒下。",
                "支持「原平台优先」与「优先最高音质（防低码率抢跑）」：选最高音质时系统会等待高码率/无损源返回，不再被低码率快源抢先播放。",
            ],
            tips: [
                "Token 仅存本机系统钥匙串，不上传任何服务器。",
            ],
            keywords: ["音源", "自定义源", "测速", "延迟", "排序", "github", "token", "403", "下载失败", "限流", "最高音质", "原平台优先"]
        ),
        FeatureGuideItem(
            id: "cache-export-and-storage",
            title: "音频缓存与已下载音频一键导出",
            summary: "缓存管理与下载列表旁新增导出按钮，方便把已缓存/下载的音频直接保存到文件或隔空投送。",
            category: .powerAndSources,
            icon: "square.and.arrow.up.on.square",
            badge: "v1.5.0",
            settingsPath: "设置 › 音源、存储与系统 › 存储、下载与预缓存",
            steps: [
                "进入「存储、下载与预缓存」，在「音频缓存」与「离线下载」的清空/删除按钮旁边新增了「导出」入口。",
                "可单首或批量把音频文件导出到 iOS「文件」App、隔空投送或 Mac 指定目录。",
                "同时可按 Wi-Fi / 蜂窝网络分别设置下一首预缓存数量，兼顾秒切体验与流量节省。",
            ],
            tips: [
                "支持下载时自动写入完整歌曲封面与 ID3/FLAC 标签元数据。",
            ],
            keywords: ["缓存", "导出", "下载", "存储", "预缓存", "文件", "元数据", "mp3", "flac"]
        ),
        FeatureGuideItem(
            id: "power-and-120hz",
            title: "120Hz ProMotion 高刷、轻量省电模式与防发热指南",
            summary: "全端自适应 120Hz 丝滑高刷；老机型或怕发热可开「轻量省电模式」并关闭 MV/Folia。",
            category: .powerAndSources,
            icon: "leaf.fill",
            badge: nil,
            settingsPath: "设置 › 音源、存储与系统 › 性能省电与纯净原版",
            steps: [
                "ProMotion 机型默认享受 120Hz 逐字歌词、水波纹、跑马灯与液态玻璃动效；当系统开启低电量或检测到机身升温时自动智能降档保护续航。",
                "追求极致省电清凉：打开「轻量省电模式」，并保持「多平台 MV 总开关」「歌曲过渡」「Folia 动态歌词」「AI 本地分轨」处于关闭状态。",
            ],
            tips: [
                "本「使用说明与功能百科」仅为几十 KB 静态文字，不打开时不占内存、不耗一格电。",
            ],
            keywords: ["省电", "发热", "发烫", "120hz", "高刷", "卡顿", "流畅", "内存", "老机型", "性能"]
        ),
        FeatureGuideItem(
            id: "pure-vanilla-easter-egg",
            title: "隐藏彩蛋：一键恢复「纯净原版省电模式」& 连点 3 次版本号解锁",
            summary: "想彻底回到干爽纯原 Coda？可一键隐藏所有增强功能，连点 3 次版本号随时重新唤醒！",
            category: .hiddenGestures,
            icon: "sparkles.rectangle.stack.fill",
            badge: "隐藏彩蛋",
            settingsPath: "设置 › 音源、存储与系统 › 性能省电与纯净原版 / 关于 › 版本号",
            steps: [
                "进入「设置 › 性能省电与纯净原版」，点击「切换回纯净原版模式」，所有增强功能与设置项会全部收起隐藏，瞬间回到最干爽、最省电的纯原 Coda。",
                "想再次找回全部增强功能：进入「设置 › 关于」，对着「版本号」连续快速点击 3 次，即可重新解锁「开发者增强功能」开关并一键恢复所有配置！",
            ],
            tips: [
                "切换纯净原版不会删除你的歌单、收藏或个性化设置，重新解锁后所有习惯原样保留。",
            ],
            keywords: ["彩蛋", "隐藏", "纯净", "原版", "恢复默认", "版本号", "点三次", "连点3次", "解锁", "开发者", "省电"]
        ),
        FeatureGuideItem(
            id: "quick-hub-and-siri",
            title: "快捷插件面板（左上角拼图图标）与 Siri 快捷指令",
            summary: "设置左上角一键直达极简开关总控面板；支持 Siri 语音切歌、跳高潮与开启漫游。",
            category: .hiddenGestures,
            icon: "puzzlepiece.extension.fill",
            badge: "v1.5.0",
            settingsPath: "设置页左上角「🧩 拼图图标」（Mac 同时在设置 › 音源、存储与系统提供入口）",
            steps: [
                "点击设置页左上角「拼图图标 🧩」，直接弹出快捷插件与极简交互总控面板（v1.5.0 已彻底修复 iOS 16–27 弹窗冲突无反应的问题）。",
                "可在一个面板里快速开关高潮速听、车载模式、锁屏歌词、省电模式等常用能力。",
                "在系统「快捷指令」App 搜索 Coda，可绑定 Siri 语音、操作按钮或 NFC 贴纸实现「播放聚合漫游」「直达高潮」「听歌识曲」等自动化操作。",
            ],
            tips: [
                "配合 iPhone 操作按钮或车内 NFC 贴纸，上车一碰自动开播聚合漫游并进入车载大屏。",
            ],
            keywords: ["快捷面板", "插件面板", "拼图", "聚合菜单", "siri", "快捷指令", "nfc", "操作按钮"]
        ),
        FeatureGuideItem(
            id: "sponsor-and-feedback",
            title: "问题反馈、爱发电赞助支持与专属功能定制",
            summary: "遇到 Bug 或想加新功能欢迎去 GitHub 提 Issue；支持爱发电自由赞助与定制。",
            category: .powerAndSources,
            icon: "heart.circle.fill",
            badge: nil,
            settingsPath: "设置 › 音源、存储与系统 › 赞助支持与专属定制 / 关于",
            steps: [
                "在「设置 › 关于」可直接打开作者 GitHub 主页（github.com/91vrvd）、查看版本发布或一键前往 Issues 提交 Bug / 功能建议。",
                "在「设置 › 赞助支持与专属定制」可通过爱发电支持作者持续维护（支持多档方案及自定义金额，单次 ¥100 及以上可联系作者一对一专属定制功能）。",
            ],
            tips: [
                "提交 Bug 时顺手附上「设置 › 运行日志」里的日志和机型/系统版本，修复速度会快很多。",
            ],
            keywords: ["反馈", "bug", "issue", "github", "91vrvd", "赞助", "打赏", "爱发电", "定制", "日志"]
        ),
    ]
}

/// Searchable feature guide & usage encyclopedia page inside Settings.
/// Collapsed by default so users see a clean, scannable index and can search any keyword
/// or tap any card to reveal full step-by-step instructions and hidden gesture tips.
struct FeatureGuidePage: View {
    @State private var searchText: String = ""
    @State private var selectedCategory: FeatureGuideItem.Category = .all
    @State private var expandedIDs: Set<String> = []

    private var filteredItems: [FeatureGuideItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return FeatureGuideCatalog.items.filter { item in
            let matchesCategory: Bool = {
                switch selectedCategory {
                case .all:
                    return true
                case .whatsNew:
                    return item.isWhatsNew
                default:
                    return item.category == selectedCategory
                }
            }()
            return matchesCategory && item.matches(query: trimmed)
        }
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        SettingsPageForm {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("搜索功能、手势或关键词（如 MV、长按、横屏、高潮、彩蛋）", text: $searchText)
                            .textFieldStyle(.plain)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            #endif
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除搜索词")
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    // Hot keyword chips for 1-tap lookup
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(FeatureGuideCatalog.quickKeywords, id: \.self) { kw in
                                let active = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    .caseInsensitiveCompare(kw) == .orderedSame
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        searchText = active ? "" : kw
                                        if !active { selectedCategory = .all }
                                    }
                                } label: {
                                    Text("#\(kw)")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(active ? .white : .secondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4.5)
                                        .background(
                                            active ? Theme.accent : Color.primary.opacity(0.06),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Category filter bar
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(FeatureGuideItem.Category.allCases) { category in
                                let active = selectedCategory == category
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        selectedCategory = category
                                    }
                                } label: {
                                    Text(category.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(active ? .white : .primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            active ? Theme.accent : Color.primary.opacity(0.08),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                SettingsPageHeader("使用说明与功能百科")
            } footer: {
                Text("共收录 \(FeatureGuideCatalog.items.count) 项功能与隐藏手势。默认折叠详情保持清爽，搜索关键词或点开条目即可查看详细用法；纯静态索引，零后台内存与电量占用。")
            }

            Section {
                if filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 26, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("没有找到与「\(searchText)」相关的说明")
                            .font(.subheadline.weight(.medium))
                        Text("试试搜：MV、长按、横屏、高潮、漫游、分轨、车载、彩蛋、403、省电")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                } else {
                    ForEach(filteredItems) { item in
                        FeatureGuideRow(
                            item: item,
                            isExpanded: expandedIDs.contains(item.id)
                                || (isSearching && filteredItems.count <= 2)
                        ) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if expandedIDs.contains(item.id) {
                                    expandedIDs.remove(item.id)
                                } else {
                                    expandedIDs.insert(item.id)
                                }
                            }
                        }
                    }
                }
            } header: {
                HStack {
                    Text(isSearching
                         ? "搜索结果（\(filteredItems.count) 项）"
                         : "\(selectedCategory.rawValue)（\(filteredItems.count) 项 · 点按展开详细用法）")
                    Spacer()
                    if !filteredItems.isEmpty {
                        let allExpanded = filteredItems.allSatisfy { expandedIDs.contains($0.id) }
                        Button(allExpanded ? "全部收起" : "全部展开") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if allExpanded {
                                    expandedIDs.removeAll()
                                } else {
                                    expandedIDs.formUnion(filteredItems.map(\.id))
                                }
                            }
                        }
                        .font(.caption.weight(.medium))
                        .textCase(nil)
                    }
                }
            }
        }
        .settingsPageTitle("使用说明与功能百科")
    }
}

private struct FeatureGuideRow: View {
    let item: FeatureGuideItem
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onToggle) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 26, height: 26)
                        .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            if let badge = item.badge {
                                Text(badge)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        badge == "隐藏彩蛋" ? Color.orange : Theme.accent,
                                        in: Capsule()
                                    )
                            }
                        }
                        Text(item.summary)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 6)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .padding(.top, 5)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.top, 3)
                        Text("入口位置：\(item.settingsPath)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(item.steps.enumerated()), id: \.offset) { idx, step in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(idx + 1).")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 16, alignment: .trailing)
                                Text(step)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if !item.tips.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(item.tips, id: \.self) { tip in
                                HStack(alignment: .top, spacing: 5) {
                                    Text("💡")
                                        .font(.caption2)
                                    Text(tip)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.leading, 36)
                .padding(.bottom, 2)
                .transition(.opacity)
            }
        }
        .padding(.vertical, 3)
    }
}
