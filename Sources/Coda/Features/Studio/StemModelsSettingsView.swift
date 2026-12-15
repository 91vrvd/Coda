import SwiftUI
import UniformTypeIdentifiers

/// Shared sheet presenter attached outside `Form` in `SettingsView` so iOS never
/// drops or crashes modal presentations when a `Form` section updates.
@MainActor
final class StudioSettingsPresentation: ObservableObject {
    enum Sheet: String, Identifiable {
        case audioStudio
        case modelManager
        case recordings
        case listeningStats
        case customSleepTimer
        case runLog
        case quickHub

        var id: String { rawValue }
    }

    @Published var activeSheet: Sheet?
}

struct StudioSettingsPresenter: ViewModifier {
    @ObservedObject var presentation: StudioSettingsPresentation
    @EnvironmentObject private var player: PlayerService

    func body(content: Content) -> some View {
        content
            .sheet(item: $presentation.activeSheet) { sheet in
                switch sheet {
                case .audioStudio:
                    AudioStudioSheet()
                        .environmentObject(player)
                case .modelManager:
                    NavigationStack {
                        StemModelsManagementPage()
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("完成") { presentation.activeSheet = nil }
                                }
                            }
                    }
                    #if os(macOS)
                    .frame(minWidth: 520, minHeight: 460)
                    #endif
                case .recordings:
                    NavigationStack {
                        KaraokeRecordingsListView()
                            .environmentObject(player)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("完成") { presentation.activeSheet = nil }
                                }
                            }
                    }
                    #if os(macOS)
                    .frame(minWidth: 520, minHeight: 460)
                    #endif
                case .listeningStats:
                    NavigationStack {
                        ListeningReportView(showsDoneButton: true)
                    }
                    #if os(macOS)
                    .frame(minWidth: 680, minHeight: 620)
                    #endif
                case .customSleepTimer:
                    CustomSleepTimerSheet(player: player)
                case .runLog:
                    NavigationStack {
                        RunLogView(showsDoneButton: true)
                    }
                    #if os(macOS)
                    .frame(minWidth: 580, minHeight: 540)
                    #endif
                case .quickHub:
                    StudioQuickHubSheet()
                        .environmentObject(player)
                }
            }
    }
}

