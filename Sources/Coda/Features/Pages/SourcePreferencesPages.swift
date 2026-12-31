import SwiftUI

/// Configures unified priority ordering and individual enable/disable toggles
/// for official music platforms and imported custom audio sources.
struct AudioSourcePreferencesPage: View {
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var aggregate = AggregateMode.shared
    @ObservedObject private var customSources = CustomSourceStore.shared

    private var mode: PlaybackSourceMode {
        settings.playbackSourceMode
    }

    private var platforms: [MusicProvider] {
        aggregate.browsingProviders
    }

    private var allOrderedKeys: [String] {
        settings.resolvedAudioSourceKeys(platforms: platforms, customSources: customSources.sources)
    }

    private var visibleKeys: [String] {
        allOrderedKeys.filter(isVisible)
    }

    private func isVisible(_ key: String) -> Bool {
        switch mode {
        case .auto: return true
        case .official: return AudioSourcePreferenceKey.provider(from: key) != nil
        case .custom: return AudioSourcePreferenceKey.customID(from: key) != nil
        }
    }

    private func applyVisibleOrder(_ reorderedVisible: [String]) {
        var merged = allOrderedKeys
        var next = reorderedVisible.makeIterator()
        for index in merged.indices where isVisible(merged[index]) {
            if let value = next.next() {
                merged[index] = value
            }
        }
        settings.audioSourceOrder = merged
    }

    private var emptyMessage: LocalizedStringKey {
        switch mode {
        case .auto: return "当前没有可用的音乐平台或第三方音源"
        case .official: return "当前没有可用的官方平台"
        case .custom: return "当前没有可用的第三方音源"
        }
    }

    var body: some View {
        SettingsPageForm {
            SettingsPageHeader("音源优选顺序")

            Section {
                Toggle(isOn: $settings.customAudioSourceOrderEnabled) {
                    settingsRowLabel(
                        "启用自定义音源优选顺序",
                        "开启后按下方列表顺序和开关挑选音源；关闭后恢复自动竞速与默认策略。"
                    )
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("customAudioSourceOrderEnabled")
            }

            if settings.customAudioSourceOrderEnabled {
                Section {
                    let keys = visibleKeys
                    if keys.isEmpty {
                        Text(emptyMessage)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                            row(for: key, index: index, total: keys.count)
                                .deleteDisabled(true)
                        }
                        #if os(iOS)
                        .onMove { offsets, destination in
                            var updated = visibleKeys
                            updated.move(fromOffsets: offsets, toOffset: destination)
                            applyVisibleOrder(updated)
                        }
                        #endif
                    }
                } header: {
                    Text("优选顺序与开关")
                } footer: {
                    #if os(iOS)
                    Text("拖动调整顺序：开启后按顺位优先请求（首源先发、超时或未达标再顺延）；关闭官方平台仅停用音源，不影响浏览歌单。")
                    #else
                    Text("点击上下箭头调整顺序：开启后按顺位优先请求（首源先发、超时或未达标再顺延）；关闭官方平台仅停用音源，不影响浏览歌单。")
                    #endif
                }

                Section {
                    Button("恢复默认顺序与平台开关", role: .destructive) {
                        settings.resetAudioSourcePreferences()
                    }
                    .accessibilityIdentifier("resetAudioSourcePreferences")
                }
            }
        }
        #if os(iOS)
        .environment(\.editMode, .constant(settings.customAudioSourceOrderEnabled ? .active : .inactive))
        #endif
        .settingsPageTitle("音源优选顺序")
    }

