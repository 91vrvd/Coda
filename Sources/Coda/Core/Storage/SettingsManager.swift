import Combine
import SwiftUI

enum AudioQuality: String, CaseIterable, Identifiable, Codable {
    case standard
    case higher
    case exhigh
    case lossless
    case hires
    case jyeffect
    case sky
    case jymaster

    var id: String { rawValue }

    /// The one name every platform's tier is shown by. A platform's own
    /// product name (超清母带, 蝰蛇全景声…) is only added beside it, through
    /// `brandName(_:)`, so one platform's brand never names another's file.
    var displayName: String {
        switch self {
        case .standard: return String(localized: "标准")
        case .higher: return String(localized: "较高")
        case .exhigh: return String(localized: "极高")
        case .lossless: return String(localized: "无损")
        case .hires: return "Hi-Res"
        case .jyeffect: return String(localized: "高清臻音")
        case .sky: return String(localized: "全景声")
        case .jymaster: return String(localized: "母带")
        }
    }

    /// The platform's own name for a tier the unified name covers for
    /// several different products; nil where the unified name is enough.
    func brandName(_ provider: MusicProvider) -> String? {
        switch (provider, self) {
        case (.netease, .jymaster): return String(localized: "超清母带")
        case (.netease, .sky): return String(localized: "沉浸环绕声")
        case (.kugou, .jymaster): return String(localized: "蝰蛇超清")
        case (.kugou, .sky): return String(localized: "蝰蛇全景声")
        default: return nil
        }
    }
}

/// Downloads come from custom sources, which offer the LX tiers.
enum DownloadQuality: String, CaseIterable, Identifiable {
    case followPlayback
    case standard
    case higher
    case exhigh
    case lossless
    case hires
    case master

    var id: String { rawValue }

    /// Nil follows the playback preference.
    var fixedQuality: AudioQuality? {
        switch self {
        case .followPlayback: return nil
        case .standard: return .standard
        case .higher: return .higher
        case .exhigh: return .exhigh
        case .lossless: return .lossless
        case .hires: return .hires
        case .master: return .jymaster
        }
    }

    var displayName: String {
        fixedQuality.map { AudioQualityOption.unifiedTitle(quality: $0) } ?? String(localized: "跟随播放音质")
    }

    static var fixedChoices: [DownloadQuality] { allCases.filter { $0 != .followPlayback } }
}

enum MVPreferredQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case p1080 = "1080"
    case p720 = "720"
    case p480 = "480"

    var id: String { rawValue }

    var resolutionValue: Int {
        Int(rawValue) ?? 1080
    }

    var displayName: String {
        switch self {
        case .p1080: return "1080P 超清"
        case .p720: return "720P 高清"
        case .p480: return "480P 流畅"
        }
    }
}

/// How tapping the bottom-bar `MV` button presents the Music Video on Now Playing.
enum MVPresentationStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case embedded
    case background
    case standalone

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .embedded: return "全幅融入播放页（横版影院全幅 · 竖屏全幅配歌词）"
        case .background: return "仅竖屏全幅动态背景"
        case .standalone: return "独立全屏视频窗口"
        }
    }

    var shortName: String {
        switch self {
        case .embedded: return "嵌入播放页"
        case .background: return "动态背景"
        case .standalone: return "独立播放器"
        }
    }
}

/// Audio source used while an embedded/background MV is playing on Now Playing.
enum MVAudioSourceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case followTrackAudio
    case mvOriginalAudio

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .followTrackAudio: return "跟随歌曲高音质音源（MV 静音同步）"
        case .mvOriginalAudio: return "直接使用 MV 原声音轨（原声直出）"
        }
    }

    var shortName: String {
        switch self {
        case .followTrackAudio: return "歌曲音源"
        case .mvOriginalAudio: return "MV 原声"
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case auto, light, dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return String(localized: "跟随系统")
        case .light: return String(localized: "浅色")
        case .dark: return String(localized: "深色")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// What to show above Japanese lyrics.
enum LyricsAnnotation: String, CaseIterable, Identifiable {
    case off
    case romaji
    case furigana

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: return String(localized: "关闭")
        case .romaji: return String(localized: "罗马音")
        case .furigana: return String(localized: "汉字读音")
        }
    }
}

/// Where playback looks for a stream once nothing local plays.
enum PlaybackSourceMode: String, CaseIterable, Identifiable, Sendable {
    /// The platforms' own interfaces and the custom sources, asked at once.
    case auto
    /// Only the platforms' own interfaces.
    case official
    /// Only the imported custom sources.
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return String(localized: "自动")
        case .official: return String(localized: "官方")
        case .custom: return String(localized: "自定义")
        }
    }

    var summary: String {
        switch self {
        case .auto: return String(localized: "同时查询所有已启用平台的官方接口与自定义音源，最先返回且满足期望音质的音源用于播放。")
        case .official: return String(localized: "同时查询所有已启用平台的官方接口（含登录与游客状态），最先返回且满足期望音质的平台用于播放。")
        case .custom: return String(localized: "只使用已启用的自定义音源，所有歌曲都从自定义音源获取。")
        }
    }

    var usesOfficial: Bool { self != .custom }
    var usesCustom: Bool { self != .official }
}

/// One stop on the expected-quality slider. Spatial audio is a separate
/// switch, since it is a different mix rather than a higher tier.
enum PlaybackQualityLevel: String, CaseIterable, Identifiable, Sendable {
    case standard, higher, exhigh, lossless, hires, master, highest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return String(localized: "标准")
        case .higher: return String(localized: "较高")
        case .exhigh: return String(localized: "极高")
        case .lossless: return String(localized: "无损")
        case .hires: return String(localized: "Hi-Res")
        case .master: return String(localized: "母带")
        case .highest: return String(localized: "最高")
        }
    }

    /// What the stop asks for, for the label under the slider.
    var detail: String {
        switch self {
        case .standard: return String(localized: "128 kbps")
        case .higher: return String(localized: "192 kbps")
        case .exhigh: return String(localized: "320 kbps")
        case .lossless: return String(localized: "16 bit / 44.1 kHz")
        case .hires: return String(localized: "24 bit 及以上")
        case .master: return String(localized: "母带音质，没有时取最好的一档")
        case .highest: return String(localized: "取能播放的最高一档")
        }
    }

    /// The fixed tier, or nil for "always the highest".
    var quality: AudioQuality? {
        switch self {
        case .standard: return .standard
        case .higher: return .higher
        case .exhigh: return .exhigh
        case .lossless: return .lossless
        case .hires: return .hires
        case .master: return .jymaster
        case .highest: return nil
        }
    }

    init(quality: AudioQuality, alwaysHighest: Bool) {
        if alwaysHighest { self = .highest; return }
        switch quality {
        case .standard: self = .standard
        case .higher: self = .higher
        case .exhigh: self = .exhigh
        case .lossless: self = .lossless
        case .hires, .jyeffect, .sky: self = .hires
        case .jymaster: self = .master
        }
    }
}

/// Controls the left-side feedback slot inside the native translucent iOS Lock Screen
/// media card (`MPRemoteCommandCenter`), without adding a separate black Live Activity bar.
enum LockScreenLeftActionStyle: String, CaseIterable, Identifiable, Sendable {
    case likeAndModeMenu
    case modeCycleOnly
    case likeOnly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .likeAndModeMenu: return "喜欢 + 切换播放模式菜单（···）"
        case .modeCycleOnly: return "一键切换随机 / 播放模式"
        case .likeOnly: return "仅喜欢收藏（★）"
        }
    }
}

/// Where live synced lyrics are injected into AVRCP Now Playing metadata on car Bluetooth / Lock Screen.
enum CarBluetoothLyricsMode: String, CaseIterable, Identifiable {
    case title
    case artist

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .title: return String(localized: "歌名栏（推荐，兼容多数车机）")
        case .artist: return String(localized: "歌手栏（保留原歌名）")
        }
    }
}

/// User-assigned or auto-inferred category for a connected Bluetooth audio device.
enum BluetoothDeviceKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case car
    case headphones

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .car: return String(localized: "车载蓝牙 / 车机")
        case .headphones: return String(localized: "耳机 / 音箱")
        }
    }

    var shortBadge: String {
        switch self {
        case .car: return "🚗 车载"
        case .headphones: return "🎧 耳机"
        }
    }

    var systemImage: String {
        switch self {
        case .car: return "car.fill"
        case .headphones: return "airpodspro"
        }
    }
}

/// Policy controlling whether connecting Bluetooth auto-opens Driving Mode.
enum BluetoothDrivingTriggerMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case carDevicesOnly
    case allBluetooth
    case manualOnly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .carDevicesOnly: return String(localized: "仅已标记的车载蓝牙自动弹出（推荐）")
        case .allBluetooth: return String(localized: "所有蓝牙设备连接时自动弹出")
        case .manualOnly: return String(localized: "关闭自动弹出（仅手动点 🚗 进入）")
        }
    }

    var shortTitle: String {
        switch self {
        case .carDevicesOnly: return String(localized: "仅车载蓝牙")
        case .allBluetooth: return String(localized: "全部蓝牙")
        case .manualOnly: return String(localized: "仅手动切换")
        }
    }
}

/// Pure, deterministic classifier for distinguishing car head units from headphones/speakers.
enum BluetoothDeviceClassifier {
    private static let headphoneKeywords: [String] = [
        "airpods", "beats", "earpods", "buds", "freebuds", "enco", "wh-1000", "wf-1000",
        "bose", "qc35", "qc45", "quietcomfort", "sony", "sennheiser", "headphone", "headset",
        "earphone", "earbud", "marshall", "jbl", "homepod", "speaker", "soundbar", "pod",
        "耳机", "音箱", "音响", "小爱", "天猫精灵"
    ]

    private static let carKeywords: [String] = [
        "car", "carplay", "mycar", "bmw", "benz", "mercedes", "audi", "tesla", "byd",
        "nio", "xpeng", "lixiang", "li auto", "zeekr", "xiaomi su7", "su7", "huawei",
        "hicar", "toyota", "honda", "nissan", "volkswagen", "vw ", "mazda", "ford",
        "porsche", "lexus", "volvo", "geely", "changan", "haval", "lynk", "sync",
        "handsfree", "hands-free", "mbux", "idrive", "uconnect", "mygig", "car_bt",
        "车载", "汽车", "车机", "比亚迪", "理想", "蔚来", "小鹏", "问界", "极氪", "奔驰", "宝马", "奥迪", "特斯拉"
    ]

    static func inferKind(name: String, isCarAudioPort: Bool) -> BluetoothDeviceKind {
        if isCarAudioPort { return .car }
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return .headphones }
        if headphoneKeywords.contains(where: { normalized.contains($0) }) {
            return .headphones
        }
        if carKeywords.contains(where: { normalized.contains($0) }) {
            return .car
        }
        return .headphones
    }

    static func effectiveKind(
        deviceName: String,
        isCarAudioPort: Bool,
        overrides: [String: BluetoothDeviceKind]
    ) -> BluetoothDeviceKind {
        let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, let explicit = overrides[trimmed] {
            return explicit
        }
        return inferKind(name: trimmed, isCarAudioPort: isCarAudioPort)
    }

    static func shouldAutoEnterDrivingMode(
        enhancedFeaturesEnabled: Bool,
        triggerMode: BluetoothDrivingTriggerMode,
        isBluetoothOrCarConnected: Bool,
        deviceKind: BluetoothDeviceKind,
        dismissedSessionKey: String?,
        currentSessionKey: String?
    ) -> Bool {
        guard enhancedFeaturesEnabled, isBluetoothOrCarConnected else { return false }
        if let currentSessionKey, !currentSessionKey.isEmpty, dismissedSessionKey == currentSessionKey {
            return false
        }
        switch triggerMode {
        case .manualOnly:
            return false
        case .allBluetooth:
            return true
        case .carDevicesOnly:
            return deviceKind == .car
        }
    }
}

/// Pure 3-tap-within-window easter egg tracker for toggling Pure Vanilla Mode ↔ Enhanced Studio Mode.
/// Three polished portrait bottom bar styles on iPhone (Settings › 通用、底栏与显示).
enum IOSBottomBarStyle: String, CaseIterable, Identifiable, Sendable {
    case native
    case appleMusicCollapsible
    case safariCompact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .native: return "系统原生底栏"
        case .appleMusicCollapsible: return "Apple Music 滚动收缩底栏"
        case .safariCompact: return "Safari 极简胶囊底栏"
        }
    }

    var summary: String {
        switch self {
        case .native:
            return "经典苹果原生底部导航与悬浮播放条（始终展开不收缩）"
        case .appleMusicCollapsible:
            return "向下滑动页面时底部导航自动收成单行液态玻璃形态（iOS 26 采用系统原生滚动收缩），上滑或轻触自动展开"
        case .safariCompact:
            return "左右圆形玻璃按钮（推荐 / 音乐库）+ 中央可滑动迷你播控胶囊（左右滑切歌、上滑进探索、下滑收缩）"
        }
    }
}

/// Color preset for the live synced lyric line displayed inside the bottom mini-player bar.
enum BottomBarLyricColorPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case accent
    case auto
    case black
    case white
    case red
    case green
    case blue
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accent: return "默认"
        case .auto: return "自适应"
        case .black: return "黑色"
        case .white: return "白色"
        case .red: return "红色"
        case .green: return "绿色"
        case .blue: return "蓝色"
        case .custom: return "自定义"
        }
    }

    static let selectableSwatches: [BottomBarLyricColorPreset] = [
        .accent, .black, .white, .red, .green, .blue, .auto
    ]

    static func parseHexRGB(_ raw: String) -> (red: Double, green: Double, blue: Double)? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") { trimmed.removeFirst() }
        guard trimmed.count == 6, let value = UInt64(trimmed, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    static func formatHexRGB(red: Double, green: Double, blue: Double) -> String {
        let r = max(0, min(255, Int((red * 255.0).rounded())))
        let g = max(0, min(255, Int((green * 255.0).rounded())))
        let b = max(0, min(255, Int((blue * 255.0).rounded())))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    func resolvedColor(customHex: String, fallbackPrimary: Color = .primary) -> Color {
        switch self {
        case .accent: return Theme.accent
        case .auto: return fallbackPrimary
        case .black: return .black
        case .white: return .white
        case .red: return Color(red: 0.94, green: 0.27, blue: 0.27)
        case .green: return Color(red: 0.16, green: 0.72, blue: 0.38)
        case .blue: return Color(red: 0.16, green: 0.49, blue: 0.96)
        case .custom:
            if let rgb = Self.parseHexRGB(customHex) {
                return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
            }
            return Theme.accent
        }
    }

    func swatchColor(customHex: String, colorScheme: ColorScheme) -> Color {
        switch self {
        case .auto:
            return colorScheme == .dark ? .white : .black
        default:
            return resolvedColor(customHex: customHex, fallbackPrimary: .primary)
        }
    }
}

/// Visual style of the chorus highlight overlay on the Now Playing progress scrubber (Issue #16).
enum ChorusHighlightStyle: String, CaseIterable, Identifiable, Sendable {
    case classicRed
    case subtleGray
    case startMarkerOnly
    case hidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classicRed: return "经典红（高亮区间 + 起跳点）"
        case .subtleGray: return "低调灰白（半透明区间 + 白点）"
        case .startMarkerOnly: return "仅起跳点（极简小白点）"
        case .hidden: return "隐藏高潮进度标记"
        }
    }
}

/// Cover art transition style when switching tracks (1:1 Heartbeat Ripple & Ripple 2.0).
enum CoverTransitionStyle: String, CaseIterable, Identifiable, Sendable {
    case normal
    case ripple
    case ripple2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: return "默认"
        case .ripple: return "水波纹"
        case .ripple2: return "水波纹 2.0（自定义参数）"
        }
    }
}

/// Pure hysteresis state machine deciding whether the 3-tap version easter egg
/// in Settings › 关于 unlocks or restores Enhanced Studio Mode.
struct VanillaModeEasterEggTracker {
    static let requiredTaps = 3
    static let windowSeconds: TimeInterval = 2.5

    private(set) var tapTimestamps: [Date] = []

    mutating func registerTap(at now: Date = Date()) -> Bool {
        tapTimestamps = tapTimestamps.filter { now.timeIntervalSince($0) <= Self.windowSeconds }
        tapTimestamps.append(now)
        if tapTimestamps.count >= Self.requiredTaps {
            tapTimestamps.removeAll()
            return true
        }
        return false
    }

    mutating func reset() {
        tapTimestamps.removeAll()
    }
}

@MainActor
final class SettingsManager: ObservableObject {
    static let shared = SettingsManager()

