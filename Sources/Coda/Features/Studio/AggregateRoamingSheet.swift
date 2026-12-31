import SwiftUI

/// Compact 1-tap card for Cross-Platform Aggregate Roaming ("聚合漫游 2.0") on Home & Library,
/// inspired by `mytv-android/myMusic` (`AggregateListenCard`):
/// - Shows active status, multi-lane summary, taste-profile badge, 「换一批」 & per-platform errors
/// - Tap card to start immediately or open player; tap tune icon to configure per-platform multi-lanes & 1–3 weights.
struct AggregateRoamingBannerCard: View {
    @ObservedObject private var roaming = AggregateRoamingService.shared
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var chrome = PlayerChromeState.shared
    private var player: PlayerService { .shared }

    @State private var showConfigSheet = false

    private var busy: Bool { roaming.isLoading || roaming.isAppending }

    var body: some View {
        if settings.enhancedFeaturesEnabled && settings.aggregateRoamingEnabled {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Button {
                        if roaming.isActuallyPlayingRoamingQueue(in: player) && chrome.hasCurrentTrack {
                            player.showNowPlaying = true
                        } else {
                            Task { await roaming.startRoaming(in: player) }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Theme.accent, Color.purple.opacity(0.85)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 44, height: 44)
                                if busy {
                                    ProgressView()
                                        .tint(.white)
                                        .scaleEffect(0.85)
                                } else {
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("跨平台聚合漫游")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.primary)
                                    if roaming.isActiveSession {
                                        Text(roaming.isAppending ? "衔接中" : "漫游中")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Theme.accent.opacity(0.16), in: Capsule())
                                            .foregroundStyle(Theme.accent)
                                    } else if settings.aggregateRoamingTasteBoostEnabled && roaming.favoriteArtistCount > 0 {
                                        Text("精准口味")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.purple.opacity(0.15), in: Capsule())
                                            .foregroundStyle(Color.purple)
                                    }
                                }
                                Text(roaming.activeSourcesSummary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy && !roaming.isActiveSession)

