import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Official 19-Mode Folia Stage Registry (chthollyphile/folia-major)

/// All 19 built-in kinetic lyric visualizers from `chthollyphile/folia-major`,
/// ordered identically to upstream `src/components/visualizer/*/entry.tsx`.
enum FoliaStageMode: String, CaseIterable, Identifiable, Sendable {
    case tune
    case sonnet
    case tempera
    case lumiere
    case hanabi
    case machi
    case nebbia
    case metaphor
    case classic
    case cadenza
    case partita
    case fume
    case tilt
    case claddagh
    case monet
    case pendolo
    case cappella
    case diorama
    case still

    var id: String { rawValue }

    var indexNumber: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }

    var badgeNumber: String {
        String(format: "%02d", indexNumber)
    }

    var shortName: String {
        switch self {
        case .tune: return "调谐"
        case .sonnet: return "商籁"
        case .tempera: return "凝彩"
        case .lumiere: return "绘光"
        case .hanabi: return "花火"
        case .machi: return "町景"
        case .nebbia: return "雾笺"
        case .metaphor: return "隐喻"
        case .classic: return "流光"
        case .cadenza: return "心象"
        case .partita: return "云阶"
        case .fume: return "浮名"
        case .tilt: return "倾诉"
        case .claddagh: return "回环"
        case .monet: return "莫奈"
        case .pendolo: return "时计"
        case .cappella: return "群唱"
        case .diorama: return "镜台"
        case .still: return "静止"
        }
    }

    var displayName: String {
        switch self {
        case .tune: return "调谐 · Tune"
        case .sonnet: return "商籁 · Sonnet"
        case .tempera: return "凝彩 · Tempera"
        case .lumiere: return "绘光 · Lumière"
        case .hanabi: return "花火 · Hanabi"
        case .machi: return "町景 · Machi"
        case .nebbia: return "雾笺 · Nebbia"
        case .metaphor: return "隐喻 · Metaphor"
        case .classic: return "流光 · Classic"
        case .cadenza: return "心象 · Cadenza"
        case .partita: return "云阶 · Partita"
        case .fume: return "浮名 · Fume"
        case .tilt: return "倾诉 · Tilt"
        case .claddagh: return "回环 · Claddagh"
        case .monet: return "莫奈 · Monet"
        case .pendolo: return "时计 · Pendolo"
        case .cappella: return "群唱 · Cappella"
        case .diorama: return "镜台 · Diorama"
        case .still: return "静止 · Still"
        }
    }

    var subtitle: String {
        switch self {
        case .tune: return "像素点阵与节拍合成器动态舞台"
        case .sonnet: return "电影镜头运动与高级动态平面排版"
        case .tempera: return "艺术海报色块拼贴与撞色构图"
        case .lumiere: return "光影投射与荧光流体轨迹"
        case .hanabi: return "烟火粒子随节拍逐词绽放"
        case .machi: return "城市取景框与漫游街景氛围"
        case .nebbia: return "雾气玻璃手写笔迹与雨滴消散"
        case .metaphor: return "诗意几何与极简文学排版"
        case .classic: return "经典流光居中呼吸与逐词点亮"
        case .cadenza: return "3D 透视心象舞台与纵深光束"
        case .partita: return "阶梯律动错落进场与辅助标线"
        case .fume: return "印刷质感纸面推拉运镜"
        case .tilt: return "倾斜切分构图与动态张力"
        case .claddagh: return "3D 倾斜椭圆轨道环形环绕"
        case .monet: return "印象派油画构图与封面浮影"
        case .pendolo: return "精密机械齿轮摆轮与表盘弧线"
        case .cappella: return "你唱我和往复聊天气泡与表情"
        case .diorama: return "Three.js 3D 纵深走廊舞台"
        case .still: return "极简静谧专注排版，更省电"
        }
    }

    var icon: String {
        switch self {
        case .tune: return "square.grid.3x3.topleft.filled"
        case .sonnet: return "film"
        case .tempera: return "paintpalette.fill"
        case .lumiere: return "rays"
        case .hanabi: return "sparkles"
        case .machi: return "viewfinder"
        case .nebbia: return "cloud.fog.fill"
        case .metaphor: return "quote.opening"
        case .classic: return "wand.and.stars"
        case .cadenza: return "light.beacon.max.fill"
        case .partita: return "text.alignleft"
        case .fume: return "doc.richtext"
        case .tilt: return CodaSymbols.foliaTiltStage
        case .claddagh: return "circle.dashed"
        case .monet: return "opticaldisc.fill"
        case .pendolo: return "gearshape.2.fill"
        case .cappella: return "bubble.left.and.bubble.right.fill"
        case .diorama: return "cube.transparent"
        case .still: return "moon.stars.fill"
        }
    }

    /// Resolves persisted raw values, gracefully migrating legacy Coda stage IDs.
    static func resolve(_ raw: String) -> FoliaStageMode {
        if let exact = FoliaStageMode(rawValue: raw) {
            return exact
        }
        switch raw {
        case "cantus": return .partita
        case "nimbus": return .classic
        default: return .diorama
        }
    }

    /// Maps keyboard digits 1-9 to the 9 signature stages for quick switching on macOS.
    private static let quickDigitModes: [FoliaStageMode] = [
        .diorama, .sonnet, .hanabi, .nebbia, .pendolo, .claddagh, .fume, .cappella, .classic
    ]

    static func fromDigitKey(_ key: Int) -> FoliaStageMode? {
        guard (1...quickDigitModes.count).contains(key) else { return nil }
        return quickDigitModes[key - 1]
    }
}