    /// Internal rather than private: `AudioCache` reads its own limit straight
    /// from `UserDefaults` before any settings object exists, and must spell
    /// the key the same way.
    enum Keys {
        static let quality = "settings.audioQuality"
        static let highestQuality = "settings.alwaysHighestAudioQuality"
        static let preferSpatialAudio = "settings.preferSpatialAudio"
        static let autoPreferSource = "settings.autoPreferSource"  // replaced by `sourceMode`
        static let sourceMode = "settings.playbackSourceMode"
        static let wifiQuality = "settings.wifiPlaybackQuality"
        static let cellularQuality = "settings.cellularPlaybackQuality"
        static let downloadQuality = "settings.downloadQuality"
        static let unifiedMP3Download = "settings.unifiedMP3Download"
        static let appearance = "settings.appearance"
        static let showTranslation = "settings.showLyricsTranslation"
        static let showRomaji = "settings.showLyricsRomaji"  // migrated to `annotation`
        static let annotation = "settings.lyricsAnnotation"
        static let verbatimLyrics = "settings.verbatimLyrics"
        static let volume = "settings.volume"
        static let fmMode = "settings.fmMode"
        /// Removed settings from older builds, deleted at launch.
        static let legacySourceKeys = ["settings.enableUnblock", "settings.enabledUnblockSources"]
        static let autoCheckUpdates = "settings.autoCheckUpdates"
        static let searchHistory = "settings.searchHistory"
        static let desktopLyrics = "settings.showDesktopLyrics"
        static let automix = "settings.automixEnabled"
        static let loudnessCompensation = "settings.loudnessCompensation"
        /// Removed with the old macOS AutoMix stack, deleted at launch.
        static let legacyAutoMixKeys = [
            "settings.automixTransitions", "settings.automixOrder",
            "settings.audioCacheLimit",
        ]
        static let motionCover = "settings.motionCover"
        #if os(iOS)
        static let keepNowPlayingAwake = "settings.keepNowPlayingAwake"
        static let mixWithOtherApps = "settings.mixWithOtherApps"
        static let mixWithOtherAppsMigratedV2 = "settings.mixWithOtherAppsMigratedV2"
        static let shakeToRotate = "settings.shakeToRotate"
        #endif
        static let desktopLyricsCentered = "settings.desktopLyricsCentered"
        static let wideCoverFlowEnabled = "settings.wideCoverFlowEnabled"
        static let mainWindowAmbientBackground = "settings.showMainWindowAmbientBackground"
        static let mainWindowAmbientBackgroundIntensity = "settings.mainWindowAmbientBackgroundIntensity"
        static let enableAudioCache = "settings.enableAudioCache"
        static let audioCacheSizeMB = "settings.audioCacheSizeMB"
        static let audioCacheAutomatic = "settings.audioCacheAutomatic"
        static let showInAppVolumeControl = "settings.showInAppVolumeControl"
        static let preferSystemVolumeHUD = "settings.preferSystemVolumeHUD"
        static let volumeSyncMigratedV164 = "settings.volumeSyncMigratedV164"
        static let enforceBluetoothCarControl = "settings.enforceBluetoothCarControl"
        static let autoSkipUnplayableInBackground = "settings.autoSkipUnplayableInBackground"
        static let backgroundTransitionKeepAlive = "settings.backgroundTransitionKeepAlive"
        static let autoDrivingModeOnBluetooth = "settings.autoDrivingModeOnBluetooth"
        static let drivingModeHideLyrics = "settings.drivingModeHideLyrics"
        static let drivingModeKeepAwake = "settings.drivingModeKeepAwake"
        static let carLyricOffset = "settings.carLyricOffset"
        static let lockScreenLyricOffset = "settings.lockScreenLyricOffset"
        static let bluetoothDeviceLyricsEnabled = "settings.bluetoothDeviceLyricsEnabled"
        static let carBluetoothLyricsEnabled = "settings.carBluetoothLyricsEnabled"
        static let carBluetoothLyricsMode = "settings.carBluetoothLyricsMode"
        static let lockScreenLyricsEnabled = "settings.lockScreenLyricsEnabled"
        static let lockScreenLyricsMode = "settings.lockScreenLyricsMode"
        static let lockScreenCoverLyricsEnabled = "settings.lockScreenCoverLyricsEnabled"
        static let lockScreenCoverLyricsMigratedV2 = "settings.lockScreenCoverLyricsMigratedV2"
        static let safariCompactBottomBar = "settings.safariCompactBottomBar"
        static let dynamicIslandPullDownEnabled = "settings.dynamicIslandPullDownEnabled"
        static let listeningStatsEnabled = "settings.listeningStatsEnabled"
        static let platformCloudSyncEnabled = "settings.platformCloudSyncEnabled"
        static let tapArtworkToToggleLyrics = "settings.tapArtworkToToggleLyrics"
        static let hiddenLibraryPlaylistIDs = "settings.hiddenLibraryPlaylistIDs"
        static let hiddenLibraryPodcastIDs = "settings.hiddenLibraryPodcastIDs"
        static let compactFeaturedCards = "settings.compactFeaturedCards"
        static let featuredCardOrder = "settings.featuredCardOrder"
        static let reportPosterAuthorName = "settings.reportPosterAuthorName"
        static let lyricShareCustomSignature = "settings.lyricShareCustomSignature"
        static let lyricShareShowBrandBadge = "settings.lyricShareShowBrandBadge"
        static let foliaKineticLyricsEnabled = "settings.foliaKineticLyricsEnabled"
        static let foliaStageMode = "settings.foliaStageMode"
        static let foliaBackgroundMode = "settings.foliaBackgroundMode"
        static let foliaImmersiveAutoHideSeconds = "settings.foliaImmersiveAutoHideSeconds"
        static let foliaExternalDisplayEnabled = "settings.foliaExternalDisplayEnabled"
        static let carAutoInterconnectEnabled = "settings.carAutoInterconnectEnabled"
        static let carPlayDynamicLyricsPromptEnabled = "settings.carPlayDynamicLyricsPromptEnabled"
        static let directLikeToTrackPlatform = "settings.directLikeToTrackPlatform"
        static let lowPowerMode = "settings.lowPowerMode"
        static let collapsedLibraryProviders = "settings.collapsedLibraryProviders"
        static let mergedCollectionEnabled = "settings.mergedCollectionEnabled"
        static let mergedCollectionIncludeAllLiked = "settings.mergedCollectionIncludeAllLiked"
        static let mergedCollectionDedupSameSong = "settings.mergedCollectionDedupSameSong"
        static let mergedCollectionSortMode = "settings.mergedCollectionSortMode"
        static let chorusPreviewModeEnabled = "settings.chorusPreviewModeEnabled"
        static let chorusPreviewDurationSeconds = "settings.chorusPreviewDurationSeconds"
        static let chorusPreviewScope = "settings.chorusPreviewScope"
        static let lyricsAutoFullscreenSeconds = "settings.lyricsAutoFullscreenSeconds"
        static let autoResumeOnHeadphonesReconnect = "settings.autoResumeOnHeadphonesReconnect"
        static let playerActionBarItems = "settings.playerActionBarItems"
        static let enhancedFeaturesEnabled = "settings.enhancedFeaturesEnabled"
        static let enhancedEasterEggUnlocked = "settings.enhancedEasterEggUnlocked"
        static let gaplessPlaybackEnabled = "settings.gaplessPlaybackEnabled"
        static let embedAudioMetadataOnDownload = "settings.embedAudioMetadataOnDownload"
        static let lockScreenFullScreenArtworkEnabled = "settings.lockScreenFullScreenArtworkEnabled"
        static let unifiedPlaybackControlsEnabled = "settings.unifiedPlaybackControlsEnabled"
        static let lockScreenLiveActivityControlsEnabled = "settings.lockScreenLiveActivityControlsEnabled.v2"
        static let lockScreenLeftActionStyle = "settings.lockScreenLeftActionStyle"
        static let detailMotionCoversEnabled = "settings.detailMotionCoversEnabled"
        static let safariBarScrollCollapseEnabled = "settings.safariBarScrollCollapseEnabled"
        static let bluetoothDrivingTriggerMode = "settings.bluetoothDrivingTriggerMode"
        static let bluetoothDeviceClassifications = "settings.bluetoothDeviceClassifications"
        static let knownBluetoothDevices = "settings.knownBluetoothDevices"
        static let carPlayNowPlayingLyricsEnabled = "settings.carPlayNowPlayingLyricsEnabled"
        static let localPlaylistsEnabled = "settings.localPlaylistsEnabled"
        static let aggregateRoamingEnabled = "settings.aggregateRoamingEnabled"
        static let aggregateRoamingProviders = "settings.aggregateRoamingProviders"
        static let aggregateRoamingModes = "settings.aggregateRoamingModes"
        static let aggregateRoamingSelections = "settings.aggregateRoamingSelections"
        static let aggregateRoamingWeights = "settings.aggregateRoamingWeights"
        static let aggregateRoamingTasteBoostEnabled = "settings.aggregateRoamingTasteBoostEnabled"
        static let preferOriginPlatformSource = "settings.preferOriginPlatformSource"
        static let duetLyricsRightAligned = "settings.duetLyricsRightAligned"
        static let titleMarqueeEnabled = "settings.titleMarqueeEnabled"
        static let compactIPhoneTrackSubtitle = "settings.compactIPhoneTrackSubtitle"
        static let wifiPrefetchCount = "settings.wifiPrefetchCount"
        static let cellularPrefetchCount = "settings.cellularPrefetchCount"
        static let homeSnapshotCacheEnabled = "settings.homeSnapshotCacheEnabled"
        static let iPadLastSidePanelRaw = "settings.iPadLastSidePanelRaw"
        static let separateSearchTabEnabled = "settings.separateSearchTabEnabled"
        static let iosBottomBarStyle = "settings.iosBottomBarStyle"
        static let motionCoverFallbackBreathingEnabled = "settings.motionCoverFallbackBreathingEnabled"
        static let localAudioLibraryEnabled = "settings.localAudioLibraryEnabled"
        static let remoteAnnouncementsEnabled = "settings.remoteAnnouncementsEnabled"
        static let lyricsTapMiniCoverReturnsToCover = "settings.lyricsTapMiniCoverReturnsToCover"
        static let iPhoneLastNowPlayingShowsLyrics = "settings.iPhoneLastNowPlayingShowsLyrics"
        static let showRecentCollectionsSection = "settings.showRecentCollectionsSection"
        static let showLibraryPlaylistsSection = "settings.showLibraryPlaylistsSection"
        static let showLibraryPodcastsSection = "settings.showLibraryPodcastsSection"
        static let showLibraryAlbumsSection = "settings.showLibraryAlbumsSection"
        static let appleMusicBarShowSearchTab = "settings.appleMusicBarShowSearchTab"
        static let safariBarShowSearchButton = "settings.safariBarShowSearchButton"
        static let socialDiscoveryEnabled = "settings.socialDiscoveryEnabled"
        static let appleMusicBarLiveLyricsEnabled = "settings.appleMusicBarLiveLyricsEnabled"
        static let bottomBarLiveLyricColorPreset = "settings.bottomBarLiveLyricColorPreset"
        static let bottomBarLiveLyricCustomHex = "settings.bottomBarLiveLyricCustomHex"
        static let lockPortraitLyricsControls = "settings.lockPortraitLyricsControls"
        static let chorusHighlightStyle = "settings.chorusHighlightStyle"
        static let hideHomePlaylistsAndRadios = "settings.hideHomePlaylistsAndRadios"
        static let syncLikeToAllSignedInPlatforms = "settings.syncLikeToAllSignedInPlatforms"
        static let settingsAccountSectionExpanded = "settings.settingsAccountSectionExpanded"
        static let aiStemsEnabled = "settings.aiStemsEnabled"
        static let aiStemsFloatingButtonEnabled = "settings.aiStemsFloatingButtonEnabled"
        static let coverTransitionStyle = "settings.coverTransitionStyle"
        static let coverRippleTransitionEnabled = "settings.coverRippleTransitionEnabled"
        static let ripple2Strength = "settings.ripple2Strength"
        static let ripple2Density = "settings.ripple2Density"
        static let ripple2Duration = "settings.ripple2Duration"
        static let ripple2Softness = "settings.ripple2Softness"
        static let lockScreenFaceFramingEnabled = "settings.lockScreenFaceFramingEnabled"
        static let appleMusicBarSymmetricCollapse = "settings.appleMusicBarSymmetricCollapse"
        static let preferHighestQualityOverSpeed = "settings.preferHighestQualityOverSpeed"
        static let mvFeatureEnabled = "settings.mvFeatureEnabled.v2"
        static let mvAsDynamicBackgroundEnabled = "settings.mvAsDynamicBackgroundEnabled"
        static let mvPreferredQuality = "settings.mvPreferredQuality"
        static let mvPresentationStyle = "settings.mvPresentationStyle"
        static let mvAudioSourceMode = "settings.mvAudioSourceMode"
        static let mvSyncWithLyricsAndProgress = "settings.mvSyncWithLyricsAndProgress"
        static let mvAutoFollowNextTrack = "settings.mvAutoFollowNextTrack.v2"
        static let autoPlayOnLaunchEnabled = "settings.autoPlayOnLaunchEnabled"
        static let mvActionBarMigratedV1 = "settings.mvActionBarMigratedV1"
        static let cinemaCustomURL = "settings.cinemaCustomURL"
        // New ported toggles & preferences (2026-12-31)
        static let crossPlatformCacheReuseEnabled = "settings.crossPlatformCacheReuseEnabled"
        static let cacheToLocalEnabled = "settings.cacheToLocalEnabled"
        static let customAudioSourceOrderEnabled = "settings.customAudioSourceOrderEnabled"
        static let audioSourceOrder = "settings.audioSourceOrder"
        static let disabledAudioSourcePlatforms = "settings.disabledAudioSourcePlatforms"
        static let customLyricsSourceOrderEnabled = "settings.customLyricsSourceOrderEnabled"
        static let lyricsSourceOrder = "settings.lyricsSourceOrder"
        static let disabledLyricsSources = "settings.disabledLyricsSources"
        static let motionCoverDataSaverEnabled = "settings.motionCoverDataSaverEnabled"
        static let alphabetIndexBarEnabled = "settings.alphabetIndexBarEnabled"
        static let artistWordmarkLogoEnabled = "settings.artistWordmarkLogoEnabled"
        static let artistBioAndLatestReleaseEnabled = "settings.artistBioAndLatestReleaseEnabled"
        static let controlCenterMediaSuggestionsEnabled = "settings.controlCenterMediaSuggestionsEnabled"
        static let desktopLyricsClickThrough = "settings.desktopLyricsClickThrough"
        static let macTrackpadScrollAdjustEnabled = "settings.macTrackpadScrollAdjustEnabled"
        static let macIndependentFullScreenPlayerEnabled = "settings.macIndependentFullScreenPlayerEnabled"
        static let customDownloadDirectoryEnabled = "settings.customDownloadDirectoryEnabled"
        static let customDownloadDirectory = "settings.customDownloadDirectory"
    }

    /// The tier the current network asks for. Set by the network's slider;
    /// a direct change (picking a tier while playing) becomes that slider's value.
    @Published var audioQuality: AudioQuality {
        didSet {
            RunLog.setting("播放音质", oldValue, audioQuality)
            UserDefaults.standard.set(audioQuality.rawValue, forKey: Keys.quality)
            storeActiveLevel()
        }
    }

    @Published var alwaysHighestAudioQuality: Bool {
        didSet {
            RunLog.setting("始终最高音质", oldValue, alwaysHighestAudioQuality)
            UserDefaults.standard.set(alwaysHighestAudioQuality, forKey: Keys.highestQuality)
            storeActiveLevel()
        }
    }

    /// Expected quality on Wi-Fi and wired networks.
    @Published var wifiPlaybackQuality: PlaybackQualityLevel {
        didSet {
            RunLog.setting("Wi-Fi 播放音质", oldValue, wifiPlaybackQuality)
            UserDefaults.standard.set(wifiPlaybackQuality.rawValue, forKey: Keys.wifiQuality)
            if !usesCellularQuality, !isApplyingLevel { applyActiveLevel() }
        }
    }

    /// Expected quality on cellular, a personal hotspot or Low Data Mode.
    @Published var cellularPlaybackQuality: PlaybackQualityLevel {
        didSet {
            RunLog.setting("蜂窝网络播放音质", oldValue, cellularPlaybackQuality)
            UserDefaults.standard.set(cellularPlaybackQuality.rawValue, forKey: Keys.cellularQuality)
            if usesCellularQuality, !isApplyingLevel { applyActiveLevel() }
        }
    }

    @Published var splitPlaybackQuality = PlaybackEnhancements.splitsNetworks() {
        didSet {
            UserDefaults.standard.set(splitPlaybackQuality, forKey: PlaybackEnhancements.networkQuality)
            if knowsNetwork { updateNetwork(metered: lastMeteredNetwork) }
        }
    }
    private var lastMeteredNetwork = false

    /// Whether the metered slider is in effect, not a permission to download.
    @Published private(set) var usesCellularQuality = false

    /// Asks for the spatial mix (Dolby Atmos and the like) first, whatever
    /// the slider says, and plays the slider's tier when a song has none.
    @Published var preferSpatialAudio: Bool {
        didSet { RunLog.setting("优先空间音频", oldValue, preferSpatialAudio); UserDefaults.standard.set(preferSpatialAudio, forKey: Keys.preferSpatialAudio) }
    }

    @Published var playbackSourceMode: PlaybackSourceMode {
        didSet { RunLog.setting("音源模式", oldValue, playbackSourceMode); UserDefaults.standard.set(playbackSourceMode.rawValue, forKey: Keys.sourceMode) }
    }

    private var isApplyingLevel = false

    var activePlaybackQuality: PlaybackQualityLevel {
        usesCellularQuality ? cellularPlaybackQuality : wifiPlaybackQuality
    }

    /// Set once the first network report has arrived; until then the Wi-Fi
    /// slider is assumed.
    private var knowsNetwork = false

    /// Follows the network the device is on: the matching slider becomes the
    /// playback preference. The first report always applies, since the tier
    /// restored from the last session may belong to the other network.
    func updateNetwork(metered: Bool) {
        lastMeteredNetwork = metered
        let useCellular = splitPlaybackQuality && metered
        guard !knowsNetwork || useCellular != usesCellularQuality else { return }
        let previous = activePlaybackQuality
        knowsNetwork = true
        usesCellularQuality = useCellular
        applyActiveLevel()
        let level = activePlaybackQuality
        RunLog.info(.settings, "当前网络：\(metered ? "蜂窝/计费网络" : "Wi-Fi/常规网络")，期望音质 \(level.title)")
        if level != previous { networkQualityChanged.send(level) }
    }

    /// The expected tier changed because the device moved to another kind of
    /// network; the player moves the song that is playing to it.
    let networkQualityChanged = PassthroughSubject<PlaybackQualityLevel, Never>()

    private func applyActiveLevel() {
        let level = activePlaybackQuality
        isApplyingLevel = true
        defer { isApplyingLevel = false }
        if let quality = level.quality {
            if alwaysHighestAudioQuality { alwaysHighestAudioQuality = false }
            if audioQuality != quality { audioQuality = quality }
        } else if !alwaysHighestAudioQuality {
            alwaysHighestAudioQuality = true
        }
    }

    private func storeActiveLevel() {
        guard !isApplyingLevel else { return }
        let level = PlaybackQualityLevel(quality: audioQuality, alwaysHighest: alwaysHighestAudioQuality)
        isApplyingLevel = true
        defer { isApplyingLevel = false }
        if usesCellularQuality {
            if cellularPlaybackQuality != level { cellularPlaybackQuality = level }
        } else if wifiPlaybackQuality != level {
            wifiPlaybackQuality = level
        }
    }

    var preferredPlaybackQuality: AudioQuality {
        alwaysHighestAudioQuality ? .jymaster : audioQuality
    }

    /// Kept per device: what fits one device's storage may not fit another's.
    @Published var downloadQuality: DownloadQuality {
        didSet { RunLog.setting("下载音质", oldValue, downloadQuality); UserDefaults.standard.set(downloadQuality.rawValue, forKey: Keys.downloadQuality) }
    }

    /// Unifies user downloads to MP3 (320k / 128k) for smaller files and universal compatibility.
    @Published var unifiedMP3Download: Bool {
        didSet { RunLog.setting("统一 MP3 下载", oldValue, unifiedMP3Download); UserDefaults.standard.set(unifiedMP3Download, forKey: Keys.unifiedMP3Download) }
    }

    /// The level new downloads request. When `unifiedMP3Download` is enabled, requests MP3 tiers.
    var preferredDownloadQuality: AudioQuality {
        if unifiedMP3Download {
            return downloadQuality == .standard ? .standard : .exhigh
        }
        if let fixed = downloadQuality.fixedQuality { return fixed }
        return alwaysHighestAudioQuality ? .hires : audioQuality
    }

    static let audioCacheSizeRangeMB = 100...10_000
    static let audioCacheSizeStepMB = 100

    /// Use locally stored audio files before resolving a remote source and
    /// retain completed remote playback for future requests.
    @Published var enableAudioCache: Bool {
        didSet { RunLog.setting("歌曲缓存", oldValue, enableAudioCache); UserDefaults.standard.set(enableAudioCache, forKey: Keys.enableAudioCache) }
    }

    /// Size the song cache from the device's free space instead of
    /// `audioCacheSizeMB`; see `AutomaticCacheLimit`.
    @Published var audioCacheAutomatic: Bool {
        didSet { RunLog.setting("自动缓存上限", oldValue, audioCacheAutomatic); UserDefaults.standard.set(audioCacheAutomatic, forKey: Keys.audioCacheAutomatic) }
    }

    static func normalizedAudioCacheSizeMB(_ value: Int) -> Int {
        let boundedValue = min(
            max(value, audioCacheSizeRangeMB.lowerBound),
            audioCacheSizeRangeMB.upperBound
        )
        let distanceFromLowerBound = boundedValue - audioCacheSizeRangeMB.lowerBound
        return audioCacheSizeRangeMB.lowerBound
            + Int((Double(distanceFromLowerBound) / Double(audioCacheSizeStepMB)).rounded())
                * audioCacheSizeStepMB
    }

    @Published var audioCacheSizeMB: Int {
        didSet {
            let normalizedValue = Self.normalizedAudioCacheSizeMB(audioCacheSizeMB)
            guard normalizedValue == audioCacheSizeMB else {
                audioCacheSizeMB = normalizedValue
                return
            }
            UserDefaults.standard.set(audioCacheSizeMB, forKey: Keys.audioCacheSizeMB)
        }
    }

    /// Light, dark, or following the system. Per device: never taken from sync.
    @Published var appearance: AppAppearance {
        didSet { RunLog.setting("主题", oldValue, appearance); UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }


    @Published var showLyricsTranslation: Bool {
        didSet { RunLog.setting("歌词翻译", oldValue, showLyricsTranslation); UserDefaults.standard.set(showLyricsTranslation, forKey: Keys.showTranslation) }
    }

    /// Check for updates on launch. When off, no update sheet appears
    /// automatically; the user can still check manually (#42).
    @Published var autoCheckUpdates: Bool {
        didSet {
            RunLog.setting("自动检查更新", oldValue, autoCheckUpdates)
            UserDefaults.standard.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates)
            #if os(macOS)
            UpdaterManager.shared.setAutomaticChecks(autoCheckUpdates)
            #endif
        }
    }

    /// Reading shown for Japanese lyrics: a romaji line above, furigana over
    /// the kanji, or nothing.
    @Published var lyricsAnnotation: LyricsAnnotation {
        didSet { RunLog.setting("日语歌词注音", oldValue, lyricsAnnotation); UserDefaults.standard.set(lyricsAnnotation.rawValue, forKey: Keys.annotation) }
    }

    /// Karaoke-style word-by-word highlighting when the song has verbatim
    /// (yrc) lyrics; falls back to line highlighting when it doesn't.
    @Published var verbatimLyrics: Bool {
        didSet { UserDefaults.standard.set(verbatimLyrics, forKey: Keys.verbatimLyrics) }
    }

    /// Floating desktop lyrics window (LyricsX-style).
    @Published var showDesktopLyrics: Bool {
        didSet { RunLog.setting("桌面歌词", oldValue, showDesktopLyrics); UserDefaults.standard.set(showDesktopLyrics, forKey: Keys.desktopLyrics) }
    }

