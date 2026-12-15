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
        static let enforceBluetoothCarControl = "settings.enforceBluetoothCarControl"
        static let autoSkipUnplayableInBackground = "settings.autoSkipUnplayableInBackground"
        static let backgroundTransitionKeepAlive = "settings.backgroundTransitionKeepAlive"
        static let autoDrivingModeOnBluetooth = "settings.autoDrivingModeOnBluetooth"
        static let drivingModeHideLyrics = "settings.drivingModeHideLyrics"
        static let drivingModeKeepAwake = "settings.drivingModeKeepAwake"
        static let carLyricOffset = "settings.carLyricOffset"
        static let lockScreenLyricOffset = "settings.lockScreenLyricOffset"
        static let carBluetoothLyricsEnabled = "settings.carBluetoothLyricsEnabled"
        static let carBluetoothLyricsMode = "settings.carBluetoothLyricsMode"
        static let lockScreenLyricsEnabled = "settings.lockScreenLyricsEnabled"
        static let lockScreenLyricsMode = "settings.lockScreenLyricsMode"
        static let lockScreenCoverLyricsEnabled = "settings.lockScreenCoverLyricsEnabled"
        static let lockScreenCoverLyricsMigratedV2 = "settings.lockScreenCoverLyricsMigratedV2"
        static let safariCompactBottomBar = "settings.safariCompactBottomBar"
        static let dynamicIslandPullDownEnabled = "settings.dynamicIslandPullDownEnabled"
        static let listeningStatsEnabled = "settings.listeningStatsEnabled"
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

    /// Whether the current network is metered, so the cellular slider applies.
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
        guard !knowsNetwork || metered != usesCellularQuality else { return }
        let previous = activePlaybackQuality
        knowsNetwork = true
        usesCellularQuality = metered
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
    @Published private(set) var verbatimLyrics = true

    /// Floating desktop lyrics window (LyricsX-style).
    @Published var showDesktopLyrics: Bool {
        didSet { RunLog.setting("桌面歌词", oldValue, showDesktopLyrics); UserDefaults.standard.set(showDesktopLyrics, forKey: Keys.desktopLyrics) }
    }

    /// The AutoMix master switch (MeloX AutoMix, both platforms). Opt-in:
    /// AutoMix analyzes the upcoming track's audio, which costs CPU and,
    /// for streamed tracks, an extra download.
    @Published var automixEnabled: Bool {
        didSet {
            RunLog.setting("AutoMix", oldValue, automixEnabled)
            UserDefaults.standard.set(automixEnabled, forKey: Keys.automix)
            AudioStudioManager.shared.broadcast()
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
        didSet { RunLog.setting("动态封面", oldValue, motionCoverEnabled); UserDefaults.standard.set(motionCoverEnabled, forKey: Keys.motionCover) }
    }

    #if os(iOS)
    /// Keep the screen from auto-locking while the now-playing page is shown.
    @Published var keepNowPlayingAwake: Bool {
        didSet { RunLog.setting("播放页常亮", oldValue, keepNowPlayingAwake); UserDefaults.standard.set(keepNowPlayingAwake, forKey: Keys.keepNowPlayingAwake) }
    }

    /// Play alongside other apps' audio. The system does not treat a mixable
    /// app as the Now Playing app, so smart coexistence restores Now Playing once other apps stop.
    @Published var mixWithOtherApps: Bool {
        didSet { RunLog.setting("与其他应用同时播放", oldValue, mixWithOtherApps); UserDefaults.standard.set(mixWithOtherApps, forKey: Keys.mixWithOtherApps) }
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

    @Published var carBluetoothLyricsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(carBluetoothLyricsEnabled, forKey: Keys.carBluetoothLyricsEnabled)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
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
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    @Published var lockScreenLyricsMode: CarBluetoothLyricsMode {
        didSet {
            UserDefaults.standard.set(lockScreenLyricsMode.rawValue, forKey: Keys.lockScreenLyricsMode)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    @Published var lockScreenCoverLyricsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lockScreenCoverLyricsEnabled, forKey: Keys.lockScreenCoverLyricsEnabled)
            NowPlayingManager.shared.refreshBluetoothLyricsState(immediate: true)
        }
    }

    @Published var safariCompactBottomBar: Bool {
        didSet { UserDefaults.standard.set(safariCompactBottomBar, forKey: Keys.safariCompactBottomBar) }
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
            UserDefaults.standard.set(trimmed.isEmpty ? AppAboutInfo.customAccountHandle : trimmed, forKey: Keys.reportPosterAuthorName)
        }
    }

    var effectiveReportPosterAuthorName: String {
        let trimmed = reportPosterAuthorName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AppAboutInfo.customAccountHandle : trimmed
    }

    /// Editable custom author/signature text on exported Lyrics Share Cards (defaults to `91vrvd`).
    @Published var lyricShareCustomSignature: String {
        didSet {
            UserDefaults.standard.set(lyricShareCustomSignature, forKey: Keys.lyricShareCustomSignature)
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
            AudioSpectrum.shared.setPowerSaverBypass(lowPowerMode)
            AudioStudioManager.shared.broadcast()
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

    /// Retained for compatibility with existing views and older sync records.
    @Published private(set) var showMainWindowAmbientBackground = false

    /// Multiplier applied to the main interface's artwork tint.
    @Published var mainWindowAmbientBackgroundIntensity: Double {
        didSet {
            UserDefaults.standard.set(
                mainWindowAmbientBackgroundIntensity,
                forKey: Keys.mainWindowAmbientBackgroundIntensity
            )
        }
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
        defaults.set(true, forKey: Keys.verbatimLyrics)
        Keys.legacySourceKeys.forEach(defaults.removeObject(forKey:))
        // Keep upstream update checks off by default in Studio builds.
        autoCheckUpdates = defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? false
        showDesktopLyrics = defaults.object(forKey: Keys.desktopLyrics) as? Bool ?? false
        automixEnabled = defaults.object(forKey: Keys.automix) as? Bool ?? false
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
        defaults.set(false, forKey: Keys.mainWindowAmbientBackground)
        let storedAmbientBackgroundIntensity = defaults.object(
            forKey: Keys.mainWindowAmbientBackgroundIntensity
        ) as? Double ?? 1
        mainWindowAmbientBackgroundIntensity = min(
            max(storedAmbientBackgroundIntensity, Self.mainWindowAmbientBackgroundIntensityRange.lowerBound),
            Self.mainWindowAmbientBackgroundIntensityRange.upperBound
        )
        showInAppVolumeControl = defaults.object(forKey: Keys.showInAppVolumeControl) as? Bool ?? true
        preferSystemVolumeHUD = defaults.object(forKey: Keys.preferSystemVolumeHUD) as? Bool ?? true
        enforceBluetoothCarControl = defaults.object(forKey: Keys.enforceBluetoothCarControl) as? Bool ?? true
        autoSkipUnplayableInBackground = defaults.object(forKey: Keys.autoSkipUnplayableInBackground) as? Bool ?? true
        backgroundTransitionKeepAlive = defaults.object(forKey: Keys.backgroundTransitionKeepAlive) as? Bool ?? true
        autoDrivingModeOnBluetooth = defaults.object(forKey: Keys.autoDrivingModeOnBluetooth) as? Bool ?? true
        drivingModeHideLyrics = defaults.object(forKey: Keys.drivingModeHideLyrics) as? Bool ?? true
        drivingModeKeepAwake = defaults.object(forKey: Keys.drivingModeKeepAwake) as? Bool ?? true
        carLyricOffset = (defaults.object(forKey: Keys.carLyricOffset) as? Double).flatMap { $0.isFinite ? min(5, max(-2, $0)) : nil }
        lockScreenLyricOffset = (defaults.object(forKey: Keys.lockScreenLyricOffset) as? Double).flatMap { $0.isFinite ? min(3, max(-2, $0)) : nil }
        carBluetoothLyricsEnabled = defaults.object(forKey: Keys.carBluetoothLyricsEnabled) as? Bool ?? false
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
        safariCompactBottomBar = defaults.object(forKey: Keys.safariCompactBottomBar) as? Bool ?? false
        #if os(iOS)
        dynamicIslandPullDownEnabled = defaults.object(forKey: Keys.dynamicIslandPullDownEnabled) as? Bool ?? true
        #else
        dynamicIslandPullDownEnabled = defaults.object(forKey: Keys.dynamicIslandPullDownEnabled) as? Bool ?? false
        #endif
        listeningStatsEnabled = defaults.object(forKey: Keys.listeningStatsEnabled) as? Bool ?? true
        compactFeaturedCards = defaults.object(forKey: Keys.compactFeaturedCards) as? Bool ?? false
        featuredCardOrder = defaults.stringArray(forKey: Keys.featuredCardOrder) ?? []
        let storedAuthor = defaults.string(forKey: Keys.reportPosterAuthorName)?.trimmingCharacters(in: .whitespacesAndNewlines)
        reportPosterAuthorName = (storedAuthor?.isEmpty == false) ? storedAuthor! : AppAboutInfo.customAccountHandle
        let storedShareSig = defaults.string(forKey: Keys.lyricShareCustomSignature)
        lyricShareCustomSignature = storedShareSig ?? AppAboutInfo.customAccountHandle
        defaults.set(true, forKey: Keys.lyricShareShowBrandBadge)
        foliaKineticLyricsEnabled = defaults.object(forKey: Keys.foliaKineticLyricsEnabled) as? Bool ?? false
        foliaStageModeRaw = defaults.string(forKey: Keys.foliaStageMode) ?? "diorama"
        foliaBackgroundModeRaw = defaults.string(forKey: Keys.foliaBackgroundMode) ?? "latent"
        let storedImmersiveHide = defaults.object(forKey: Keys.foliaImmersiveAutoHideSeconds) as? Int ?? 15
        foliaImmersiveAutoHideSeconds = Self.normalizedFoliaImmersiveAutoHideSeconds(storedImmersiveHide)
        foliaExternalDisplayEnabled = defaults.object(forKey: Keys.foliaExternalDisplayEnabled) as? Bool ?? true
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
            playerActionBarItems = PlayerActionBarItem.decoded(from: rawActionItems)
        } else {
            playerActionBarItems = PlayerActionBarItem.defaultItems
        }
        AudioSpectrum.shared.setPowerSaverBypass(lowPowerMode)
    }
}