    @ViewBuilder
    private func row(for key: String, index: Int, total: Int) -> some View {
        if let provider = AudioSourcePreferenceKey.provider(from: key) {
            HStack(spacing: 12) {
                PlatformMark(provider: provider, size: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.name)
                    Text("官方平台")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                #if os(macOS)
                reorderButtons(index: index, total: total)
                #endif
                Toggle("", isOn: Binding(
                    get: { settings.isAudioSourcePlatformEnabled(provider) },
                    set: { settings.setAudioSourcePlatformEnabled(provider, enabled: $0) }
                ))
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityLabel("启用 \(provider.name) 音源")
            }
        } else if let customID = AudioSourcePreferenceKey.customID(from: key),
                  let script = customSources.sources.first(where: { $0.id == customID }) {
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22, height: 22)
                    .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(script.name)
                        .lineLimit(1)
                    Text("第三方音源")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                #if os(macOS)
                reorderButtons(index: index, total: total)
                #endif
                Toggle("", isOn: Binding(
                    get: { script.isEnabled },
                    set: { customSources.setEnabled(script.id, $0) }
                ))
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityLabel("启用 \(script.name) 第三方音源")
            }
        }
    }

    #if os(macOS)
    private func reorderButtons(index: Int, total: Int) -> some View {
        HStack(spacing: 4) {
            Button {
                move(from: index, to: index - 1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)
            .accessibilityLabel("上移")

            Button {
                move(from: index, to: index + 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(index >= total - 1)
            .accessibilityLabel("下移")
        }
    }

    private func move(from source: Int, to target: Int) {
        var updated = visibleKeys
        guard updated.indices.contains(source), updated.indices.contains(target) else { return }
        let item = updated.remove(at: source)
        updated.insert(item, at: target)
        applyVisibleOrder(updated)
    }
    #endif
}

/// Configures priority ordering and enable/disable toggles for automatic lyrics selection.
struct LyricsSourcePreferencesPage: View {
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var plugins = PluginManager.shared

    private var orderedSources: [LyricsSource] {
        _ = plugins.lyricProviders
        return settings.resolvedLyricsSources(active: LyricsSource.activeProviders)
    }

    var body: some View {
        SettingsPageForm {
            SettingsPageHeader("歌词优选顺序")

            Section {
                Toggle(isOn: $settings.customLyricsSourceOrderEnabled) {
                    settingsRowLabel(
                        "启用自定义歌词优选顺序",
                        "开启后按下方顺序与开关自动优选歌词；关闭后恢复默认顺序。"
                    )
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("customLyricsSourceOrderEnabled")
                .onChange(of: settings.customLyricsSourceOrderEnabled) { _ in
                    Task<Void, Never> { await LyricsSelectionCache.shared.clear() }
                }
            }

            if settings.customLyricsSourceOrderEnabled {
                Section {
                    let sources = orderedSources
                    ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                        row(for: source, index: index, total: sources.count)
                            .deleteDisabled(true)
                    }
                    #if os(iOS)
                    .onMove { offsets, destination in
                        var updated = orderedSources.map(\.rawValue)
                        updated.move(fromOffsets: offsets, toOffset: destination)
                        settings.lyricsSourceOrder = updated
                        Task { await LyricsSelectionCache.shared.clear() }
                    }
                    #endif
                } header: {
                    Text("自动优选来源")
                } footer: {
                    #if os(iOS)
                    Text("拖动调整顺序（至少保留 1 个自动优选来源）；关闭后仅退出自动优选，仍可在播放页手动切换。本地同名 .lrc 始终优先。")
                    #else
                    Text("点击上下箭头调整顺序（至少保留 1 个自动优选来源）；关闭后仅退出自动优选，仍可在播放页手动切换。本地同名 .lrc 始终优先。")
                    #endif
                }

                Section {
                    Button("恢复默认顺序与开关", role: .destructive) {
                        settings.resetLyricsSourcePreferences()
                        Task { await LyricsSelectionCache.shared.clear() }
                    }
                    .accessibilityIdentifier("resetLyricsSourcePreferences")
                }
            }
        }
        #if os(iOS)
        .environment(\.editMode, .constant(settings.customLyricsSourceOrderEnabled ? .active : .inactive))
        #endif
        .settingsPageTitle("歌词优选顺序")
    }

    private func row(for source: LyricsSource, index: Int, total: Int) -> some View {
        let isEnabled = settings.isLyricsSourceEnabled(source)
        let enabledCount = orderedSources.filter { settings.isLyricsSourceEnabled($0) }.count
        let isLastEnabled = isEnabled && enabledCount <= 1
        return HStack(spacing: 12) {
            sourceIcon(for: source)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.title)
                Text(isLastEnabled ? String(localized: "至少保留 1 个自动优选来源") : sourceSubtitle(for: source))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            #if os(macOS)
            reorderButtons(index: index, total: total)
            #endif
            Toggle("", isOn: Binding(
                get: { settings.isLyricsSourceEnabled(source) },
                set: { newValue in
                    let applied = settings.setLyricsSourceEnabled(source, enabled: newValue, active: orderedSources)
                    if !applied && !newValue {
                        ToastCenter.shared.show("至少保留 1 个自动优选歌词来源")
                    }
                }
            ))
            .labelsHidden()
            .tint(Theme.accent)
            .disabled(isLastEnabled)
            .accessibilityLabel("启用 \(source.title) 自动优选")
        }
    }

    @ViewBuilder
    private func sourceIcon(for source: LyricsSource) -> some View {
        if let provider = source.provider {
            PlatformMark(provider: provider, size: 22)
        } else {
            let symbol = source == .amll ? "sparkles" : "quote.bubble"
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 22, height: 22)
                .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func sourceSubtitle(for source: LyricsSource) -> String {
        if source == .amll { return String(localized: "社区精校逐字歌词库") }
        if source == .lrclib { return String(localized: "开源歌词库") }
        return String(localized: "平台歌词")
    }

    #if os(macOS)
    private func reorderButtons(index: Int, total: Int) -> some View {
        HStack(spacing: 4) {
            Button {
                move(from: index, to: index - 1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)
            .accessibilityLabel("上移")

            Button {
                move(from: index, to: index + 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(index >= total - 1)
            .accessibilityLabel("下移")
        }
    }

    private func move(from source: Int, to target: Int) {
        var updated = orderedSources.map(\.rawValue)
        guard updated.indices.contains(source), updated.indices.contains(target) else { return }
        let item = updated.remove(at: source)
        updated.insert(item, at: target)
        settings.lyricsSourceOrder = updated
        Task { await LyricsSelectionCache.shared.clear() }
    }
    #endif
}
