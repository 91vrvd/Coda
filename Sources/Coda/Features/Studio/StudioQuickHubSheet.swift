import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Central presentation coordinator for Coda's Quick Plugin & Controls Hub,
/// triggered by a two-finger long press anywhere in the app (iOS) or the
/// top-left extension button in Settings (iOS & macOS).
@MainActor
final class StudioQuickHubController: ObservableObject {
    static let shared = StudioQuickHubController()
    @Published var isPresented = false

    func open() {
        isPresented = true
    }
}

#if os(iOS)
/// Window-level two-finger long-press recognizer (`numberOfTouchesRequired = 2`)
/// that never intercepts normal single-finger scrolling, taps, or swipes.
struct TwoFingerLongPressHost: UIViewRepresentable {
    let onTrigger: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTrigger: onTrigger)
    }

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        context.coordinator.onTrigger = onTrigger
        uiView.attachIfNeeded()
    }

    final class HostView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard let window, let coordinator else { return }
            coordinator.attach(to: window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTrigger: () -> Void
        private weak var attachedWindow: UIWindow?
        private var recognizer: UILongPressGestureRecognizer?

        init(onTrigger: @escaping () -> Void) {
            self.onTrigger = onTrigger
        }

        func attach(to window: UIWindow) {
            if attachedWindow === window, recognizer != nil { return }
            if let old = recognizer, let oldWindow = attachedWindow {
                oldWindow.removeGestureRecognizer(old)
            }
            let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            gesture.numberOfTouchesRequired = 2
            gesture.minimumPressDuration = 0.42
            gesture.allowableMovement = 24
            gesture.cancelsTouchesInView = false
            gesture.delaysTouchesBegan = false
            gesture.delaysTouchesEnded = false
            gesture.delegate = self
            window.addGestureRecognizer(gesture)
            attachedWindow = window
            recognizer = gesture
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began else { return }
            let feedback = UIImpactFeedbackGenerator(style: .medium)
            feedback.impactOccurred()
            onTrigger()
        }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
#endif

/// Unified Quick Plugin & Controls Hub accessible from any screen (two-finger long press)
/// or from Settings' top-left button.
struct StudioQuickHubSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var repos = SourceRepositorySubscriptions.shared
    @ObservedObject private var castServer = FoliaCastServer.shared

    @State private var activeModal: ModalDestination?

    private enum ModalDestination: String, Identifiable {
        case effects
        case tuning
        case accompaniment
        case karaoke
        case recognition
        case stats
        case sleepTimer
        case runLog
        case cast
        case actionBar

        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    #if os(iOS)
                    Toggle(isOn: $settings.safariCompactBottomBar) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Safari 风格极简胶囊底栏", systemImage: "capsule.portrait.bottomhalf.filled")
                            Text("竖屏底栏收成小胶囊：左推荐、右音乐库，中间上划进探索，左右滑切歌")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    Toggle(isOn: $settings.dynamicIslandPullDownEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("灵动岛长按悬浮播控与歌词", systemImage: "rectangle.topthird.inset.filled")
                            Text("长按顶部中间灵动岛区域，弹出悬浮窗切歌、拖动进度条并显示实时歌词")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            DynamicIslandHUDController.shared.open()
                        }
                    } label: {
                        Label("立即展开灵动岛悬浮播控", systemImage: "rectangle.expand.vertical")
                            .foregroundStyle(Theme.accent)
                    }
                    #endif

                    Toggle(isOn: $settings.foliaKineticLyricsEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Folia 动态歌词舞台（原版 19 套 + 6 套背景）", systemImage: "sparkles.tv")
                            Text("全屏无黑框无缝融合，支持常规极简底栏与全屏沉浸自动淡隐")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    if settings.foliaKineticLyricsEnabled {
                        Picker("动态歌词舞台", selection: $settings.foliaStageModeRaw) {
                            ForEach(FoliaStageMode.allCases) { mode in
                                Text("\(mode.badgeNumber) · \(mode.displayName)").tag(mode.rawValue)
                            }
                        }
                        Picker("舞台背景", selection: $settings.foliaBackgroundModeRaw) {
                            ForEach(FoliaBackgroundMode.allCases) { bg in
                                Text(bg.displayName).tag(bg.rawValue)
                            }
                        }
                        Picker("全屏沉浸自动隐藏", selection: $settings.foliaImmersiveAutoHideSeconds) {
                            ForEach(SettingsManager.foliaImmersiveAutoHideOptions, id: \.self) { sec in
                                Text(sec == 15 ? "\(sec) 秒（默认）" : "\(sec) 秒").tag(sec)
                            }
                        }
                    }

                    Button {
                        activeModal = .actionBar
                    } label: {
                        HStack {
                            Label("播放页功能栏自定义", systemImage: "square.grid.2x2")
                            Spacer()
                            Text("已选 \(settings.playerActionBarItems.count) 项")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        activeModal = .cast
                    } label: {
                        HStack {
                            Label("Folia 动态歌词大屏投屏", systemImage: "tv.and.mediabox")
                            Spacer()
                            if castServer.hasActiveProjection {
                                Text(castServer.connectedClientsCount > 0 ? "已投屏 \(castServer.connectedClientsCount) 台" : "屏幕镜像中")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                            } else if castServer.isRunning {
                                Text("待连接（未投上屏）")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Toggle(isOn: $settings.directLikeToTrackPlatform) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("点喜欢默认收藏到歌曲所属平台歌单", systemImage: "heart.circle")
                            Text("开启后点红心直接收藏到当前歌曲所属平台的「我喜欢的音乐」")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    Toggle(isOn: $settings.listeningStatsEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("听歌时长统计", systemImage: "chart.bar.xaxis")
                            Text("关闭后停止后台统计计时与写入，更省电")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    Toggle(isOn: $settings.compactFeaturedCards) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("专属精选推荐小方块模式", systemImage: "square.grid.2x2")
                            Text("将大卡片收成紧凑小方块一目了然，长按卡片可拖动排序")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    if !settings.featuredCardOrder.isEmpty {
                        Button {
                            settings.resetFeaturedCardOrder()
                            ToastCenter.shared.show("已恢复专属精选推荐默认排序")
                        } label: {
                            Label("恢复专属精选推荐默认排序", systemImage: "arrow.uturn.backward")
                        }
                    }
                } header: {
                    Text("极简交互与界面插件")
                }

                #if os(iOS)
                Section {
                    Toggle(isOn: $settings.lockScreenLyricsEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("锁屏与灵动岛文字歌词", systemImage: "quote.bubble")
                            Text("仅文字栏滚动歌词，不刷新封面；关闭则仅留原歌名与封面")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    Toggle(isOn: $settings.lockScreenCoverLyricsEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("锁屏封面三行歌词（独立开关）", systemImage: "photo.on.rectangle.angled")
                            Text("默认关闭防灵动岛封面频繁刷新；需要时可单独开启")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    Toggle(isOn: $settings.carBluetoothLyricsEnabled) {
                        Label("车载蓝牙歌词", systemImage: "car.fill")
                    }
                    .tint(Theme.accent)

                    Button {
                        player.refreshCarBluetoothNowPlaying()
                        ToastCenter.shared.show("已重新绑定锁屏、控制中心与灵动岛播放状态")
                    } label: {
                        Label("立即恢复锁屏 / 灵动岛播放显示", systemImage: "arrow.triangle.2.circlepath")
                            .foregroundStyle(Theme.accent)
                    }
                } header: {
                    Text("锁屏、灵动岛与车机")
                }
                #endif

                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        quickTile("专业音效", subtitle: studio.fxEnabled ? "已开启" : "原声直通", icon: "slider.vertical.3", tint: Theme.accent) {
                            activeModal = .effects
                        }
                        quickTile("升降调 / 调音", subtitle: studio.tuning.pitchSummary, icon: "tuningfork", tint: .orange) {
                            activeModal = .tuning
                        }
                        quickTile("音源优选", subtitle: (settings.usesCellularQuality ? settings.cellularPlaybackQuality : settings.wifiPlaybackQuality).title, icon: "waveform.badge.plus", tint: .purple) {
                            if let track = player.currentTrack {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    MeteredDownloadCenter.shared.playbackSourceRequest = DownloadSourceRequest(track: track)
                                }
                            } else {
                                ToastCenter.shared.show("请先播放一首歌曲后再打开音源优选")
                            }
                        }
                        quickTile("进入 K 歌房", subtitle: "伴奏 / 录音 / 混音", icon: "mic.fill", tint: .pink) {
                            if player.currentTrack != nil {
                                activeModal = .karaoke
                            } else {
                                ToastCenter.shared.show("请先播放一首歌曲")
                            }
                        }
                        quickTile("听歌识曲", subtitle: "全平台双引擎", icon: "waveform.badge.magnifyingglass", tint: .cyan) {
                            activeModal = .recognition
                        }
                        quickTile("听歌报告", subtitle: "时长统计 / 海报", icon: "chart.bar.fill", tint: .indigo) {
                            activeModal = .stats
                        }
                        quickTile("自定义定时", subtitle: "倒计时 / 指定时刻", icon: "moon.zzz.fill", tint: .teal) {
                            activeModal = .sleepTimer
                        }
                        quickTile(
                            settings.lowPowerMode ? "已开启省电" : "轻量省电",
                            subtitle: settings.lowPowerMode ? "点击恢复常规" : "降发热省电",
                            icon: settings.lowPowerMode ? "leaf.fill" : "leaf",
                            tint: .green
                        ) {
                            settings.lowPowerMode.toggle()
                            ToastCenter.shared.show(settings.lowPowerMode ? "已开启轻量省电模式" : "已关闭轻量省电模式")
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                } header: {
                    Text("快捷工具箱")
                }

                Section {
                    Button {
                        Task { await repos.refresh(force: true) }
                        ToastCenter.shared.show("正在手动检查 GitHub 音源仓库更新…")
                    } label: {
                        HStack {
                            Label("立即手动更新 GitHub 音源", systemImage: "arrow.clockwise.circle")
                            Spacer()
                            if repos.refreshing {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(repos.refreshing)

                    Button {
                        activeModal = .runLog
                    } label: {
                        Label("运行日志与性能诊断", systemImage: "doc.text.magnifyingglass")
                    }
                } header: {
                    Text("维护与诊断")
                } footer: {
                    Text("提示：任意界面双指长按，或点设置页左上角图标，可随时呼出本快捷插件面板。")
                }
            }
            .navigationTitle("快捷插件面板")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 540, minHeight: 540, idealHeight: 620)
        #endif
        .sheet(item: $activeModal) { dest in
            switch dest {
            case .effects:
                AudioStudioSheet(initialTab: .effects).environmentObject(player)
            case .tuning:
                AudioStudioSheet(initialTab: .tuning).environmentObject(player)
            case .accompaniment:
                AudioStudioSheet(initialTab: .accompaniment).environmentObject(player)
            case .karaoke:
                if let track = player.currentTrack {
                    KaraokeStudioView(track: track).environmentObject(player)
                }
            case .recognition:
                SongRecognitionSheet().environmentObject(player)
            case .stats:
                NavigationStack {
                    ListeningReportView(showsDoneButton: true)
                }
                #if os(macOS)
                .frame(minWidth: 680, minHeight: 620)
                #endif
            case .sleepTimer:
                CustomSleepTimerSheet(player: player)
            case .runLog:
                NavigationStack {
                    RunLogView(showsDoneButton: true)
                }
                #if os(macOS)
                .frame(minWidth: 580, minHeight: 540)
                #endif
            case .cast:
                FoliaCastSheet()
            case .actionBar:
                NavigationStack {
                    PlayerActionBarSettingsPage(showsDoneButton: true)
                }
                #if os(macOS)
                .frame(minWidth: 560, minHeight: 560)
                #endif
            }
        }
    }

    private func quickTile(
        _ title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