extension Notification.Name {
    static let codaLowPowerModeChanged = Notification.Name("coda.lowPowerModeChanged")
    static let codaCarPlayDidConnect = Notification.Name("coda.carPlayDidConnect")
}

/// Pure policy governing smart audio coexistence with third-party apps (Douyin, Bilibili,
/// WeChat voice, Safari videos, games) while preserving Lock Screen, Control Center, and
/// Dynamic Island playback controls.
enum AudioInterruptionRecoveryPolicy {
    static let maxImplicitAutoResumeSeconds: TimeInterval = 180
    static let requiredSilentWatcherTicks: Int = 2

    static func shouldReclaimNowPlaying(
        smartCoexistence: Bool,
        hasCurrentTrack: Bool,
        otherAudioPlaying: Bool
    ) -> Bool {
        guard smartCoexistence, hasCurrentTrack, !otherAudioPlaying else { return false }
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
        guard smartCoexistence else { return false }
        return interruptionDuration >= 0 && interruptionDuration <= maxImplicitAutoResumeSeconds
    }

    static func shouldTriggerWatcherRecovery(
        consecutiveSilentTicks: Int,
        otherAudioPlaying: Bool,
        smartCoexistence: Bool
    ) -> Bool {
        smartCoexistence && !otherAudioPlaying && consecutiveSilentTicks >= requiredSilentWatcherTicks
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
        guard isPlaying else { return 500 }
        guard isForegroundActive else { return 500 }
        guard isPlayerSurfaceVisible else { return 200 }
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

    var id: String { rawValue }

    /// Familiar default toolbar matching Coda Studio out of the box.
    static let defaultItems: [PlayerActionBarItem] = [
        .chorus, .folia, .driving, .comments, .queue, .lyrics,
    ]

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
        case .playbackSpeed: return "gauge.with.dots.needle.67percent"
        case .abLoop: return "repeat.1.circle"
        case .download: return "arrow.down.circle"
        case .addToPlaylist: return "text.badge.plus"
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
}
