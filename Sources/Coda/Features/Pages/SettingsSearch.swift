import SwiftUI

/// Search is presentation state. A match never creates a second preference or writes defaults.
struct SettingsSearch {
    private let words: [String]

    init(_ query: String) {
        words = Self.normalize(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    var isEmpty: Bool { words.isEmpty }

    func matches(_ terms: String) -> Bool {
        if isEmpty { return true }
        let text = Self.normalize(terms).replacingOccurrences(of: " ", with: "")
        return words.allSatisfy { text.contains($0) }
    }

    var showsAccounts: Bool {
        matches("音乐账号 音乐平台账号管理 账户 登录 切换 排序 网易云 QQ 音乐 酷狗")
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
            Text("试试更短的词，比如「音质」或「歌词」")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

/// Same icon column for links, disclosure buttons and switches. The glyph and title
/// carry the meaning even when the user can't distinguish the section colors.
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

/// Page aliases include the detail controls that people look for by name.
/// During search the live MV switch is supplied by FeatureSwitchSections.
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
    case library = "本地歌单与漫游 本地音乐库 融合收藏 聚合漫游 高潮速听连播 导入"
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
    case aiAssistant = "7obuAI助手 7obu AI 助手 问答 知识库 搜索 客服 帮助"
    case sponsor = "赞助与定制 赞助支持与专属定制 爱发电"
    case about = "关于 版本 更新 开源 许可 反馈 GitHub"
    #if os(macOS)
    case shortcuts = "快捷键 键盘 热键"
    case quickHub = "快捷插件面板 极简控制面板"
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
            Group(title: "系统与支持", tint: .secondary, items: system + [.log, .guide, .aiAssistant, .sponsor, .about])
        ]
        guard !search.isEmpty else { return groups }
        return groups.compactMap { group in
            var filtered = group
            filtered.items = group.items.filter { search.matches($0.rawValue) }
            return filtered.items.isEmpty ? nil : filtered
        }
    }
}
