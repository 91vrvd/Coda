import SwiftUI

/// Settings › 外观与显示 › 播放页功能栏:
/// Compact editor with live preview (matching real player visibility), quick multi-select
/// "添加功能" sheet grouped into 4 categories, drag/accessible reordering, and top-right "方案" menu.
struct PlayerActionBarSettingsPage: View {
    var showsDoneButton = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = SettingsManager.shared

    @State private var showAddSheet = false
    @State private var pendingPreset: Preset?

    enum Preset: String, Identifiable {
        case classic
        case minimal
        case karaoke

        var id: String { rawValue }

        var title: String {
            switch self {
            case .classic: return "恢复经典布局"
            case .minimal: return "极简方案"
            case .karaoke: return "K 歌与调音方案"
            }
        }

        var items: [PlayerActionBarItem] {
            switch self {
            case .classic: return PlayerActionBarItem.defaultItems
            case .minimal: return [.audioStudio, .sleepTimer, .queue, .lyrics]
            case .karaoke: return [.chorus, .audioStudio, .karaoke, .abLoop, .playbackSpeed, .queue, .lyrics]
            }
        }

        var confirmMessage: String {
            let names = items.map(\.shortTitle).joined(separator: "、")
            return "将替换为共 \(items.count) 项：\(names)。你当前自定义的顺序会被覆盖。"
        }
    }

    private var selectedItems: [PlayerActionBarItem] {
        settings.playerActionBarItems
    }

    private var visiblePreviewItems: [PlayerActionBarItem] {
        PlayerActionBarItem.visibleItems(
            from: selectedItems,
            enhancedFeaturesEnabled: settings.enhancedFeaturesEnabled,
            mvFeatureEnabled: settings.mvFeatureEnabled
        )
    }

    private var availableItems: [PlayerActionBarItem] {
        PlayerActionBarItem.allCases.filter { !selectedItems.contains($0) }
    }

    private var usesFallbackQueue: Bool {
        settings.enhancedFeaturesEnabled
            && !settings.mvFeatureEnabled
            && selectedItems == [.mv]
    }

