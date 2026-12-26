import SwiftUI

enum AudioStudioTab: String, CaseIterable, Identifiable {
    case effects = "专业音效"
    case tuning = "专业调节"
    case accompaniment = "伴奏与分轨"

    var id: String { rawValue }
}

/// Native, lightweight secondary panel for Professional Audio FX, Pro Playback
/// Tuning, and Online Accompaniment / Optional Local AI Stem Separation.
/// Matches Coda's visual design system on macOS, iPadOS, and iPhone.
struct AudioStudioSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var studio = AudioStudioManager.shared
    @ObservedObject private var metronome = MetronomeEngine.shared
    @ObservedObject private var accompaniment = AccompanimentCoordinator.shared
    @ObservedObject private var stemModels = StemModelManager.shared
    @ObservedObject private var stemMixer = StemMixerPlayer.shared
    @EnvironmentObject private var player: PlayerService

    private var sheetSurface: Color {
        colorScheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.13) : Color(red: 0.96, green: 0.96, blue: 0.98)
    }

    private var cardSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.075) : Color.white
    }

    private var cardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    @State private var selectedTab: AudioStudioTab
    @State private var selectedCategory: AudioEffectCategory = .appleMaster
    @State private var showSavePresetAlert = false
    @State private var newPresetName = ""
    @State private var showSaveTuningAlert = false
    @State private var newTuningPresetName = ""
    @State private var showModelManager = false
    @State private var showKaraokeStudio = false
    @State private var targetBPMText = ""

    init(initialTab: AudioStudioTab = .effects) {
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("功能分区", selection: $selectedTab) {
                    ForEach(AudioStudioTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, Theme.Spacing.component)
                .padding(.vertical, Theme.Spacing.small)

                Divider().opacity(0.4)

                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                        switch selectedTab {
                        case .effects:
                            effectsContent
                        case .tuning:
                            tuningContent
                        case .accompaniment:
                            accompanimentContent
                        }
                    }
                    .padding(Theme.Spacing.component)
                }
                .scrollContentBackground(.hidden)
            }
            .background(sheetSurface.ignoresSafeArea())
            .navigationTitle("音效与专业调节")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if player.currentTrack != nil {
                        Button {
                            showKaraokeStudio = true
                        } label: {
                            Label("K 歌", systemImage: "mic.fill")
                        }
                    }
                }
            }
        }
        .preferredColorScheme(colorScheme)
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 560, idealHeight: 680)
        #endif
        .alert("保存自定义音效预设", isPresented: $showSavePresetAlert) {
            TextField("预设名称", text: $newPresetName)
            Button("取消", role: .cancel) { newPresetName = "" }
            Button("保存") {
                _ = studio.saveCurrentAsCustomPreset(name: newPresetName)
                newPresetName = ""
            }
        }
        .alert("保存调音预设", isPresented: $showSaveTuningAlert) {
            TextField("预设名称", text: $newTuningPresetName)
            Button("取消", role: .cancel) { newTuningPresetName = "" }
            Button("保存") {
                studio.saveCurrentTuningPreset(name: newTuningPresetName)
                newTuningPresetName = ""
            }
        }
        .sheet(isPresented: $showModelManager) {
            NavigationStack {
                StemModelsManagementPage()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showModelManager = false }
                        }
                    }
            }
            .preferredColorScheme(colorScheme)
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 460)
            #endif
        }
        .sheet(isPresented: $showKaraokeStudio) {
            if let track = player.currentTrack {
                KaraokeStudioView(track: track)
                    .environmentObject(player)
            }
        }
    }

    private var equalizerControls: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            Toggle("均衡器与前级增益", isOn: $studio.equalizerEnabled)
                .font(Theme.Typography.cardTitle)
                .tint(Theme.accent)
                .accessibilityIdentifier("studioEqualizerEnabled")
            if studio.equalizerEnabled {
                Picker("均衡器模式", selection: $studio.simpleEqualizer) {
                    Text("3 段").tag(true)
                    Text("10 段").tag(false)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("studioEqualizerMode")
                if studio.simpleEqualizer {
                    ForEach(StudioToneBand.allCases, id: \.rawValue) { band in
                        studioSliderRow(
                            title: band.title,
                            valueText: String(format: "%+.1f dB", band.level(in: studio.eqGains)),
                            value: Binding(get: { Double(band.level(in: studio.eqGains)) }, set: { value in
                                if !studio.fxEnabled { studio.fxEnabled = true }
                                studio.eqGains = band.adjusting(studio.eqGains, to: Float(value))
                            }),
                            range: -12...12)
                    }
                    Text("三段滑块按频段成组调整，同步到十段曲线。").font(.caption).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 4) {
                        ForEach(0..<10, id: \.self) { idx in
                            VStack(spacing: 6) {
                                Text(String(format: "%+.0f", studio.eqGains[idx]))
                                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                                    .foregroundStyle(abs(studio.eqGains[idx]) >= 0.5 ? Theme.accent : .secondary)

                                VerticalGainSlider(value: Binding(
                                    get: { studio.eqGains[idx] },
                                    set: { newVal in
                                        if !studio.fxEnabled { studio.fxEnabled = true }
                                        studio.eqGains[idx] = newVal
                                    }
                                ), range: -12...12)
                                .frame(height: 112)

                                Text(AudioEffectPreset.bandLabels[idx])
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }

                studioSliderRow(
                    title: "前级增益 (Preamp)",
                    valueText: String(format: "%+.1f dB", studio.preampDB),
                    value: Binding(get: { Double(studio.preampDB) }, set: {
                        if !studio.fxEnabled { studio.fxEnabled = true }
                        studio.preampDB = Float($0)
                    }),
                    range: -12...6
                )
                Button("保存为预设") { showSavePresetAlert = true }
                    .font(Theme.Typography.caption.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
            } else {
                Text("已暂停均衡器、设备频响补偿与前级增益。其他音效和原曲线保持不变。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Tab 1: Professional Audio FX

    private var effectsContent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            // Master Toggle Card
            studioCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("专业音效引擎")
                            .font(Theme.Typography.cardTitle)
                        Text(studio.fxEnabled ? "实时本地 DSP 处理中 · 零网络依赖" : "当前直通原声播放 · 零额外 CPU / 耗电")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $studio.fxEnabled)
                        .labelsHidden()
                        .tint(Theme.accent)
                }
            }

            // Preset Categories & Grid
            VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                HStack {
                    Text("音效预设")
                        .font(Theme.Typography.cardTitle)
                    Spacer()
                    Button("恢复原声") {
                        studio.resetEffectsToFlat()
                    }
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AudioEffectCategory.allCases) { category in
                            Button {
                                selectedCategory = category
                            } label: {
                                Label(category.rawValue, systemImage: category.systemImage)
                                    .font(Theme.Typography.caption.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        selectedCategory == category ? Theme.accent : Color.primary.opacity(0.07),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(selectedCategory == category ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                let presets = studio.allPresets.filter { $0.category == selectedCategory }
                if presets.isEmpty {
                    Text("暂无自定义预设，调节下方均衡器后点击「保存为预设」即可添加。")
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(presets) { preset in
                            let isSelected = studio.selectedPresetID == preset.id && (studio.fxEnabled || preset.id == AudioEffectPreset.flat.id)
                            Button {
                                studio.selectPreset(preset)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(preset.name)
                                            .font(Theme.Typography.trackTitle)
                                            .foregroundStyle(isSelected ? Theme.accent : .primary)
                                            .lineLimit(1)
                                        Spacer()
                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 13))
                                                .foregroundStyle(Theme.accent)
                                        }
                                    }
                                    Text(preset.summary)
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.Radius.large)
                                        .fill(isSelected ? Theme.accent.opacity(0.12) : Color.primary.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.Radius.large)
                                        .stroke(isSelected ? Theme.accent.opacity(0.55) : Color.clear, lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if !preset.isBuiltIn {
                                    Button(role: .destructive) {
                                        studio.deleteCustomPreset(preset.id)
                                    } label: {
                                        Label("删除预设", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            studioCard { equalizerControls }

            // Spatial, Environment, Bass, Tube Warmth & Mastering Clarity Fine Controls
            studioCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    Text("空间声场、胆机模拟与母带解析")
                        .font(Theme.Typography.cardTitle)

                    HStack {
                        Text("空间音效")
                            .font(Theme.Typography.body)
                        Spacer()
                        Picker("空间音效", selection: Binding(
                            get: { studio.spatialMode },
                            set: {
                                if $0 != .off && !studio.fxEnabled { studio.fxEnabled = true }
                                studio.spatialMode = $0
                                if $0 != .off && studio.spatialDepth < 0.2 { studio.spatialDepth = 0.6 }
                            }
                        )) {
                            ForEach(AudioSpatialMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .labelsHidden()
                    }

                    if studio.spatialMode != .off {
                        studioSliderRow(
                            title: "空间深度",
                            valueText: "\(Int(studio.spatialDepth * 100))%",
                            value: Binding(get: { Double(studio.spatialDepth) }, set: { studio.spatialDepth = Float($0) }),
                            range: 0...1
                        )
                    }

                    HStack {
                        Text("环境混响")
                            .font(Theme.Typography.body)
                        Spacer()
                        Picker("环境混响", selection: Binding(
                            get: { studio.reverbKind },
                            set: {
                                if $0 != .off && !studio.fxEnabled { studio.fxEnabled = true }
                                studio.reverbKind = $0
                                if $0 != .off && studio.reverbWetMix < 5 { studio.reverbWetMix = 22 }
                            }
                        )) {
                            ForEach(AudioReverbKind.allCases) { kind in
                                Text(kind.rawValue).tag(kind)
                            }
                        }
                        .labelsHidden()
                    }

                    if studio.reverbKind != .off {
                        studioSliderRow(
                            title: "混响湿度",
                            valueText: "\(Int(studio.reverbWetMix))%",
                            value: Binding(get: { Double(studio.reverbWetMix) }, set: { studio.reverbWetMix = Float($0) }),
                            range: 0...75
                        )
                    }

                    studioSliderRow(
                        title: "谐波重低音激励",
                        valueText: "\(Int(studio.bassPunch * 100))%",
                        value: Binding(get: { Double(studio.bassPunch) }, set: {
                            if $0 > 0.01 && !studio.fxEnabled { studio.fxEnabled = true }
                            studio.bassPunch = Float($0)
                        }),
                        range: 0...1
                    )

                    studioSliderRow(
                        title: "高频细节解析",
                        valueText: "\(Int(studio.detailExciter * 100))%",
                        value: Binding(get: { Double(studio.detailExciter) }, set: {
                            if $0 > 0.01 && !studio.fxEnabled { studio.fxEnabled = true }
                            studio.detailExciter = Float($0)
                        }),
                        range: 0...1
                    )

                    studioSliderRow(
                        title: "电子管胆机温暖谐波",
                        valueText: "\(Int(studio.tubeWarmth * 100))%",
                        value: Binding(get: { Double(studio.tubeWarmth) }, set: {
                            if $0 > 0.01 && !studio.fxEnabled { studio.fxEnabled = true }
                            studio.tubeWarmth = Float($0)
                        }),
                        range: 0...1
                    )

                    studioSliderRow(
                        title: "母带瞬态清晰度 & 空气感",
                        valueText: "\(Int(studio.transientClarity * 100))%",
                        value: Binding(get: { Double(studio.transientClarity) }, set: {
                            if $0 > 0.01 && !studio.fxEnabled { studio.fxEnabled = true }
                            studio.transientClarity = Float($0)
                        }),
                        range: 0...1
                    )
                }
            }

            // Device Optimization & Dynamics / Anti-Clipping
            studioCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    Text("设备声学优化与防爆音保护")
                        .font(Theme.Typography.cardTitle)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(DeviceOptimizationProfile.allCases) { profile in
                            let selected = studio.deviceProfile == profile
                            Button {
                                if profile != .none && !studio.fxEnabled { studio.fxEnabled = true }
                                studio.deviceProfile = profile
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: profile.systemImage)
                                        .font(.system(size: 14))
                                        .foregroundStyle(selected ? Theme.accent : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(profile.rawValue)
                                            .font(Theme.Typography.secondary.weight(.medium))
                                            .foregroundStyle(selected ? Theme.accent : .primary)
                                            .lineLimit(1)
                                        Text(profile.subtitle)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.Radius.standard)
                                        .fill(selected ? Theme.accent.opacity(0.12) : Color.primary.opacity(0.05))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider().opacity(0.4)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("音量均衡与动态优化")
                                .font(Theme.Typography.body)
                            Text(studio.dynamicsMode.subtitle)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("动态模式", selection: Binding(
                            get: { studio.dynamicsMode },
                            set: {
                                if $0 != .off && !studio.fxEnabled { studio.fxEnabled = true }
                                studio.dynamicsMode = $0
                            }
                        )) {
                            ForEach(DynamicsMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .labelsHidden()
                    }

                    Toggle(isOn: $studio.antiClippingEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("防爆音母带限幅器 (-1 dBFS)")
                                .font(Theme.Typography.body)
                            Text("大幅增益低音或 EQ 时防止削波失真与爆音")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)
                }
            }
        }
    }

    // MARK: - Tab 2: Professional Playback Tuning

    private var tuningContent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            // Detected BPM & Key + Quick Reset
            studioCard {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(player.currentTrack?.name ?? "当前未播放歌曲")
                            .font(Theme.Typography.cardTitle)
                            .lineLimit(1)
                        HStack(spacing: 10) {
                            if studio.isAnalyzingTheory {
                                ProgressView().controlSize(.small)
                                Text("正在识别曲目 BPM 与调性…")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                            } else if let info = studio.currentTrackTheory {
                                Label(info.formattedBPM, systemImage: "metronome")
                                    .font(Theme.Typography.caption.weight(.medium))
                                    .foregroundStyle(Theme.accent)
                                if let key = info.keyName {
                                    Label(key, systemImage: "music.note")
                                        .font(Theme.Typography.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text("曲目缓存后自动识别 BPM 与调性")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer()
                    Button("一键恢复默认") {
                        studio.resetTuningToDefault()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(studio.tuning.isDefault)
                }
            }

            // Pitch Shift (Semitones + Fine Cents + Stepless Varispeed Compensation)
            studioCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(studio.tuning.clampedPitchSpeedCompensation >= 0.99
                                 ? "升降调（原生无损变速变调）"
                                 : (studio.tuning.clampedPitchSpeedCompensation >= 0.01
                                    ? "升降调（无极变速补偿）"
                                    : "升降调（变调不变速）"))
                                .font(Theme.Typography.cardTitle)
                            Text(studio.tuning.clampedPitchSpeedCompensation >= 0.99
                                 ? "由无损 Varispeed 引擎直接变调，降调零电音、保留自然模拟质感"
                                 : "以半音为单位调节演唱调高；拉高下方变速无极补偿可大幅减少降调电音感")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(studio.tuning.pitchSummary)
                            .font(Theme.Typography.secondary.weight(.semibold).monospacedDigit())
                            .foregroundStyle(studio.tuning.semitones != 0 || abs(studio.tuning.cents) >= 0.5 ? Theme.accent : .secondary)
                    }

                    HStack(spacing: 12) {
                        Button {
                            studio.tuning.semitones = max(-12, studio.tuning.semitones - 1)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 22))
                        }
                        .buttonStyle(.plain)

                        Slider(
                            value: Binding(
                                get: { Double(studio.tuning.semitones) },
                                set: { studio.tuning.semitones = Int($0.rounded()) }
                            ),
                            in: -12...12,
                            step: 1
                        )
                        .tint(Theme.accent)

                        Button {
                            studio.tuning.semitones = min(12, studio.tuning.semitones + 1)
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 22))
                        }
                        .buttonStyle(.plain)
                    }

                    studioSliderRow(
                        title: "精细音高微调 (Cents)",
                        valueText: String(format: "%+.0f 音分", studio.tuning.cents),
                        value: $studio.tuning.cents,
                        range: -50...50
                    )

                    Divider().opacity(0.35)

                    // Stepless Varispeed Speed Compensation (0% ... 100% continuous)
                    VStack(alignment: .leading, spacing: 6) {
                        let compPct = Int((studio.tuning.clampedPitchSpeedCompensation * 100).rounded())
                        let compValueText: String = {
                            if compPct == 0 {
                                return "0%（保持原速）"
                            }
                            if abs(studio.tuning.totalPitchCents) < 0.5 {
                                return "\(compPct)%（待升降调生效）"
                            }
                            return compPct >= 100
                                ? String(format: "100%% · 无损 %.2fx", studio.tuning.varispeedRate)
                                : String(format: "%d%% · 补偿 %.2fx", compPct, studio.tuning.varispeedRate)
                        }()

                        studioSliderRow(
                            title: "变速无极补偿（降调去电音）",
                            valueText: compValueText,
                            value: $studio.tuning.pitchSpeedCompensation,
                            range: 0...1
                        )

                        Text("连续无极调节：0% 严守原速，100% 全程走无损 Varispeed（零相位声码器失真），中间任意比例平滑平衡音质与节奏")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            ForEach([
                                (label: "0% 原速", value: 0.0),
                                (label: "35% 轻补", value: 0.35),
                                (label: "65% 自然", value: 0.65),
                                (label: "100% 无损", value: 1.0),
                            ], id: \.label) { preset in
                                quickPill(
                                    preset.label,
                                    highlighted: abs(studio.tuning.clampedPitchSpeedCompensation - preset.value) < 0.02
                                ) {
                                    studio.tuning.pitchSpeedCompensation = preset.value
                                }
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        quickPill("原调 0", highlighted: studio.tuning.semitones == 0 && abs(studio.tuning.cents) < 0.5) {
                            studio.tuning.semitones = 0
                            studio.tuning.cents = 0
                        }
                        quickPill("降 2 键", highlighted: studio.tuning.semitones == -2 && abs(studio.tuning.cents) < 0.5) {
                            studio.tuning.cents = 0
                            studio.tuning.semitones = -2
                        }
                        quickPill("升 2 键", highlighted: studio.tuning.semitones == 2 && abs(studio.tuning.cents) < 0.5) {
                            studio.tuning.cents = 0
                            studio.tuning.semitones = 2
                        }
                        quickPill("432 Hz (-32¢)", highlighted: studio.tuning.semitones == 0 && abs(studio.tuning.cents + 32) < 0.5) {
                            studio.tuning.semitones = 0
                            studio.tuning.cents = -32
                        }
                    }
                }
            }

            // Playback Speed (Preserves Pitch) + Target BPM
            studioCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    let speedLabel = abs(studio.tuning.varispeedRate - 1.0) >= 0.005
                        ? String(format: "%.2fx（总速 %.2fx）", studio.tuning.speed, studio.tuning.effectivePlaybackRate)
                        : String(format: "%.2fx", studio.tuning.speed)
                    studioSliderRow(
                        title: "播放速度（独立变速）",
                        valueText: speedLabel,
                        value: $studio.tuning.speed,
                        range: 0.5...2.0
                    )

                    HStack(spacing: 8) {
                        ForEach([
                            (label: "0.75x", rate: 0.75),
                            (label: "0.85x", rate: 0.85),
                            (label: "1x", rate: 1.0),
                            (label: "1.15x", rate: 1.15),
                            (label: "1.25x", rate: 1.25),
                            (label: "1.5x", rate: 1.5),
                        ], id: \.label) { option in
                            quickPill(option.label, highlighted: abs(studio.tuning.speed - option.rate) < 0.01) {
                                studio.tuning.speed = option.rate
                            }
                        }
                    }

                    if let detectedBPM = studio.currentTrackTheory?.bpm, detectedBPM > 20 {
                        let currentBPM = detectedBPM * Double(studio.tuning.effectivePlaybackRate)
                        HStack(spacing: 8) {
                            Text("当前节奏约 \(Int(currentBPM.rounded())) BPM")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            TextField("目标 BPM", text: $targetBPMText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 84)
                            Button("应用") {
                                if let val = Double(targetBPMText), val >= 40, val <= 260 {
                                    studio.setTargetBPM(val)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            // Vocal Timbre / Formant & Stereo Channel Controls
            studioCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    Text("人声音色（共振峰）与声场参数")
                        .font(Theme.Typography.cardTitle)

                    studioSliderRow(
                        title: "人声共振峰 / 音色",
                        valueText: String(format: "%+.1f", studio.tuning.formantShift),
                        value: $studio.tuning.formantShift,
                        range: -6...6
                    )

                    studioSliderRow(
                        title: "左右声道平衡",
                        valueText: abs(studio.tuning.balance) < 0.02 ? "居中" :
                            (studio.tuning.balance < 0 ? "偏左 \(Int(abs(studio.tuning.balance) * 100))%" : "偏右 \(Int(studio.tuning.balance * 100))%"),
                        value: $studio.tuning.balance,
                        range: -1...1
                    )

                    studioSliderRow(
                        title: "立体声宽度",
                        valueText: studio.tuning.stereoWidth < 0.05 ? "单声道" : "\(Int(studio.tuning.stereoWidth * 100))%",
                        value: $studio.tuning.stereoWidth,
                        range: 0...2.0
                    )
                }
            }

            // AB Paragraph Loop + Practice Metronome
            studioCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    Text("A-B 段落循环与练习节拍器")
                        .font(Theme.Typography.cardTitle)

                    HStack(spacing: 8) {
                        Button("设 A 点 (\(formatClock(studio.tuning.abLoopStart)))") {
                            studio.setABStart(player.progress)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("设 B 点 (\(formatClock(studio.tuning.abLoopEnd)))") {
                            studio.setABEnd(player.progress)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Toggle("循环", isOn: $studio.tuning.abLoopEnabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .tint(Theme.accent)
                            .disabled(studio.tuning.abLoopStart == nil || studio.tuning.abLoopEnd == nil)

                        Spacer()
                        if studio.tuning.abLoopStart != nil || studio.tuning.abLoopEnd != nil {
                            Button("清除") { studio.clearABLoop() }
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                                .buttonStyle(.plain)
                        }
                    }

                    Divider().opacity(0.4)

                    HStack(spacing: 10) {
                        Button {
                            metronome.toggle()
                        } label: {
                            Label(metronome.isRunning ? "停止节拍器" : "开启节拍器",
                                  systemImage: metronome.isRunning ? "stop.circle.fill" : "metronome.fill")
                                .font(Theme.Typography.secondary.weight(.medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(metronome.isRunning ? Theme.accent : .secondary)
                        .controlSize(.small)

                        Picker("拍号", selection: $metronome.timeSignature) {
                            ForEach(MetronomeTimeSignature.allCases) { sig in
                                Text(sig.rawValue).tag(sig)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 74)

                        if let bpm = studio.currentTrackTheory?.bpm, bpm >= 40, bpm <= 240 {
                            Button("同步曲速") {
                                metronome.bpm = (bpm * studio.tuning.speed).rounded()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Spacer()
                        if metronome.isRunning {
                            HStack(spacing: 4) {
                                ForEach(1...metronome.timeSignature.beatsPerBar, id: \.self) { beat in
                                    Circle()
                                        .fill(metronome.currentBeat == beat ? Theme.accent : Color.primary.opacity(0.18))
                                        .frame(width: beat == 1 ? 9 : 7, height: beat == 1 ? 9 : 7)
                                }
                            }
                        }
                    }

                    studioSliderRow(
                        title: "节拍器速度",
                        valueText: "\(Int(metronome.bpm)) BPM",
                        value: $metronome.bpm,
                        range: 40...240
                    )
                }
            }

            // Per-Track Memory & Custom Tuning Presets
            studioCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    Toggle("单曲记忆（为每首歌记住升降调与速度）", isOn: $studio.rememberPerTrackTuning)
                        .tint(Theme.accent)

                    HStack {
                        Text("调音预设")
                            .font(Theme.Typography.secondary.weight(.medium))
                        Spacer()
                        Button("保存当前调音") {
                            showSaveTuningAlert = true
                        }
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                    }

                    if !studio.customTuningPresets.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(studio.customTuningPresets) { preset in
                                    Button(preset.name) {
                                        studio.applyTuningPreset(preset)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            studio.deleteTuningPreset(preset.id)
                                        } label: {
                                            Label("删除预设", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Accompaniment & Optional Local AI Stems

    private var accompanimentContent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            if let track = player.currentTrack {
                // Path 1: Online Accompaniment Search (Zero AI Model Download Required)
                studioCard {
                    VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("方式一：在线伴奏匹配")
                                    .font(Theme.Typography.cardTitle)
                                Text("免下载 AI 模型，直接从当前音源检索官方伴奏版本")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                accompaniment.searchOnlineAccompaniment(for: track)
                            } label: {
                                if accompaniment.isSearchingOnline {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("搜索伴奏", systemImage: "magnifyingglass")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                            .controlSize(.small)
                            .disabled(accompaniment.isSearchingOnline)
                        }

                        if accompaniment.onlineSearchedTrackID == track.id && !accompaniment.isSearchingOnline && accompaniment.onlineCandidates.isEmpty {
                            Text("暂未在当前平台搜到明确的官方伴奏，可尝试下方「本地 AI 分轨」或切换其他平台搜索。")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }

                        ForEach(accompaniment.onlineCandidates) { cand in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(cand.track.name)
                                            .font(Theme.Typography.trackTitle)
                                            .lineLimit(1)
                                        Text(cand.confidenceBadge)
                                            .font(Theme.Typography.badge)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Theme.accent.opacity(0.14), in: Capsule())
                                            .foregroundStyle(Theme.accent)
                                    }
                                    Text("\(cand.track.artistNames) · \(cand.matchReason)")
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("播放伴奏") {
                                    StemMixerPlayer.shared.stop()
                                    accompaniment.playOnlineAccompaniment(cand, for: track)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                // Path 2: Optional Local CoreML AI Stem Separation
                studioCard {
                    VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("方式二：本地 AI 人声与乐器分轨（可选）")
                                    .font(Theme.Typography.cardTitle)
                                Text("离线 CoreML 分轨，默认关闭不占内存；分离后支持原唱/伴奏/纯人声/跟唱与多轨调音")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("模型管理") {
                                showModelManager = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        switch accompaniment.separationPhase {
                        case .idle:
                            let method = SeparationSettings.method
                            if method != .local {
                                HStack {
                                    Label("当前通道：\(method.label)", systemImage: "cloud.fill")
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.blue)
                                    Spacer()
                                    Button("开始 AI 分轨") {
                                        accompaniment.startLocalAISeparation(for: track)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Theme.accent)
                                    .controlSize(.small)
                                }
                            } else if let model = stemModels.activeInstalledModel {
                                HStack {
                                    Label("已就绪：\(model.name)", systemImage: "checkmark.seal.fill")
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.green)
                                    Spacer()
                                    Button("开始 AI 分轨") {
                                        accompaniment.startLocalAISeparation(for: track)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Theme.accent)
                                    .controlSize(.small)
                                }
                            } else {
                                HStack {
                                    Text("尚未启用或下载本地 AI 模型，点击「模型管理」按需下载（支持 6 连接镜像加速）或切换云端分轨通道。")
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                            }

                        case .running(let progress, let status):
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(status)
                                        .font(Theme.Typography.caption)
                                    Spacer()
                                    Text("\(Int(progress * 100))%")
                                        .font(Theme.Typography.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Button("取消") {
                                        accompaniment.cancelLocalAISeparation()
                                    }
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(Theme.accent)
                                    .buttonStyle(.plain)
                                }
                                ProgressView(value: progress)
                                    .tint(Theme.accent)
                            }

                        case .ready:
                            VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                                HStack {
                                    Label("本地 AI 分轨已缓存（离线可用）", systemImage: "sparkles")
                                        .font(Theme.Typography.caption.weight(.medium))
                                        .foregroundStyle(.green)
                                    Spacer()
                                    if stemMixer.isLoaded {
                                        Button("切回主播放") {
                                            accompaniment.stopSeparatedStemsAndReturnToMainPlayer()
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    } else {
                                        Button("进入分轨播放") {
                                            accompaniment.activateSeparatedStemsPlayback(mode: .accompaniment)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(Theme.accent)
                                        .controlSize(.small)
                                    }
                                }

                                if stemMixer.isLoaded {
                                    Picker("听歌模式", selection: $stemMixer.mode) {
                                        ForEach(StemListeningMode.allCases) { m in
                                            Text(m.rawValue).tag(m)
                                        }
                                    }
                                    .pickerStyle(.segmented)

                                    HStack(spacing: 12) {
                                        Button {
                                            stemMixer.togglePlayPause()
                                        } label: {
                                            Image(systemName: stemMixer.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                                .font(.system(size: 28))
                                                .foregroundStyle(Theme.accent)
                                        }
                                        .buttonStyle(.plain)

                                        Slider(
                                            value: Binding(
                                                get: { stemMixer.currentTime },
                                                set: { stemMixer.seek(to: $0) }
                                            ),
                                            in: 0...max(stemMixer.duration, 1)
                                        )
                                        .tint(Theme.accent)

                                        Text(formatClock(stemMixer.currentTime))
                                            .font(Theme.Typography.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }

                                    studioSliderRow(title: "人声轨", valueText: "\(Int(stemMixer.vocalsVolume * 100))%",
                                                    value: Binding(get: { Double(stemMixer.vocalsVolume) }, set: { stemMixer.vocalsVolume = Float($0) }),
                                                    range: 0...1.2)
                                    if stemMixer.hasFourStems {
                                        studioSliderRow(title: "鼓组轨", valueText: "\(Int(stemMixer.drumsVolume * 100))%",
                                                        value: Binding(get: { Double(stemMixer.drumsVolume) }, set: { stemMixer.drumsVolume = Float($0) }),
                                                        range: 0...1.2)
                                        studioSliderRow(title: "贝斯轨", valueText: "\(Int(stemMixer.bassVolume * 100))%",
                                                        value: Binding(get: { Double(stemMixer.bassVolume) }, set: { stemMixer.bassVolume = Float($0) }),
                                                        range: 0...1.2)
                                        studioSliderRow(title: "其他乐器", valueText: "\(Int(stemMixer.otherVolume * 100))%",
                                                        value: Binding(get: { Double(stemMixer.otherVolume) }, set: { stemMixer.otherVolume = Float($0) }),
                                                        range: 0...1.2)
                                    } else {
                                        studioSliderRow(title: "伴奏轨", valueText: "\(Int(stemMixer.accompanimentVolume * 100))%",
                                                        value: Binding(get: { Double(stemMixer.accompanimentVolume) }, set: { stemMixer.accompanimentVolume = Float($0) }),
                                                        range: 0...1.2)
                                    }
                                }
                            }

                        case .failed(let message):
                            VStack(alignment: .leading, spacing: 6) {
                                Text(message)
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.orange)
                                Button("重试分轨") {
                                    accompaniment.startLocalAISeparation(for: track)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                // Transparent DSP Center-Vocal Reduction Fallback (Clearly Labeled)
                studioCard {
                    VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                        studioSliderRow(
                            title: "实时中置人声减弱（纯 DSP 应急，非 AI 分轨）",
                            valueText: studio.tuning.dspVocalSuppression < 0.01 ? "关闭" : "\(Int(studio.tuning.dspVocalSuppression * 100))%",
                            value: $studio.tuning.dspVocalSuppression,
                            range: 0...1
                        )
                        Text("仅在无在线伴奏且未下载 AI 模型时作为辅助参考，效果取决于原曲立体声混音；如需真正纯伴奏请优先使用上方两种方式。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                EmptyStateView(icon: "music.mic", title: "请先播放一首歌曲")
                    .frame(minHeight: 240)
            }
        }
    }

    // MARK: - Helpers

    private func studioCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(Theme.Spacing.component)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.large)
                    .stroke(cardBorder, lineWidth: 0.75)
            )
    }

    private func studioSliderRow(title: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(Theme.Typography.secondary)
                Spacer()
                Text(valueText)
                    .font(Theme.Typography.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
                .tint(Theme.accent)
        }
    }

    private func quickPill(_ title: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typography.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(highlighted ? Theme.accent : Color.primary.opacity(0.08), in: Capsule())
                .foregroundStyle(highlighted ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func formatClock(_ time: TimeInterval?) -> String {
        guard let time, time.isFinite, time >= 0 else { return "--:--" }
        let sec = Int(time)
        return String(format: "%d:%02d", sec / 60, sec % 60)
    }
}

/// Compact vertical EQ gain fader matching native Apple Music / macOS aesthetics.
private struct VerticalGainSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>

    var body: some View {
        GeometryReader { geo in
            let height = max(geo.size.height, 1)
            let normalized = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            let knobY = height * (1 - normalized)
            let centerY = height * 0.5

            ZStack {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 4)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 4, height: abs(knobY - centerY))
                    .position(x: geo.size.width / 2, y: (knobY + centerY) / 2)
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .frame(width: 14, height: 14)
                    .position(x: geo.size.width / 2, y: knobY)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let clampedY = min(max(drag.location.y, 0), height)
                        let ratio = Float(1 - clampedY / height)
                        let raw = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                        // Snap softly to 0 dB near center.
                        value = abs(raw) < 0.35 ? 0 : (raw * 2).rounded() / 2
                    }
            )
        }
    }
}