// MARK: - 6 Offline Folia Background Modes

enum FoliaBackgroundMode: String, CaseIterable, Identifiable, Sendable {
    case latent
    case transparent
    case common
    case monet
    case nomand
    case sora

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .latent: return "隐现"
        case .transparent: return "通透融合"
        case .common: return "通用"
        case .monet: return "莫奈"
        case .nomand: return "漫游"
        case .sora: return "星空"
        }
    }

    var displayName: String {
        switch self {
        case .latent: return "隐现 · Latent（流体光晕）"
        case .transparent: return "通透融合 · Coda（原生流体）"
        case .common: return "通用 · Common（几何氛围）"
        case .monet: return "莫奈 · Monet（油画笔触）"
        case .nomand: return "漫游 · Nomand（动态字符）"
        case .sora: return "星空 · Sora（静谧星野）"
        }
    }

    var icon: String {
        switch self {
        case .latent: return "aqi.medium"
        case .transparent: return "square.on.square.dashed"
        case .common: return "circle.hexagongrid"
        case .monet: return "paintbrush.pointed.fill"
        case .nomand: return "character.cursor.ibeam"
        case .sora: return "sparkles"
        }
    }

    static func resolve(_ raw: String) -> FoliaBackgroundMode {
        FoliaBackgroundMode(rawValue: raw) ?? .latent
    }
}

// MARK: - Power & Immersive Full-Screen State

/// Power & visibility gate deciding whether Folia animation frames actively tick.
enum FoliaKineticPolicy {
    static func shouldAnimate(
        enabled: Bool,
        isPlaying: Bool,
        isActive: Bool,
        lowPowerMode: Bool,
        reduceMotion: Bool,
        windowVisible: Bool
    ) -> Bool {
        enabled && isPlaying && isActive && !lowPowerMode && !reduceMotion && windowVisible
    }
}

/// Coordinates pure immersive full-screen mode for the seamless Folia stage on macOS & iOS.
@MainActor
final class FoliaStageFullScreenController: ObservableObject {
    static let shared = FoliaStageFullScreenController()
    @Published var isImmersive = false

    /// Backward-compatible alias for keyboard & window shortcuts.
    var isPresented: Bool {
        get { isImmersive }
        set { isImmersive = newValue }
    }

    func open() { isImmersive = true }
    func close() { isImmersive = false }
    func toggle() { isImmersive.toggle() }
}

// MARK: - Edge-to-Edge Seamless Full-Screen Folia Stage Container

/// Replaces the boxed split-column layout when `settings.foliaKineticLyricsEnabled` is ON,
/// taking over the entire `NowPlayingView` canvas seamlessly with two confirmed modes:
/// 1. Normal seamless mode (`!isImmersive`): full-bleed Folia stage + crisp top control pills +
///    always-visible ultra-slim translucent playback bar along the bottom.
/// 2. Pure immersive full-screen mode (`isImmersive`): ALL controls auto-fade out after 4s;
///    tap (iOS) or mouse move (macOS) reveals them temporarily.
struct FoliaSeamlessStageView: View {
    let palette: ArtworkColors
    let artworkImage: PlatformImage?
    let onCloseNowPlaying: () -> Void
    let onToggleDrivingMode: () -> Void

    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var fonts = LyricFontLibrary.shared
    @ObservedObject private var stageController = FoliaStageFullScreenController.shared
    @ObservedObject private var castServer = FoliaCastServer.shared
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared
    @ObservedObject private var windowVisibility = MainWindowVisibility.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum ActiveSheet: Identifiable {
        case stagePicker(focusBackground: Bool)
        case cast
        case share(LyricExcerpt)

        var id: String {
            switch self {
            case .stagePicker(let bg): return bg ? "stagePicker-bg" : "stagePicker-stage"
            case .cast: return "cast"
            case .share(let excerpt): return "share-\(excerpt.id)"
            }
        }
    }