    /// The AutoMix master switch (MeloX AutoMix, both platforms). Opt-in:
    /// AutoMix analyzes the upcoming track's audio, which costs CPU and,
    /// for streamed tracks, an extra download. Mutually exclusive with Gapless.
    @Published var automixEnabled: Bool {
        didSet {
            RunLog.setting("AutoMix", oldValue, automixEnabled)
            UserDefaults.standard.set(automixEnabled, forKey: Keys.automix)
            if automixEnabled && gaplessPlaybackEnabled {
                gaplessPlaybackEnabled = false
            }
            AudioStudioManager.shared.broadcast()
        }
    }

    /// Single-engine 0ms true gapless playback without crossfade/BPM stretching.
    /// Mutually exclusive with AutoMix.
    @Published var gaplessPlaybackEnabled: Bool {
        didSet {
            RunLog.setting("无间隙播放", oldValue, gaplessPlaybackEnabled)
            UserDefaults.standard.set(gaplessPlaybackEnabled, forKey: Keys.gaplessPlaybackEnabled)
            if gaplessPlaybackEnabled && automixEnabled {
                automixEnabled = false
            }
        }
    }

    // MARK: - 纯净原版模式与三连击彩蛋

    /// Master switch for ALL Studio enhanced features.
    /// When `false` ("纯净原版模式"), all custom UI, extra Settings sections, DSP effects,
    /// Folia stage, Driving Mode, Chorus locator, and background HUD helpers stay dormant & hidden
    /// for a stock-vanilla ultra-clean, ultra-battery-saving experience.
    /// Tapping the version number 3 times in About reveals/restores Enhanced Mode.
    @Published var enhancedFeaturesEnabled: Bool {
        didSet {
            RunLog.setting("增强版功能模式", oldValue, enhancedFeaturesEnabled)
            UserDefaults.standard.set(enhancedFeaturesEnabled, forKey: Keys.enhancedFeaturesEnabled)
            AudioSpectrum.shared.setPowerSaverBypass(lowPowerMode || !enhancedFeaturesEnabled)
            AudioStudioManager.shared.broadcast()
            #if os(iOS)
            if #available(iOS 26.0, *) {
                NowPlayingManager.shared.applyLockScreenArtworkPreference()
            }
            #endif
            NowPlayingManager.shared.reassertRemoteCommands()
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
            NotificationCenter.default.post(name: .codaEnhancedFeaturesChanged, object: enhancedFeaturesEnabled)
        }
    }

    /// Tracks whether the hidden developer/enhanced toggle in About has been revealed via 3-tap version easter egg.
    @Published var enhancedEasterEggUnlocked: Bool {
        didSet {
            UserDefaults.standard.set(enhancedEasterEggUnlocked, forKey: Keys.enhancedEasterEggUnlocked)
        }
    }

    /// Convenience alias for gating enhanced UI surfaces.
    var isEnhancedActive: Bool { enhancedFeaturesEnabled }

    /// Switches into Pure Vanilla Mode ("纯净原版模式"), hiding all enhanced UI & turning off
    /// heavy background features for maximum cleanliness and battery life.
    func enterPureVanillaMode() {
        enhancedEasterEggUnlocked = false
        enhancedFeaturesEnabled = false
    }

    /// Restores Enhanced Mode after unlocking via the 3-tap version easter egg.
    func enableEnhancedFeaturesFromEasterEgg() {
        enhancedEasterEggUnlocked = true
        enhancedFeaturesEnabled = true
    }

    // MARK: - 下载标签 / 锁屏全屏封面 / 详情动效 / 蓝牙设备分级 / CarPlay 歌词 / 本地歌单 / 聚合漫游

    /// Automatically writes song title, artist, album, track/disc numbers, and HD cover art
    /// into downloaded MP3 / FLAC / M4A files.
    @Published var embedAudioMetadataOnDownload: Bool {
        didSet {
            RunLog.setting("下载自动写入标签与封面", oldValue, embedAudioMetadataOnDownload)
            UserDefaults.standard.set(embedAudioMetadataOnDownload, forKey: Keys.embedAudioMetadataOnDownload)
        }
    }

    /// Enables iOS 26+ full-screen animated lock screen cover (3:4 / 1:1) and high-res full-screen static cover.
    @Published var lockScreenFullScreenArtworkEnabled: Bool {
        didSet {
            RunLog.setting("锁屏全屏封面与动态封面", oldValue, lockScreenFullScreenArtworkEnabled)
            UserDefaults.standard.set(lockScreenFullScreenArtworkEnabled, forKey: Keys.lockScreenFullScreenArtworkEnabled)
            #if os(iOS)
            if #available(iOS 26.0, *) {
                if lockScreenFullScreenArtworkEnabled && lockScreenCoverLyricsEnabled {
                    lockScreenCoverLyricsEnabled = false
                }
                NowPlayingManager.shared.applyLockScreenArtworkPreference()
            }
            #endif
            NowPlayingManager.shared.reassertRemoteCommands()
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    /// Plays Apple Music motion covers at the top of Album and Artist detail pages when `motionCoverEnabled` is on.
    @Published var detailMotionCoversEnabled: Bool {
        didSet {
            RunLog.setting("专辑/歌手页动态封面", oldValue, detailMotionCoversEnabled)
            UserDefaults.standard.set(detailMotionCoversEnabled, forKey: Keys.detailMotionCoversEnabled)
        }
    }

    /// Shrinks the Safari compact bottom bar when scrolling down and expands it when scrolling up.
    @Published var safariBarScrollCollapseEnabled: Bool {
        didSet {
            RunLog.setting("Safari 底栏滚动自动收缩", oldValue, safariBarScrollCollapseEnabled)
            UserDefaults.standard.set(safariBarScrollCollapseEnabled, forKey: Keys.safariBarScrollCollapseEnabled)
        }
    }

    /// Automatically launches LAN Folia stage + trusted car remote control whenever
    /// iPhone connects to a car Bluetooth headunit or active Personal Hotspot with a paired car,
    /// eliminating manual second-step casting on every trip.
    @Published var carAutoInterconnectEnabled: Bool {
        didSet {
            RunLog.setting("车载蓝牙/热点自动开启车机互联", oldValue, carAutoInterconnectEnabled)
            UserDefaults.standard.set(carAutoInterconnectEnabled, forKey: Keys.carAutoInterconnectEnabled)
            FoliaCastServer.shared.evaluateCarAutoInterconnect(trigger: carAutoInterconnectEnabled ? "setting_on" : "setting_off")
        }
    }
    @Published var bluetoothDrivingTriggerMode: BluetoothDrivingTriggerMode {
        didSet {
            RunLog.setting("蓝牙车载触发策略", oldValue, bluetoothDrivingTriggerMode)
            UserDefaults.standard.set(bluetoothDrivingTriggerMode.rawValue, forKey: Keys.bluetoothDrivingTriggerMode)
            let legacyAuto = bluetoothDrivingTriggerMode != .manualOnly
            if autoDrivingModeOnBluetooth != legacyAuto {
                autoDrivingModeOnBluetooth = legacyAuto
            }
        }
    }

    /// User-tagged classification (`car` vs `headphones`) keyed by Bluetooth output device name.
    @Published var bluetoothDeviceClassifications: [String: BluetoothDeviceKind] {
        didSet {
            if let data = try? JSONEncoder().encode(bluetoothDeviceClassifications) {
                UserDefaults.standard.set(data, forKey: Keys.bluetoothDeviceClassifications)
            }
        }
    }

    /// Recently seen Bluetooth output device names so users can classify each device in Settings.
    @Published var knownBluetoothDevices: [String] {
        didSet {
            UserDefaults.standard.set(knownBluetoothDevices, forKey: Keys.knownBluetoothDevices)
        }
    }

    func recordBluetoothDevice(_ rawName: String, isCarAudioPort: Bool) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !knownBluetoothDevices.contains(name) {
            var updated = knownBluetoothDevices
            updated.insert(name, at: 0)
            if updated.count > 20 { updated = Array(updated.prefix(20)) }
            knownBluetoothDevices = updated
        }
        if bluetoothDeviceClassifications[name] == nil {
            bluetoothDeviceClassifications[name] = BluetoothDeviceClassifier.inferKind(name: name, isCarAudioPort: isCarAudioPort)
        }
    }

    func classification(forBluetoothDevice rawName: String, isCarAudioPort: Bool) -> BluetoothDeviceKind {
        BluetoothDeviceClassifier.effectiveKind(
            deviceName: rawName,
            isCarAudioPort: isCarAudioPort,
            overrides: bluetoothDeviceClassifications
        )
    }

    func setBluetoothDeviceKind(_ kind: BluetoothDeviceKind, for rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var updated = bluetoothDeviceClassifications
        updated[name] = kind
        bluetoothDeviceClassifications = updated
        if !knownBluetoothDevices.contains(name) {
            knownBluetoothDevices.insert(name, at: 0)
        }
        RunLog.info(.settings, "已将蓝牙设备「\(name)」设为 \(kind.displayName)")
    }

    func removeKnownBluetoothDevice(_ rawName: String) {
        knownBluetoothDevices.removeAll { $0 == rawName }
        bluetoothDeviceClassifications.removeValue(forKey: rawName)
    }

    /// Shows live synced lyrics inside Apple CarPlay Now Playing and adds a "词" lyrics button on CarPlay.
    @Published var carPlayNowPlayingLyricsEnabled: Bool {
        didSet {
            RunLog.setting("CarPlay 播放页实时歌词", oldValue, carPlayNowPlayingLyricsEnabled)
            UserDefaults.standard.set(carPlayNowPlayingLyricsEnabled, forKey: Keys.carPlayNowPlayingLyricsEnabled)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
            NotificationCenter.default.post(name: .codaCarPlaySettingsChanged, object: nil)
        }
    }

    /// Enables device-local offline playlists independent of any cloud music account.
    @Published var localPlaylistsEnabled: Bool {
        didSet {
            RunLog.setting("本地歌单功能", oldValue, localPlaylistsEnabled)
            UserDefaults.standard.set(localPlaylistsEnabled, forKey: Keys.localPlaylistsEnabled)
        }
    }

    /// Enables Cross-Platform Aggregate Roaming Radio ("聚合漫游").
    @Published var aggregateRoamingEnabled: Bool {
        didSet {
            RunLog.setting("跨平台聚合漫游", oldValue, aggregateRoamingEnabled)
            UserDefaults.standard.set(aggregateRoamingEnabled, forKey: Keys.aggregateRoamingEnabled)
        }
    }

    /// Empty array = use all signed-in platforms; non-empty = explicit subset of `MusicProvider.rawValue`.
    @Published var aggregateRoamingProviders: [String] {
        didSet {
            UserDefaults.standard.set(aggregateRoamingProviders, forKey: Keys.aggregateRoamingProviders)
        }
    }

    /// Per-provider roaming mode raw identifier (legacy single-mode map kept for migration).
    @Published var aggregateRoamingModes: [String: String] {
        didSet {
            UserDefaults.standard.set(aggregateRoamingModes, forKey: Keys.aggregateRoamingModes)
        }
    }

    /// Multi-lane selection per platform (`provider.rawValue -> [modeID]`), ported from myMusic.
    @Published var aggregateRoamingSelections: [String: [String]] {
        didSet {
            if let data = try? JSONEncoder().encode(aggregateRoamingSelections) {
                UserDefaults.standard.set(data, forKey: Keys.aggregateRoamingSelections)
            }
        }
    }

    /// Per-lane recommendation frequency (`1 = 普通`, `2 = 较多`, `3 = 更多`), keyed by `AggregateRoamingLane.key`.
    @Published var aggregateRoamingWeights: [String: Int] {
        didSet {
            if let data = try? JSONEncoder().encode(aggregateRoamingWeights) {
                UserDefaults.standard.set(data, forKey: Keys.aggregateRoamingWeights)
            }
        }
    }

    /// Uses local cross-platform taste profile (liked songs + completion + skip feedback) to re-rank roaming feeds.
    @Published var aggregateRoamingTasteBoostEnabled: Bool {
        didSet {
            RunLog.setting("聚合漫游口味画像精准加权", oldValue, aggregateRoamingTasteBoostEnabled)
            UserDefaults.standard.set(aggregateRoamingTasteBoostEnabled, forKey: Keys.aggregateRoamingTasteBoostEnabled)
        }
    }

    /// Prefers the track's originating platform official API before racing other platforms/custom sources.
    @Published var preferOriginPlatformSource: Bool {
        didSet {
            RunLog.setting("优先使用歌曲所属原平台音源", oldValue, preferOriginPlatformSource)
            UserDefaults.standard.set(preferOriginPlatformSource, forKey: Keys.preferOriginPlatformSource)
        }
    }

    /// Right-aligns secondary/duet vocal lines in Apple Music style verbatim lyrics.
    @Published var duetLyricsRightAligned: Bool {
        didSet {
            UserDefaults.standard.set(duetLyricsRightAligned, forKey: Keys.duetLyricsRightAligned)
        }
    }

    /// Smoothly scrolls overflowing track titles and artist names instead of static ellipsis truncation.
    @Published var titleMarqueeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(titleMarqueeEnabled, forKey: Keys.titleMarqueeEnabled)
        }
    }

    /// Shows cleaner artist-only subtitles in iPhone song lists (hiding redundant album name on narrow screens).
    @Published var compactIPhoneTrackSubtitle: Bool {
        didSet {
            UserDefaults.standard.set(compactIPhoneTrackSubtitle, forKey: Keys.compactIPhoneTrackSubtitle)
        }
    }

    /// Prefetch queue count on Wi-Fi / wired networks (0...5).
    @Published var wifiPrefetchCount: Int {
        didSet {
            let clamped = min(max(wifiPrefetchCount, 0), 5)
            if clamped != wifiPrefetchCount { wifiPrefetchCount = clamped; return }
            RunLog.setting("Wi-Fi 自动预缓存首数", oldValue, wifiPrefetchCount)
            UserDefaults.standard.set(wifiPrefetchCount, forKey: Keys.wifiPrefetchCount)
        }
    }

    /// Prefetch queue count on cellular / metered networks (0...3).
    @Published var cellularPrefetchCount: Int {
        didSet {
            let clamped = min(max(cellularPrefetchCount, 0), 3)
            if clamped != cellularPrefetchCount { cellularPrefetchCount = clamped; return }
            RunLog.setting("蜂窝网络自动预缓存首数", oldValue, cellularPrefetchCount)
            UserDefaults.standard.set(cellularPrefetchCount, forKey: Keys.cellularPrefetchCount)
        }
    }

    func preferredPrefetchCount(expensiveNetwork: Bool) -> Int {
        if lowPowerMode { return 0 }
        return expensiveNetwork ? cellularPrefetchCount : wifiPrefetchCount
    }

    /// Caches Home first-screen snapshot on disk so cold relaunch opens instantaneously without blank wait.
    @Published var homeSnapshotCacheEnabled: Bool {
        didSet {
            UserDefaults.standard.set(homeSnapshotCacheEnabled, forKey: Keys.homeSnapshotCacheEnabled)
        }
    }

    /// Remembers the last opened iPad side panel (lyrics / queue / comments).
    @Published var iPadLastSidePanelRaw: String {
        didSet {
            UserDefaults.standard.set(iPadLastSidePanelRaw, forKey: Keys.iPadLastSidePanelRaw)
        }
    }

    /// Optional separate Search tab on bottom navigation (in addition to Home / Explore / Library).
    @Published var separateSearchTabEnabled: Bool {
        didSet {
            RunLog.setting("底栏独立搜索标签", oldValue, separateSearchTabEnabled)
            UserDefaults.standard.set(separateSearchTabEnabled, forKey: Keys.separateSearchTabEnabled)
        }
    }

    /// Even out mastering loudness differences between songs.
    @Published var loudnessCompensationEnabled: Bool {
        didSet {
            UserDefaults.standard.set(loudnessCompensationEnabled, forKey: Keys.loudnessCompensation)
            AudioStudioManager.shared.broadcast()
        }
    }

    /// Match albums with Apple Music's motion artwork on iOS and macOS (off by default to save power).
    @Published var motionCoverEnabled: Bool {
        didSet {
            RunLog.setting("动态封面", oldValue, motionCoverEnabled)
            UserDefaults.standard.set(motionCoverEnabled, forKey: Keys.motionCover)
            if motionCoverEnabled && !oldValue {
                MotionCoverStore.shared.clearNegativeCache()
            }
            #if os(iOS)
            if #available(iOS 26.0, *) {
                NowPlayingManager.shared.applyLockScreenArtworkPreference()
            }
            #endif
            NowPlayingManager.shared.reassertRemoteCommands()
        }
    }

    #if os(iOS)
    /// Keep the screen from auto-locking while the now-playing page is shown.
    @Published var keepNowPlayingAwake: Bool {
        didSet { RunLog.setting("播放页常亮", oldValue, keepNowPlayingAwake); UserDefaults.standard.set(keepNowPlayingAwake, forKey: Keys.keepNowPlayingAwake) }
    }

    /// Play alongside other apps' audio. The system does not treat a mixable
    /// app as the Now Playing app, so smart coexistence restores Now Playing once other apps stop.
    @Published var mixWithOtherApps: Bool {
        didSet { RunLog.setting("与其他应用智能切换播放", oldValue, mixWithOtherApps); UserDefaults.standard.set(mixWithOtherApps, forKey: Keys.mixWithOtherApps) }
    }

    /// Shake the device to flip between portrait and landscape, even with
    /// the system orientation lock on.
    @Published var shakeToRotate: Bool {
        didSet { RunLog.setting("摇一摇切换横竖屏", oldValue, shakeToRotate); UserDefaults.standard.set(shakeToRotate, forKey: Keys.shakeToRotate) }
    }
    #endif

    @Published var showInAppVolumeControl: Bool {
        didSet { UserDefaults.standard.set(showInAppVolumeControl, forKey: Keys.showInAppVolumeControl) }
    }

    @Published var preferSystemVolumeHUD: Bool {
        didSet { UserDefaults.standard.set(preferSystemVolumeHUD, forKey: Keys.preferSystemVolumeHUD) }
    }

    @Published var platformCloudSyncEnabled: Bool {
        didSet {
            RunLog.setting("平台云端双向同步", oldValue, platformCloudSyncEnabled)
            UserDefaults.standard.set(platformCloudSyncEnabled, forKey: Keys.platformCloudSyncEnabled)
        }
    }

    @Published var tapArtworkToToggleLyrics: Bool {
        didSet {
            RunLog.setting("点击大封面切换歌词页", oldValue, tapArtworkToToggleLyrics)
            UserDefaults.standard.set(tapArtworkToToggleLyrics, forKey: Keys.tapArtworkToToggleLyrics)
        }
    }

    @Published var hiddenLibraryPlaylistIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(hiddenLibraryPlaylistIDs).sorted(), forKey: Keys.hiddenLibraryPlaylistIDs)
        }
    }

    @Published var hiddenLibraryPodcastIDs: Set<Int> {
        didSet {
            UserDefaults.standard.set(Array(hiddenLibraryPodcastIDs).sorted(), forKey: Keys.hiddenLibraryPodcastIDs)
        }
    }

    func isLibraryPlaylistHidden(provider: MusicProvider, id: Int) -> Bool {
        hiddenLibraryPlaylistIDs.contains("\(provider.rawValue):\(id)")
    }

    func setLibraryPlaylistHidden(_ hidden: Bool, provider: MusicProvider, id: Int) {
        let key = "\(provider.rawValue):\(id)"
        if hidden {
            hiddenLibraryPlaylistIDs.insert(key)
        } else {
            hiddenLibraryPlaylistIDs.remove(key)
        }
    }

    func isLibraryPodcastHidden(id: Int) -> Bool {
        hiddenLibraryPodcastIDs.contains(id)
    }

    func setLibraryPodcastHidden(_ hidden: Bool, id: Int) {
        if hidden {
            hiddenLibraryPodcastIDs.insert(id)
        } else {
            hiddenLibraryPodcastIDs.remove(id)
        }
    }

    func restoreAllHiddenLibraryItems() {
        hiddenLibraryPlaylistIDs.removeAll()
        hiddenLibraryPodcastIDs.removeAll()
    }

    @Published var enforceBluetoothCarControl: Bool {
        didSet { UserDefaults.standard.set(enforceBluetoothCarControl, forKey: Keys.enforceBluetoothCarControl) }
    }

    @Published var autoSkipUnplayableInBackground: Bool {
        didSet { UserDefaults.standard.set(autoSkipUnplayableInBackground, forKey: Keys.autoSkipUnplayableInBackground) }
    }

    @Published var backgroundTransitionKeepAlive: Bool {
        didSet { UserDefaults.standard.set(backgroundTransitionKeepAlive, forKey: Keys.backgroundTransitionKeepAlive) }
    }

    @Published var autoDrivingModeOnBluetooth: Bool {
        didSet { UserDefaults.standard.set(autoDrivingModeOnBluetooth, forKey: Keys.autoDrivingModeOnBluetooth) }
    }

    @Published var drivingModeHideLyrics: Bool {
        didSet { UserDefaults.standard.set(drivingModeHideLyrics, forKey: Keys.drivingModeHideLyrics) }
    }

    @Published var drivingModeKeepAwake: Bool {
        didSet { UserDefaults.standard.set(drivingModeKeepAwake, forKey: Keys.drivingModeKeepAwake) }
    }

    @Published var carLyricOffset: Double? {
        didSet {
            UserDefaults.standard.set(carLyricOffset, forKey: Keys.carLyricOffset)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    @Published var lockScreenLyricOffset: Double? {
        didSet {
            UserDefaults.standard.set(lockScreenLyricOffset, forKey: Keys.lockScreenLyricOffset)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    /// Independent switch controlling whether synced lyrics are pushed over Bluetooth AVRCP
    /// to car head units / Bluetooth audio devices. When `false`, Bluetooth routes NEVER fall back
    /// to Lock Screen text lyrics and immediately clear any residual lyric display on the car screen.
    @Published var bluetoothDeviceLyricsEnabled: Bool {
        didSet {
            RunLog.setting("蓝牙设备显示歌词", oldValue, bluetoothDeviceLyricsEnabled)
            UserDefaults.standard.set(bluetoothDeviceLyricsEnabled, forKey: Keys.bluetoothDeviceLyricsEnabled)
            UserDefaults.standard.set(bluetoothDeviceLyricsEnabled, forKey: Keys.carBluetoothLyricsEnabled)
            if carBluetoothLyricsEnabled != bluetoothDeviceLyricsEnabled {
                carBluetoothLyricsEnabled = bluetoothDeviceLyricsEnabled
            }
            NowPlayingManager.shared.handleBluetoothLyricsToggleChanged(enabled: bluetoothDeviceLyricsEnabled)
        }
    }

    /// Legacy alias kept synchronized with `bluetoothDeviceLyricsEnabled` for backward compatibility.
    @Published var carBluetoothLyricsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(carBluetoothLyricsEnabled, forKey: Keys.carBluetoothLyricsEnabled)
            UserDefaults.standard.set(carBluetoothLyricsEnabled, forKey: Keys.bluetoothDeviceLyricsEnabled)
            if bluetoothDeviceLyricsEnabled != carBluetoothLyricsEnabled {
                bluetoothDeviceLyricsEnabled = carBluetoothLyricsEnabled
            }
        }
    }

    @Published var carBluetoothLyricsMode: CarBluetoothLyricsMode {
        didSet {
            UserDefaults.standard.set(carBluetoothLyricsMode.rawValue, forKey: Keys.carBluetoothLyricsMode)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    @Published var lockScreenLyricsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lockScreenLyricsEnabled, forKey: Keys.lockScreenLyricsEnabled)
            NowPlayingManager.shared.reassertRemoteCommands()
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    @Published var lockScreenLyricsMode: CarBluetoothLyricsMode {
        didSet {
            UserDefaults.standard.set(lockScreenLyricsMode.rawValue, forKey: Keys.lockScreenLyricsMode)
            NowPlayingManager.shared.reassertRemoteCommands()
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    @Published var lockScreenCoverLyricsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lockScreenCoverLyricsEnabled, forKey: Keys.lockScreenCoverLyricsEnabled)
            #if os(iOS)
            if #available(iOS 26.0, *), lockScreenCoverLyricsEnabled && lockScreenFullScreenArtworkEnabled {
                lockScreenFullScreenArtworkEnabled = false
            }
            #endif
            NowPlayingManager.shared.reassertRemoteCommands()
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    /// When true, portrait iPhone uses a compact/collapsible bottom bar (Safari or Apple Music).
    /// Kept synced with `iosBottomBarStyle` for backwards compatibility.
    @Published var safariCompactBottomBar: Bool {
        didSet {
            UserDefaults.standard.set(safariCompactBottomBar, forKey: Keys.safariCompactBottomBar)
            if safariCompactBottomBar && iosBottomBarStyle == .native {
                iosBottomBarStyle = .safariCompact
            } else if !safariCompactBottomBar && iosBottomBarStyle != .native {
                iosBottomBarStyle = .native
            }
        }
    }

    /// Portrait iPhone bottom navigation style: Native, Apple Music Collapsible, or Safari Compact.
    @Published var iosBottomBarStyle: IOSBottomBarStyle {
        didSet {
            RunLog.setting("iPhone 底部栏样式", oldValue.rawValue, iosBottomBarStyle.rawValue)
            UserDefaults.standard.set(iosBottomBarStyle.rawValue, forKey: Keys.iosBottomBarStyle)
            let isCompactOrCollapsible = (iosBottomBarStyle != .native)
            if safariCompactBottomBar != isCompactOrCollapsible {
                safariCompactBottomBar = isCompactOrCollapsible
            }
        }
    }

    /// When Motion Cover is ON and Apple Music has no official video for a release,
    /// gently animate the artwork with an Apple-like slow breathing zoom/drift.
    @Published var motionCoverFallbackBreathingEnabled: Bool {
        didSet {
            RunLog.setting("动态封面无官方视频轻呼吸兜底", oldValue, motionCoverFallbackBreathingEnabled)
            UserDefaults.standard.set(motionCoverFallbackBreathingEnabled, forKey: Keys.motionCoverFallbackBreathingEnabled)
        }
    }

    /// Shows the "最近播放" playlists/albums horizontal shelf inside Library (default OFF for a clean library).
    @Published var showRecentCollectionsSection: Bool {
        didSet {
            RunLog.setting("音乐库显示最近播放歌单栏", oldValue, showRecentCollectionsSection)
            UserDefaults.standard.set(showRecentCollectionsSection, forKey: Keys.showRecentCollectionsSection)
        }
    }

    /// Shows the playlists section inside Library (default ON).
    @Published var showLibraryPlaylistsSection: Bool {
        didSet {
            RunLog.setting("音乐库显示歌单分区", oldValue, showLibraryPlaylistsSection)
            UserDefaults.standard.set(showLibraryPlaylistsSection, forKey: Keys.showLibraryPlaylistsSection)
        }
    }

    /// Shows the NetEase podcasts shelf inside Library (default ON).
    @Published var showLibraryPodcastsSection: Bool {
        didSet {
            RunLog.setting("音乐库显示播客分区", oldValue, showLibraryPodcastsSection)
            UserDefaults.standard.set(showLibraryPodcastsSection, forKey: Keys.showLibraryPodcastsSection)
        }
    }

    /// Shows the saved albums shelf inside Library (default ON).
    @Published var showLibraryAlbumsSection: Bool {
        didSet {
            RunLog.setting("音乐库显示收藏专辑分区", oldValue, showLibraryAlbumsSection)
            UserDefaults.standard.set(showLibraryAlbumsSection, forKey: Keys.showLibraryAlbumsSection)
        }
    }

    /// Shows the Local Audio File Scanner & Player (MP3/FLAC/M4A/WAV) across macOS & iOS Library.
    /// Default OFF; turning OFF hides all local audio sections completely on both Mac and iPhone.
    @Published var localAudioLibraryEnabled: Bool {
        didSet {
            RunLog.setting("显示本机本地音乐扫描", oldValue, localAudioLibraryEnabled)
            UserDefaults.standard.set(localAudioLibraryEnabled, forKey: Keys.localAudioLibraryEnabled)
        }
    }

    /// Shows the third "搜索" tab inside the Apple Music collapsible bottom bar (default OFF so 推荐/探索 don't duplicate Search; Issue #17).
    @Published var appleMusicBarShowSearchTab: Bool {
        didSet {
            UserDefaults.standard.set(appleMusicBarShowSearchTab, forKey: Keys.appleMusicBarShowSearchTab)
        }
    }

    /// Shows the dedicated Search circle button inside the Safari compact bottom bar (default OFF to keep the capsule minimal).
    @Published var safariBarShowSearchButton: Bool {
        didSet {
            UserDefaults.standard.set(safariBarShowSearchButton, forKey: Keys.safariBarShowSearchButton)
        }
    }

    /// Shows cross-platform social discovery entries (动态广场 / 搜索用户 / 关注更新). Default OFF to stay lightweight and quiet.
    @Published var socialDiscoveryEnabled: Bool {
        didSet {
            RunLog.setting("跨平台动态与关注入口", oldValue, socialDiscoveryEnabled)
            UserDefaults.standard.set(socialDiscoveryEnabled, forKey: Keys.socialDiscoveryEnabled)
        }
    }

    // MARK: - Cross-Platform Cache / Source & Lyrics Order / UI / macOS / Control Center Toggles

    /// Reuses cached or downloaded audio across different platforms when title, artist, album, version and duration match.
    @Published var crossPlatformCacheReuseEnabled: Bool {
        didSet {
            RunLog.setting("跨平台音频缓存与下载复用", oldValue, crossPlatformCacheReuseEnabled)
            UserDefaults.standard.set(crossPlatformCacheReuseEnabled, forKey: Keys.crossPlatformCacheReuseEnabled)
        }
    }

    /// Shows batch and single-track "缓存转本地" actions to promote cached audio into Downloads and free duplicate cache.
    @Published var cacheToLocalEnabled: Bool {
        didSet {
            RunLog.setting("批量缓存转本地", oldValue, cacheToLocalEnabled)
            UserDefaults.standard.set(cacheToLocalEnabled, forKey: Keys.cacheToLocalEnabled)
        }
    }

    /// Enables custom drag-reordered priority and per-source switches for official platforms & custom audio sources.
    @Published var customAudioSourceOrderEnabled: Bool {
        didSet {
            RunLog.setting("自定义音源优选顺序", oldValue, customAudioSourceOrderEnabled)
            UserDefaults.standard.set(customAudioSourceOrderEnabled, forKey: Keys.customAudioSourceOrderEnabled)
            AudioCache.invalidateBestOffers()
        }
    }

    /// Unified priority order (`platform:<rawValue>` / `custom:<id>`) used when `customAudioSourceOrderEnabled` is true.
    @Published var audioSourceOrder: [String] {
        didSet {
            UserDefaults.standard.set(audioSourceOrder, forKey: Keys.audioSourceOrder)
            AudioCache.invalidateBestOffers()
        }
    }

    /// Official platform rawValues disabled as audio playback sources (browsing unaffected).
    @Published var disabledAudioSourcePlatforms: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(disabledAudioSourcePlatforms).sorted(), forKey: Keys.disabledAudioSourcePlatforms)
            AudioCache.invalidateBestOffers()
        }
    }

    /// Enables custom drag-reordered priority and per-source switches for automatic lyrics matching.
    @Published var customLyricsSourceOrderEnabled: Bool {
        didSet {
            RunLog.setting("自定义歌词优选顺序", oldValue, customLyricsSourceOrderEnabled)
            UserDefaults.standard.set(customLyricsSourceOrderEnabled, forKey: Keys.customLyricsSourceOrderEnabled)
            Task { await LyricsSelectionCache.shared.clear() }
        }
    }

    /// Ordered `LyricsSource.rawValue` list used when `customLyricsSourceOrderEnabled` is true.
    @Published var lyricsSourceOrder: [String] {
        didSet {
            UserDefaults.standard.set(lyricsSourceOrder, forKey: Keys.lyricsSourceOrder)
            Task { await LyricsSelectionCache.shared.clear() }
        }
    }

    /// Disabled `LyricsSource.rawValue` set for automatic lyrics lookup.
    @Published var disabledLyricsSources: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(disabledLyricsSources).sorted(), forKey: Keys.disabledLyricsSources)
            Task { await LyricsSelectionCache.shared.clear() }
        }
    }

    /// Skips downloading new motion covers on cellular or personal hotspot connections (already cached clips still play).
    @Published var motionCoverDataSaverEnabled: Bool {
        didSet {
            RunLog.setting("动态封面蜂窝省流模式", oldValue, motionCoverDataSaverEnabled)
            UserDefaults.standard.set(motionCoverDataSaverEnabled, forKey: Keys.motionCoverDataSaverEnabled)
        }
    }

    /// Shows the A-Z quick alphabet index scrubber along the trailing edge of sorted song lists.
    @Published var alphabetIndexBarEnabled: Bool {
        didSet {
            RunLog.setting("列表右侧 A-Z 字母索引栏", oldValue, alphabetIndexBarEnabled)
            UserDefaults.standard.set(alphabetIndexBarEnabled, forKey: Keys.alphabetIndexBarEnabled)
        }
    }

    /// Shows official Apple Music wordmark logos in the Artist detail hero when available.
    @Published var artistWordmarkLogoEnabled: Bool {
        didSet {
            RunLog.setting("歌手页官方艺术字 Logo", oldValue, artistWordmarkLogoEnabled)
            UserDefaults.standard.set(artistWordmarkLogoEnabled, forKey: Keys.artistWordmarkLogoEnabled)
        }
    }

    /// Shows the Artist biography sheet entry and the Latest Release card on Artist detail pages.
    @Published var artistBioAndLatestReleaseEnabled: Bool {
        didSet {
            RunLog.setting("歌手简介与最新发布卡片", oldValue, artistBioAndLatestReleaseEnabled)
            UserDefaults.standard.set(artistBioAndLatestReleaseEnabled, forKey: Keys.artistBioAndLatestReleaseEnabled)
        }
    }

    /// Publishes Control Center / Lock Screen recommended playlist cards via `INUpcomingMediaManager` (iOS).
    @Published var controlCenterMediaSuggestionsEnabled: Bool {
        didSet {
            RunLog.setting("控制中心与锁屏歌单推荐卡片", oldValue, controlCenterMediaSuggestionsEnabled)
            UserDefaults.standard.set(controlCenterMediaSuggestionsEnabled, forKey: Keys.controlCenterMediaSuggestionsEnabled)
            NotificationCenter.default.post(name: .codaMediaSuggestionsPreferenceChanged, object: nil)
        }
    }

    /// Locks macOS floating desktop lyrics to mouse click-through (`ignoresMouseEvents = true`).
    @Published var desktopLyricsClickThrough: Bool {
        didSet {
            RunLog.setting("桌面歌词鼠标穿透", oldValue, desktopLyricsClickThrough)
            UserDefaults.standard.set(desktopLyricsClickThrough, forKey: Keys.desktopLyricsClickThrough)
            #if os(macOS)
            DesktopLyricsController.shared.applyClickThroughPreference()
            #endif
        }
    }

    /// Enables macOS trackpad two-finger scroll / mouse wheel adjustment on scrubber & volume bars.
    @Published var macTrackpadScrollAdjustEnabled: Bool {
        didSet {
            RunLog.setting("触控板双指滑与滚轮微调", oldValue, macTrackpadScrollAdjustEnabled)
            UserDefaults.standard.set(macTrackpadScrollAdjustEnabled, forKey: Keys.macTrackpadScrollAdjustEnabled)
        }
    }

    /// Opens macOS full-screen Now Playing in an independent macOS Space (Space 2), leaving the main window intact.
    @Published var macIndependentFullScreenPlayerEnabled: Bool {
        didSet {
            RunLog.setting("独立全屏播放空间", oldValue, macIndependentFullScreenPlayerEnabled)
            UserDefaults.standard.set(macIndependentFullScreenPlayerEnabled, forKey: Keys.macIndependentFullScreenPlayerEnabled)
        }
    }

    /// Enables user-selected download folder on macOS (when OFF, uses the default private store).
    @Published var customDownloadDirectoryEnabled: Bool {
        didSet {
            RunLog.setting("自定义下载目录", oldValue, customDownloadDirectoryEnabled)
            UserDefaults.standard.set(customDownloadDirectoryEnabled, forKey: Keys.customDownloadDirectoryEnabled)
        }
    }

    /// User-chosen macOS download directory path when `customDownloadDirectoryEnabled` is true.
    @Published var customDownloadDirectoryPath: String? {
        didSet {
            RunLog.setting("下载目录路径", oldValue ?? "默认", customDownloadDirectoryPath ?? "默认")
            if let path = customDownloadDirectoryPath, !path.isEmpty {
                UserDefaults.standard.set(path, forKey: Keys.customDownloadDirectory)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.customDownloadDirectory)
            }
        }
    }

    func isAudioSourcePlatformEnabled(_ provider: MusicProvider) -> Bool {
        guard customAudioSourceOrderEnabled else { return true }
        return !disabledAudioSourcePlatforms.contains(provider.rawValue)
    }

    func setAudioSourcePlatformEnabled(_ provider: MusicProvider, enabled: Bool) {
        if enabled {
            disabledAudioSourcePlatforms.remove(provider.rawValue)
        } else {
            disabledAudioSourcePlatforms.insert(provider.rawValue)
        }
    }

    func resolvedAudioSourceKeys(platforms: [MusicProvider], customSources: [CustomSource]) -> [String] {
        let defaultKeys = platforms.map(AudioSourcePreferenceKey.platform)
            + customSources.map { AudioSourcePreferenceKey.custom($0.id) }
        guard customAudioSourceOrderEnabled else { return defaultKeys }
        let valid = Set(defaultKeys)
        var ordered: [String] = []
        var seen = Set<String>()
        for key in audioSourceOrder where valid.contains(key) && seen.insert(key).inserted {
            ordered.append(key)
        }
        for key in defaultKeys where seen.insert(key).inserted {
            ordered.append(key)
        }
        return ordered
    }

    func resetAudioSourcePreferences() {
        audioSourceOrder = []
        disabledAudioSourcePlatforms = []
    }

    func isLyricsSourceEnabled(_ source: LyricsSource) -> Bool {
        guard customLyricsSourceOrderEnabled else { return true }
        return !disabledLyricsSources.contains(source.rawValue)
    }

    @discardableResult
    func setLyricsSourceEnabled(
        _ source: LyricsSource,
        enabled: Bool,
        active: [LyricsSource]? = nil
    ) -> Bool {
        if enabled {
            disabledLyricsSources.remove(source.rawValue)
            return true
        }
        let pool = active ?? LyricsSource.activeProviders
        let remainingEnabled = pool.filter { candidate in
            candidate != source && !disabledLyricsSources.contains(candidate.rawValue)
        }
        guard !remainingEnabled.isEmpty else {
            return false
        }
        disabledLyricsSources.insert(source.rawValue)
        return true
    }

    func resolvedLyricsSources(active: [LyricsSource]) -> [LyricsSource] {
        guard customLyricsSourceOrderEnabled else { return active }
        let byRaw = Dictionary(uniqueKeysWithValues: active.map { ($0.rawValue, $0) })
        var ordered: [LyricsSource] = []
        var seen = Set<LyricsSource>()
        for raw in lyricsSourceOrder {
            if let source = byRaw[raw], seen.insert(source).inserted {
                ordered.append(source)
            }
        }
        for source in active where seen.insert(source).inserted {
            ordered.append(source)
        }
        return ordered
    }

    func resetLyricsSourcePreferences() {
        lyricsSourceOrder = []
        disabledLyricsSources = []
    }

    /// Displays real-time synced lyric line inside the Apple Music collapsible mini-player bar (default OFF; Issue #22).
    @Published var appleMusicBarLiveLyricsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(appleMusicBarLiveLyricsEnabled, forKey: Keys.appleMusicBarLiveLyricsEnabled)
        }
    }

    /// Selected preset color for real-time synced lyrics in the bottom mini-player bar.
    @Published var bottomBarLiveLyricColorPreset: BottomBarLyricColorPreset {
        didSet {
            UserDefaults.standard.set(bottomBarLiveLyricColorPreset.rawValue, forKey: Keys.bottomBarLiveLyricColorPreset)
        }
    }

    /// Hex string (`#RRGGBB`) used when `bottomBarLiveLyricColorPreset == .custom`.
    @Published var bottomBarLiveLyricCustomHex: String {
        didSet {
            UserDefaults.standard.set(bottomBarLiveLyricCustomHex, forKey: Keys.bottomBarLiveLyricCustomHex)
        }
    }

    /// Keeps Apple Music collapsible bottom bar symmetric (3-piece [Left | Mini | Library]) on iOS 26/27 (default ON; Issue #30).
    @Published var appleMusicBarSymmetricCollapse: Bool {
        didSet {
            RunLog.setting("Apple 收缩底栏对称三段式", oldValue, appleMusicBarSymmetricCollapse)
            UserDefaults.standard.set(appleMusicBarSymmetricCollapse, forKey: Keys.appleMusicBarSymmetricCollapse)
        }
    }

    /// Waits for custom/high-tier sources when auto-resolving lossless/Hi-Res/Master tracks instead of settling for fast low-bitrate official streams (default ON; Issue #29).
    @Published var preferHighestQualityOverSpeed: Bool {
        didSet {
            RunLog.setting("最高音质优先多源比对", oldValue, preferHighestQualityOverSpeed)
            UserDefaults.standard.set(preferHighestQualityOverSpeed, forKey: Keys.preferHighestQualityOverSpeed)
        }
    }

    /// Enables multi-platform native MV playback button & entry across Now Playing and track menus.
    /// Turning OFF immediately releases all MV AVPlayer instances & caches for lower RAM and battery usage.
    @Published var mvFeatureEnabled: Bool {
        didSet {
            RunLog.setting("多平台原生 MV 播放", oldValue, mvFeatureEnabled)
            UserDefaults.standard.set(mvFeatureEnabled, forKey: Keys.mvFeatureEnabled)
            if !mvFeatureEnabled {
                mvAsDynamicBackgroundEnabled = false
                NowPlayingMVController.shared.teardownCompletely(player: PlayerService.shared)
                MusicVideoService.shared.clearCache()
            }
        }
    }

    /// Enables the embedded Moovie-compatible Cinema empty-shell player entry points.
    /// Zero background RAM/battery when closed (strictly lazy-loaded WKWebView).

    /// Optional self-hosted URL for the Cinema shell (empty uses offline built-in bundle + native relay).
    @Published var cinemaCustomURL: String {
        didSet {
            UserDefaults.standard.set(cinemaCustomURL, forKey: Keys.cinemaCustomURL)
        }
    }

    /// Uses the song's official MV video as a muted looping dynamic background on Now Playing (default OFF; respects Low Power Mode).
    @Published var mvAsDynamicBackgroundEnabled: Bool {
        didSet {
            RunLog.setting("MV 作为播放页动态背景", oldValue, mvAsDynamicBackgroundEnabled)
            UserDefaults.standard.set(mvAsDynamicBackgroundEnabled, forKey: Keys.mvAsDynamicBackgroundEnabled)
        }
    }

    /// Preferred MV playback resolution (`1080P / 720P / 480P`).
    @Published var mvPreferredQuality: MVPreferredQuality {
        didSet {
            UserDefaults.standard.set(mvPreferredQuality.rawValue, forKey: Keys.mvPreferredQuality)
        }
    }

    /// Default presentation style when tapping the Now Playing `MV` action button.
    @Published var mvPresentationStyle: MVPresentationStyle {
        didSet {
            UserDefaults.standard.set(mvPresentationStyle.rawValue, forKey: Keys.mvPresentationStyle)
        }
    }

    /// Audio source used for inline/background MV playback (follow lossless song audio vs use MV's own audio track).
    @Published var mvAudioSourceMode: MVAudioSourceMode {
        didSet {
            UserDefaults.standard.set(mvAudioSourceMode.rawValue, forKey: Keys.mvAudioSourceMode)
        }
    }

    /// Keeps embedded & background MV video strictly synced with song progress, scrubbing, chorus jump, and lyrics (default ON).
    @Published var mvSyncWithLyricsAndProgress: Bool {
        didSet {
            UserDefaults.standard.set(mvSyncWithLyricsAndProgress, forKey: Keys.mvSyncWithLyricsAndProgress)
        }
    }

    /// When switching to another track while MV is active: true = automatically switch to the next song's MV;
    /// false = automatically close MV and return cleanly to cover/lyrics without preloading any MV (default ON).
    @Published var mvAutoFollowNextTrack: Bool {
        didSet {
            RunLog.setting("切歌自动跟随播放下一首 MV", oldValue, mvAutoFollowNextTrack)
            UserDefaults.standard.set(mvAutoFollowNextTrack, forKey: Keys.mvAutoFollowNextTrack)
        }
    }

    /// Automatically resumes playing the last saved track & timestamp when opening the app (default OFF).
    @Published var autoPlayOnLaunchEnabled: Bool {
        didSet {
            RunLog.setting("打开应用自动继续播放", oldValue, autoPlayOnLaunchEnabled)
            UserDefaults.standard.set(autoPlayOnLaunchEnabled, forKey: Keys.autoPlayOnLaunchEnabled)
        }
    }

    /// Prevents scrolling lyrics upward from hiding bottom transport controls (default OFF; Issue #20).
    @Published var lockPortraitLyricsControls: Bool {
        didSet {
            UserDefaults.standard.set(lockPortraitLyricsControls, forKey: Keys.lockPortraitLyricsControls)
        }
    }

    /// Progress bar chorus highlight visual style (Issue #16).
    @Published var chorusHighlightStyle: ChorusHighlightStyle {
        didSet {
            UserDefaults.standard.set(chorusHighlightStyle.rawValue, forKey: Keys.chorusHighlightStyle)
        }
    }

    /// Hides recommended playlist & radio shelves on Home for a cleaner track-focused feed (default OFF; Issue #16).
    @Published var hideHomePlaylistsAndRadios: Bool {
        didSet {
            UserDefaults.standard.set(hideHomePlaylistsAndRadios, forKey: Keys.hideHomePlaylistsAndRadios)
        }
    }

    /// When liking a track, optionally attempt to also like the matched song on all other signed-in platforms (default OFF; Issue #18).
    @Published var syncLikeToAllSignedInPlatforms: Bool {
        didSet {
            UserDefaults.standard.set(syncLikeToAllSignedInPlatforms, forKey: Keys.syncLikeToAllSignedInPlatforms)
        }
    }

    /// Controls whether the Settings › 账号管理 section starts expanded (default OFF / collapsed; Issue #19).
    @Published var settingsAccountSectionExpanded: Bool {
        didSet {
            UserDefaults.standard.set(settingsAccountSectionExpanded, forKey: Keys.settingsAccountSectionExpanded)
        }
    }

    /// Master switch for the upgraded native AI Local Stem Separation engine (Linwf2004 v1.0.2; default OFF).
    @Published var aiStemsEnabled: Bool {
        didSet {
            RunLog.setting("AI 本地分轨伴奏开关", oldValue, aiStemsEnabled)
            UserDefaults.standard.set(aiStemsEnabled, forKey: Keys.aiStemsEnabled)
            NotificationCenter.default.post(name: .codaAIStemsEnabledChanged, object: nil)
        }
    }

    /// Optional draggable floating "伴奏" pill on the Now Playing page when AI Stems is enabled (default OFF).
    @Published var aiStemsFloatingButtonEnabled: Bool {
        didSet {
            UserDefaults.standard.set(aiStemsFloatingButtonEnabled, forKey: Keys.aiStemsFloatingButtonEnabled)
        }
    }

    /// Cover transition style on song change (Heartbeat 1:1: 默认 / 水波纹 / 水波纹 2.0).
    @Published var coverTransitionStyle: CoverTransitionStyle {
        didSet {
            UserDefaults.standard.set(coverTransitionStyle.rawValue, forKey: Keys.coverTransitionStyle)
            UserDefaults.standard.set(coverTransitionStyle != .normal, forKey: Keys.coverRippleTransitionEnabled)
        }
    }

    /// Ripple 2.0 tuning parameters (Heartbeat 1:1 ranges & defaults).
    @Published var ripple2Strength: Double {
        didSet { UserDefaults.standard.set(ripple2Strength, forKey: Keys.ripple2Strength) }
    }

    @Published var ripple2Density: Double {
        didSet { UserDefaults.standard.set(ripple2Density, forKey: Keys.ripple2Density) }
    }

    @Published var ripple2Duration: Double {
        didSet { UserDefaults.standard.set(ripple2Duration, forKey: Keys.ripple2Duration) }
    }

    @Published var ripple2Softness: Double {
        didSet { UserDefaults.standard.set(ripple2Softness, forKey: Keys.ripple2Softness) }
    }

    /// Uses Vision face/saliency framing for full-screen Lock Screen artwork (Heartbeat 1:1; default ON).
    @Published var lockScreenFaceFramingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lockScreenFaceFramingEnabled, forKey: Keys.lockScreenFaceFramingEnabled)
            #if os(iOS)
            if #available(iOS 26.0, *) {
                NowPlayingManager.shared.applyLockScreenArtworkPreference()
            }
            #endif
            NowPlayingManager.shared.reassertRemoteCommands()
        }
    }

    /// Allows checking GitHub `announcement.json` on launch for developer holiday greetings / notices.
    @Published var remoteAnnouncementsEnabled: Bool {
        didSet {
            RunLog.setting("接收开发者远端公告与节日提示", oldValue, remoteAnnouncementsEnabled)
            UserDefaults.standard.set(remoteAnnouncementsEnabled, forKey: Keys.remoteAnnouncementsEnabled)
            if !remoteAnnouncementsEnabled {
                RemoteAnnouncementService.shared.cancelAutoCheck()
            }
        }
    }

    /// Issue #7(3): Tapping the compact mini-cover in portrait Lyrics view switches back to the
    /// large cover artwork view (while tapping the large cover still navigates to the Album page).
    @Published var lyricsTapMiniCoverReturnsToCover: Bool {
        didSet {
            RunLog.setting("歌词页点小封面切回大封面", oldValue, lyricsTapMiniCoverReturnsToCover)
            UserDefaults.standard.set(lyricsTapMiniCoverReturnsToCover, forKey: Keys.lyricsTapMiniCoverReturnsToCover)
        }
    }

    /// Issue #7(1): Remembers whether iPhone Now Playing was last showing Lyrics or Large Cover.
    @Published var iPhoneLastNowPlayingShowsLyrics: Bool {
        didSet {
            UserDefaults.standard.set(iPhoneLastNowPlayingShowsLyrics, forKey: Keys.iPhoneLastNowPlayingShowsLyrics)
        }
    }

    @Published var dynamicIslandPullDownEnabled: Bool {
        didSet { UserDefaults.standard.set(dynamicIslandPullDownEnabled, forKey: Keys.dynamicIslandPullDownEnabled) }
    }

    @Published var listeningStatsEnabled: Bool {
        didSet {
            RunLog.setting("听歌时长统计", oldValue, listeningStatsEnabled)
            UserDefaults.standard.set(listeningStatsEnabled, forKey: Keys.listeningStatsEnabled)
        }
    }

    @Published var compactFeaturedCards: Bool {
        didSet { UserDefaults.standard.set(compactFeaturedCards, forKey: Keys.compactFeaturedCards) }
    }

    @Published var featuredCardOrder: [String] {
        didSet { UserDefaults.standard.set(featuredCardOrder, forKey: Keys.featuredCardOrder) }
    }

    func orderedFeatureSlots(_ slots: [AggregateFeatureSlot]) -> [AggregateFeatureSlot] {
        guard !featuredCardOrder.isEmpty else { return slots }
        let rankMap = Dictionary(uniqueKeysWithValues: featuredCardOrder.enumerated().map { ($0.element, $0.offset) })
        let baseUnordered = featuredCardOrder.count
        let basePlaceholder = featuredCardOrder.count + slots.count + 100
        return slots.enumerated().sorted { lhs, rhs in
            let lr: Int
            if let explicit = rankMap[lhs.element.id] {
                lr = explicit
            } else if lhs.element.feature != nil {
                lr = baseUnordered + lhs.offset
            } else {
                lr = basePlaceholder + lhs.offset
            }
            let rr: Int
            if let explicit = rankMap[rhs.element.id] {
                rr = explicit
            } else if rhs.element.feature != nil {
                rr = baseUnordered + rhs.offset
            } else {
                rr = basePlaceholder + rhs.offset
            }
            if lr != rr { return lr < rr }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    func moveFeaturedCard(draggedID: String, toTargetID targetID: String, currentIDs: [String]) {
        guard draggedID != targetID else { return }
        var order = currentIDs
        for existing in featuredCardOrder where !order.contains(existing) {
            order.append(existing)
        }
        guard let fromIdx = order.firstIndex(of: draggedID),
              let toIdx = order.firstIndex(of: targetID) else { return }
        let item = order.remove(at: fromIdx)
        order.insert(item, at: toIdx)
        featuredCardOrder = order
    }

    func resetFeaturedCardOrder() {
        featuredCardOrder = []
    }

    @Published var reportPosterAuthorName: String {
        didSet {
            let trimmed = reportPosterAuthorName.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed.isEmpty ? "7obu" : trimmed, forKey: Keys.reportPosterAuthorName)
        }
    }

    var effectiveReportPosterAuthorName: String {
        let trimmed = reportPosterAuthorName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "7obu" : trimmed
    }

    /// Editable custom author/signature text on exported Lyrics Share Cards (e.g. "7obu").
    @Published var lyricShareCustomSignature: String {
        didSet {
            UserDefaults.standard.set(lyricShareCustomSignature, forKey: Keys.lyricShareCustomSignature)
        }
    }

    /// True: Left quick playlist switcher + Right unified 5-mode icon (tap cycle / long-press menu).
    /// False: Classic left shuffle + right repeat icon buttons.
    @Published var unifiedPlaybackControlsEnabled: Bool {
        didSet {
            RunLog.setting("新版快捷歌单与统一播放模式按钮", oldValue, unifiedPlaybackControlsEnabled)
            UserDefaults.standard.set(unifiedPlaybackControlsEnabled, forKey: Keys.unifiedPlaybackControlsEnabled)
        }
    }

    /// Shows an optional extra black Live Activity card on the Lock Screen (default OFF so
    /// the Dynamic Island stays clean with the system default cover + waveform).
    @Published var lockScreenLiveActivityControlsEnabled: Bool {
        didSet {
            RunLog.setting("锁屏额外底部实时活动卡片", oldValue, lockScreenLiveActivityControlsEnabled)
            UserDefaults.standard.set(lockScreenLiveActivityControlsEnabled, forKey: Keys.lockScreenLiveActivityControlsEnabled)
        }
    }

    /// Left-side action inside the native translucent iOS Lock Screen Now Playing card.
    @Published var lockScreenLeftActionStyle: LockScreenLeftActionStyle {
        didSet {
            RunLog.setting("锁屏透明播控栏左侧按钮", oldValue.rawValue, lockScreenLeftActionStyle.rawValue)
            UserDefaults.standard.set(lockScreenLeftActionStyle.rawValue, forKey: Keys.lockScreenLeftActionStyle)
            NowPlayingManager.shared.reassertRemoteCommands()
        }
    }

    /// Pinned non-editable author watermark on Lyrics Share Cards (`GitHub:91vrvd`).
    var lyricShareShowBrandBadge: Bool { true }

    var effectiveLyricShareSignature: String {
        lyricShareCustomSignature.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Enables official embedded Folia 19-mode immersive dynamic lyrics (defaults OFF to save battery/GPU).
    @Published var foliaKineticLyricsEnabled: Bool {
        didSet {
            RunLog.setting("Folia 沉浸式动态歌词", oldValue, foliaKineticLyricsEnabled)
            UserDefaults.standard.set(foliaKineticLyricsEnabled, forKey: Keys.foliaKineticLyricsEnabled)
        }
    }

    /// Selected Folia visualizer mode raw identifier (all 19 official folia-major modes).
    @Published var foliaStageModeRaw: String {
        didSet {
            UserDefaults.standard.set(foliaStageModeRaw, forKey: Keys.foliaStageMode)
        }
    }

    /// Selected Folia stage background mode raw identifier (latent / transparent / common / monet / nomand / sora).
    @Published var foliaBackgroundModeRaw: String {
        didSet {
            UserDefaults.standard.set(foliaBackgroundModeRaw, forKey: Keys.foliaBackgroundMode)
        }
    }

    nonisolated static let foliaImmersiveAutoHideRange = 3...120
    nonisolated static let foliaImmersiveAutoHideOptions = [5, 10, 15, 20, 30, 45, 60]

    nonisolated static func normalizedFoliaImmersiveAutoHideSeconds(_ value: Int) -> Int {
        min(max(value, foliaImmersiveAutoHideRange.lowerBound), foliaImmersiveAutoHideRange.upperBound)
    }

    /// Seconds before woken HUD controls auto-hide again in Folia full-screen immersive mode (default 15s).
    @Published var foliaImmersiveAutoHideSeconds: Int {
        didSet {
            let clamped = Self.normalizedFoliaImmersiveAutoHideSeconds(foliaImmersiveAutoHideSeconds)
            if clamped != foliaImmersiveAutoHideSeconds {
                foliaImmersiveAutoHideSeconds = clamped
                return
            }
            RunLog.setting("全屏沉浸自动隐藏秒数", oldValue, foliaImmersiveAutoHideSeconds)
            UserDefaults.standard.set(foliaImmersiveAutoHideSeconds, forKey: Keys.foliaImmersiveAutoHideSeconds)
        }
    }

    /// Automatically projects pure full-screen 16:9 Folia dynamic lyrics onto any connected
    /// Apple TV / AirPlay Screen Mirroring / HDMI external display while keeping iPhone free.
    @Published var foliaExternalDisplayEnabled: Bool {
        didSet {
            RunLog.setting("外接大屏独立全屏 Folia 歌词", oldValue, foliaExternalDisplayEnabled)
            UserDefaults.standard.set(foliaExternalDisplayEnabled, forKey: Keys.foliaExternalDisplayEnabled)
        }
    }

    /// Prompts on iPhone when Apple CarPlay connects to optionally turn on full-screen Folia dynamic lyrics.
    @Published var carPlayDynamicLyricsPromptEnabled: Bool {
        didSet {
            RunLog.setting("连接 CarPlay 提醒开启动态歌词", oldValue, carPlayDynamicLyricsPromptEnabled)
            UserDefaults.standard.set(carPlayDynamicLyricsPromptEnabled, forKey: Keys.carPlayDynamicLyricsPromptEnabled)
        }
    }

    /// When enabled, clicking the heart/star button directly likes/unlikes the song on its
    /// own source platform (e.g. NetEase song → NetEase Liked, QQ song → QQ Liked).
    @Published var directLikeToTrackPlatform: Bool {
        didSet {
            RunLog.setting("按歌曲所属平台收藏喜欢", oldValue, directLikeToTrackPlatform)
            UserDefaults.standard.set(directLikeToTrackPlatform, forKey: Keys.directLikeToTrackPlatform)
        }
    }

    /// Automatically resumes playback when AirPods / Bluetooth / wired headphones are
    /// put back on or reconnected after playback paused due to taking them off.
    @Published var autoResumeOnHeadphonesReconnect: Bool {
        didSet {
            RunLog.setting("戴上耳机自动恢复播放", oldValue, autoResumeOnHeadphonesReconnect)
            UserDefaults.standard.set(autoResumeOnHeadphonesReconnect, forKey: Keys.autoResumeOnHeadphonesReconnect)
        }
    }

    /// Customizable ordered list of quick-action icons shown in the Now Playing utility bar.
    @Published var playerActionBarItems: [PlayerActionBarItem] {
        didSet {
            let normalized = PlayerActionBarItem.normalized(playerActionBarItems)
            if normalized != playerActionBarItems {
                playerActionBarItems = normalized
                return
            }
            UserDefaults.standard.set(normalized.map(\.rawValue), forKey: Keys.playerActionBarItems)
        }
    }

    func resetPlayerActionBarItems() {
        playerActionBarItems = PlayerActionBarItem.defaultItems
        RunLog.info(.settings, "已恢复播放功能栏默认布局")
    }

    /// Lightweight Eco / Power Saver Mode: disables motion covers, Folia 3D lyrics,
    /// spectrum FFT, background queue prefetch, screen keep-awake, and bypasses live audio DSP.
    @Published var lowPowerMode: Bool {
        didSet {
            UserDefaults.standard.set(lowPowerMode, forKey: Keys.lowPowerMode)
            AudioSpectrum.shared.setPowerSaverBypass(lowPowerMode || !enhancedFeaturesEnabled)
            AudioStudioManager.shared.broadcast()
            #if os(iOS)
            if #available(iOS 26.0, *) {
                NowPlayingManager.shared.applyLockScreenArtworkPreference()
            }
            #endif
            NowPlayingManager.shared.reassertRemoteCommands()
            NotificationCenter.default.post(name: .codaLowPowerModeChanged, object: lowPowerMode)
            RunLogStore.shared.log(
                category: .system,
                level: .info,
                message: lowPowerMode ? "已开启轻量省电模式（已关闭动态画面、动效歌词、频谱与实时音效 DSP）" : "已关闭轻量省电模式（已恢复常规视觉与音效配置）"
            )
        }
    }

    @Published private(set) var collapsedLibraryProviders: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(collapsedLibraryProviders).sorted(), forKey: Keys.collapsedLibraryProviders)
        }
    }

    // MARK: - 全平台收藏歌单（同步跟随）

    /// Shows the unified cross-platform collection playlist in Library and keeps it synced.
    @Published var mergedCollectionEnabled: Bool {
        didSet {
            RunLog.setting("全平台收藏歌单", oldValue, mergedCollectionEnabled)
            UserDefaults.standard.set(mergedCollectionEnabled, forKey: Keys.mergedCollectionEnabled)
        }
    }

    /// Automatically includes every signed-in platform's Liked Songs playlist and sync-follows changes.
    @Published var mergedCollectionIncludeAllLiked: Bool {
        didSet {
            RunLog.setting("全平台歌单默认融合全部喜欢", oldValue, mergedCollectionIncludeAllLiked)
            UserDefaults.standard.set(mergedCollectionIncludeAllLiked, forKey: Keys.mergedCollectionIncludeAllLiked)
        }
    }

    /// Deduplicates same-title + same-artist tracks across platforms (keeping highest-priority platform).
    @Published var mergedCollectionDedupSameSong: Bool {
        didSet {
            UserDefaults.standard.set(mergedCollectionDedupSameSong, forKey: Keys.mergedCollectionDedupSameSong)
        }
    }

    /// Ordering strategy for tracks inside the unified cross-platform playlist.
    @Published var mergedCollectionSortModeRaw: String {
        didSet {
            UserDefaults.standard.set(mergedCollectionSortModeRaw, forKey: Keys.mergedCollectionSortMode)
        }
    }

    // MARK: - 音乐高潮速听连播模式

    nonisolated static let chorusPreviewDurationRange = 10...180
    nonisolated static let chorusPreviewDurationPresets = [15, 30, 45, 60, 90]

    nonisolated static func normalizedChorusPreviewDurationSeconds(_ value: Int) -> Int {
        min(max(value, chorusPreviewDurationRange.lowerBound), chorusPreviewDurationRange.upperBound)
    }

    /// When enabled, tracks automatically jump straight to their chorus / climax and auto-advance
    /// to the next song's chorus once `chorusPreviewDurationSeconds` elapses.
    @Published var chorusPreviewModeEnabled: Bool {
        didSet {
            RunLog.setting("高潮速听连播模式", oldValue, chorusPreviewModeEnabled)
            UserDefaults.standard.set(chorusPreviewModeEnabled, forKey: Keys.chorusPreviewModeEnabled)
        }
    }

    /// Custom duration (in seconds, 10...180) to listen to each song's chorus before auto-skipping.
    @Published var chorusPreviewDurationSeconds: Int {
        didSet {
            let clamped = Self.normalizedChorusPreviewDurationSeconds(chorusPreviewDurationSeconds)
            if clamped != chorusPreviewDurationSeconds {
                chorusPreviewDurationSeconds = clamped
                return
            }
            RunLog.setting("高潮速听时长（秒）", oldValue, chorusPreviewDurationSeconds)
            UserDefaults.standard.set(chorusPreviewDurationSeconds, forKey: Keys.chorusPreviewDurationSeconds)
        }
    }

    /// Scope raw value: `"all"` (everywhere) or `"recommendationsOnly"` (Recommendations / Explore / FM).
    @Published var chorusPreviewScopeRaw: String {
        didSet {
            RunLog.setting("高潮速听生效范围", oldValue, chorusPreviewScopeRaw)
            UserDefaults.standard.set(chorusPreviewScopeRaw, forKey: Keys.chorusPreviewScope)
        }
    }

    // MARK: - 歌词播放页自动全屏时间（iOS 竖屏/歌词页）

    nonisolated static let lyricsAutoFullscreenOptions = [3, 5, 10, 15, 20, 30, 45, 60, 0]

    nonisolated static func normalizedLyricsAutoFullscreenSeconds(_ value: Int) -> Int {
        if value <= 0 { return 0 }
        return min(max(value, 3), 300)
    }

    nonisolated static func lyricsAutoFullscreenLabel(_ seconds: Int) -> String {
        switch seconds {
        case ...0: return "永不自动全屏"
        case 15: return "15 秒（默认）"
        case 60: return "60 秒（1 分钟）"
        default: return "\(seconds) 秒"
        }
    }

    /// Idle delay in seconds before portrait lyrics playback collapses bottom controls into full-screen lyrics.
    /// `0` disables automatic collapsing (manual tap still toggles). Default is 15 seconds.
    @Published var lyricsAutoFullscreenSeconds: Int {
        didSet {
            let clamped = Self.normalizedLyricsAutoFullscreenSeconds(lyricsAutoFullscreenSeconds)
            if clamped != lyricsAutoFullscreenSeconds {
                lyricsAutoFullscreenSeconds = clamped
                return
            }
            RunLog.setting("歌词播放页自动全屏时间（秒）", oldValue, lyricsAutoFullscreenSeconds)
            UserDefaults.standard.set(lyricsAutoFullscreenSeconds, forKey: Keys.lyricsAutoFullscreenSeconds)
        }
    }

    func isLibraryProviderCollapsed(_ provider: MusicProvider) -> Bool {
        collapsedLibraryProviders.contains(provider.rawValue)
    }

    func toggleLibraryProviderCollapsed(_ provider: MusicProvider) {
        if collapsedLibraryProviders.contains(provider.rawValue) {
            collapsedLibraryProviders.remove(provider.rawValue)
        } else {
            collapsedLibraryProviders.insert(provider.rawValue)
        }
    }

    /// Lock the desktop-lyrics capsule to the horizontal centre of the screen
    /// instead of the free-drag position (#48).
    @Published var desktopLyricsCentered: Bool {
        didSet { RunLog.setting("桌面歌词水平居中", oldValue, desktopLyricsCentered); UserDefaults.standard.set(desktopLyricsCentered, forKey: Keys.desktopLyricsCentered) }
    }

    /// Whether Mac and iPad wide windows present supported library/song pages in Cover Flow.
    /// Defaults to true and persists across launches; iPhone landscape always shows Cover Flow.
    @Published var wideCoverFlowEnabled: Bool {
        didSet { RunLog.setting("宽屏封面流", oldValue, wideCoverFlowEnabled); UserDefaults.standard.set(wideCoverFlowEnabled, forKey: Keys.wideCoverFlowEnabled) }
    }

    static let mainWindowAmbientBackgroundIntensityRange = 0.5...1.5

    /// Kept local so legacy sync records cannot reset the user's choice.
    @Published var showMainWindowAmbientBackground: Bool {
        didSet { UserDefaults.standard.set(showMainWindowAmbientBackground, forKey: Keys.mainWindowAmbientBackground) }
    }

    /// Multiplier applied to the main interface's artwork tint.
    @Published var mainWindowAmbientBackgroundIntensity: Double {
        didSet {
            UserDefaults.standard.set(
                mainWindowAmbientBackgroundIntensity,
                forKey: Keys.mainWindowAmbientBackgroundIntensity
            )
        }
    }
    /// Reloads portable published settings after a local backup import so UI
    /// updates immediately without requiring a cold relaunch.
    func reloadFromDefaults(_ defaults: UserDefaults = .standard) {
        if let v = defaults.string(forKey: Keys.wifiQuality).flatMap(PlaybackQualityLevel.init) {
            wifiPlaybackQuality = v
        }
        if let v = defaults.string(forKey: Keys.cellularQuality).flatMap(PlaybackQualityLevel.init) {
            cellularPlaybackQuality = v
        }
        if let v = defaults.object(forKey: Keys.preferSpatialAudio) as? Bool { preferSpatialAudio = v }
        if let v = defaults.object(forKey: Keys.unifiedPlaybackControlsEnabled) as? Bool { unifiedPlaybackControlsEnabled = v }
        if let v = defaults.object(forKey: Keys.lockScreenLiveActivityControlsEnabled) as? Bool { lockScreenLiveActivityControlsEnabled = v }
        if let v = defaults.string(forKey: Keys.lockScreenLeftActionStyle).flatMap(LockScreenLeftActionStyle.init) { lockScreenLeftActionStyle = v }
        if let v = defaults.string(forKey: Keys.sourceMode).flatMap(PlaybackSourceMode.init) { playbackSourceMode = v }
        if let v = defaults.string(forKey: Keys.downloadQuality).flatMap(DownloadQuality.init) { downloadQuality = v }
        if let v = defaults.string(forKey: Keys.appearance).flatMap(AppAppearance.init) { appearance = v }
        if let v = defaults.object(forKey: Keys.showTranslation) as? Bool { showLyricsTranslation = v }
        if let v = defaults.string(forKey: Keys.annotation).flatMap(LyricsAnnotation.init) { lyricsAnnotation = v }
        if let v = defaults.object(forKey: Keys.verbatimLyrics) as? Bool { verbatimLyrics = v }
        if let v = defaults.object(forKey: Keys.enhancedFeaturesEnabled) as? Bool { enhancedFeaturesEnabled = v }
        if let v = defaults.object(forKey: Keys.mvFeatureEnabled) as? Bool { mvFeatureEnabled = v }
        if let v = defaults.object(forKey: Keys.autoPlayOnLaunchEnabled) as? Bool { autoPlayOnLaunchEnabled = v }
        if let v = defaults.object(forKey: Keys.gaplessPlaybackEnabled) as? Bool { gaplessPlaybackEnabled = v }
        if let v = defaults.object(forKey: Keys.automix) as? Bool { automixEnabled = v }
        if let v = defaults.object(forKey: Keys.localAudioLibraryEnabled) as? Bool { localAudioLibraryEnabled = v }
        if let v = defaults.object(forKey: Keys.localPlaylistsEnabled) as? Bool { localPlaylistsEnabled = v }
        if let v = defaults.object(forKey: Keys.mainWindowAmbientBackground) as? Bool { showMainWindowAmbientBackground = v }
        if let v = defaults.object(forKey: Keys.mainWindowAmbientBackgroundIntensity) as? Double {
            mainWindowAmbientBackgroundIntensity = v
        }
        if let v = defaults.object(forKey: Keys.foliaKineticLyricsEnabled) as? Bool { foliaKineticLyricsEnabled = v }
        if let v = defaults.object(forKey: Keys.chorusPreviewModeEnabled) as? Bool { chorusPreviewModeEnabled = v }
        if let v = defaults.object(forKey: Keys.mergedCollectionEnabled) as? Bool { mergedCollectionEnabled = v }
        if let v = defaults.object(forKey: Keys.aggregateRoamingEnabled) as? Bool { aggregateRoamingEnabled = v }
        if let v = defaults.object(forKey: Keys.lowPowerMode) as? Bool { lowPowerMode = v }
        if let v = defaults.object(forKey: Keys.desktopLyrics) as? Bool { showDesktopLyrics = v }
        safariBarShowSearchButton = defaults.object(forKey: Keys.safariBarShowSearchButton) as? Bool ?? false
        socialDiscoveryEnabled = defaults.object(forKey: Keys.socialDiscoveryEnabled) as? Bool ?? false
        crossPlatformCacheReuseEnabled = defaults.object(forKey: Keys.crossPlatformCacheReuseEnabled) as? Bool ?? true
        cacheToLocalEnabled = defaults.object(forKey: Keys.cacheToLocalEnabled) as? Bool ?? true
        customAudioSourceOrderEnabled = defaults.object(forKey: Keys.customAudioSourceOrderEnabled) as? Bool ?? false
        audioSourceOrder = defaults.stringArray(forKey: Keys.audioSourceOrder) ?? []
        disabledAudioSourcePlatforms = Set(defaults.stringArray(forKey: Keys.disabledAudioSourcePlatforms) ?? [])
        customLyricsSourceOrderEnabled = defaults.object(forKey: Keys.customLyricsSourceOrderEnabled) as? Bool ?? false
        lyricsSourceOrder = defaults.stringArray(forKey: Keys.lyricsSourceOrder) ?? []
        disabledLyricsSources = Set(defaults.stringArray(forKey: Keys.disabledLyricsSources) ?? [])
        motionCoverDataSaverEnabled = defaults.object(forKey: Keys.motionCoverDataSaverEnabled) as? Bool ?? true
        alphabetIndexBarEnabled = defaults.object(forKey: Keys.alphabetIndexBarEnabled) as? Bool ?? true
        artistWordmarkLogoEnabled = defaults.object(forKey: Keys.artistWordmarkLogoEnabled) as? Bool ?? true
        artistBioAndLatestReleaseEnabled = defaults.object(forKey: Keys.artistBioAndLatestReleaseEnabled) as? Bool ?? true
        controlCenterMediaSuggestionsEnabled = defaults.object(forKey: Keys.controlCenterMediaSuggestionsEnabled) as? Bool ?? true
        desktopLyricsClickThrough = defaults.object(forKey: Keys.desktopLyricsClickThrough) as? Bool ?? false
        macTrackpadScrollAdjustEnabled = defaults.object(forKey: Keys.macTrackpadScrollAdjustEnabled) as? Bool ?? true
        macIndependentFullScreenPlayerEnabled = defaults.object(forKey: Keys.macIndependentFullScreenPlayerEnabled) as? Bool ?? true
        customDownloadDirectoryEnabled = defaults.object(forKey: Keys.customDownloadDirectoryEnabled) as? Bool ?? false
        customDownloadDirectoryPath = defaults.string(forKey: Keys.customDownloadDirectory)
        objectWillChange.send()
    }

    private init() {
        let defaults = UserDefaults.standard
        let storedQuality = defaults.string(forKey: Keys.quality).flatMap(AudioQuality.init) ?? .exhigh
        let storedHighest = defaults.bool(forKey: Keys.highestQuality)
        audioQuality = storedQuality
        alwaysHighestAudioQuality = storedHighest
        // Both networks start from the single preference older versions kept.
        let legacyLevel = PlaybackQualityLevel(quality: storedQuality, alwaysHighest: storedHighest)
        let wifiLevel = defaults.string(forKey: Keys.wifiQuality).flatMap(PlaybackQualityLevel.init) ?? legacyLevel
        wifiPlaybackQuality = wifiLevel
        cellularPlaybackQuality = defaults.string(forKey: Keys.cellularQuality).flatMap(PlaybackQualityLevel.init) ?? legacyLevel
        // The stored tier is whichever network was last active; start from the
        // Wi-Fi slider until the network monitor reports.
        if let quality = wifiLevel.quality {
            audioQuality = quality
            alwaysHighestAudioQuality = false
        } else {
            alwaysHighestAudioQuality = true
        }
        preferSpatialAudio = defaults.bool(forKey: Keys.preferSpatialAudio)
        playbackSourceMode = defaults.string(forKey: Keys.sourceMode).flatMap(PlaybackSourceMode.init) ?? .auto
        defaults.removeObject(forKey: Keys.autoPreferSource)
        downloadQuality = defaults.string(forKey: Keys.downloadQuality).flatMap(DownloadQuality.init) ?? .followPlayback
        unifiedMP3Download = defaults.object(forKey: Keys.unifiedMP3Download) as? Bool ?? true
        enableAudioCache = defaults.object(forKey: Keys.enableAudioCache) as? Bool ?? true
        // A size somebody chose stays chosen; the untouched default becomes automatic.
        audioCacheAutomatic = defaults.object(forKey: Keys.audioCacheAutomatic) as? Bool
            ?? (defaults.object(forKey: Keys.audioCacheSizeMB) as? Int).map { $0 == AudioCache.defaultMaximumSizeMB } ?? true
        let storedAudioCacheSizeMB = defaults.object(forKey: Keys.audioCacheSizeMB) as? Int
            ?? AudioCache.defaultMaximumSizeMB
        let normalizedAudioCacheSizeMB = Self.normalizedAudioCacheSizeMB(storedAudioCacheSizeMB)
        audioCacheSizeMB = normalizedAudioCacheSizeMB
        defaults.set(normalizedAudioCacheSizeMB, forKey: Keys.audioCacheSizeMB)
        appearance = defaults.string(forKey: Keys.appearance).flatMap(AppAppearance.init) ?? .auto
        defaults.removeObject(forKey: "settings.nowPlayingMode")
        showLyricsTranslation = defaults.object(forKey: Keys.showTranslation) as? Bool ?? true
        // Carry over the old on/off romaji toggle for anyone who had it on.
        let storedAnnotation = defaults.string(forKey: Keys.annotation).flatMap(LyricsAnnotation.init)
            ?? (defaults.bool(forKey: Keys.showRomaji) ? .romaji : .off)
        // Furigana no longer has a settings entry; keep only the romaji toggle.
        let annotation = storedAnnotation == .furigana ? LyricsAnnotation.off : storedAnnotation
        lyricsAnnotation = annotation
        defaults.set(annotation.rawValue, forKey: Keys.annotation)
        verbatimLyrics = defaults.object(forKey: Keys.verbatimLyrics) as? Bool ?? true
        Keys.legacySourceKeys.forEach(defaults.removeObject(forKey:))
        // Keep upstream update checks off by default in Studio builds.
        autoCheckUpdates = defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? false
        showDesktopLyrics = defaults.object(forKey: Keys.desktopLyrics) as? Bool ?? false
        let storedAutomix = defaults.object(forKey: Keys.automix) as? Bool ?? false
        automixEnabled = storedAutomix
        gaplessPlaybackEnabled = (defaults.object(forKey: Keys.gaplessPlaybackEnabled) as? Bool ?? false) && !storedAutomix
        let storedEnhanced = defaults.object(forKey: Keys.enhancedFeaturesEnabled) as? Bool ?? true
        enhancedFeaturesEnabled = storedEnhanced
        enhancedEasterEggUnlocked = defaults.object(forKey: Keys.enhancedEasterEggUnlocked) as? Bool ?? storedEnhanced
        embedAudioMetadataOnDownload = defaults.object(forKey: Keys.embedAudioMetadataOnDownload) as? Bool ?? true
        lockScreenFullScreenArtworkEnabled = defaults.object(forKey: Keys.lockScreenFullScreenArtworkEnabled) as? Bool ?? true
        unifiedPlaybackControlsEnabled = defaults.object(forKey: Keys.unifiedPlaybackControlsEnabled) as? Bool ?? true
        lockScreenLiveActivityControlsEnabled = defaults.object(forKey: Keys.lockScreenLiveActivityControlsEnabled) as? Bool ?? false
        lockScreenLeftActionStyle = defaults.string(forKey: Keys.lockScreenLeftActionStyle)
            .flatMap(LockScreenLeftActionStyle.init) ?? .likeAndModeMenu
        detailMotionCoversEnabled = defaults.object(forKey: Keys.detailMotionCoversEnabled) as? Bool ?? true
        safariBarScrollCollapseEnabled = defaults.object(forKey: Keys.safariBarScrollCollapseEnabled) as? Bool ?? true
        let legacyAutoDriving = defaults.object(forKey: Keys.autoDrivingModeOnBluetooth) as? Bool ?? true
        if let rawTrigger = defaults.string(forKey: Keys.bluetoothDrivingTriggerMode),
           let parsedTrigger = BluetoothDrivingTriggerMode(rawValue: rawTrigger) {
            bluetoothDrivingTriggerMode = parsedTrigger
        } else {
            bluetoothDrivingTriggerMode = legacyAutoDriving ? .carDevicesOnly : .manualOnly
        }
        if let data = defaults.data(forKey: Keys.bluetoothDeviceClassifications),
           let decoded = try? JSONDecoder().decode([String: BluetoothDeviceKind].self, from: data) {
            bluetoothDeviceClassifications = decoded
        } else {
            bluetoothDeviceClassifications = [:]
        }
        knownBluetoothDevices = defaults.stringArray(forKey: Keys.knownBluetoothDevices) ?? []
        carPlayNowPlayingLyricsEnabled = defaults.object(forKey: Keys.carPlayNowPlayingLyricsEnabled) as? Bool ?? true
        localAudioLibraryEnabled = defaults.object(forKey: Keys.localAudioLibraryEnabled) as? Bool ?? false
        localPlaylistsEnabled = defaults.object(forKey: Keys.localPlaylistsEnabled) as? Bool ?? false
        showRecentCollectionsSection = defaults.object(forKey: Keys.showRecentCollectionsSection) as? Bool ?? false
        showLibraryPlaylistsSection = defaults.object(forKey: Keys.showLibraryPlaylistsSection) as? Bool ?? true
        showLibraryPodcastsSection = defaults.object(forKey: Keys.showLibraryPodcastsSection) as? Bool ?? true
        showLibraryAlbumsSection = defaults.object(forKey: Keys.showLibraryAlbumsSection) as? Bool ?? true
        remoteAnnouncementsEnabled = defaults.object(forKey: Keys.remoteAnnouncementsEnabled) as? Bool ?? true
        lyricsTapMiniCoverReturnsToCover = defaults.object(forKey: Keys.lyricsTapMiniCoverReturnsToCover) as? Bool ?? true
        iPhoneLastNowPlayingShowsLyrics = defaults.object(forKey: Keys.iPhoneLastNowPlayingShowsLyrics) as? Bool ?? false
        appleMusicBarShowSearchTab = defaults.object(forKey: Keys.appleMusicBarShowSearchTab) as? Bool ?? false
        safariBarShowSearchButton = defaults.object(forKey: Keys.safariBarShowSearchButton) as? Bool ?? false
        socialDiscoveryEnabled = defaults.object(forKey: Keys.socialDiscoveryEnabled) as? Bool ?? false
        crossPlatformCacheReuseEnabled = defaults.object(forKey: Keys.crossPlatformCacheReuseEnabled) as? Bool ?? true
        cacheToLocalEnabled = defaults.object(forKey: Keys.cacheToLocalEnabled) as? Bool ?? true
        customAudioSourceOrderEnabled = defaults.object(forKey: Keys.customAudioSourceOrderEnabled) as? Bool ?? false
        audioSourceOrder = defaults.stringArray(forKey: Keys.audioSourceOrder) ?? []
        disabledAudioSourcePlatforms = Set(defaults.stringArray(forKey: Keys.disabledAudioSourcePlatforms) ?? [])
        customLyricsSourceOrderEnabled = defaults.object(forKey: Keys.customLyricsSourceOrderEnabled) as? Bool ?? false
        lyricsSourceOrder = defaults.stringArray(forKey: Keys.lyricsSourceOrder) ?? []
        disabledLyricsSources = Set(defaults.stringArray(forKey: Keys.disabledLyricsSources) ?? [])
        motionCoverDataSaverEnabled = defaults.object(forKey: Keys.motionCoverDataSaverEnabled) as? Bool ?? true
        alphabetIndexBarEnabled = defaults.object(forKey: Keys.alphabetIndexBarEnabled) as? Bool ?? true
        artistWordmarkLogoEnabled = defaults.object(forKey: Keys.artistWordmarkLogoEnabled) as? Bool ?? true
        artistBioAndLatestReleaseEnabled = defaults.object(forKey: Keys.artistBioAndLatestReleaseEnabled) as? Bool ?? true
        controlCenterMediaSuggestionsEnabled = defaults.object(forKey: Keys.controlCenterMediaSuggestionsEnabled) as? Bool ?? true
        desktopLyricsClickThrough = defaults.object(forKey: Keys.desktopLyricsClickThrough) as? Bool ?? false
        macTrackpadScrollAdjustEnabled = defaults.object(forKey: Keys.macTrackpadScrollAdjustEnabled) as? Bool ?? true
        macIndependentFullScreenPlayerEnabled = defaults.object(forKey: Keys.macIndependentFullScreenPlayerEnabled) as? Bool ?? true
        customDownloadDirectoryEnabled = defaults.object(forKey: Keys.customDownloadDirectoryEnabled) as? Bool ?? false
        customDownloadDirectoryPath = defaults.string(forKey: Keys.customDownloadDirectory)
        appleMusicBarLiveLyricsEnabled = defaults.object(forKey: Keys.appleMusicBarLiveLyricsEnabled) as? Bool ?? false
        bottomBarLiveLyricColorPreset = defaults.string(forKey: Keys.bottomBarLiveLyricColorPreset)
            .flatMap(BottomBarLyricColorPreset.init(rawValue:)) ?? .accent
        if let savedHex = defaults.string(forKey: Keys.bottomBarLiveLyricCustomHex),
           BottomBarLyricColorPreset.parseHexRGB(savedHex) != nil {
            bottomBarLiveLyricCustomHex = savedHex
        } else {
            bottomBarLiveLyricCustomHex = "#FF6B81"
        }
        appleMusicBarSymmetricCollapse = defaults.object(forKey: Keys.appleMusicBarSymmetricCollapse) as? Bool ?? true
        preferHighestQualityOverSpeed = defaults.object(forKey: Keys.preferHighestQualityOverSpeed) as? Bool ?? true
        mvFeatureEnabled = defaults.object(forKey: Keys.mvFeatureEnabled) as? Bool ?? false
        cinemaCustomURL = defaults.string(forKey: Keys.cinemaCustomURL) ?? ""
        mvAsDynamicBackgroundEnabled = defaults.object(forKey: Keys.mvAsDynamicBackgroundEnabled) as? Bool ?? false
        mvPreferredQuality = defaults.string(forKey: Keys.mvPreferredQuality).flatMap(MVPreferredQuality.init) ?? .p1080
        mvPresentationStyle = defaults.string(forKey: Keys.mvPresentationStyle).flatMap(MVPresentationStyle.init) ?? .embedded
        mvAudioSourceMode = defaults.string(forKey: Keys.mvAudioSourceMode).flatMap(MVAudioSourceMode.init) ?? .followTrackAudio
        mvSyncWithLyricsAndProgress = defaults.object(forKey: Keys.mvSyncWithLyricsAndProgress) as? Bool ?? true
        mvAutoFollowNextTrack = defaults.object(forKey: Keys.mvAutoFollowNextTrack) as? Bool ?? false
        autoPlayOnLaunchEnabled = defaults.object(forKey: Keys.autoPlayOnLaunchEnabled) as? Bool ?? false
        lockPortraitLyricsControls = defaults.object(forKey: Keys.lockPortraitLyricsControls) as? Bool ?? false
        chorusHighlightStyle = defaults.string(forKey: Keys.chorusHighlightStyle).flatMap(ChorusHighlightStyle.init) ?? .classicRed
        hideHomePlaylistsAndRadios = defaults.object(forKey: Keys.hideHomePlaylistsAndRadios) as? Bool ?? false
        syncLikeToAllSignedInPlatforms = defaults.object(forKey: Keys.syncLikeToAllSignedInPlatforms) as? Bool ?? false
        settingsAccountSectionExpanded = defaults.object(forKey: Keys.settingsAccountSectionExpanded) as? Bool ?? false
        aiStemsEnabled = defaults.object(forKey: Keys.aiStemsEnabled) as? Bool ?? false
        aiStemsFloatingButtonEnabled = defaults.object(forKey: Keys.aiStemsFloatingButtonEnabled) as? Bool ?? false
        if let rawTransition = defaults.string(forKey: Keys.coverTransitionStyle),
           let parsedTransition = CoverTransitionStyle(rawValue: rawTransition) {
            coverTransitionStyle = parsedTransition
        } else if defaults.bool(forKey: Keys.coverRippleTransitionEnabled) {
            coverTransitionStyle = .ripple
        } else {
            coverTransitionStyle = .normal
        }
        ripple2Strength = min(max(defaults.object(forKey: Keys.ripple2Strength) as? Double ?? 25, 5), 60)
        ripple2Density = min(max(defaults.object(forKey: Keys.ripple2Density) as? Double ?? 20, 5), 45)
        ripple2Duration = min(max(defaults.object(forKey: Keys.ripple2Duration) as? Double ?? 2.0, 0.6), 4.0)
        ripple2Softness = min(max(defaults.object(forKey: Keys.ripple2Softness) as? Double ?? 100, 20), 240)
        lockScreenFaceFramingEnabled = defaults.object(forKey: Keys.lockScreenFaceFramingEnabled) as? Bool ?? true
        motionCoverFallbackBreathingEnabled = defaults.object(forKey: Keys.motionCoverFallbackBreathingEnabled) as? Bool ?? true
        aggregateRoamingEnabled = defaults.object(forKey: Keys.aggregateRoamingEnabled) as? Bool ?? true
        aggregateRoamingProviders = defaults.stringArray(forKey: Keys.aggregateRoamingProviders) ?? []
        aggregateRoamingModes = (defaults.dictionary(forKey: Keys.aggregateRoamingModes) as? [String: String]) ?? [:]
        if let selData = defaults.data(forKey: Keys.aggregateRoamingSelections),
           let decoded = try? JSONDecoder().decode([String: [String]].self, from: selData) {
            aggregateRoamingSelections = decoded
        } else {
            aggregateRoamingSelections = [:]
        }
        if let wtData = defaults.data(forKey: Keys.aggregateRoamingWeights),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: wtData) {
            aggregateRoamingWeights = decoded
        } else {
            aggregateRoamingWeights = [:]
        }
        aggregateRoamingTasteBoostEnabled = defaults.object(forKey: Keys.aggregateRoamingTasteBoostEnabled) as? Bool ?? true
        preferOriginPlatformSource = defaults.object(forKey: Keys.preferOriginPlatformSource) as? Bool ?? false
        duetLyricsRightAligned = defaults.object(forKey: Keys.duetLyricsRightAligned) as? Bool ?? true
        titleMarqueeEnabled = defaults.object(forKey: Keys.titleMarqueeEnabled) as? Bool ?? true
        compactIPhoneTrackSubtitle = defaults.object(forKey: Keys.compactIPhoneTrackSubtitle) as? Bool ?? true
        wifiPrefetchCount = min(max(defaults.object(forKey: Keys.wifiPrefetchCount) as? Int ?? 2, 0), 5)
        cellularPrefetchCount = min(max(defaults.object(forKey: Keys.cellularPrefetchCount) as? Int ?? 0, 0), 3)
        homeSnapshotCacheEnabled = defaults.object(forKey: Keys.homeSnapshotCacheEnabled) as? Bool ?? true
        iPadLastSidePanelRaw = defaults.string(forKey: Keys.iPadLastSidePanelRaw) ?? ""
        separateSearchTabEnabled = defaults.object(forKey: Keys.separateSearchTabEnabled) as? Bool ?? false
        loudnessCompensationEnabled = defaults.object(forKey: Keys.loudnessCompensation) as? Bool ?? true
        Keys.legacyAutoMixKeys.forEach { key in
            if key != Keys.loudnessCompensation { defaults.removeObject(forKey: key) }
        }
        motionCoverEnabled = defaults.bool(forKey: Keys.motionCover)
        #if os(iOS)
        keepNowPlayingAwake = defaults.bool(forKey: Keys.keepNowPlayingAwake)
        if !defaults.bool(forKey: Keys.mixWithOtherAppsMigratedV2) {
            defaults.set(true, forKey: Keys.mixWithOtherAppsMigratedV2)
            defaults.set(true, forKey: Keys.mixWithOtherApps)
            mixWithOtherApps = true
        } else {
            mixWithOtherApps = defaults.object(forKey: Keys.mixWithOtherApps) as? Bool ?? true
        }
        shakeToRotate = defaults.bool(forKey: Keys.shakeToRotate)
        #endif
        desktopLyricsCentered = defaults.object(forKey: Keys.desktopLyricsCentered) as? Bool ?? false
        wideCoverFlowEnabled = defaults.object(forKey: Keys.wideCoverFlowEnabled) as? Bool ?? true
        showMainWindowAmbientBackground = defaults.bool(forKey: Keys.mainWindowAmbientBackground)
        let storedAmbientBackgroundIntensity = defaults.object(
            forKey: Keys.mainWindowAmbientBackgroundIntensity
        ) as? Double ?? 1
        mainWindowAmbientBackgroundIntensity = min(
            max(storedAmbientBackgroundIntensity, Self.mainWindowAmbientBackgroundIntensityRange.lowerBound),
            Self.mainWindowAmbientBackgroundIntensityRange.upperBound
        )
        showInAppVolumeControl = defaults.object(forKey: Keys.showInAppVolumeControl) as? Bool ?? true
        if !defaults.bool(forKey: Keys.volumeSyncMigratedV164) {
            defaults.set(true, forKey: Keys.volumeSyncMigratedV164)
            defaults.set(false, forKey: Keys.preferSystemVolumeHUD)
            preferSystemVolumeHUD = false
        } else {
            preferSystemVolumeHUD = defaults.object(forKey: Keys.preferSystemVolumeHUD) as? Bool ?? false
        }
        platformCloudSyncEnabled = defaults.object(forKey: Keys.platformCloudSyncEnabled) as? Bool ?? true
        tapArtworkToToggleLyrics = defaults.object(forKey: Keys.tapArtworkToToggleLyrics) as? Bool ?? false
        hiddenLibraryPlaylistIDs = Set(defaults.stringArray(forKey: Keys.hiddenLibraryPlaylistIDs) ?? [])
        hiddenLibraryPodcastIDs = Set((defaults.array(forKey: Keys.hiddenLibraryPodcastIDs) as? [Int]) ?? [])
        enforceBluetoothCarControl = defaults.object(forKey: Keys.enforceBluetoothCarControl) as? Bool ?? true
        autoSkipUnplayableInBackground = defaults.object(forKey: Keys.autoSkipUnplayableInBackground) as? Bool ?? true
        backgroundTransitionKeepAlive = defaults.object(forKey: Keys.backgroundTransitionKeepAlive) as? Bool ?? true
        autoDrivingModeOnBluetooth = defaults.object(forKey: Keys.autoDrivingModeOnBluetooth) as? Bool ?? true
        drivingModeHideLyrics = defaults.object(forKey: Keys.drivingModeHideLyrics) as? Bool ?? true
        drivingModeKeepAwake = defaults.object(forKey: Keys.drivingModeKeepAwake) as? Bool ?? true
        carLyricOffset = (defaults.object(forKey: Keys.carLyricOffset) as? Double).flatMap { $0.isFinite ? min(5, max(-2, $0)) : nil }
        lockScreenLyricOffset = (defaults.object(forKey: Keys.lockScreenLyricOffset) as? Double).flatMap { $0.isFinite ? min(3, max(-2, $0)) : nil }
        let storedBluetoothLyrics = defaults.object(forKey: Keys.bluetoothDeviceLyricsEnabled) as? Bool
            ?? defaults.object(forKey: Keys.carBluetoothLyricsEnabled) as? Bool
            ?? false
        bluetoothDeviceLyricsEnabled = storedBluetoothLyrics
        carBluetoothLyricsEnabled = storedBluetoothLyrics
        carBluetoothLyricsMode = defaults.string(forKey: Keys.carBluetoothLyricsMode).flatMap(CarBluetoothLyricsMode.init) ?? .title
        #if os(iOS)
        lockScreenLyricsEnabled = defaults.object(forKey: Keys.lockScreenLyricsEnabled) as? Bool ?? true
        if !defaults.bool(forKey: Keys.lockScreenCoverLyricsMigratedV2) {
            defaults.set(true, forKey: Keys.lockScreenCoverLyricsMigratedV2)
            defaults.set(false, forKey: Keys.lockScreenCoverLyricsEnabled)
            lockScreenCoverLyricsEnabled = false
        } else {
            lockScreenCoverLyricsEnabled = defaults.object(forKey: Keys.lockScreenCoverLyricsEnabled) as? Bool ?? false
        }
        #else
        lockScreenLyricsEnabled = defaults.object(forKey: Keys.lockScreenLyricsEnabled) as? Bool ?? false
        lockScreenCoverLyricsEnabled = defaults.object(forKey: Keys.lockScreenCoverLyricsEnabled) as? Bool ?? false
        #endif
        lockScreenLyricsMode = defaults.string(forKey: Keys.lockScreenLyricsMode).flatMap(CarBluetoothLyricsMode.init) ?? .artist
        let storedSafariBar = defaults.object(forKey: Keys.safariCompactBottomBar) as? Bool ?? false
        safariCompactBottomBar = storedSafariBar
        if let rawStyle = defaults.string(forKey: Keys.iosBottomBarStyle) {
            if let parsedStyle = IOSBottomBarStyle(rawValue: rawStyle) {
                iosBottomBarStyle = parsedStyle
            } else if rawStyle == "heartbeatExpandable" {
                iosBottomBarStyle = .appleMusicCollapsible
                defaults.set(IOSBottomBarStyle.appleMusicCollapsible.rawValue, forKey: Keys.iosBottomBarStyle)
            } else {
                iosBottomBarStyle = .native
            }
        } else {
            iosBottomBarStyle = storedSafariBar ? .safariCompact : .native
        }
        #if os(iOS)
        dynamicIslandPullDownEnabled = defaults.object(forKey: Keys.dynamicIslandPullDownEnabled) as? Bool ?? true
        #else
        dynamicIslandPullDownEnabled = defaults.object(forKey: Keys.dynamicIslandPullDownEnabled) as? Bool ?? false
        #endif
        listeningStatsEnabled = defaults.object(forKey: Keys.listeningStatsEnabled) as? Bool ?? true
        compactFeaturedCards = defaults.object(forKey: Keys.compactFeaturedCards) as? Bool ?? false
        featuredCardOrder = defaults.stringArray(forKey: Keys.featuredCardOrder) ?? []
        let storedAuthor = defaults.string(forKey: Keys.reportPosterAuthorName)?.trimmingCharacters(in: .whitespacesAndNewlines)
        reportPosterAuthorName = (storedAuthor?.isEmpty == false) ? storedAuthor! : "7obu"
        let storedShareSig = defaults.string(forKey: Keys.lyricShareCustomSignature)
        lyricShareCustomSignature = storedShareSig ?? "7obu"
        defaults.set(true, forKey: Keys.lyricShareShowBrandBadge)
        foliaKineticLyricsEnabled = defaults.object(forKey: Keys.foliaKineticLyricsEnabled) as? Bool ?? false
        foliaStageModeRaw = defaults.string(forKey: Keys.foliaStageMode) ?? "diorama"
        foliaBackgroundModeRaw = defaults.string(forKey: Keys.foliaBackgroundMode) ?? "latent"
        let storedImmersiveHide = defaults.object(forKey: Keys.foliaImmersiveAutoHideSeconds) as? Int ?? 15
        foliaImmersiveAutoHideSeconds = Self.normalizedFoliaImmersiveAutoHideSeconds(storedImmersiveHide)
        foliaExternalDisplayEnabled = defaults.object(forKey: Keys.foliaExternalDisplayEnabled) as? Bool ?? true
        carAutoInterconnectEnabled = defaults.object(forKey: Keys.carAutoInterconnectEnabled) as? Bool ?? true
        carPlayDynamicLyricsPromptEnabled = defaults.object(forKey: Keys.carPlayDynamicLyricsPromptEnabled) as? Bool ?? true
        directLikeToTrackPlatform = defaults.object(forKey: Keys.directLikeToTrackPlatform) as? Bool ?? true
        lowPowerMode = defaults.object(forKey: Keys.lowPowerMode) as? Bool ?? false
        collapsedLibraryProviders = Set(defaults.stringArray(forKey: Keys.collapsedLibraryProviders) ?? [])
        mergedCollectionEnabled = defaults.object(forKey: Keys.mergedCollectionEnabled) as? Bool ?? true
        mergedCollectionIncludeAllLiked = defaults.object(forKey: Keys.mergedCollectionIncludeAllLiked) as? Bool ?? true
        mergedCollectionDedupSameSong = defaults.object(forKey: Keys.mergedCollectionDedupSameSong) as? Bool ?? true
        mergedCollectionSortModeRaw = defaults.string(forKey: Keys.mergedCollectionSortMode) ?? "interleaved"
        chorusPreviewModeEnabled = defaults.object(forKey: Keys.chorusPreviewModeEnabled) as? Bool ?? false
        let storedChorusDur = defaults.object(forKey: Keys.chorusPreviewDurationSeconds) as? Int ?? 30
        chorusPreviewDurationSeconds = Self.normalizedChorusPreviewDurationSeconds(storedChorusDur)
        chorusPreviewScopeRaw = defaults.string(forKey: Keys.chorusPreviewScope) ?? "all"
        let storedAutoFullscreen = defaults.object(forKey: Keys.lyricsAutoFullscreenSeconds) as? Int ?? 15
        lyricsAutoFullscreenSeconds = Self.normalizedLyricsAutoFullscreenSeconds(storedAutoFullscreen)
        autoResumeOnHeadphonesReconnect = defaults.object(forKey: Keys.autoResumeOnHeadphonesReconnect) as? Bool ?? true
        if let rawActionItems = defaults.stringArray(forKey: Keys.playerActionBarItems) {
            var decoded = PlayerActionBarItem.decoded(from: rawActionItems)
            if !defaults.bool(forKey: Keys.mvActionBarMigratedV1) {
                if !decoded.contains(.mv) {
                    decoded.append(.mv)
                }
                defaults.set(true, forKey: Keys.mvActionBarMigratedV1)
                defaults.set(decoded.map(\.rawValue), forKey: Keys.playerActionBarItems)
            }
            playerActionBarItems = decoded
        } else {
            defaults.set(true, forKey: Keys.mvActionBarMigratedV1)
            playerActionBarItems = PlayerActionBarItem.defaultItems
        }
        AudioSpectrum.shared.setPowerSaverBypass(lowPowerMode || !enhancedFeaturesEnabled)
    }
}