/// Dedicated Performance, Battery Saver & Diagnostics section.
struct PerformancePowerSettingsSection: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject var presentation: StudioSettingsPresentation
    @ObservedObject private var logStore = RunLogStore.shared

    var body: some View {
        Section("性能、省电与诊断") {
            Toggle(isOn: $settings.lowPowerMode) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("轻量省电模式（降发热 / 降耗电）", systemImage: settings.lowPowerMode ? "leaf.fill" : "leaf")
                        .foregroundStyle(settings.lowPowerMode ? .green : .primary)
                    Text("开启后自动关闭 5 大耗电项：① 动态流体封面渲染（改静态渐变） ② 逐字歌词高频动画与行模糊 ③ 后台预下载缓存 ④ 实时音效/调音 DSP（切硬件直通） ⑤ 播放页与车载常亮。关闭后恢复原配置。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.green)

            Button {
                presentation.activeSheet = .runLog
            } label: {
                HStack {
                    Label("运行日志与性能诊断（查看 / 导出）", systemImage: "doc.text.magnifyingglass")
                    Spacer()
                    Text("\(logStore.entries.count) 条")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

/// Settings section + standalone management page for optional local CoreML AI
/// stem separation models, Audio Studio quick access, and Karaoke recordings.
struct AudioStudioSettingsSection: View {
    @ObservedObject var presentation: StudioSettingsPresentation
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var stemModels = StemModelManager.shared
    @ObservedObject private var recordings = KaraokeRecordingStore.shared
    @EnvironmentObject private var settings: SettingsManager

    var body: some View {
        Section("专业音效、AI 分轨与 K 歌") {
            Button {
                presentation.activeSheet = .audioStudio
            } label: {
                HStack {
                    Label("音效均衡器与专业调节", systemImage: "slider.horizontal.3")
                    Spacer()
                    Text(settings.lowPowerMode ? "省电暂挂" : (studio.fxEnabled ? "已开启" : "原声直通"))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(settings.lowPowerMode ? .green : (studio.fxEnabled ? Theme.accent : .secondary))
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            Button {
                presentation.activeSheet = .modelManager
            } label: {
                HStack {
                    Label("本地 AI 分轨模型（可选）", systemImage: "cpu")
                    Spacer()
                    Text(stemModels.activeInstalledModel != nil ? "已就绪" : "未下载")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(stemModels.activeInstalledModel != nil ? .green : .secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            Button {
                presentation.activeSheet = .recordings
            } label: {
                HStack {
                    Label("K 歌录音作品管理", systemImage: "mic.fill")
                    Spacer()
                    Text("\(recordings.recordings.count) 首")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

/// Settings sections for Volume controls, Listening Duration Stats, Custom Sleep Timer,
/// Car Bluetooth AVRCP reliability, Background Lock-Screen playback, and Driving Mode.
struct PlaybackConvenienceSettingsSection: View {
    @ObservedObject var presentation: StudioSettingsPresentation
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared
    @ObservedObject private var listeningLog = ListeningLog.shared
    @ObservedObject private var sleepTimer = PlayerService.shared.sleepTimer

    var body: some View {
        Section("音量、听歌统计与自定义定时") {
            Toggle(isOn: $settings.showInAppVolumeControl) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("应用内显示音量控制")
                    Text("在播放页与车载界面显示带「- / 滑块 / +」的音量调节栏")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            #if os(iOS)
            Toggle(isOn: $settings.preferSystemVolumeHUD) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("按物理键始终显示系统音量条")
                    Text("开启后应用内使用独立音量条，按 iPhone 音量键时系统音量条可正常弹出；关闭后滑块直接联动系统音量")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
            #endif

            Toggle(isOn: $settings.listeningStatsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("开启听歌时长统计")
                    Text("记录每日听歌时长、常听歌曲与常听歌手以生成报告；关闭后停止后台计时与磁盘写入，更省电")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Button {
                presentation.activeSheet = .listeningStats
            } label: {
                HStack {
                    Label("听歌报告与时长统计（可自定义署名海报）", systemImage: "chart.bar.fill")
                    Spacer()
                    Text(settings.listeningStatsEnabled ? "今日 \(ListeningReport.durationText(listeningLog.todaySeconds()))" : "已关闭")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .task { await listeningLog.load() }

            Button {
                presentation.activeSheet = .customSleepTimer
            } label: {
                HStack {
                    Label("自定义睡眠定时关闭", systemImage: "moon.zzz.fill")
                    Spacer()
                    Text(sleepTimerSummary)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(sleepTimer.state.isActive ? Theme.accent : .secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }

        Section("锁屏、灵动岛与车机蓝牙") {
            HStack {
                Label("当前音频输出", systemImage: bluetooth.isRouteBluetoothOrCar ? "car.fill" : "speaker.wave.2.fill")
                Spacer()
                Text(bluetooth.isRouteBluetoothOrCar ? "蓝牙 · \(bluetooth.outputDeviceName)" : bluetooth.outputDeviceName)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(bluetooth.isRouteBluetoothOrCar ? .green : .secondary)
            }

            #if os(iOS)
            Toggle(isOn: $settings.mixWithOtherApps) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("允许与其他应用智能切换播放")
                    Text("默认开启且不与控制中心/灵动岛冲突：播放其他应用时自动让出，对方播完后自动恢复本应用的锁屏、控制中心与灵动岛显示")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.dynamicIslandPullDownEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("灵动岛长按悬浮播控与歌词")
                    Text("长按屏幕顶部中间（灵动岛区域），立即展开悬浮播控：切歌、拖动进度条、实时歌词")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.lockScreenLyricsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("锁屏与灵动岛文字歌词")
                    Text("仅在锁屏/灵动岛文字栏滚动显示当前歌词，不改动封面图标；关闭则只显示原歌名与静态高清封面")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if settings.lockScreenLyricsEnabled {
                Picker("锁屏歌词位置", selection: $settings.lockScreenLyricsMode) {
                    ForEach(CarBluetoothLyricsMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Toggle("自动微调提前 (+0.25s)", isOn: Binding(
                    get: { settings.lockScreenLyricOffset == nil },
                    set: { settings.lockScreenLyricOffset = $0 ? nil : 0.25 }))
                    .tint(Theme.accent)
                if let lockOffset = settings.lockScreenLyricOffset {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(abs(lockOffset) < 0.05
                             ? "锁屏歌词同步偏移  0.0 秒"
                             : String(format: "锁屏歌词同步偏移  %+.1f 秒", lockOffset))
                            .monospacedDigit()
                        Slider(value: Binding(get: { settings.lockScreenLyricOffset ?? 0.25 },
                                              set: { settings.lockScreenLyricOffset = $0 }),
                               in: -2.0...3.0, step: 0.1)
                        Text("若锁屏/灵动岛歌词与人声略有快慢，可在此 -2.0 ~ +3.0 秒微调（+ 为提前显示）。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("默认提前 +0.25 秒补偿系统媒体面板刷新延迟；如需精细调节可关闭自动后拖动滑块。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $settings.lockScreenCoverLyricsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("锁屏封面三行歌词（独立可选）")
                    Text("默认关闭以保持灵动岛封面稳定不翻转刷新且更省电；可独立开启在锁屏大封面底部绘制三行同步歌词（iOS 灵动岛共用封面，开启后会随每句歌词刷新封面）")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
            #endif

            Toggle(isOn: $settings.enforceBluetoothCarControl) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("车机 / 蓝牙切歌与歌名显示保护")
                    Text("连接车机或蓝牙时自动保持独占长音频通道，确保方向盘切歌与中控屏歌名显示可用")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.carBluetoothLyricsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("车载蓝牙歌词")
                    Text("仅在连接蓝牙或车机播放时，将当前同步歌词通过蓝牙 AVRCP 实时推送到车机中控屏 / 仪表盘；暂停或断开蓝牙后自动恢复原歌名")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if settings.carBluetoothLyricsEnabled {
                Toggle("自动预补偿", isOn: Binding(
                    get: { settings.carLyricOffset == nil },
                    set: { settings.carLyricOffset = $0 ? nil : 0.5 }))
                    .tint(Theme.accent)
                if let offset = settings.carLyricOffset {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(format: "蓝牙歌词提前量  %+.1f 秒", offset)).monospacedDigit()
                        Slider(value: Binding(get: { settings.carLyricOffset ?? 0.5 },
                                              set: { settings.carLyricOffset = $0 }),
                               in: -2...5, step: 0.1)
                        Text("歌词慢就往右调，快就往左调。仅影响车载元数据，停车后校准。")
                            .font(Theme.Typography.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("按音频输出延迟估算提前量。不同车机刷新速度不同，可关闭自动后手动调整。")
                        .font(Theme.Typography.caption).foregroundStyle(.secondary)
                }
                Picker("蓝牙歌词显示位置", selection: $settings.carBluetoothLyricsMode) {
                    ForEach(CarBluetoothLyricsMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            Toggle(isOn: $settings.autoSkipUnplayableInBackground) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("锁屏 / 后台播放出错自动切下一首")
                    Text("锁屏状态下遇到版权失效或网络异常歌曲时，自动换源或跳过继续连播")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.backgroundTransitionKeepAlive) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("后台切歌防系统挂起（车机连播）")
                    Text("切歌与解析下一首期间保持音频会话活跃，避免播完一首后必须回到 App 才继续播")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Button {
                player.refreshCarBluetoothNowPlaying()
                ToastCenter.shared.show("已重新激活音频会话并同步锁屏 / 灵动岛 / 车机控制")
            } label: {
                HStack {
                    Label("立即恢复锁屏 / 灵动岛与车机显示", systemImage: "arrow.triangle.2.circlepath")
                    Spacer()
                    Text("手动修复")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.accent)
                }
            }
            .buttonStyle(.plain)

            Toggle(isOn: $settings.autoDrivingModeOnBluetooth) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("连接蓝牙时自动开启车载驾驶模式")
                    Text("将专业音效开关、专业音乐调节与大按键居中显示，方便开车盲操；也可随时在播放页一键开关")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.autoResumeOnHeadphonesReconnect) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("摘下耳机暂停 · 戴上自动续播")
                    Text("摘下或断开 AirPods / 蓝牙 / 有线耳机自动暂停后，15 分钟内重新戴上或回连自动继续播放（支持手机、iPad 与电脑）")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.drivingModeHideLyrics) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("车载模式下隐藏全屏歌词")
                    Text("去掉全屏滚动歌词减少驾驶分心；关闭后将在顶部保留单行精简歌词")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            #if os(iOS)
            Toggle(isOn: $settings.drivingModeKeepAwake) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("车载模式下屏幕保持常亮")
                    Text("处于车载驾驶模式页面时避免自动息屏")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.carPlayDynamicLyricsPromptEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("连接 CarPlay 时提醒开启动态歌词")
                    Text("连接 Apple CarPlay 时自动提醒在手机端一键开启全屏 Folia 动态歌词舞台（车机端按苹果 CarPlay 规范保持标准播控与同步歌词）")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
            #endif
        }

        Section("下载与视觉动效") {
            Toggle(isOn: $settings.unifiedMP3Download) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("下载统一优先 MP3 格式")
                    Text("避免部分设备无法读取无损容器或触发校验失败，统一优先下载兼容性最佳的 MP3 音频")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.foliaKineticLyricsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Folia 沉浸式动态歌词舞台（原版 19 套）")
                    Text("完整离线内置开源 Folia 19 套视觉舞台与 6 套背景，全屏无黑框融合播放（默认关闭，关闭后零内存与 GPU 占用）")
                        .font(Theme.Typography.caption)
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
                Picker("动态歌词背景", selection: $settings.foliaBackgroundModeRaw) {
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

            HStack {
                Label("歌词卡片默认署名", systemImage: "signature")
                Spacer()
                TextField(AppAboutInfo.customAccountHandle, text: $settings.lyricShareCustomSignature)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 160)
            }
        }
    }

    private var sleepTimerSummary: String {
        switch sleepTimer.state {
        case .inactive:
            return "未开启"
        case .countdown:
            if let clock = sleepTimer.targetClockText {
                return "\(clock) 停止"
            }
            return "倒计时中"
        case .endOfCurrentTrack:
            return "本曲播完停止"
        }
    }
}

struct StemModelsManagementPage: View {
    @ObservedObject private var manager = StemModelManager.shared
    @State private var showFileImporter = false
    @State private var importError: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $manager.aiStemsEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("启用本地 AI 伴奏与分轨")
                        Text("关闭时不会加载任何模型，零内存与后台耗电；你仍可随时免费使用「在线伴奏搜索」。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
            }

            Section("开源 CoreML 分轨模型") {
                ForEach(manager.allModels) { model in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(model.name)
                                        .font(Theme.Typography.cardTitle)
                                    Text(model.formattedSize)
                                        .font(Theme.Typography.badge)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.primary.opacity(0.08), in: Capsule())
                                }
                                Text("\(model.version) · \(model.license)")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                                Text("适用设备：\(model.deviceGuidance)")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                                Text(model.performanceNote)
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                                Text("支持音轨：\(model.stemNames.joined(separator: " / "))")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }

                        modelActionBar(for: model)
                    }
                    .padding(.vertical, 4)
                }

                Button {
                    showFileImporter = true
                } label: {
                    Label("导入本地 CoreML 模型（.mlpackage / .mlmodelc）", systemImage: "square.and.arrow.down")
                }

                if let importError {
                    Text(importError)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("分轨缓存管理") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已缓存的伴奏与分轨音频")
                        Text("同一首歌分轨后自动复用，无需重复计算")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: manager.stemCacheBytes, countStyle: .file))
                        .font(Theme.Typography.secondary.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Button(role: .destructive) {
                    manager.clearStemCache()
                } label: {
                    Label("清空分轨缓存", systemImage: "trash")
                }
                .disabled(manager.stemCacheBytes == 0)
            }
        }
        .navigationTitle("本地 AI 分轨模型")
        .onAppear { manager.refreshStates() }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.folder, .item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    do {
                        _ = try await manager.importLocalModel(from: url)
                        importError = nil
                    } catch {
                        importError = error.localizedDescription
                    }
                }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func modelActionBar(for model: StemModelDescriptor) -> some View {
        let state = manager.states[model.id] ?? .notInstalled
        switch state {
        case .notInstalled:
            HStack {
                Text("来源：\(model.sourceLabel)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("下载模型") {
                    manager.startDownload(for: model)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.small)
            }

        case .downloading(let progress, let downloaded, let total):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("正在下载 \(ByteCountFormatter.string(fromByteCount: downloaded, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))")
                        .font(Theme.Typography.caption.monospacedDigit())
                    Spacer()
                    Button("取消") {
                        manager.cancelDownload(for: model.id)
                    }
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                }
                ProgressView(value: progress)
                    .tint(Theme.accent)
            }

        case .compiling:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在为本机芯片编译优化 CoreML 模型…")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

        case .installed:
            HStack {
                Label(manager.selectedModelID == model.id ? "当前使用 · 可离线分轨" : "已下载 · 可离线分轨",
                      systemImage: "checkmark.circle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.green)
                Spacer()
                if manager.selectedModelID != model.id {
                    Button("设为默认") {
                        manager.selectedModelID = model.id
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button("删除模型", role: .destructive) {
                    manager.deleteModel(model.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.orange)
                Button("重新下载") {
                    manager.startDownload(for: model)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}
