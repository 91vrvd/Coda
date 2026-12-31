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
        case foliaCast
        case libraryVisibility
        case localAudio
        case localPlaylists
        case roamingConfig
        case mergedSources
        case volumeDiagnostics
        case listenTogether

        var id: String { rawValue }
    }

    @Published var activeSheet: Sheet?
}

struct StudioSettingsPresenter: ViewModifier {
    @ObservedObject var presentation: StudioSettingsPresentation
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountStore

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
                        .environmentObject(SettingsManager.shared)
                        .environmentObject(account)
                case .foliaCast:
                    FoliaCastSheet()
                        .environmentObject(player)
                case .libraryVisibility:
                    LibraryVisibilitySheet()
                        .environmentObject(account)
                case .localAudio:
                    LocalAudioLibraryManagerSheet()
                        .environmentObject(player)
                case .localPlaylists:
                    LocalPlaylistsManagerSheet()
                        .environmentObject(player)
                case .roamingConfig:
                    AggregateRoamingConfigSheet()
                        .environmentObject(player)
                case .mergedSources:
                    NavigationStack {
                        SettingsPageForm {
                            MergedCollectionSettingsSections(includeChorusSection: false)
                        }
                        .settingsPageTitle("融合收藏来源歌单")
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { presentation.activeSheet = nil }
                            }
                        }
                    }
                    #if os(macOS)
                    .frame(minWidth: 540, minHeight: 520)
                    #endif
                case .volumeDiagnostics:
                    NavigationStack {
                        VolumeDiagnosticsSheet()
                            .environmentObject(player)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("完成") { presentation.activeSheet = nil }
                                }
                            }
                    }
                    #if os(macOS)
                    .frame(minWidth: 480, minHeight: 360)
                    #endif
                case .listenTogether:
                    ListenTogetherSheet()
                        .environmentObject(player)
                }
            }
    }
}