    @State private var hudVisible = true
    @State private var hudGeneration = 0
    @State private var activeSheet: ActiveSheet?
    @State private var isDraggingProgress = false
    #if os(iOS)
    @State private var isAppInForeground = UIApplication.shared.applicationState != .background
    #endif
    #if os(macOS)
    @State private var lastHoverLocation: CGPoint?
    #endif

    private var stageMode: FoliaStageMode {
        FoliaStageMode.resolve(settings.foliaStageModeRaw)
    }

    private var backgroundMode: FoliaBackgroundMode {
        FoliaBackgroundMode.resolve(settings.foliaBackgroundModeRaw)
    }

    private var activeCustomFont: LyricFontLibrary.Face? {
        guard let selectedID = fonts.selection else { return nil }
        return fonts.faces.first { $0.id == selectedID }
    }

    private var isStageVisible: Bool {
        guard activeSheet == nil else { return false }
        #if os(iOS)
        // `@Environment(\.scenePhase)` can stay stuck at `.background`/`.inactive` inside
        // iOS 16 `OverFullScreenCover`, so track real UIApplication foreground notifications instead.
        return player.showNowPlaying && isAppInForeground
        #else
        // Use `isOnScreen` (not `isVisible`) on macOS so a visible desktop window sitting
        // beside or behind another app never stalls Folia lyrics, while miniaturising pauses cleanly.
        return player.showNowPlaying && scenePhase != .background && windowVisibility.isOnScreen
        #endif
    }

    private var staticMode: Bool {
        reduceMotion || settings.lowPowerMode
    }

    private var controlsShown: Bool {
        !stageController.isImmersive || hudVisible
    }

