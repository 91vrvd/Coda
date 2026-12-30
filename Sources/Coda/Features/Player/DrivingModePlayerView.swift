import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Ergonomic Car / Bluetooth Driving Mode player view:
/// - Places collapsible Professional Audio Effects and Professional Music Tuning modules
///   in the center of the screen so the entire player fits on one screen without scrolling.
/// - Hides full-screen scrolling lyrics (configurable in Settings) to eliminate distraction.
/// - Provides oversized transport controls, explicit `-`/slider/`+` volume controls, and an
///   on-demand high-contrast Play Queue drawer (never stays permanently on screen).
struct DrivingModePlayerView: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var settings: SettingsManager
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared
    @ObservedObject private var sleepTimer = PlayerService.shared.sleepTimer
    @ObservedObject private var similarService = SimilarSongsService.shared
    @ObservedObject private var chorusLocator = ChorusLocatorService.shared

    var availableWidth: CGFloat? = nil
    let onExitDrivingMode: () -> Void
    let onCloseNowPlaying: () -> Void

    @AppStorage("driving.effectsCollapsed") private var effectsCollapsed = true
    @AppStorage("driving.tuningCollapsedV2") private var tuningCollapsed = false

    @State private var studioSheetTab: AudioStudioTab?
    @State private var showSimilarSongs = false
    @State private var restoreLastSimilar = false
    @State private var showSleepTimer = false
    @State private var showRecognition = false
    @State private var showQueueDrawer = false
    @State private var showPlaylistSwitcher = false

    private static let quickPresetIDs: [String] = [
        "builtin.apple_digital_master",
        "builtin.harman_2019",
        "builtin.deep_bass",
        "builtin.vocal_clarity",
        "builtin.surround_3d",
        "builtin.env_live",
        "builtin.tube_vinyl_master",
        "builtin.cinema_spatial"
    ]

    private var quickPresets: [AudioEffectPreset] {
        let map = Dictionary(uniqueKeysWithValues: AudioEffectPreset.builtInPresets.map { ($0.id, $0) })
        return Self.quickPresetIDs.compactMap { map[$0] }
    }

    private var activePresetName: String {
        if settings.lowPowerMode { return "省电暂挂" }
        guard studio.fxEnabled else { return "原声直通" }
        return studio.allPresets.first(where: { $0.id == studio.selectedPresetID })?.name ?? "自定义音效"
    }

    private var tuningSummary: String {
        if settings.lowPowerMode { return "省电暂挂" }
        let pitchText = studio.tuning.semitones == 0
            ? "原调"
            : (studio.tuning.semitones > 0 ? "+\(studio.tuning.semitones)半音" : "\(studio.tuning.semitones)半音")
        let speedText = abs(studio.tuning.speed - 1.0) < 0.01 ? "1.0x" : String(format: "%.2fx", studio.tuning.speed)
        return "\(pitchText) · \(speedText)"
    }

    private var totalQueueCount: Int {
        player.upcomingTracks.count + (player.hasCurrentTrack ? 1 : 0)
    }

    var body: some View {
        let safeWidth = max(280, availableWidth ?? 560)
        let columnWidth = min(safeWidth, 560)
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 12) {
                topBar
                lastSimilarBanner
                trackHeaderCard
                if !settings.drivingModeHideLyrics {
                    compactCurrentLyricBanner
                }
                scrubberOnlyCard
                transportRow
                quickActionsRow
                drivingVolumeCard
                centeredEffectsModule
                centeredTuningModule
            }
            .padding(.horizontal, 16)
            .padding(.top, topSafePadding)
            .padding(.bottom, 36)
            .frame(width: columnWidth)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("drivingModeScrollView")
        .onAppear { applyKeepAwake(true) }
        .onDisappear { applyKeepAwake(false) }
        .onChange(of: settings.drivingModeKeepAwake) { enabled in
            applyKeepAwake(enabled)
        }
        .onChange(of: settings.lowPowerMode) { _ in
            applyKeepAwake(true)
        }
        .sheet(item: $studioSheetTab) { tab in
            AudioStudioSheet(initialTab: tab)
                .environmentObject(player)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showSimilarSongs) {
            if restoreLastSimilar, let session = similarService.lastSession {
                SimilarSongsSheet(seedTrack: session.seedTrack, restoreLastSessionIfAvailable: true)
                    .environmentObject(player)
            } else if let track = player.currentTrack {
                SimilarSongsSheet(seedTrack: track)
                    .environmentObject(player)
            }
        }
        .sheet(isPresented: $showSleepTimer) {
            CustomSleepTimerSheet(player: player)
        }
        .sheet(isPresented: $showRecognition) {
            SongRecognitionSheet()
                .environmentObject(player)
        }
        .sheet(isPresented: $showQueueDrawer) {
            DrivingQueueSheet()
                .environmentObject(player)
                .preferredColorScheme(.dark)
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #endif
        }
        .sheet(isPresented: $showPlaylistSwitcher) {
            QuickPlaylistSwitcherSheet()
                .environmentObject(player)
                .environmentObject(account)
        }
    }

    private var topSafePadding: CGFloat {
        #if os(iOS)
        return 12
        #else
        return 34
        #endif
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button(action: onCloseNowPlaying) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.16), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起播放页")

            if bluetooth.isRouteBluetoothOrCar && !bluetooth.outputDeviceName.isEmpty {
                Menu {
                    Text("当前蓝牙：\(bluetooth.outputDeviceName)")
                    Divider()
                    Button {
                        settings.setBluetoothDeviceKind(.car, for: bluetooth.outputDeviceName)
                        ToastCenter.shared.show("已将「\(bluetooth.outputDeviceName)」标记为车载蓝牙")
                    } label: {
                        Label(
                            bluetooth.activeDeviceKind == .car ? "车载蓝牙 / 车机 ✓" : "标记为车载蓝牙（连上自动进入）",
                            systemImage: "car.fill"
                        )
                    }
                    Button {
                        settings.setBluetoothDeviceKind(.headphones, for: bluetooth.outputDeviceName)
                        ToastCenter.shared.show("已设为耳机/音箱，下次连接不再自动弹出车载界面")
                        onExitDrivingMode()
                    } label: {
                        Label(
                            bluetooth.activeDeviceKind == .headphones ? "耳机 / 音箱 ✓" : "标记为耳机/音箱（不自动弹出）",
                            systemImage: "airpodspro"
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: bluetooth.activeDeviceKind == .car ? "car.fill" : "airpodspro")
                            .font(.caption.weight(.bold))
                        Text("\(bluetooth.activeDeviceKind == .car ? "车载" : "蓝牙") · \(bluetooth.outputDeviceName)")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .opacity(0.75)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        (bluetooth.activeDeviceKind == .car ? Color.green.opacity(0.34) : Color.blue.opacity(0.30)),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: CodaSymbols.steeringWheel)
                        .font(.caption.weight(.bold))
                    Text("车载驾驶模式")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.14), in: Capsule())
                .overlay(
                    Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75)
                )
            }

            Spacer(minLength: 4)

            Button {
                showRecognition = true
            } label: {
                Image(systemName: CodaSymbols.songRecognition)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.16), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 0.75))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("听歌识曲")
            .accessibilityLabel("听歌识曲")

            Button(action: onExitDrivingMode) {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                    Text("普通界面")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(.white.opacity(0.22), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.28), lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切回普通播放界面")
        }
    }

    @ViewBuilder
    private var lastSimilarBanner: some View {
        if let session = similarService.lastSession {
            HStack(spacing: 8) {
                Button {
                    restoreLastSimilar = true
                    showSimilarSongs = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.accent)
                        Text("返回上次相似：《\(session.seedTrack.name)》")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                Button {
                    similarService.clearLastSession()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.white.opacity(0.10), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 0.75))
        }
    }

    // MARK: - Track Header

    private var trackHeaderCard: some View {
        HStack(spacing: 12) {
            CachedAsyncImage(url: player.currentTrack?.album.picUrl?.resizedImageURL(240))
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.35), radius: 8, y: 3)

            if settings.titleMarqueeEnabled && !settings.lowPowerMode, let track = player.currentTrack {
                SyncedMarqueePair(
                    resetKey: "driving:\(track.provider.rawValue):\(track.id):\(track.name)",
                    spacing: 3,
                    alignment: .leading,
                    showsSecondary: true,
                    pauseDuration: 1.6,
                    speed: 32
                ) {
                    Text(track.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                } secondary: {
                    Text(track.artistNames.isEmpty ? "等待播放" : track.artistNames)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contextMenu {
                    Button {
                        copyTextToPasteboard(track.name)
                        ToastCenter.shared.show("已复制歌名：《\(track.name)》")
                    } label: {
                        Label("复制歌名", systemImage: "doc.on.doc")
                    }
                    if !track.artistNames.isEmpty {
                        Button {
                            copyTextToPasteboard("\(track.name) - \(track.artistNames)")
                            ToastCenter.shared.show("已复制「\(track.name) - \(track.artistNames)」")
                        } label: {
                            Label("复制歌名与歌手", systemImage: "music.note")
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.currentTrack?.name ?? "未播放歌曲")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(player.currentTrack?.artistNames.isEmpty == false ? (player.currentTrack?.artistNames ?? "") : "等待播放")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)

            Button {
                let msg = player.refreshCarBluetoothNowPlaying(userInitiated: true)
                ToastCenter.shared.show(msg)
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: 38, height: 38)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .help("刷新车机歌名与蓝牙切歌控制")
        }
        .padding(12)
        .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 0.75))
    }

    // MARK: - Optional Single-Line Lyric Banner

    @ViewBuilder
    private var compactCurrentLyricBanner: some View {
        if let lines = player.lyrics?.lines,
           let idx = player.lyricsCursor.activeIndex,
           lines.indices.contains(idx) {
            let line = lines[idx].text
            if !line.isEmpty {
                Text(line)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.08), in: Capsule())
            }
        }
    }

    // MARK: - Center Module 1: Collapsible Professional Audio Effects

    private var centeredEffectsModule: some View {
        VStack(alignment: .leading, spacing: effectsCollapsed ? 0 : 12) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        effectsCollapsed.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.vertical.3")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(studio.fxEnabled && !settings.lowPowerMode ? Theme.accent : .white)
                        Text("专业音乐音效")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Text(activePresetName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(studio.fxEnabled && !settings.lowPowerMode ? .white : .white.opacity(0.75))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                studio.fxEnabled && !settings.lowPowerMode ? Theme.accent.opacity(0.75) : Color.white.opacity(0.12),
                                in: Capsule()
                            )
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: effectsCollapsed ? "chevron.down" : "chevron.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Toggle("", isOn: Binding(
                    get: { studio.fxEnabled && !settings.lowPowerMode },
                    set: { enabled in
                        if enabled && settings.lowPowerMode {
                            settings.lowPowerMode = false
                            ToastCenter.shared.show("已关闭省电模式以启用实时音效")
                        }
                        studio.fxEnabled = enabled
                        if enabled && studio.selectedPresetID == AudioEffectPreset.flat.id,
                           let first = quickPresets.first {
                            studio.selectPreset(first)
                        }
                    }
                ))
                .labelsHidden()
                .tint(Theme.accent)
            }

            if !effectsCollapsed {
                if settings.lowPowerMode {
                    powerSaverBypassNotice
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(quickPresets) { preset in
                        let active = studio.fxEnabled && !settings.lowPowerMode && studio.selectedPresetID == preset.id
                        Button {
                            if settings.lowPowerMode {
                                settings.lowPowerMode = false
                                ToastCenter.shared.show("已关闭省电模式并切换音效")
                            }
                            studio.selectPreset(preset)
                        } label: {
                            Text(preset.name)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(
                                    active ? Theme.accent : Color.white.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                )
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    let carProfileOn = studio.fxEnabled && !settings.lowPowerMode && studio.deviceProfile == .bluetoothSpeaker
                    Button {
                        if settings.lowPowerMode { settings.lowPowerMode = false }
                        if carProfileOn {
                            studio.deviceProfile = .none
                        } else {
                            studio.fxEnabled = true
                            studio.deviceProfile = .bluetoothSpeaker
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: carProfileOn ? "checkmark.circle.fill" : "hifispeaker.fill")
                                .foregroundStyle(carProfileOn ? .green : .white.opacity(0.85))
                            Text("车载音响优化")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text(carProfileOn ? "已开" : "开启")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(carProfileOn ? .green : .white.opacity(0.65))
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(
                            carProfileOn ? Color.green.opacity(0.20) : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        studioSheetTab = .effects
                    } label: {
                        Text("详细 EQ")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 0.75))
    }

    // MARK: - Center Module 2: Collapsible Professional Music Tuning

    private var centeredTuningModule: some View {
        VStack(alignment: .leading, spacing: tuningCollapsed ? 0 : 12) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        tuningCollapsed.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "tuningfork")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(!studio.tuning.isDefault && !settings.lowPowerMode ? Theme.accent : .white)
                        Text("专业音乐调节")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Text(tuningSummary)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(!studio.tuning.isDefault && !settings.lowPowerMode ? .white : .white.opacity(0.75))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                !studio.tuning.isDefault && !settings.lowPowerMode ? Theme.accent.opacity(0.75) : Color.white.opacity(0.12),
                                in: Capsule()
                            )
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: tuningCollapsed ? "chevron.down" : "chevron.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !studio.tuning.isDefault {
                    Button("还原") {
                        studio.resetTuningToDefault()
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.18), in: Capsule())
                    .buttonStyle(.plain)
                }
            }

            if !tuningCollapsed {
                if settings.lowPowerMode {
                    powerSaverBypassNotice
                }

                // 1. BPM & Musical Key Info + 1-Tap Reset
                HStack(spacing: 8) {
                    if studio.isAnalyzingTheory {
                        ProgressView().controlSize(.mini).tint(.white)
                        Text("正在识别 BPM 与调性…")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.72))
                    } else if let info = studio.currentTrackTheory {
                        Label(info.formattedBPM, systemImage: "metronome")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        if let key = info.keyName {
                            Label(key, systemImage: "music.note")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    } else {
                        Text("缓存后自动识别曲目 BPM 与调性")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    Spacer(minLength: 4)
                    Button("一键恢复默认") {
                        studio.resetTuningToDefault()
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.14), in: Capsule())
                    .buttonStyle(.plain)
                    .disabled(studio.tuning.isDefault)
                }

                // 2. Draggable Semitone Pitch Shift (Preserves Speed)
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("升降调（变调不变速）")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("滑动或点按调节半音调高，保持原曲速度")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                        Spacer()
                        Text(studio.tuning.pitchSummary)
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(studio.tuning.semitones != 0 ? Theme.accent : .white.opacity(0.85))
                    }

                    HStack(spacing: 10) {
                        drivingStepButton(icon: "minus") {
                            ensureTuningActive()
                            studio.tuning.semitones = max(-12, studio.tuning.semitones - 1)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(studio.tuning.semitones) },
                                set: { val in
                                    let rounded = Int(val.rounded())
                                    if rounded != studio.tuning.semitones {
                                        ensureTuningActive()
                                        studio.tuning.semitones = rounded
                                    }
                                }
                            ),
                            in: -12...12,
                            step: 1
                        )
                        .tint(Theme.accent)

                        drivingStepButton(icon: "plus") {
                            ensureTuningActive()
                            studio.tuning.semitones = min(12, studio.tuning.semitones + 1)
                        }
                    }

                    HStack(spacing: 7) {
                        drivingTuningChip("原调 0", highlighted: studio.tuning.semitones == 0 && abs(studio.tuning.cents) < 0.5) {
                            studio.tuning.semitones = 0
                            studio.tuning.cents = 0
                        }
                        drivingTuningChip("降 2 键", highlighted: studio.tuning.semitones == -2 && abs(studio.tuning.cents) < 0.5) {
                            ensureTuningActive()
                            studio.tuning.cents = 0
                            studio.tuning.semitones = -2
                        }
                        drivingTuningChip("升 2 键", highlighted: studio.tuning.semitones == 2 && abs(studio.tuning.cents) < 0.5) {
                            ensureTuningActive()
                            studio.tuning.cents = 0
                            studio.tuning.semitones = 2
                        }
                    }

                    // Stepless varispeed compensation quick presets for zero-artifact pitch shift while driving
                    VStack(alignment: .leading, spacing: 6) {
                        let compPct = Int((studio.tuning.clampedPitchSpeedCompensation * 100).rounded())
                        HStack {
                            Text("变速无极补偿（降调去电音）")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.75))
                            Spacer()
                            Text(compPct == 0 ? "0% 原速" : String(format: "%d%% · %.2fx", compPct, studio.tuning.varispeedRate))
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(compPct > 0 ? Theme.accent : .white.opacity(0.7))
                        }
                        Slider(value: $studio.tuning.pitchSpeedCompensation, in: 0...1)
                            .tint(Theme.accent)
                        HStack(spacing: 7) {
                            drivingTuningChip("0% 原速", highlighted: studio.tuning.clampedPitchSpeedCompensation < 0.02) {
                                studio.tuning.pitchSpeedCompensation = 0.0
                            }
                            drivingTuningChip("50% 补偿", highlighted: abs(studio.tuning.clampedPitchSpeedCompensation - 0.5) < 0.05) {
                                studio.tuning.pitchSpeedCompensation = 0.5
                            }
                            drivingTuningChip("100% 无损", highlighted: studio.tuning.clampedPitchSpeedCompensation > 0.98) {
                                studio.tuning.pitchSpeedCompensation = 1.0
                            }
                        }
                    }
                }
                .padding(11)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                // 3. Playback Speed Quick Rate Buttons Only (Preserves Pitch)
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("播放速度（独立变速）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Text(String(format: "%.2fx", studio.tuning.effectivePlaybackRate))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(abs(studio.tuning.effectivePlaybackRate - 1.0) >= 0.01 ? Theme.accent : .white.opacity(0.75))
                    }

                    HStack(spacing: 6) {
                        ForEach([
                            (label: "0.75x", rate: 0.75),
                            (label: "0.85x", rate: 0.85),
                            (label: "1.0x", rate: 1.0),
                            (label: "1.15x", rate: 1.15),
                            (label: "1.25x", rate: 1.25),
                            (label: "1.5x", rate: 1.5),
                        ], id: \.label) { item in
                            drivingTuningChip(
                                item.label,
                                highlighted: abs(studio.tuning.speed - item.rate) < 0.01
                            ) {
                                studio.tuning.speed = item.rate
                            }
                        }
                    }

                    if let detectedBPM = studio.currentTrackTheory?.bpm, detectedBPM > 20 {
                        let currentBPM = detectedBPM * Double(studio.tuning.effectivePlaybackRate)
                        Text("当前实时节奏：约 \(Int(currentBPM.rounded())) BPM")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .padding(11)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                // 4. Per-Track Memory & Detailed Studio Shortcut
                HStack(spacing: 8) {
                    Toggle(isOn: $studio.rememberPerTrackTuning) {
                        Text("单曲记忆升降调与速度")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .tint(Theme.accent)

                    Button {
                        studioSheetTab = .tuning
                    } label: {
                        Text("更多调音")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 0.75))
    }

    private var powerSaverBypassNotice: some View {
        Button {
            settings.lowPowerMode = false
            ToastCenter.shared.show("已关闭轻量省电模式，音效与调节已恢复")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(.green)
                Text("当前处于轻量省电模式，实时音频 DSP 已旁路 · 点此恢复")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private func ensureTuningActive() {
        if settings.lowPowerMode { settings.lowPowerMode = false }
    }

    private func drivingTuningChip(_ title: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(highlighted ? Theme.accent : .white.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func drivingStepButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 34)
                .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Playback Progress Scrubber + Blind-Touch Chorus Jump Bar

    private var scrubberOnlyCard: some View {
        let chorus = chorusLocator.segment(for: player.currentTrack?.id)
        let inChorus = chorus?.contains(player.livePlaybackTime) ?? false
        return VStack(spacing: 8) {
            NowPlayingScrubber(showsRemainingTime: true, rowHeight: 42, trackHeight: 8, showsQualityControl: false)

            if let track = player.currentTrack, player.duration > 10 {
                let previewOn = settings.chorusPreviewModeEnabled
                let previewActive = chorusLocator.isPreviewCountdownActive
                HStack(spacing: 8) {
                    let drivingChorusLabel = HStack(spacing: 8) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle((inChorus || previewActive) ? .white : Theme.accent)
                        Text(
                            previewActive
                                ? "高潮连播 · 剩余 \(chorusLocator.previewRemainingSeconds ?? 0)s"
                                : (inChorus ? "高潮段落播放中" : "一键直达音乐高潮")
                        )
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        if let chorus, !previewActive {
                            Text(chorus.formattedStart)
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(inChorus ? .white.opacity(0.95) : Theme.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(inChorus ? Color.white.opacity(0.22) : Theme.accent.opacity(0.18), in: Capsule())
                        }
                        Spacer(minLength: 4)
                        if !previewActive {
                            Text(chorus?.source.rawValue ?? "高潮节点")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(
                        (inChorus || previewActive) ? Theme.accent.opacity(0.78) : Color.white.opacity(0.11),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke((inChorus || previewActive) ? Color.white.opacity(0.28) : Theme.accent.opacity(0.32), lineWidth: 0.85)
                    )

                    let drivingAutoChipLabel = Text(previewOn ? "连播 \(settings.chorusPreviewDurationSeconds)s" : "连播")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .frame(height: 40)
                        .background(
                            previewOn ? Theme.accent : Color.white.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )

                    #if os(iOS)
                    Menu {
                        ChorusQuickMenuItems(player: player)
                    } label: {
                        drivingChorusLabel
                    } primaryAction: {
                        chorusLocator.jumpToChorus(in: player)
                    }
                    .menuOrder(.fixed)
                    .accessibilityLabel("一键跳转至《\(track.name)》音乐高潮节点，长按打开高潮速听菜单")

                    Menu {
                        ChorusQuickMenuItems(player: player)
                    } label: {
                        drivingAutoChipLabel
                    } primaryAction: {
                        chorusLocator.toggleChorusPreviewMode(in: player)
                    }
                    .menuOrder(.fixed)
                    .accessibilityLabel(previewOn ? "关闭高潮速听连播，长按切换时长" : "开启高潮速听连播，长按切换时长")
                    #else
                    Button {
                        chorusLocator.jumpToChorus(in: player)
                    } label: {
                        drivingChorusLabel
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        ChorusQuickMenuItems(player: player)
                    }
                    .accessibilityLabel("一键跳转至《\(track.name)》音乐高潮节点")

                    Button {
                        chorusLocator.toggleChorusPreviewMode(in: player)
                    } label: {
                        drivingAutoChipLabel
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        ChorusQuickMenuItems(player: player)
                    }
                    .accessibilityLabel(previewOn ? "关闭高潮速听连播" : "开启高潮速听连播")
                    #endif
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Oversized Blind-Touch Transport Row

    private var transportRow: some View {
        HStack(spacing: 24) {
            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 62)
                    .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上一首")

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(Theme.accentGradient, in: Circle())
                    .shadow(color: Theme.accent.opacity(0.42), radius: 14, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 62)
                    .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("下一首")
        }
        .padding(.vertical, 2)
    }

    // MARK: - Driving Quick Actions Row (includes on-demand Play Queue drawer)

    private var quickActionsRow: some View {
        let liked = player.currentTrack.map { account.isLiked($0.id) } ?? false
        return HStack(spacing: 9) {
            drivingQuickButton(
                icon: "list.bullet",
                label: totalQueueCount > 0 ? "列表 \(totalQueueCount)" : "列表",
                tint: .white
            ) {
                showQueueDrawer = true
            }

            drivingQuickButton(
                icon: liked ? "heart.fill" : "heart",
                label: liked ? "已喜欢" : "喜欢",
                tint: liked ? Theme.accent : .white
            ) {
                guard let id = player.currentTrack?.id else { return }
                Task { await account.toggleLike(trackID: id) }
            }

            drivingQuickButton(icon: "sparkles", label: "相似", tint: .white) {
                if player.currentTrack != nil {
                    restoreLastSimilar = false
                    showSimilarSongs = true
                }
            }

            drivingQuickButton(
                icon: sleepTimer.state.isActive ? "timer.circle.fill" : "moon.zzz.fill",
                label: sleepTimer.state.isActive ? "定时中" : "定时",
                tint: sleepTimer.state.isActive ? Theme.accent : .white
            ) {
                showSleepTimer = true
            }

            drivingQuickButton(
                icon: "music.note.list",
                label: "歌单",
                tint: player.pendingPlaylistSwitch != nil ? Theme.accent : .white
            ) {
                showPlaylistSwitcher = true
            }

            drivingQuickButton(
                icon: player.playbackMode.symbolName,
                label: player.playbackMode.shortTitle,
                tint: player.playbackMode.isHighlighted ? Theme.accent : .white.opacity(0.84)
            ) {
                #if os(iOS)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                #endif
                player.cyclePlaybackModeForExternalControl()
            }
            .contextMenu {
                ForEach(PlaybackMode.allCases) { mode in
                    Button {
                        player.setPlaybackMode(mode, triggeredByUser: true)
                    } label: {
                        if player.playbackMode == mode {
                            Label(mode.displayName, systemImage: "checkmark")
                        } else {
                            Label(mode.displayName, systemImage: mode.symbolName)
                        }
                    }
                }
            }
            .accessibilityLabel("播放模式：\(player.playbackMode.displayName)，轻点直接切换，长按选择特定模式")
        }
    }

    @ViewBuilder
    private var drivingVolumeCard: some View {
        if settings.showInAppVolumeControl {
            Group {
                #if os(iOS) && !targetEnvironment(simulator)
                if settings.preferSystemVolumeHUD {
                    InAppVolumeControlBar(
                        player: player,
                        trackHeight: 7,
                        buttonSize: 32,
                        badgeText: "应用内增益"
                    )
                } else {
                    IOSSystemVolumeSlider(
                        trackHeight: 7,
                        showsLevelIcon: false,
                        showsStepButtons: true,
                        showsPercentage: true
                    )
                }
                #else
                InAppVolumeControlBar(
                    player: player,
                    trackHeight: 7,
                    buttonSize: 32
                )
                #endif
            }
            .frame(minHeight: 40)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func drivingQuickButton(icon: String, label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(tint)
                    .modifier(PlayerSymbolTransition(symbol: icon))
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .contentTransition(.opacity)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func applyKeepAwake(_ enabled: Bool) {
        #if os(iOS)
        if settings.lowPowerMode {
            UIApplication.shared.isIdleTimerDisabled = false
            return
        }
        UIApplication.shared.isIdleTimerDisabled = (enabled && settings.drivingModeKeepAwake) || settings.keepNowPlayingAwake
        #endif
    }
}

// MARK: - On-Demand High-Contrast Driving Queue Drawer

/// Pop-up driving play queue sheet: stays hidden until tapped so it never occupies
/// the screen permanently, with enlarged touch targets for quick one-tap switching.
private struct DrivingQueueSheet: View {
    private enum QueueTab: String, CaseIterable {
        case upcoming = "待播清单"
        case history = "播放历史"
    }

    @EnvironmentObject private var player: PlayerService
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var history = LocalPlaybackHistory.shared
    @State private var selectedTab: QueueTab = .upcoming

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Label("播放列表", systemImage: "list.bullet")
                    .font(.headline)
                    .foregroundStyle(.white)
                Picker("", selection: $selectedTab) {
                    ForEach(QueueTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 168)
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider().overlay(.white.opacity(0.12))

            if selectedTab == .upcoming {
                if let current = player.currentTrack {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            Text("正在播放")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.6))
                                .padding(.top, 4)

                            drivingQueueRow(track: current, isCurrent: true) {
                                player.togglePlayPause()
                            }

                            if !player.upcomingTracks.isEmpty {
                                Text("接下来播放（\(player.upcomingTracks.count)）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .padding(.top, 8)

                                ForEach(Array(player.upcomingTracks.prefix(120).enumerated()), id: \.offset) { idx, track in
                                    drivingQueueRow(track: track, isCurrent: false, index: idx + 1) {
                                        player.jumpToUpcoming(at: idx, matching: track.id)
                                        dismiss()
                                    }
                                }
                            } else {
                                Text("队列中暂无更多待播歌曲")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.5))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 24)
                            }
                        }
                        .padding(16)
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note.list")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.5))
                        Text("当前播放列表为空")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                if history.records.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.5))
                        Text("暂无播放历史记录")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(history.records.prefix(100).enumerated()), id: \.offset) { idx, record in
                                drivingQueueRow(track: record.song, isCurrent: player.currentTrack?.id == record.song.id, index: idx + 1) {
                                    player.playTrack(record.song)
                                    dismiss()
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .task {
            if !history.isLoaded { await history.load() }
        }
        .background(Color(red: 0.09, green: 0.09, blue: 0.11).ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 460, idealHeight: 540)
        #endif
    }

    private func drivingQueueRow(track: Track, isCurrent: Bool, index: Int? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let index {
                    Text("\(index)")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 22)
                } else {
                    Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.accent)
                        .frame(width: 22)
                }

                CachedAsyncImage(url: track.album.picUrl?.resizedImageURL(120), animated: false)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.name)
                        .font(.subheadline.weight(isCurrent ? .bold : .semibold))
                        .foregroundStyle(isCurrent ? Theme.accent : .white)
                        .lineLimit(1)
                    Text(track.artistNames.isEmpty ? "未知歌手" : track.artistNames)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isCurrent {
                    Text(player.isPlaying ? "播放中" : "已暂停")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.accent, in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: 60)
            .background(
                isCurrent ? Theme.accent.opacity(0.16) : Color.white.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isCurrent ? Theme.accent.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