extension Notification.Name {
    static let codaLowPowerModeChanged = Notification.Name("coda.lowPowerModeChanged")
    static let codaCarPlayDidConnect = Notification.Name("coda.carPlayDidConnect")
    static let codaMediaSuggestionsPreferenceChanged = Notification.Name("coda.mediaSuggestionsPreferenceChanged")
    static let codaCarPlaySettingsChanged = Notification.Name("coda.carPlaySettingsChanged")
    static let codaEnhancedFeaturesChanged = Notification.Name("coda.enhancedFeaturesChanged")
    static let codaAIStemsEnabledChanged = Notification.Name("coda.aiStemsEnabledChanged")
}

/// Pure policy governing smart audio coexistence with third-party apps (Douyin, Bilibili,
/// WeChat voice, Safari videos, games) while preserving Lock Screen, Control Center, and
/// Dynamic Island playback controls.
enum AudioInterruptionRecoveryPolicy {
    /// Covers system phone calls, third-party VoIP calls (WeChat/QQ), and voice messages
    /// even when the interrupting app omits `.shouldResume` upon deactivation (up to 30 min).
    static let maxImplicitAutoResumeSeconds: TimeInterval = 1800
    static let requiredSilentWatcherTicks: Int = 2

    static func shouldReclaimNowPlaying(
        smartCoexistence: Bool,
        hasCurrentTrack: Bool,
        otherAudioPlaying: Bool,
        isAudioSessionInterrupted: Bool = false,
        isAppActive: Bool = true,
        hasVoiceMicRoute: Bool = false
    ) -> Bool {
        guard smartCoexistence,
              hasCurrentTrack,
              isAppActive,
              !otherAudioPlaying,
              !isAudioSessionInterrupted,
              !hasVoiceMicRoute else { return false }
        return true
    }