    var body: some View {
        GeometryReader { geo in
            let isCompact = geo.size.width < 600

            ZStack {
                // Full-bleed authentic Folia 19-mode + 6-background WebKit renderer (100% offline).
                FoliaStageWebView(
                    mode: stageMode,
                    backgroundMode: backgroundMode,
                    track: player.currentTrack,
                    lyrics: player.lyrics,
                    palette: palette,
                    artworkImage: artworkImage,
                    showTranslation: settings.showLyricsTranslation,
                    showRomaji: settings.lyricsAnnotation == .romaji,
                    customFont: activeCustomFont,
                    staticMode: staticMode,
                    lowPower: settings.lowPowerMode,
                    isPlaying: player.isPlaying,
                    isVisible: isStageVisible,
                    onSeek: { time in
                        player.seek(to: time)
                    },
                    onLongPressLyric: { lineIndex in
                        openLyricShare(preferredIndex: lineIndex)
                    },
                    onTapStage: {
                        handleStageTap()
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    LinearGradient(
                        colors: [palette.primary.opacity(0.72), palette.secondary.opacity(0.96)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .ignoresSafeArea()

                // Top floating frosted pills + Bottom ultra-slim translucent playback bar.
                VStack(spacing: 0) {
                    topControlBar(isCompact: isCompact)
                        .padding(.top, topBarInset(safeArea: geo.safeAreaInsets.top, isLandscape: geo.size.width > geo.size.height))
                        .padding(.horizontal, isCompact ? 14 : 24)
                        .opacity(controlsShown ? 1 : 0)
                        .offset(y: controlsShown ? 0 : -14)
                        .allowsHitTesting(controlsShown)

                    Spacer(minLength: 0)

                    bottomSlimPlaybackBar(isCompact: isCompact)
                        .padding(.horizontal, isCompact ? 14 : 28)
                        .padding(.bottom, bottomBarInset(safeArea: geo.safeAreaInsets.bottom, isCompact: isCompact))
                        .opacity(controlsShown ? 1 : 0)
                        .offset(y: controlsShown ? 0 : 18)
                        .allowsHitTesting(controlsShown)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .animation(.easeInOut(duration: 0.28), value: controlsShown)
            }
            .frame(width: geo.size.width)
            #if os(macOS)
            .onContinuousHover { phase in
                guard stageController.isImmersive else {
                    lastHoverLocation = nil
                    return
                }
                switch phase {
                case .active(let location):
                    if let prev = lastHoverLocation {
                        let dist = hypot(location.x - prev.x, location.y - prev.y)
                        guard dist > 10 else { return }
                    }
                    lastHoverLocation = location
                    bumpImmersiveHUD()
                case .ended:
                    lastHoverLocation = nil
                }
            }
            #endif
        }
        #if os(iOS)
        .statusBarHidden(stageController.isImmersive)
        .persistentSystemOverlays(stageController.isImmersive ? .hidden : .automatic)
        #endif
        .onChange(of: stageController.isImmersive) { immersive in
            if immersive {
                // Entering full-screen immersive hides ALL controls immediately.
                #if os(macOS)
                lastHoverLocation = nil
                #endif
                hudGeneration &+= 1
                withAnimation(.easeInOut(duration: 0.22)) {
                    hudVisible = false
                }
            } else {
                hudGeneration &+= 1
                withAnimation(.easeInOut(duration: 0.22)) {
                    hudVisible = true
                }
            }
        }
        .onChange(of: settings.foliaImmersiveAutoHideSeconds) { _ in
            if stageController.isImmersive && hudVisible {
                hudGeneration &+= 1
            }
        }
        .task(id: hudGeneration) {
            guard stageController.isImmersive, hudVisible, !isDraggingProgress else { return }
            let delaySeconds = Double(SettingsManager.normalizedFoliaImmersiveAutoHideSeconds(settings.foliaImmersiveAutoHideSeconds))
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard !Task.isCancelled, stageController.isImmersive, !isDraggingProgress else { return }
            withAnimation(.easeInOut(duration: 0.32)) {
                hudVisible = false
            }
        }
        // Single unified `.sheet(item:)` prevents UIKit / iPadOS multi-sheet presentation
        // deadlocks and guarantees WebGL pauses cleanly while any modal is presented.
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .share(let excerpt):
                LyricShareStudio(excerpt: excerpt)
            case .cast:
                FoliaCastSheet()
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    #endif
            case .stagePicker(let focusBackground):
                #if os(iOS)
                FoliaStagePickerSheet(
                    selectedModeRaw: $settings.foliaStageModeRaw,
                    selectedBackgroundRaw: $settings.foliaBackgroundModeRaw,
                    focusBackground: focusBackground
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #else
                EmptyView()
                #endif
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            isAppInForeground = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            isAppInForeground = true
        }
        .onAppear {
            isAppInForeground = UIApplication.shared.applicationState != .background
        }
        #endif
        .onDisappear {
            stageController.isImmersive = false
        }
    }

    // MARK: - Top Control Pills (High-Contrast Dark Frosted Glass)

    private func topControlBar(isCompact: Bool) -> some View {
        HStack(spacing: isCompact ? 6 : 8) {
            // Dismiss NowPlaying button
            Button {
                stageController.isImmersive = false
                onCloseNowPlaying()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 32, height: 32)
                    .background(Color.black.opacity(0.46), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.20), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("收起播放页")
            .accessibilityLabel("收起播放页")

            Spacer(minLength: 4)

            // 19-Mode Stage Picker + One-Tap Next Theme Button (+ Background Picker on wide/long-press)
            #if os(iOS)
            Button {
                activeSheet = .stagePicker(focusBackground: false)
                bumpImmersiveHUD()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: stageMode.icon)
                        .font(.system(size: 11, weight: .semibold))
                    Text("\(stageMode.badgeNumber) · \(stageMode.shortName)")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.52), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.24), lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换 Folia 动态歌词舞台与背景")
            .accessibilityValue("\(stageMode.badgeNumber) · \(stageMode.shortName)")
            .accessibilityIdentifier("foliaStagePickerButton")

            // One-tap Next Theme button (replaces background-only tap in portrait; long-press still switches background directly)
            Button {
                cycleNextStageMode()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.forward.2")
                        .font(.system(size: 11, weight: .bold))
                    if !isCompact {
                        Text("下个主题")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompact ? 11 : 11)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.52), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.24), lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Section("快速切换舞台背景") {
                    ForEach(FoliaBackgroundMode.allCases) { bg in
                        Button {
                            settings.foliaBackgroundModeRaw = bg.rawValue
                            bumpImmersiveHUD()
                        } label: {
                            Label(
                                bg.displayName,
                                systemImage: backgroundMode == bg ? "checkmark" : bg.icon
                            )
                        }
                    }
                }
            }
            .accessibilityLabel("切换下一个 Folia 主题")
            .accessibilityIdentifier("foliaNextStageButton")

            if !isCompact {
                Button {
                    activeSheet = .stagePicker(focusBackground: true)
                    bumpImmersiveHUD()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: backgroundMode.icon)
                            .font(.system(size: 11, weight: .semibold))
                        Text("背景 · \(backgroundMode.shortName)")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.52), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.24), lineWidth: 0.75))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换舞台背景")
            }
            #else
            Menu {
                ForEach(FoliaStageMode.allCases) { mode in
                    Button {
                        settings.foliaStageModeRaw = mode.rawValue
                        bumpImmersiveHUD()
                    } label: {
                        Label(
                            "\(mode.badgeNumber) · \(mode.displayName)",
                            systemImage: stageMode == mode ? "checkmark" : mode.icon
                        )
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: stageMode.icon)
                        .font(.system(size: 11, weight: .semibold))
                    Text("\(stageMode.badgeNumber) · \(stageMode.shortName)")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
            }
            .menuStyle(.borderlessButton)
            .tint(.white)
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.50), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
            .help("切换原版 Folia 19 套动态歌词舞台")

            Button {
                cycleNextStageMode()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.forward.2")
                        .font(.system(size: 10.5, weight: .bold))
                    Text("下个主题")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.50), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("一键切换到下一个 Folia 舞台主题")
            .accessibilityLabel("切换下一个 Folia 主题")
            .accessibilityIdentifier("foliaNextStageButton")

            Menu {
                ForEach(FoliaBackgroundMode.allCases) { bg in
                    Button {
                        settings.foliaBackgroundModeRaw = bg.rawValue
                        bumpImmersiveHUD()
                    } label: {
                        Label(
                            bg.displayName,
                            systemImage: backgroundMode == bg ? "checkmark" : bg.icon
                        )
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: backgroundMode.icon)
                        .font(.system(size: 11, weight: .semibold))
                    Text("背景 · \(backgroundMode.shortName)")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
            }
            .menuStyle(.borderlessButton)
            .tint(.white)
            .fixedSize()
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.50), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
            .help("切换舞台背景样式（隐现 / 通透融合 / 通用 / 莫奈 / 漫游 / 星空）")
            #endif

            // Cast / Project Folia Stage to Nearby TV or LAN Display
            Button {
                activeSheet = .cast
                bumpImmersiveHUD()
            } label: {
                let activeCast = castServer.hasActiveProjection
                let waitingCast = castServer.isRunning && !activeCast
                HStack(spacing: 4) {
                    if waitingCast {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                    } else {
                        Image(systemName: activeCast ? "tv.and.mediabox.fill" : "tv.and.mediabox")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    if !isCompact || activeCast || waitingCast {
                        Text(activeCast
                             ? (castServer.connectedClientsCount > 0 ? "已投屏 \(castServer.connectedClientsCount)" : "镜像中")
                             : (waitingCast ? "待连接" : "投屏"))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompact && !activeCast && !waitingCast ? 9 : 11)
                .padding(.vertical, 6.5)
                .background(
                    (activeCast ? Theme.accent : Color.black.opacity(0.48)),
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(
                        waitingCast ? Color.orange.opacity(0.55) : .white.opacity(0.24),
                        lineWidth: 0.75
                    )
                )
            }
            .buttonStyle(.plain)
            .help(castServer.hasActiveProjection
                  ? "大屏已连接，点击管理 Folia 投屏"
                  : (castServer.isRunning ? "局域网投屏服务待连接（尚未投上屏），点击查看地址或关闭" : "投屏 Folia 动态歌词舞台到电视、平板或电脑大屏"))
            .accessibilityLabel("投屏 Folia 动态歌词舞台")

            // Pure Immersive Full-Screen Toggle
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    stageController.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: stageController.isImmersive
                          ? "arrow.down.right.and.arrow.up.left"
                          : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold))
                    if !isCompact || stageController.isImmersive {
                        Text(stageController.isImmersive ? "退出沉浸" : "全屏沉浸")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompact && !stageController.isImmersive ? 9 : 11)
                .padding(.vertical, 6.5)
                .background(
                    (stageController.isImmersive ? Theme.accent : Color.black.opacity(0.48)),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(.white.opacity(0.24), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help(stageController.isImmersive ? "退出全屏沉浸，恢复底部播控条" : "全屏沉浸播放，控件自动淡隐")

            #if os(macOS)
            if stageController.isImmersive {
                Button {
                    NSApp.keyWindow?.toggleFullScreen(nil)
                    bumpImmersiveHUD()
                } label: {
                    Image(systemName: "macwindow")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.black.opacity(0.48), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help("切换 macOS 窗口全屏")
            }
            #endif

            // Restore Classic Apple Music Layout (图一)
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    stageController.isImmersive = false
                    settings.foliaKineticLyricsEnabled = false
                    castServer.handleExitedFoliaView()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "text.justify.left")
                        .font(.system(size: 10.5, weight: .semibold))
                    if !isCompact {
                        Text("切回经典")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, isCompact ? 9 : 11)
                .padding(.vertical, 6.5)
                .background(Color.black.opacity(0.48), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .help("关闭动态歌词，切回经典左侧封面 + 右侧歌词布局")
            .accessibilityLabel("切回经典歌词布局")
        }
    }

    // MARK: - Bottom Ultra-Slim Translucent Playback Bar

    private func bottomSlimPlaybackBar(isCompact: Bool) -> some View {
        let track = player.currentTrack
        let liked = track.map { account.isLiked($0.id) } ?? false

        return VStack(spacing: 6) {
            // Isolated live-clock scrubber so progress updates smoothly at 4 Hz without
            // re-rendering the entire Folia WKWebView subtree.
            FoliaSlimProgressBar(
                clock: player.clock,
                trackID: track?.id,
                isVisible: isStageVisible,
                isDragging: $isDraggingProgress,
                onInteract: { bumpImmersiveHUD() }
            )
            .padding(.horizontal, 14)

            HStack(spacing: isCompact ? 10 : 14) {
                // Mini rounded cover
                Group {
                    if let artworkImage {
                        #if os(iOS)
                        Image(uiImage: artworkImage)
                            .resizable()
                            .scaledToFill()
                        #else
                        Image(nsImage: artworkImage)
                            .resizable()
                            .scaledToFill()
                        #endif
                    } else {
                        ZStack {
                            Color.white.opacity(0.14)
                            Image(systemName: "music.note")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 0.6))

                // Song title & artist
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(track?.name ?? "未在播放")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(track?.artistNames ?? "")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                        if !isCompact {
                            FoliaSlimClockText(clock: player.clock, isVisible: isStageVisible)
                        }
                    }
                }
                .frame(minWidth: isCompact ? 96 : nil, maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

                // Quick Chorus jump + Chorus Preview countdown button (🔥)
                if !isCompact, track != nil, player.duration > 10 {
                    let inChorus = chorusLocator.segment(for: track?.id)?.contains(player.livePlaybackTime) ?? false
                    let previewActive = chorusLocator.isPreviewCountdownActive
                    let previewOn = settings.chorusPreviewModeEnabled
                    let foliaFlameLabel = HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: previewActive ? 12 : 14, weight: .semibold))
                        if previewActive, let rem = chorusLocator.previewRemainingSeconds {
                            Text("\(rem)s")
                                .font(.caption2.weight(.bold).monospacedDigit())
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(previewActive ? .white : ((inChorus || previewOn) ? Theme.accent : .white.opacity(0.86)))
                    .padding(.horizontal, previewActive ? 7 : 0)
                    .frame(minWidth: 30, minHeight: 30)
                    .background(
                        previewActive ? Theme.accent.opacity(0.85) : Color.clear,
                        in: Capsule()
                    )
                    .contentShape(Capsule())

                    #if os(iOS)
                    Menu {
                        ChorusQuickMenuItems(player: player) {
                            bumpImmersiveHUD()
                        }
                    } label: {
                        foliaFlameLabel
                    } primaryAction: {
                        chorusLocator.jumpToChorus(in: player)
                        bumpImmersiveHUD()
                    }
                    .menuOrder(.fixed)
                    .accessibilityLabel("一键直达音乐高潮，长按打开高潮速听菜单")
                    #else
                    Button {
                        chorusLocator.jumpToChorus(in: player)
                        bumpImmersiveHUD()
                    } label: {
                        foliaFlameLabel
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        ChorusQuickMenuItems(player: player) {
                            bumpImmersiveHUD()
                        }
                    }
                    .help(previewActive ? "高潮速听连播中（点击重跳高潮，右键可切完整版或调时长）" : "一键直达音乐高潮（右键打开高潮速听菜单）")
                    .accessibilityLabel("一键直达音乐高潮")
                    #endif
                }

                // Like button (honors directLikeToTrackPlatform) — tucked into overflow menu on compact phones
                if !isCompact, let track {
                    Button {
                        Task { await account.toggleLike(track: track) }
                        bumpImmersiveHUD()
                    } label: {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(liked ? Theme.accent : .white.opacity(0.84))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .help(liked ? "取消喜欢" : "喜欢")
                }

                // Prev / Play-Pause / Next
                HStack(spacing: isCompact ? 10 : 14) {
                    Button {
                        player.previous()
                        bumpImmersiveHUD()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("上一首")

                    Button {
                        player.togglePlayPause()
                        bumpImmersiveHUD()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 36, height: 36)
                            .background(.white, in: Circle())
                            .shadow(color: .white.opacity(0.28), radius: 8, y: 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

                    Button {
                        player.next()
                        bumpImmersiveHUD()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("下一首")
                }

                // Quick driving mode trigger (🚗) & compact overflow menu on phones
                if isCompact {
                    Menu {
                        if track != nil, player.duration > 10 {
                            ChorusQuickMenuItems(player: player) {
                                bumpImmersiveHUD()
                            }
                            Divider()
                        }
                        if let track {
                            Button {
                                Task { await account.toggleLike(track: track) }
                                bumpImmersiveHUD()
                            } label: {
                                Label(liked ? "取消喜欢" : "喜欢", systemImage: liked ? "heart.fill" : "heart")
                            }
                        }
                        Button {
                            stageController.isImmersive = false
                            onToggleDrivingMode()
                        } label: {
                            Label("车载驾驶模式", systemImage: "car.fill")
                        }
                        if let lyrics = player.lyrics, !lyrics.isEmpty {
                            Button {
                                openLyricShare(preferredIndex: player.lyricsCursor.activeIndex ?? 0)
                            } label: {
                                Label("生成歌词分享卡片", systemImage: "square.and.arrow.up")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 30, height: 30)
                    }
                    .menuOrder(.fixed)
                    .accessibilityLabel("更多舞台操作")
                } else {
                    Button {
                        stageController.isImmersive = false
                        onToggleDrivingMode()
                    } label: {
                        Image(systemName: "car.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("切换到车载驾驶模式")
                    .accessibilityLabel("车载驾驶模式")

                    // Quick lyric share card trigger
                    if let lyrics = player.lyrics, !lyrics.isEmpty {
                        Button {
                            openLyricShare(preferredIndex: player.lyricsCursor.activeIndex ?? 0)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .frame(width: 30, height: 30)
                                .background(Color.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("生成歌词分享卡片（长按歌词也可呼出）")
                        .accessibilityLabel("生成歌词分享卡片")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .padding(.top, 6)
        .frame(maxWidth: isCompact ? .infinity : 760)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.10), Color.black.opacity(0.46)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.32), .white.opacity(0.10)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
        )
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
    }

    // MARK: - Helpers

    private func cycleNextStageMode() {
        let all = FoliaStageMode.allCases
        guard !all.isEmpty else { return }
        let currentIndex = all.firstIndex(of: stageMode) ?? 0
        let next = all[(currentIndex + 1) % all.count]
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        settings.foliaStageModeRaw = next.rawValue
        bumpImmersiveHUD()
        ToastCenter.shared.show("已切换主题：\(next.badgeNumber) · \(next.shortName)")
    }

    private func topBarInset(safeArea: CGFloat, isLandscape: Bool) -> CGFloat {
        #if os(iOS)
        // Clear both the Dynamic Island/status bar in portrait and the centered dismiss grabber pill in landscape.
        if UIDevice.current.userInterfaceIdiom == .pad {
            return 48
        }
        return isLandscape ? 26 : 34
        #else
        return 18
        #endif
    }

    private func bottomBarInset(safeArea: CGFloat, isCompact: Bool) -> CGFloat {
        #if os(iOS)
        return max(safeArea > 0 ? 6 : 14, isCompact ? 10 : 16)
        #else
        return 20
        #endif
    }

    private func handleStageTap() {
        guard stageController.isImmersive else { return }
        if hudVisible {
            withAnimation(.easeInOut(duration: 0.25)) {
                hudVisible = false
            }
        } else {
            bumpImmersiveHUD()
        }
    }

    private func bumpImmersiveHUD() {
        guard stageController.isImmersive else { return }
        if !hudVisible {
            withAnimation(.easeInOut(duration: 0.22)) {
                hudVisible = true
            }
        }
        hudGeneration &+= 1
    }

    private func openLyricShare(preferredIndex: Int) {
        guard let track = player.currentTrack,
              let lyrics = player.lyrics,
              !lyrics.lines.isEmpty else {
            ToastCenter.shared.show("当前歌曲暂无可分享的歌词")
            return
        }
        let fallbackIdx = player.lyricsCursor.activeIndex ?? 0
        let rawIdx = preferredIndex >= 0 ? preferredIndex : fallbackIdx
        let safeAnchor = min(max(0, rawIdx), lyrics.lines.count - 1)
        activeSheet = .share(LyricExcerpt(
            track: track,
            lines: lyrics.lines.map(\.text),
            anchor: safeAnchor
        ))
    }
}

// MARK: - Isolated Live-Clock Scrubber & Time Readout (Zero WKWebView Re-Renders)

private struct FoliaSlimProgressBar: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject var clock: PlaybackClock
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared
    let trackID: Int?
    let isVisible: Bool
    @Binding var isDragging: Bool
    let onInteract: () -> Void

    @State private var dragProgress: Double?
    @State private var tick: UInt = 0

    private var shouldTick: Bool {
        player.isPlaying && !isDragging && isVisible
    }

    var body: some View {
        let _ = tick
        let safeDuration = max(1, player.duration)
        let livePos = player.livePlaybackTime
        let currentPos = livePos.isFinite ? max(0, livePos) : max(0, clock.progress)
        let displayProgress = dragProgress ?? currentPos
        let fraction = min(1, max(0, displayProgress / safeDuration))

        GeometryReader { barGeo in
            let w = max(1, barGeo.size.width)
            let chorusRange = chorusLocator.segment(for: trackID)?.fractionRange(duration: safeDuration)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.20))
                    .frame(height: isDragging ? 5 : 3)
                if let chorusRange {
                    let startX = w * chorusRange.lowerBound
                    let spanW = max(5, w * (chorusRange.upperBound - chorusRange.lowerBound))
                    Capsule()
                        .fill(Theme.accent.opacity(0.75))
                        .frame(width: spanW, height: isDragging ? 5 : 3)
                        .offset(x: startX)
                    Circle()
                        .fill(.white)
                        .frame(width: 6, height: 6)
                        .overlay(Circle().stroke(Theme.accent, lineWidth: 1.3))
                        .offset(x: max(0, startX - 3))
                }
                Capsule()
                    .fill(.white.opacity(0.92))
                    .frame(width: w * fraction, height: isDragging ? 5 : 3)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        let pct = min(1, max(0, value.location.x / w))
                        dragProgress = pct * safeDuration
                        onInteract()
                    }
                    .onEnded { value in
                        let pct = min(1, max(0, value.location.x / w))
                        let target = pct * safeDuration
                        dragProgress = nil
                        isDragging = false
                        player.seek(to: target)
                        onInteract()
                    }
            )
        }
        .frame(height: 12)
        .task(id: shouldTick) {
            guard shouldTick else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                tick &+= 1
            }
        }
    }
}

private struct FoliaSlimClockText: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject var clock: PlaybackClock
    let isVisible: Bool
    @State private var tick: UInt = 0

    private var shouldTick: Bool {
        player.isPlaying && isVisible
    }

    var body: some View {
        let _ = tick
        let livePos = player.livePlaybackTime
        let pos = livePos.isFinite ? max(0, livePos) : max(0, clock.progress)
        Text("· \(Self.formatClock(pos)) / \(Self.formatClock(player.duration))")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
            .lineLimit(1)
            .task(id: shouldTick) {
                guard shouldTick else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }
                    tick &+= 1
                }
            }
    }

    private static func formatClock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

#if os(iOS)
// MARK: - Native iOS Sheet Picker (19 Stages + 6 Backgrounds)

/// Dedicated dark-frosted sheet picker on iOS, avoiding unreliable SwiftUI `Menu` hit-testing
/// over a full-screen `WKWebView` while displaying rich stage descriptions and checkmarks.
private struct FoliaStagePickerSheet: View {
    @Binding var selectedModeRaw: String
    @Binding var selectedBackgroundRaw: String
    var focusBackground: Bool = false
    @Environment(\.dismiss) private var dismiss

    private var activeMode: FoliaStageMode { FoliaStageMode.resolve(selectedModeRaw) }
    private var activeBg: FoliaBackgroundMode { FoliaBackgroundMode.resolve(selectedBackgroundRaw) }

    private static let legacyFriendlyModes: Set<FoliaStageMode> = [.still, .sonnet, .classic, .monet]

    var body: some View {
        NavigationStack {
            List {
                Section("舞台背景（6 套离线渲染）") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FoliaBackgroundMode.allCases) { bg in
                                let selected = bg == activeBg
                                Button {
                                    selectedBackgroundRaw = bg.rawValue
                                    if focusBackground {
                                        dismiss()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: bg.icon)
                                            .font(.caption.weight(.semibold))
                                        Text(bg.shortName)
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .foregroundStyle(selected ? .white : .primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        selected ? Theme.accent : Color.primary.opacity(0.08),
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }

                Section {
                    ForEach(FoliaStageMode.allCases) { mode in
                        let selected = mode == activeMode
                        let isLightweight = Self.legacyFriendlyModes.contains(mode)
                        Button {
                            selectedModeRaw = mode.rawValue
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: mode.icon)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(selected ? Theme.accent : .secondary)
                                    .frame(width: 28, height: 28)
                                    .background(
                                        (selected ? Theme.accent.opacity(0.16) : Color.primary.opacity(0.06)),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("\(mode.badgeNumber) · \(mode.displayName)")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        if isLightweight {
                                            Text("省电流畅")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.green)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(Color.green.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    Text(mode.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("原版 Folia 动态歌词舞台（19 套特效）")
                } footer: {
                    Text("提示：iPad 大屏与老机型已自动启用显存像素预算保护，开启「省电流畅」标签舞台可进一步降温降耗。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(focusBackground ? "Folia 舞台背景" : "Folia 舞台与背景")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
#endif