private struct VolumeDiagnosticsSheet: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared
    #if os(iOS)
    @ObservedObject private var systemVolume = IOSSystemVolumeMonitor.shared
    #endif

    var body: some View {
        SettingsPageForm {
            Section("三层音量实时状态") {
                LabeledContent("① Coda 应用增益") {
                    Text(settings.preferSystemVolumeHUD
                         ? "\(Int((player.volume * 100).rounded()))%（独立软件衰减）"
                         : "100% 直通（无二次衰减）")
                        .foregroundStyle(.secondary)
                }
                #if os(iOS)
                LabeledContent("② iOS 媒体音量") {
                    Text("\(Int((systemVolume.fraction * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                #endif
                LabeledContent("当前音频路由") {
                    Text(bluetooth.outputDeviceName.isEmpty ? "本机扬声器" : bluetooth.outputDeviceName)
                        .foregroundStyle(.secondary)
                }
            }
            Section("说明与建议") {
                Text("iOS 不允许 App 读取或控制原厂车机硬件旋钮音量。若老款车机不支持蓝牙 AVRCP 绝对音量同步，手机音量只缩放发给车机的音频电平；建议保持关闭「独立应用内音量增益」、将 iPhone 媒体音量保持在 85%–100%，车内统一用方向盘或车机旋钮调响度。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .settingsPageTitle("三层音量诊断")
    }
}

/// Dedicated Performance, Battery Saver & Diagnostics section.
struct PerformancePowerSettingsSection: View {
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject var presentation: StudioSettingsPresentation
    @ObservedObject private var logStore = RunLogStore.shared
    @State private var showVanillaConfirm = false

    var body: some View {
        Section {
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
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(logStore.entries.count) 条")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            Text("性能、省电与诊断")
        }

        Section {
            Button(role: .destructive) {
                showVanillaConfirm = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("切换为纯净原版模式（极简超省电）", systemImage: "sparkles.rectangle.stack")
                            .foregroundStyle(.primary)
                        Text("隐藏所有增强版界面与额外设置项，实时音效切回原声直通，恢复与原装 Coda 一致的极致清爽与最低功耗。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            Text("纯净原版模式（彩蛋隐藏）")
        } footer: {
            Text("提示：切换至纯净原版后，所有增强版设置都将隐藏。随时进入「设置 → 关于」，连续点击 3 次「版本」即可重新解锁并恢复全部增强功能。")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
        .confirmationDialog("确定切换为纯净原版模式？", isPresented: $showVanillaConfirm, titleVisibility: .visible) {
            Button("确认切换至纯净原版模式", role: .destructive) {
                settings.enterPureVanillaMode()
                ToastCenter.shared.show("🍃 已切换至纯净原版模式（连点「关于 → 版本」3 次可随时恢复增强版）")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将隐藏所有增强版界面、按钮与额外设置分区，并关闭实时音效与后台增强任务以获得极致省电。你的歌单、账号与本地配置不会丢失，连点 3 次版本号即可一键恢复。")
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
    #if os(iOS)
    @ObservedObject private var systemVolume = IOSSystemVolumeMonitor.shared
    #endif
    @ObservedObject private var listeningLog = ListeningLog.shared
    @ObservedObject private var sleepTimer = PlayerService.shared.sleepTimer
    @State private var lastRestoreStatus: String?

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
                    Text("使用独立应用内音量增益（不联动车机音量）")
                    Text("推荐保持关闭：默认直接联动 iPhone 物理按键与车载蓝牙绝对音量，消除双层音量不同步。开启后按物理键会弹出系统音量条，但应用内滑块仅调节软件增益")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            VStack(alignment: .leading, spacing: 4) {
                Text("三层音量诊断（核对手机与车机音量不同步）")
                    .font(Theme.Typography.caption.weight(.semibold))
                Text("① Coda 应用增益：\(settings.preferSystemVolumeHUD ? "\(Int((player.volume * 100).rounded()))%（独立软件衰减，不改系统/车机）" : "100% 直通（无二次衰减）")")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                Text("② iOS 媒体音量：\(Int((systemVolume.fraction * 100).rounded()))%（当前路由：\(bluetooth.outputDeviceName.isEmpty ? "本机扬声器" : bluetooth.outputDeviceName)）")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                Text("③ 原厂车机硬件功放：iOS 不允许 App 读取或控制原厂车机旋钮音量。若老款车机不支持蓝牙 AVRCP 绝对音量同步，手机音量只缩放发给车机的音频电平；建议保持关闭上方独立增益、将 iPhone 媒体音量固定在 85%–100%，车内统一用方向盘或车机旋钮调响度。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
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

        Section {
            HStack {
                Label("当前音频输出", systemImage: bluetooth.isRouteBluetoothOrCar ? bluetooth.activeDeviceKind.systemImage : "speaker.wave.2.fill")
                Spacer()
                Text(bluetooth.isRouteBluetoothOrCar
                     ? "\(bluetooth.activeDeviceKind.shortBadge) · \(bluetooth.outputDeviceName)"
                     : (bluetooth.outputDeviceName.isEmpty ? "本机扬声器" : bluetooth.outputDeviceName))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(bluetooth.isRouteBluetoothOrCar ? .green : .secondary)
            }

            Picker("车载驾驶模式触发策略", selection: $settings.bluetoothDrivingTriggerMode) {
                ForEach(BluetoothDrivingTriggerMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            if !settings.knownBluetoothDevices.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("已识别蓝牙设备分类（区分车载与耳机）")
                        .font(Theme.Typography.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(settings.knownBluetoothDevices, id: \.self) { device in
                        let currentKind = settings.classification(forBluetoothDevice: device, isCarAudioPort: false)
                        HStack(spacing: 8) {
                            Image(systemName: currentKind.systemImage)
                                .foregroundStyle(currentKind == .car ? .green : .secondary)
                            Text(device)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Picker("", selection: Binding(
                                get: { currentKind },
                                set: { settings.setBluetoothDeviceKind($0, for: device) }
                            )) {
                                Text("🚗 车载").tag(BluetoothDeviceKind.car)
                                Text("🎧 耳机").tag(BluetoothDeviceKind.headphones)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 146)
                        }
                    }
                }
                .padding(.vertical, 2)
            } else {
                Text("连上你的车机或耳机蓝牙后，设备会自动出现在这里，你可以手动指定它是「🚗 车载」还是「🎧 耳机」。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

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
            #endif

            Toggle(isOn: $settings.autoResumeOnHeadphonesReconnect) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("摘下耳机暂停 · 戴上自动续播")
                    Text("摘下或断开 AirPods / 蓝牙 / 有线耳机自动暂停后，15 分钟内重新戴上或回连自动继续播放（支持手机、iPad 与电脑）")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
        } header: {
            Text("蓝牙设备分级、耳机与驾驶模式")
        } footer: {
            Text("耳机（如 AirPods）默认归类为「🎧 耳机」不会误弹车载界面；在车载界面点右上角「普通界面」后，本次蓝牙连接期间不会再强行弹回。系统通话与微信/QQ 语音通话路由由 iOS 与原厂车机免提（HFP）决定，Coda 不会也不接管通话路由；通话或语音消息结束时仅按打断前的播放状态恢复蓝牙音乐，绝不强行续播原本暂停的歌曲。")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }

        Section("Apple CarPlay 与车载蓝牙歌词") {
            #if os(iOS)
            Toggle(isOn: $settings.carPlayNowPlayingLyricsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Apple CarPlay 播放页实时歌词与「词」按钮")
                    Text("连接 CarPlay 时在车机「正在播放」页同步推送实时歌词，并在控制栏新增「词」图标一键展开实时滚动歌词页")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.carPlayDynamicLyricsPromptEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("连接 CarPlay 时提醒手机开启动态歌词")
                    Text("连接 Apple CarPlay 时在手机端弹出快捷提示，一键开启全屏 Folia 动态歌词舞台")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
            #endif

            Toggle(isOn: $settings.enforceBluetoothCarControl) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("车机 / 蓝牙切歌与歌名显示保护")
                    Text("连接车机或蓝牙时保持长音频通道，确保方向盘切歌与中控屏歌名显示稳定")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.carAutoInterconnectEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("连上车载蓝牙 / 热点自动开启车机互联")
                    Text("首次配对信任车机后，后续上车连上车载蓝牙或热点即自动启动局域网互联，车机一打开 App 即可免二次操作双向同步（切歌/播停/进度/喜欢/队列/舞台/音效）；手机切回普通界面也不断连")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $settings.bluetoothDeviceLyricsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("蓝牙设备显示歌词")
                    Text("独立控制是否向蓝牙车机 / 蓝牙耳机发送 AVRCP 实时歌词（默认关闭）。关闭后立即停止发送并刷回真实歌名与艺人清除车机残留显示，不影响播放/暂停/切歌、手机端歌词与 Folia 投屏；因 iOS 锁屏文字栏与蓝牙 AVRCP 共用元数据通道，连蓝牙期间关闭本项会优先确保车机不显歌词，断开蓝牙后锁屏文字歌词自动恢复")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if settings.bluetoothDeviceLyricsEnabled {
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
                    Text("按音频输出延迟自动估算提前量；不同车机刷新速度不同，可关闭自动后手动微调。")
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
                #if os(iOS)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                #endif
                let summary = player.refreshCarBluetoothNowPlaying(userInitiated: true)
                lastRestoreStatus = summary
                ToastCenter.shared.show(summary)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("立即恢复锁屏 / 灵动岛与车机显示", systemImage: "arrow.triangle.2.circlepath")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("手动修复")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.accent)
                    }
                    Text("车机不显示歌名、被微信/短视频打断后锁屏卡片消失，或锁屏实时活动未刷新时点此一键重连")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    if let lastRestoreStatus {
                        Text(lastRestoreStatus)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(settings.lowPowerMode ? .orange : .green)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }

        #if os(iOS)
        Section("锁屏封面、文字歌词与灵动岛") {
            Picker("锁屏透明播控栏左侧按钮", selection: $settings.lockScreenLeftActionStyle) {
                ForEach(LockScreenLeftActionStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
            Text("系统原生透明锁屏卡片仅开放左侧反馈按钮槽位：默认显示 `···` 原生菜单（含「喜欢」与「切换播放模式」），也可改为单按钮直切随机/模式，或仅保留「★」。不会增加底部黑条，也不占用灵动岛。")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)

            Toggle(isOn: $settings.lockScreenFullScreenArtworkEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("锁屏全屏封面与动态封面（iOS 26+）")
                    Text("向锁屏推送高清 3:4 封面；搭配下方「动态封面」开启时同步推送 3:4 与 1:1 Apple Music 视频动态封面")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if settings.lockScreenFullScreenArtworkEnabled {
                if settings.lowPowerMode {
                    HStack(alignment: .center, spacing: 8) {
                        Label("当前处于轻量省电模式，锁屏全屏与动态封面已被暂停", systemImage: "leaf.fill")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("关闭省电模式") {
                            settings.lowPowerMode = false
                            ToastCenter.shared.show("已关闭轻量省电模式，正在恢复锁屏全屏与动态封面")
                        }
                        .font(Theme.Typography.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.borderless)
                    }
                }

                Toggle(isOn: $settings.motionCoverEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("动态封面（Apple Music 视频封面）")
                        Text("开启后自动匹配 Apple Music 官方动态封面并同步推送到锁屏与播放页")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)

                Toggle(isOn: $settings.lockScreenFaceFramingEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("人脸 / 主体智能构图")
                        Text("将方形静态封面裁为 3:4 竖版时优先保留人脸与主体")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)

                Text("在 iOS 26+ 锁屏轻点专辑方块封面即可展开/收起全屏封面；开启「动态封面」后会自动匹配并推送 Apple Music 动态视频。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(isOn: $settings.mixWithOtherApps) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("允许与其他应用智能切换播放")
                    Text("默认开启且不与控制中心/灵动岛冲突：播放其他应用时自动让出，对方播完后自动恢复本应用的锁屏、控制中心与灵动岛显示")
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
                Toggle("自动微调提前 (+0.18s)", isOn: Binding(
                    get: { settings.lockScreenLyricOffset == nil },
                    set: { settings.lockScreenLyricOffset = $0 ? nil : 0.18 }))
                    .tint(Theme.accent)
                if let lockOffset = settings.lockScreenLyricOffset {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(abs(lockOffset) < 0.05
                             ? "锁屏歌词同步偏移  0.0 秒"
                             : String(format: "锁屏歌词同步偏移  %+.1f 秒", lockOffset))
                            .monospacedDigit()
                        Slider(value: Binding(get: { settings.lockScreenLyricOffset ?? 0.18 },
                                              set: { settings.lockScreenLyricOffset = $0 }),
                               in: -2.0...3.0, step: 0.1)
                        Text("若锁屏/灵动岛歌词与人声略有快慢，可在此 -2.0 ~ +3.0 秒微调（+ 为提前显示）。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Toggle(isOn: $settings.lockScreenCoverLyricsEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("锁屏封面三行歌词（独立可选）")
                    Text("默认关闭以保持灵动岛封面稳定不刷新且更省电；在 iOS 26+ 上开启时会自动关闭「锁屏全屏动态封面」（两者互斥，避免控制栏冲突）")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
        }
        #endif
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
    @ObservedObject private var settings = SettingsManager.shared
    @State private var method: SeparationMethod = SeparationSettings.method
    @State private var replicateToken: String = SeparationSettings.replicateToken ?? ""
    @State private var replicateModel: String = SeparationSettings.replicateModel
    @State private var hfSpace: String = SeparationSettings.huggingFaceSpace
    @State private var hfToken: String = SeparationSettings.huggingFaceToken ?? ""
    @State private var customURL: String = SeparationSettings.customAPIURL
    @State private var customKey: String = SeparationSettings.customAPIKey ?? ""
    @State private var customModel: String = SeparationSettings.customModel
    @State private var showFileImporter = false
    @State private var showFolderImporter = false
    @State private var importError: String?

    var body: some View {
        SettingsPageForm {
            Section {
                Toggle(isOn: $settings.aiStemsEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("启用 AI 本地/云端分轨伴奏（升级版）")
                        Text("默认关闭，零模型加载与后台耗电；关闭时自动取消下载并释放模型，但保留已下载文件和缓存。你仍可免费使用「在线伴奏搜索」。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)

                if settings.aiStemsEnabled {
                    Toggle(isOn: $settings.aiStemsFloatingButtonEnabled) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("播放页显示可拖动「伴奏」悬浮球")
                            Text("开启后在播放页可直接一键唤起 AI 双轨伴奏面板，支持任意拖动位置")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)
                }
            }

            Section {
                Picker("分轨方式", selection: $method) {
                    ForEach(SeparationMethod.allCases) { item in
                        Text(item.label).tag(item)
                    }
                }
                .onChange(of: method) { SeparationSettings.method = $0 }

                Text(method.summary)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)

                switch method {
                case .local:
                    EmptyView()
                case .replicate:
                    SecureField("Replicate API Token（存于系统钥匙串）", text: $replicateToken)
                        .onChange(of: replicateToken) { SeparationSettings.replicateToken = $0 }
                    TextField("模型（默认 ryan5453/demucs）", text: $replicateModel)
                        .onChange(of: replicateModel) { SeparationSettings.replicateModel = $0 }
                case .huggingFace:
                    TextField("Space 地址（如 owiedotch/demucs-stem-separation）", text: $hfSpace)
                        .onChange(of: hfSpace) { SeparationSettings.huggingFaceSpace = $0 }
                    SecureField("HuggingFace Token（可选，提高配额）", text: $hfToken)
                        .onChange(of: hfToken) { SeparationSettings.huggingFaceToken = $0 }
                case .custom:
                    TextField("API 地址（https://...）", text: $customURL)
                        .onChange(of: customURL) { SeparationSettings.customAPIURL = $0 }
                    SecureField("Bearer API Key（可选，存于系统钥匙串）", text: $customKey)
                        .onChange(of: customKey) { SeparationSettings.customAPIKey = $0 }
                    TextField("模型名（默认 htdemucs）", text: $customModel)
                        .onChange(of: customModel) { SeparationSettings.customModel = $0 }
                }
            } header: {
                Text("分轨引擎（4 通道可选）")
            } footer: {
                Text("云端密钥仅加密存于本机钥匙串，绝不写入配置文件或日志；本地与云端结果写入同一缓存目录，双轨切伴奏体验完全一致。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Section("开源 CoreML 本地分轨模型（6 连接镜像断点续传）") {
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
                    Label("导入本地模型文件（.mlmodel / .mlpackage / .mlmodelc）", systemImage: "doc.badge.plus")
                }

                Button {
                    showFolderImporter = true
                } label: {
                    Label("导入已解压模型文件夹（含 .mlmodelc / .mlpackage 目录）", systemImage: "folder.badge.plus")
                }

                if let importError {
                    Text(importError)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("分轨缓存管理（跨平台模糊命中复用）") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已缓存的伴奏与分轨音频（\(manager.stemCacheCount) 首）")
                        Text("同一首歌分轨后自动跨平台复用，无需重复下载或计算")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: manager.stemCacheBytes, countStyle: .file))
                        .font(Theme.Typography.secondary.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task {
                        await CacheExportService.exportStemCacheInteractive()
                    }
                } label: {
                    Label("导出伴奏与分轨音频", systemImage: "square.and.arrow.up")
                }
                .disabled(manager.stemCacheBytes == 0)

                Button(role: .destructive) {
                    manager.clearStemCache()
                } label: {
                    Label("清空分轨缓存", systemImage: "trash")
                }
                .disabled(manager.stemCacheBytes == 0)
            }
        }
        .settingsPageTitle("AI 伴奏与分轨引擎")
        .onAppear { manager.refreshStates() }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item, .data, .zip, .archive, .package],
            allowsMultipleSelection: false
        ) { result in
            handleModelImportResult(result)
        }
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleModelImportResult(result)
        }
    }

    private func handleModelImportResult(_ result: Result<[URL], Error>) {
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

    @ViewBuilder
    private func modelActionBar(for model: StemModelDescriptor) -> some View {
        let state = manager.states[model.id] ?? .notInstalled
        switch state {
        case .notInstalled:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("来源：\(model.sourceLabel)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    if let partial = manager.unfinishedBytes[model.id], partial > 0 {
                        Button("清除断点") {
                            manager.clearUnfinishedDownloads(for: model.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button(manager.unfinishedBytes[model.id] != nil ? "继续下载" : "下载模型") {
                        manager.startDownload(for: model)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.small)
                }
                if let partial = manager.unfinishedBytes[model.id], partial > 0 {
                    Text("已保留断点进度：\(ByteCountFormatter.string(fromByteCount: partial, countStyle: .file))，点击继续下载即可断点续传")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

        case .downloading(let progress, let downloaded, let total, let speed, let sourceLabel):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    let dlStr = ByteCountFormatter.string(fromByteCount: downloaded, countStyle: .file)
                    let totalStr = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                    let speedStr = speed > 1024 ? String(format: " · %.1f MB/s", speed / 1_000_000) : ""
                    Text("正在下载 \(dlStr) / \(totalStr)\(speedStr)")
                        .font(Theme.Typography.caption.monospacedDigit())
                    Spacer()
                    Button("暂停") {
                        manager.cancelDownload(for: model.id)
                    }
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                }
                ProgressView(value: progress)
                    .tint(Theme.accent)
                HStack {
                    Text("通道：\(sourceLabel)（6 连接并行）")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if speed > 1024, total > downloaded {
                        let eta = Int(Double(total - downloaded) / speed)
                        Text("预计剩余 \(eta)s")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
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
                HStack {
                    Button("断点重试") {
                        manager.startDownload(for: model)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    if manager.unfinishedBytes[model.id] != nil {
                        Button("清除进度重下", role: .destructive) {
                            manager.clearUnfinishedDownloads(for: model.id)
                            manager.startDownload(for: model)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }
}