    static func shouldTreatRemotePauseAsEarRemoval(
        autoResumeEnabled: Bool,
        isHeadphonePort: Bool,
        isCarDevice: Bool
    ) -> Bool {
        guard autoResumeEnabled, isHeadphonePort, !isCarDevice else { return false }
        return true
    }

    static func shouldAutoResume(
        smartCoexistence: Bool,
        wasPlayingBeforeInterruption: Bool,
        hasShouldResumeOption: Bool,
        interruptionDuration: TimeInterval,
        otherAudioPlaying: Bool
    ) -> Bool {
        guard wasPlayingBeforeInterruption, !otherAudioPlaying else { return false }
        if hasShouldResumeOption { return true }
        guard interruptionDuration >= 0 else { return false }
        if interruptionDuration <= 30 { return true }
        guard smartCoexistence else { return false }
        return interruptionDuration <= maxImplicitAutoResumeSeconds
    }

    /// Preserves `wasPlayingBeforeInterruption = true` when iOS delivers both
    /// `AVAudioSession.interruptionNotification(.began)` and
    /// `AVAudioSession.silenceSecondaryAudioHintNotification(.begin)` back-to-back,
    /// OR when a second voice interruption starts during a pending recovery window
    /// (e.g. consecutive short WeChat voice messages) before playback has resumed.
    static func resolveWasPlayingOnBegin(
        currentlyPlaying: Bool,
        previouslyPlayingBeforeInterruption: Bool,
        alreadyInterruptedOrSilenced: Bool,
        hasPendingRecovery: Bool = false
    ) -> Bool {
        if currentlyPlaying { return true }
        return previouslyPlayingBeforeInterruption && (alreadyInterruptedOrSilenced || hasPendingRecovery)
    }