                    if roaming.isActiveSession {
                        Button {
                            Task { await roaming.refreshTail(in: player) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("换一批")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                        .help("保持当前曲目，刷新后续未播推荐")
                    }

                    Button {
                        showConfigSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, height: 34)
                            .background(Color.primary.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("配置聚合漫游平台、多轨道模式与推荐频率")
                    .accessibilityLabel("配置聚合漫游平台与模式")
                }

                let failed = roaming.failedPlatformErrors
                if !failed.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text(failed.map { key, msg in
                            let name = MusicProvider(rawValue: key)?.shortName ?? key
                            return "\(name)：\(msg)"
                        }.joined(separator: "；"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        Spacer(minLength: 4)
                        Button("重试") {
                            Task {
                                if roaming.isActiveSession {
                                    await roaming.refreshTail(in: player)
                                } else {
                                    await roaming.startRoaming(in: player)
                                }
                            }
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                        .disabled(busy)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .sheet(isPresented: $showConfigSheet) {
                AggregateRoamingConfigSheet()
                    .environmentObject(player)
            }
        }
    }
}

/// Multi-lane configuration sheet for Cross-Platform Aggregate Roaming ("聚合漫游 2.0"),
/// ported from `mytv-android/myMusic` (`AggregateListenSheet`):
/// - Each signed-in platform can select MULTIPLE taste modes simultaneously (Heartbeats, Personal FM,
///   Daily, Similar-Taste Expansion, Qishui Personalized Preferences & Scenes).
/// - Each selected lane has an independent 3-level frequency weight (`普通 / 较多 / 更多`).
/// - Editing mid-session updates only upcoming unplayed tracks without cutting the current song.
struct AggregateRoamingConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var roaming = AggregateRoamingService.shared
    @ObservedObject private var mode = AggregateMode.shared
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var cloudSync = PlatformCloudSyncManager.shared
    @ObservedObject private var qishuiTaste = QishuiPlayedMediaStore.shared

    @State private var expandedGroups: Set<String> = []

    private var busy: Bool { roaming.isLoading || roaming.isAppending }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("每个平台可同时勾选多个口味频道，并单独调节「普通 / 较多 / 更多」出歌频率；自动回传真实听歌记录并融合跨平台红心与完播偏好，播放中改配置不打断当前歌曲。")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if roaming.favoriteArtistCount > 0 {
                            Label("已融合 \(roaming.favoriteArtistCount) 位常听/红心歌手口味 · 自动过滤近期已播与快跳曲目", systemImage: "sparkles")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Theme.accent.opacity(0.11), in: Capsule())
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task {
                                    await roaming.startRoaming(in: player)
                                    dismiss()
                                }
                            } label: {
                                Label(roaming.isLoading ? "正在精准混合…" : (roaming.isActiveSession ? "重新开始漫游" : "立即开始精准漫游"), systemImage: "play.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .disabled(busy || roaming.activeLanes.isEmpty)

                            if roaming.isActiveSession {
                                Button {
                                    Task { await roaming.refreshTail(in: player) }
                                } label: {
                                    Label("换一批", systemImage: "arrow.triangle.2.circlepath")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(.primary)
                                }
                                .buttonStyle(.plain)
                                .disabled(busy)
                            }
                        }
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 4)

                    Toggle(isOn: $settings.aggregateRoamingTasteBoostEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("跨平台用户口味精准加权")
                                .font(.subheadline.weight(.medium))
                            Text("优先推送符合你红心与完播偏好的曲目，压低快跳/不喜欢风格并避免近期重复")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)

                    Button {
                        Task {
                            let summary = await cloudSync.syncAllBidirectional(forcePull: true)
                            ToastCenter.shared.show(summary)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.triangle.2.circlepath.circle")
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cloudSync.isBidirectionalSyncing ? "正在双向同步…" : "双向同步汽水及各平台听歌时长与喜好")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(cloudSync.lastSyncSummary ?? "已记录汽水口味向量 \(qishuiTaste.items.count) 首 · 点击立即拉取红心与时长")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if cloudSync.isBidirectionalSyncing {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(cloudSync.isBidirectionalSyncing)
                }

                Section {
                    if roaming.orderedAvailableProviders.isEmpty {
                        Text("当前没有启用的音乐平台，请先在设置中登录或启用音乐平台。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(roaming.orderedAvailableProviders, id: \.rawValue) { provider in
                            providerSection(provider)
                        }
                    }
                } header: {
                    HStack {
                        Text("参与漫游的平台与多轨道频率")
                        Spacer()
                        if roaming.isLoadingDirectory {
                            ProgressView().scaleEffect(0.7)
                        }
                    }
                } footer: {
                    Text("小提示：单个平台可同时勾选多条口味轨道（如网易云同时开「心动模式 + 私人漫游 + 相似口味拓展」，汽水开启「默认推荐 + 场景音乐」）。未登录账号的平台会自动跳过。")
                }
            }
            .navigationTitle("跨平台精准聚合漫游")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                await roaming.refreshDirectoryIfNeeded(force: false)
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 540)
        #endif
    }

    @ViewBuilder
    private func providerSection(_ provider: MusicProvider) -> some View {
        let modes = roaming.directory[provider] ?? []
        let selectedIDs = roaming.selectedModeIDs(for: provider)
        let selectedModes = modes.filter { selectedIDs.contains($0.id) }
        let grouped = groupModes(modes)
        let signedIn = mode.userID(of: provider) != nil

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                PlatformMark(provider: provider, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(provider.name)
                            .font(.subheadline.weight(.bold))
                        Text(signedIn ? "已登录" : "未登录")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(signedIn ? .green : .orange)
                    }
                    Text(selectedModes.isEmpty
                         ? "未启用"
                         : "已选 \(selectedModes.count) 条轨道：\(selectedModes.map(\.name).joined(separator: "、"))")
                        .font(.caption2)
                        .foregroundStyle(selectedModes.isEmpty ? Color.secondary : Theme.accent)
                        .lineLimit(1)
                }
                Spacer()
                if !selectedIDs.isEmpty {
                    Button("关闭") {
                        roaming.disableProvider(provider)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }
            }

            // Multi-select mode chips grouped by category (个性推荐 / 口味拓展 / 场景音乐)
            ForEach(grouped, id: \.group) { entry in
                let groupKey = "\(provider.rawValue)|\(entry.group)"
                let isSceneGroup = entry.group == "场景音乐"
                let isExpanded = !isSceneGroup || expandedGroups.contains(groupKey) || entry.modes.contains { selectedIDs.contains($0.id) }

                VStack(alignment: .leading, spacing: 6) {
                    if grouped.count > 1 {
                        Button {
                            if expandedGroups.contains(groupKey) {
                                expandedGroups.remove(groupKey)
                            } else {
                                expandedGroups.insert(groupKey)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text("\(entry.group)（\(entry.modes.count)）")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                if isSceneGroup {
                                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    if isExpanded {
                        FlowChipGrid(spacing: 7) {
                            ForEach(entry.modes) { item in
                                let picked = selectedIDs.contains(item.id)
                                Button {
                                    roaming.toggleLane(provider: provider, modeID: item.id)
                                } label: {
                                    HStack(spacing: 4) {
                                        if picked {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                        }
                                        Text(item.name)
                                            .font(.caption.weight(picked ? .semibold : .regular))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        picked ? Theme.accent : Color.primary.opacity(0.07),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(picked ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // Per-selected-lane frequency selector (普通 / 较多 / 更多) + per-lane error notice
            if !selectedModes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(selectedModes) { item in
                        let lane = item.lane
                        let currentWeight = roaming.weight(for: lane)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(item.name)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                HStack(spacing: 4) {
                                    ForEach(AggregateLaneWeight.allCases) { tier in
                                        let active = currentWeight == tier.rawValue
                                        Button(tier.label) {
                                            roaming.setWeight(tier.rawValue, for: lane)
                                        }
                                        .font(.caption2.weight(active ? .bold : .regular))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(
                                            active ? Theme.accent.opacity(0.18) : Color.primary.opacity(0.055),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(active ? Theme.accent : Color.secondary)
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            if let err = roaming.laneErrors[lane.key], !err.isEmpty {
                                Text("\(item.name)：\(err)")
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
    }

    private func groupModes(_ modes: [AggregateListeningMode]) -> [(group: String, modes: [AggregateListeningMode])] {
        var order: [String] = []
        var map: [String: [AggregateListeningMode]] = [:]
        for m in modes {
            if map[m.group] == nil { order.append(m.group) }
            map[m.group, default: []].append(m)
        }
        return order.map { ($0, map[$0] ?? []) }
    }
}

/// Lightweight wrapping chip layout for multi-lane mode selectors (macOS 15+ & iOS 16+).
private struct FlowChipGrid: Layout {
    var spacing: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 360
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