    var body: some View {
        let content = Form {
            Group {
                Section {
                    livePreviewCard
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

                    Button {
                        showAddSheet = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(availableItems.isEmpty ? Color.secondary : Theme.accent)
                            Text("添加功能")
                                .font(.body.weight(.medium))
                                .foregroundStyle(availableItems.isEmpty ? .secondary : .primary)
                            Spacer()
                            if availableItems.isEmpty {
                                Text("已全部添加")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("还可添加 \(availableItems.count) 项")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(availableItems.isEmpty)
                    .accessibilityIdentifier("playerActionBarAddButton")
                } header: {
                    #if os(macOS)
                    HStack {
                        Text("实时预览")
                        Spacer()
                        presetMenuControl
                    }
                    #else
                    EmptyView()
                    #endif
                } footer: {
                    Text(previewFooterText)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    ForEach(Array(selectedItems.enumerated()), id: \.element.id) { index, item in
                        selectedRow(item, index: index)
                    }
                    .onMove(perform: moveItems)
                } header: {
                    HStack {
                        Text("已选 \(selectedItems.count) 项")
                        Spacer()
                        Text("长按拖动排序")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("至少保留 1 项；所有修改即时生效并自动保存。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .pageFormRows()
        }

        Group {
            if showsDoneButton {
                #if os(iOS)
                content.formStyle(.grouped)
                #else
                content.pageFormStyle()
                #endif
            } else {
                content
                    .pageFormStyle()
                    .nativeTabBarScrolling()
            }
        }
        .navigationTitle("播放页功能栏")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(iOS)
            if showsDoneButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            #endif
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 10) {
                    #if os(iOS)
                    presetMenuControl
                    #else
                    if showsDoneButton {
                        presetMenuControl
                    }
                    #endif

                    if showsDoneButton {
                        Button("完成") { dismiss() }
                            .fontWeight(.semibold)
                    }
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            PlayerActionBarAddSheet(settings: settings)
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #else
                .frame(minWidth: 500, minHeight: 460)
                #endif
        }
        .confirmationDialog(
            pendingPreset.map { "应用「\($0.title)」？" } ?? "",
            isPresented: Binding(get: { pendingPreset != nil }, set: { if !$0 { pendingPreset = nil } }),
            titleVisibility: .visible,
            presenting: pendingPreset
        ) { preset in
            Button("确认应用（共 \(preset.items.count) 项）", role: preset == .classic ? .destructive : nil) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    settings.playerActionBarItems = preset.items
                }
                ToastCenter.shared.show("已切换为\(preset.title)（\(preset.items.count) 项）")
            }
            Button("取消", role: .cancel) {}
        } message: { preset in
            Text(preset.confirmMessage)
        }
    }

    private var presetMenuControl: some View {
        Menu {
            Button {
                requestPreset(.minimal)
            } label: {
                Label("极简方案（\(Preset.minimal.items.count) 项）", systemImage: "circle.grid.2x2")
            }
            Button {
                requestPreset(.karaoke)
            } label: {
                Label("K 歌与调音方案（\(Preset.karaoke.items.count) 项）", systemImage: "slider.horizontal.3")
            }
            Divider()
            Button {
                requestPreset(.classic)
            } label: {
                Label("恢复经典布局（\(Preset.classic.items.count) 项）", systemImage: "arrow.counterclockwise")
            }
        } label: {
            #if os(iOS)
            HStack(spacing: 3) {
                Text("方案")
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            #else
            Text("方案")
            #endif
        }
        .accessibilityIdentifier("playerActionBarPresetMenu")
    }

    private var previewFooterText: String {
        let selectedCount = selectedItems.count
        let visibleCount = visiblePreviewItems.count
        if usesFallbackQueue {
            return "已选 1 项（播放 MV，当前已关闭）；播放页临时显示「待播清单」兜底，重新开启 MV 后自动恢复。"
        }
        if visibleCount != selectedCount {
            return "已选 \(selectedCount) 项，当前可见 \(visibleCount) 项（MV 已关闭时在播放页隐藏）；超过 6 项自动支持左右滑动。"
        }
        return "已选 \(selectedCount) 项，当前全部可见；超过 6 项时在手机端自动支持左右平滑滑动。"
    }

    private var livePreviewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "airpodspro")
                        .font(.system(size: 13, weight: .semibold))
                    Text("设备")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.white.opacity(0.10), in: Capsule())

                Spacer(minLength: 4)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(visiblePreviewItems) { item in
                            Group {
                                if item == .mv {
                                    Text("MV")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.88))
                                        .frame(width: 34, height: 34)
                                        .background(
                                            Color.white.opacity(0.08),
                                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        )
                                } else {
                                    Image(systemName: item.systemImage)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(item == .chorus ? Theme.accent : .white.opacity(0.88))
                                        .frame(width: 34, height: 34)
                                        .background(
                                            (item == .lyrics ? Color.white.opacity(0.18) : Color.white.opacity(0.08)),
                                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        )
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.14, green: 0.15, blue: 0.20), Color(red: 0.08, green: 0.09, blue: 0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.white.opacity(0.12), lineWidth: 0.75)
            )
        }
    }

    private func selectedRow(_ item: PlayerActionBarItem, index: Int) -> some View {
        let isHiddenMV = item == .mv && !settings.mvFeatureEnabled
        return HStack(spacing: 7) {
            actionIcon(item, tint: isHiddenMV ? .secondary : Theme.accent)

            Text(item.shortTitle)
                .font(.body)
                .foregroundStyle(isHiddenMV ? .secondary : .primary)
                .lineLimit(1)
                .layoutPriority(1)

            if isHiddenMV {
                Text("MV 已关闭")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.12), in: Capsule())
            }

            Spacer(minLength: 4)

            Button {
                removeItem(item)
            } label: {
                Text("移除")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(selectedItems.count > 1 ? Color.red : Color.secondary.opacity(0.4))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        (selectedItems.count > 1 ? Color.red.opacity(0.10) : Color.secondary.opacity(0.08)),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .disabled(selectedItems.count <= 1)
            .accessibilityLabel("移除 \(item.shortTitle)")

            HStack(spacing: 1) {
                Button {
                    moveItem(at: index, offset: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .opacity(index == 0 ? 0.25 : 0.85)
                .accessibilityLabel("上移 \(item.shortTitle)")

                Button {
                    moveItem(at: index, offset: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(index == selectedItems.count - 1)
                .opacity(index == selectedItems.count - 1 ? 0.25 : 0.85)
                .accessibilityLabel("下移 \(item.shortTitle)")
            }

            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "上移") {
            if index > 0 { moveItem(at: index, offset: -1) }
        }
        .accessibilityAction(named: "下移") {
            if index < selectedItems.count - 1 { moveItem(at: index, offset: 1) }
        }
    }

    private func actionIcon(_ item: PlayerActionBarItem, tint: Color) -> some View {
        Group {
            if item == .mv {
                Text("MV")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
            } else {
                Image(systemName: item.systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: 28, height: 28)
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func requestPreset(_ preset: Preset) {
        if settings.playerActionBarItems == preset.items {
            ToastCenter.shared.show("当前已是\(preset.title)")
            return
        }
        pendingPreset = preset
    }

    private func removeItem(_ item: PlayerActionBarItem) {
        var next = settings.playerActionBarItems
        guard next.count > 1 else { return }
        next.removeAll { $0 == item }
        withAnimation(.easeInOut(duration: 0.2)) {
            settings.playerActionBarItems = next
        }
    }

    private func moveItem(at index: Int, offset: Int) {
        var next = settings.playerActionBarItems
        let target = index + offset
        guard next.indices.contains(index), next.indices.contains(target) else { return }
        next.swapAt(index, target)
        withAnimation(.easeInOut(duration: 0.2)) {
            settings.playerActionBarItems = next
        }
    }

    private func moveItems(from source: IndexSet, to destination: Int) {
        var next = settings.playerActionBarItems
        next.move(fromOffsets: source, toOffset: destination)
        settings.playerActionBarItems = next
    }
}

/// Multi-select grouped picker sheet for adding buttons to the Now Playing action bar.
/// Stays open for rapid multi-selection, shows checkmarks on added items, hides empty groups,
/// uses 2 columns at regular text sizes and switches to 1 column at large/accessibility Dynamic Type.
struct PlayerActionBarAddSheet: View {
    @ObservedObject var settings: SettingsManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var sessionAdded: Set<PlayerActionBarItem> = []
    @State private var detailItem: PlayerActionBarItem?

    private var initialSelected: Set<PlayerActionBarItem> {
        Set(settings.playerActionBarItems).subtracting(sessionAdded)
    }

    private var usesSingleColumn: Bool {
        dynamicTypeSize >= .xxLarge
    }

    private var columns: [GridItem] {
        if usesSingleColumn {
            return [GridItem(.flexible(), spacing: 10)]
        }
        return [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
        ]
    }

    /// Show groups that have at least one item not already selected before opening this sheet
    /// (items added during this sheet stay visible with checkmarks until tapping Done).
    private var visibleGroups: [(group: PlayerActionBarGroup, items: [PlayerActionBarItem])] {
        PlayerActionBarGroup.allCases.compactMap { group in
            let candidates = group.items.filter { !initialSelected.contains($0) }
            return candidates.isEmpty ? nil : (group, candidates)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if visibleGroups.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title)
                                .foregroundStyle(.green)
                            Text("已全部添加")
                                .font(.headline)
                            Text("全部 \(PlayerActionBarItem.allCases.count) 个功能按钮都已在播放页功能栏中。")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        ForEach(visibleGroups, id: \.group.id) { entry in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(entry.group.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)

                                LazyVGrid(columns: columns, spacing: 10) {
                                    ForEach(entry.items) { item in
                                        addTile(item)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .navigationTitle("添加功能")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .alert(
                detailItem?.shortTitle ?? "",
                isPresented: Binding(get: { detailItem != nil }, set: { if !$0 { detailItem = nil } }),
                presenting: detailItem
            ) { _ in
                Button("好", role: .cancel) {}
            } message: { item in
                Text(item.subtitle)
            }
        }
    }

    private func addTile(_ item: PlayerActionBarItem) -> some View {
        let isAdded = settings.playerActionBarItems.contains(item)
        return HStack(spacing: 4) {
            Button {
                toggleInSession(item)
            } label: {
                HStack(spacing: 6) {
                    Group {
                        if item == .mv {
                            Text("MV")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(isAdded ? .white : Theme.accent)
                        } else {
                            Image(systemName: item.systemImage)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(isAdded ? .white : Theme.accent)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .background(
                        isAdded ? Theme.accent : Theme.accent.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    )

                    Text(item.shortTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(usesSingleColumn ? 2 : 1)
                        .minimumScaleFactor(0.84)

                    Spacer(minLength: 2)

                    Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isAdded ? Color.green : Color.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                detailItem = item
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
                    .frame(width: 20, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看 \(item.shortTitle) 说明")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 9)
        .background(
            isAdded ? Theme.accent.opacity(0.10) : Color.primary.opacity(0.05),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isAdded ? Theme.accent.opacity(0.45) : Color.clear, lineWidth: 1)
        )
    }

    private func toggleInSession(_ item: PlayerActionBarItem) {
        var next = settings.playerActionBarItems
        if next.contains(item) {
            // Allow unchecking an item just added during this session if > 1 item remains
            guard sessionAdded.contains(item), next.count > 1 else { return }
            next.removeAll { $0 == item }
            sessionAdded.remove(item)
        } else {
            next.append(item)
            sessionAdded.insert(item)
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            settings.playerActionBarItems = next
        }
    }
}