    /// Watcher fallback ONLY recovers when another media app was genuinely observed outputting audio
    /// (`sawOtherAudioActive == true`, i.e. `isOtherAudioPlaying` transitioned `true -> false`)
    /// and then stayed silent for `requiredSilentWatcherTicks` with no voice mic or silence hint active.
    /// When `sawOtherAudioActive == false` (e.g. WeChat/QQ voice message recording, phone call,
    /// Siri, dictation where `isOtherAudioPlaying` stays `false`), the watcher MUST stay silent
    /// while `isAudioSessionInterrupted == true` so Coda never hijacks or cuts off the user's
    /// microphone recording mid-sentence.
    static func shouldTriggerWatcherRecovery(
        consecutiveSilentTicks: Int,
        otherAudioPlaying: Bool,
        smartCoexistence: Bool,
        sawOtherAudioActive: Bool = true,
        isAudioSessionInterrupted: Bool = false,
        hasVoiceMicRoute: Bool = false,
        secondaryAudioShouldBeSilenced: Bool = false,
        allowMediaStoppedWhileInterrupted: Bool = false
    ) -> Bool {
        guard smartCoexistence,
              sawOtherAudioActive,
              !otherAudioPlaying,
              !hasVoiceMicRoute,
              !secondaryAudioShouldBeSilenced else {
            return false
        }
        if isAudioSessionInterrupted {
            guard allowMediaStoppedWhileInterrupted else { return false }
            // Require an extra silent confirmation tick when the interrupting media app omitted `.ended`.
            return consecutiveSilentTicks >= requiredSilentWatcherTicks + 1
        }
        return consecutiveSilentTicks >= requiredSilentWatcherTicks
    }
}

/// Pure, concurrency-safe background task ownership tracker that binds each
/// background assertion (`Token`) to its specific async task `ownerID`, so a
/// cancelled old task's `defer` or late expiration handler can never cancel or
/// end a newer task's background assertion, and every started token is ended
/// at most once (zero leaks).
struct OwnedBackgroundTaskTracker<Token: Hashable> {
    struct Entry: Equatable {
        let ownerID: UUID
        let token: Token
    }

    private(set) var current: Entry?
    private(set) var activeTokens: Set<Token> = []

    /// Begins tracking `token` for `ownerID`, returning any prior active token
    /// that should be ended immediately (never leaving an orphan).
    mutating func begin(ownerID: UUID, token: Token) -> Token? {
        let previous = current?.token
        if let previous, previous != token {
            activeTokens.remove(previous)
        }
        current = Entry(ownerID: ownerID, token: token)
        activeTokens.insert(token)
        return previous == token ? nil : previous
    }

    /// Finishes the assertion belonging specifically to `ownerID` / `token`.
    /// Returns the token to end with the OS if and only if it has not been ended yet.
    /// Never clears `current` if a newer `ownerID` now owns the slot.
    mutating func finish(ownerID: UUID, token: Token) -> Token? {
        if current?.ownerID == ownerID {
            current = nil
        }
        guard activeTokens.remove(token) != nil else { return nil }
        return token
    }

    /// Cancels the currently active owner (if any) and returns its token to end.
    mutating func cancelCurrent() -> (ownerID: UUID, token: Token)? {
        guard let entry = current else { return nil }
        current = nil
        guard activeTokens.remove(entry.token) != nil else { return nil }
        return (entry.ownerID, entry.token)
    }

    /// Checks whether an OS expiration callback still belongs to the live task.
    func isCurrent(ownerID: UUID) -> Bool {
        current?.ownerID == ownerID
    }
}

/// Pure policy preventing Coda from ever stealing or blocking iOS microphone sessions
/// (WeChat/QQ voice messages, voice-to-text input, system keyboard dictation, phone calls, Siri)
/// whether music is paused, idle, or playing in the background.
enum AudioSessionActivationPolicy {
    enum RouteChangeKind: Equatable {
        case newDeviceAvailable
        case oldDeviceUnavailable
        case categoryChange
        case override
        case other
    }

    /// Reacting to `.categoryChange` or `.override` by calling `setCategory(.playback)` + `setActive(true)`
    /// immediately hijacks WeChat/QQ/dictation `.playAndRecord` microphone sessions even when Coda is paused.
    static func shouldReactivateOnRouteChange(
        kind: RouteChangeKind,
        isPlaying: Bool,
        isInterrupted: Bool,
        hasVoiceMicRoute: Bool
    ) -> Bool {
        guard kind == .newDeviceAvailable else { return false }
        return isPlaying && !isInterrupted && !hasVoiceMicRoute
    }

    /// Deactivate the iOS audio session cleanly when entering background while not playing
    /// (unless temporarily paused by headphone ear-detection or waiting for interruption auto-resume).
    static func shouldDeactivateOnBackground(
        isPlaying: Bool,
        hasPendingHeadphoneAutoResume: Bool,
        hasPendingInterruptionRecovery: Bool = false
    ) -> Bool {
        !isPlaying && !hasPendingHeadphoneAutoResume && !hasPendingInterruptionRecovery
    }

    /// Automatic car/Bluetooth metadata refreshes may only re-activate `AVAudioSession` while
    /// actively playing and uninterrupted; user-initiated refreshes require foreground and no active mic route.
    static func shouldActivateOnCarRefresh(
        userInitiated: Bool,
        isPlaying: Bool,
        isInterrupted: Bool,
        isAppActive: Bool,
        hasVoiceMicRoute: Bool
    ) -> Bool {
        guard !isInterrupted, !hasVoiceMicRoute else { return false }
        if userInitiated {
            return isAppActive
        }
        return isPlaying
    }

    /// Guard interruption-end resumption against active secondary-audio silence hints or active voice-mic routes.
    static func shouldResumeAfterInterruptionEnd(
        smartCoexistence: Bool,
        wasPlayingBeforeInterruption: Bool,
        hasShouldResumeOption: Bool,
        interruptionDuration: TimeInterval,
        otherAudioPlaying: Bool,
        secondaryAudioShouldBeSilenced: Bool,
        hasVoiceMicRoute: Bool
    ) -> Bool {
        guard !secondaryAudioShouldBeSilenced, !hasVoiceMicRoute else { return false }
        return AudioInterruptionRecoveryPolicy.shouldAutoResume(
            smartCoexistence: smartCoexistence,
            wasPlayingBeforeInterruption: wasPlayingBeforeInterruption,
            hasShouldResumeOption: hasShouldResumeOption,
            interruptionDuration: interruptionDuration,
            otherAudioPlaying: otherAudioPlaying
        )
    }
}

enum PlaybackClockPolicy {
    static func samplingIntervalMilliseconds(
        isPlaying: Bool,
        isForegroundActive: Bool,
        isPlayerSurfaceVisible: Bool,
        hasVerbatimLyrics: Bool,
        lowPowerMode: Bool
    ) -> Int {
        guard isPlaying else { return 1000 }
        guard isForegroundActive else { return 1000 }
        guard isPlayerSurfaceVisible else { return 250 }
        if !lowPowerMode && hasVerbatimLyrics {
            return 40
        }
        return 120
    }
}

/// Pure policy governing automatic resume when AirPods / Bluetooth / wired headphones
/// are worn back or reconnected after playback paused due to removing/disconnecting them.
enum HeadphoneAutoResumePolicy {
    /// Maximum time after taking headphones off during which putting them back on resumes automatically (15 min).
    static let maxAutoResumeWindowSeconds: TimeInterval = 900

    static func shouldTreatRemotePauseAsEarRemoval(
        autoResumeEnabled: Bool,
        isHeadphonePort: Bool,
        isCarDevice: Bool
    ) -> Bool {
        guard autoResumeEnabled, isHeadphonePort, !isCarDevice else { return false }
        return true
    }

    static func shouldAutoResume(
        enabled: Bool,
        pausedByHeadphoneRemovalAt: Date?,
        now: Date = Date(),
        hasCurrentTrack: Bool,
        isPlaying: Bool,
        isHeadphoneRoute: Bool,
        otherAudioPlaying: Bool
    ) -> Bool {
        guard enabled,
              hasCurrentTrack,
              !isPlaying,
              isHeadphoneRoute,
              !otherAudioPlaying,
              let pausedAt = pausedByHeadphoneRemovalAt else { return false }
        let elapsed = now.timeIntervalSince(pausedAt)
        return elapsed >= 0 && elapsed <= maxAutoResumeWindowSeconds
    }
}

/// Customizable items available for the Now Playing bottom action/utility bar.
/// Users can add, remove, and drag-reorder any combination in Settings.
enum PlayerActionBarItem: String, CaseIterable, Identifiable, Codable, Sendable {
    case chorus
    case folia
    case driving
    case comments
    case queue
    case lyrics
    case audioStudio
    case karaoke
    case sleepTimer
    case similarSongs
    case lyricShare
    case playbackSpeed
    case abLoop
    case download
    case addToPlaylist
    case mv
    case transition

    var id: String { rawValue }

    /// Familiar default toolbar (7 items: 6 core controls + scrollable MV button at slot 7).
    static let defaultItems: [PlayerActionBarItem] = [
        .chorus, .folia, .driving, .comments, .queue, .lyrics, .mv,
    ]

    var shortTitle: String {
        switch self {
        case .chorus: return "高潮直达"
        case .folia: return "Folia 动态歌词"
        case .driving: return "车载驾驶模式"
        case .comments: return "歌曲评论"
        case .queue: return "待播清单"
        case .lyrics: return "经典歌词"
        case .audioStudio: return "专业音效"
        case .karaoke: return "K 歌房"
        case .sleepTimer: return "睡眠定时"
        case .similarSongs: return "相似歌曲"
        case .lyricShare: return "歌词分享"
        case .playbackSpeed: return "倍速"
        case .abLoop: return "A-B 循环"
        case .download: return "一键下载"
        case .addToPlaylist: return "收藏到歌单"
        case .mv: return "播放 MV"
        case .transition: return "歌曲过渡"
        }
    }

    var title: String {
        switch self {
        case .chorus: return "高潮直达 / 速听"
        case .folia: return "Folia 动态歌词"
        case .driving: return "车载驾驶模式"
        case .comments: return "歌曲评论"
        case .queue: return "待播清单 / 历史"
        case .lyrics: return "经典歌词"
        case .audioStudio: return "专业音效 / EQ"
        case .karaoke: return "K 歌房"
        case .sleepTimer: return "睡眠定时"
        case .similarSongs: return "相似歌曲"
        case .lyricShare: return "歌词分享卡片"
        case .playbackSpeed: return "倍速调节"
        case .abLoop: return "A-B 片段循环"
        case .download: return "一键下载"
        case .addToPlaylist: return "收藏到歌单"
        case .mv: return "播放 MV"
        case .transition: return "歌曲过渡"
        }
    }

    var subtitle: String {
        switch self {
        case .chorus: return "短按跳高潮，长按/右键开启高潮速听连播"
        case .folia: return "一键开启或关闭 19 套离线动态歌词舞台"
        case .driving: return "大字大按钮防误触驾驶模式"
        case .comments: return "查看当前歌曲热门评论"
        case .queue: return "查看待播队列、定位歌曲与播放历史"
        case .lyrics: return "在专辑封面与滚动歌词之间快速切换"
        case .audioStudio: return "一键打开 39 套音效预设、10 段 EQ 与升降调"
        case .karaoke: return "立即进入当前歌曲的 K 歌录音房"
        case .sleepTimer: return "快捷设置倒计时或本曲播完停止"
        case .similarSongs: return "发现同风格曲目，试听不打断歌词页"
        case .lyricShare: return "将当前歌词渲染为 Folia 视觉分享长图"
        case .playbackSpeed: return "快捷切换 0.75x – 1.5x 变速不变调"
        case .abLoop: return "点选 A/B 两点自动复读练唱或扒谱"
        case .download: return "一键缓存离线播放（已下载绿色高亮）"
        case .addToPlaylist: return "快速将当前歌曲收入个人歌单"
        case .mv: return "点按直接开启嵌入/全屏 MV，长按一键切换模式与原声音轨"
        case .transition: return "快捷切换普通切歌、无间隙播放与 AutoMix 智能混音/交叉淡化"
        }
    }

    var systemImage: String {
        switch self {
        case .chorus: return "flame.fill"
        case .folia: return "sparkles.tv"
        case .driving: return "car.fill"
        case .comments: return "text.bubble"
        case .queue: return "list.bullet"
        case .lyrics: return "quote.bubble"
        case .audioStudio: return "slider.horizontal.3"
        case .karaoke: return "mic.fill"
        case .sleepTimer: return "moon.zzz.fill"
        case .similarSongs: return "sparkles"
        case .lyricShare: return "square.and.arrow.up"
        case .playbackSpeed: return CodaSymbols.playbackSpeed
        case .abLoop: return "repeat.1.circle"
        case .download: return "arrow.down.circle"
        case .addToPlaylist: return "text.badge.plus"
        case .mv: return "play.tv"
        case .transition: return "arrow.triangle.merge"
        }
    }

    /// Deduplicates while preserving order; falls back to defaults if empty so the user is never stranded.
    static func normalized(_ items: [PlayerActionBarItem]) -> [PlayerActionBarItem] {
        var seen: Set<PlayerActionBarItem> = []
        var result: [PlayerActionBarItem] = []
        for item in items where seen.insert(item).inserted {
            result.append(item)
        }
        return result.isEmpty ? defaultItems : result
    }

    static func decoded(from rawValues: [String]) -> [PlayerActionBarItem] {
        let parsed = rawValues.compactMap(PlayerActionBarItem.init(rawValue:))
        return normalized(parsed)
    }

    /// Single source of truth for the buttons actually rendered in both `NowPlayingView`
    /// and the `PlayerActionBarSettingsPage` live preview.
    /// - When `mvFeatureEnabled == false`, `.mv` is hidden while kept in the user's saved selection.
    /// - If the user selected ONLY `.mv` and MV is turned off, temporarily falls back to `[.queue]`
    ///   without mutating the saved preference so turning MV back on restores their exact selection.
    static func visibleItems(
        from selected: [PlayerActionBarItem],
        enhancedFeaturesEnabled: Bool,
        mvFeatureEnabled: Bool
    ) -> [PlayerActionBarItem] {
        guard enhancedFeaturesEnabled else {
            return [.comments, .queue, .lyrics]
        }
        let filtered = normalized(selected).filter { $0 != .mv || mvFeatureEnabled }
        return filtered.isEmpty ? [.queue] : filtered
    }
}

/// Four semantic groups used in the `PlayerActionBarAddSheet` picker.
enum PlayerActionBarGroup: String, CaseIterable, Identifiable, Sendable {
    case playbackCar
    case lyricsVideo
    case audioPractice
    case discoverCollect

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playbackCar: return "播放与车载"
        case .lyricsVideo: return "歌词与视频"
        case .audioPractice: return "音效与练唱"
        case .discoverCollect: return "发现与收藏"
        }
    }

    var items: [PlayerActionBarItem] {
        switch self {
        case .playbackCar: return [.chorus, .queue, .sleepTimer, .transition, .driving]
        case .lyricsVideo: return [.lyrics, .folia, .lyricShare, .mv]
        case .audioPractice: return [.audioStudio, .karaoke, .playbackSpeed, .abLoop]
        case .discoverCollect: return [.comments, .similarSongs, .download, .addToPlaylist]
        }
    }
}

/// Stable keys for unified ordering of official music platforms and imported custom sources.
enum AudioSourcePreferenceKey {
    static func platform(_ provider: MusicProvider) -> String {
        "platform:\(provider.rawValue)"
    }

    static func custom(_ scriptID: String) -> String {
        "custom:\(scriptID)"
    }

    static func provider(from key: String) -> MusicProvider? {
        guard key.hasPrefix("platform:") else { return nil }
        return MusicProvider(rawValue: String(key.dropFirst("platform:".count)))
    }

    static func customID(from key: String) -> String? {
        guard key.hasPrefix("custom:") else { return nil }
        return String(key.dropFirst("custom:".count))
    }

    static func rank(for key: String, order: [String]) -> Int {
        order.firstIndex(of: key) ?? Int.max
    }
}
