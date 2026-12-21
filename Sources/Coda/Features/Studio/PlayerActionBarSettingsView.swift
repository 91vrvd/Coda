import SwiftUI

/// Settings › 播放页功能栏自定义:
/// Lets the user freely add, remove, and reorder quick-action icons shown on the
/// Now Playing bottom utility bar (iPhone, iPad, and macOS), with live preview and presets.
struct PlayerActionBarSettingsPage: View {
    var showsDoneButton = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = SettingsManager.shared

    private var enabledItems: [PlayerActionBarItem] {
        settings.playerActionBarItems
    }

    private var availableItems: [PlayerActionBarItem] {
        PlayerActionBarItem.allCases.filter { !enabledItems.contains($0) }
    }

    var body: some View {
        let content = Form {
            Group {
                Section {
                    livePreviewCard
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                } header: {
                    Text("实时效果预览（播放页底部功能栏）")
                } footer: {
                    Text("当前已选 \(enabledItems.count) 个功能按钮；超出 6 个时在手机端自动支持左右平滑滑动，绝不遮挡或裁切图标。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    ForEach(Array(enabledItems.enumerated()), id: \.element.id) { index, item in
                        enabledRow(item, index: index)
                    }
                    .onMove(perform: moveItems)
                } header: {
                    Text("已显示的功能（\(enabledItems.count) 项 · 可调整顺序或移除）")
                } footer: {
                    Text("点击上下箭头（或长按拖动）可调整图标先后顺序；至少保留 1 项。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    if availableItems.isEmpty {
                        Text("全部 \(PlayerActionBarItem.allCases.count) 个小功能均已添加到功能栏")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(availableItems) { item in
                            availableRow(item)
                        }
                    }
                } header: {
                    Text("可添加的实用小功能（\(availableItems.count) 项）")
                }

                Section("快捷方案与重置") {
                    Button {
                        settings.playerActionBarItems = PlayerActionBarItem.defaultItems
                        ToastCenter.shared.show("已切换为经典默认功能栏（6 项）")
                    } label: {
                        Label("经典完整版（高潮 / Folia / 车载 / 评论 / 队列 / 歌词）", systemImage: "sparkles")
                    }
                    Button {
                        settings.playerActionBarItems = [.audioStudio, .sleepTimer, .queue, .lyrics]
                        ToastCenter.shared.show("已切换为极简纯净功能栏（4 项）")
                    } label: {
                        Label("极简纯净版（音效 / 定时 / 队列 / 歌词）", systemImage: "circle.grid.2x2")
                    }
                    Button {
                        settings.playerActionBarItems = [.chorus, .audioStudio, .karaoke, .abLoop, .playbackSpeed, .queue, .lyrics]
                        ToastCenter.shared.show("已切换为发烧调音 / K 歌功能栏（7 项）")
                    } label: {
                        Label("发烧调音与 K 歌版（高潮 / 音效 / K 歌 / A-B 循环 / 倍速）", systemImage: "slider.horizontal.3")
                    }
                    Button(role: .destructive) {
                        settings.resetPlayerActionBarItems()
                        ToastCenter.shared.show("已恢复默认功能栏布局")
                    } label: {
                        Label("恢复默认布局", systemImage: "arrow.counterclockwise")
                            .foregroundStyle(.red)
                    }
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
        .navigationTitle("播放页功能栏自定义")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        #endif
        .toolbar {
            if showsDoneButton {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var livePreviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                        ForEach(enabledItems) { item in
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

    private func enabledRow(_ item: PlayerActionBarItem, index: Int) -> some View {
        HStack(spacing: 12) {
            if item == .mv {
                Text("MV")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: item.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 6)

            HStack(spacing: 4) {
                Button {
                    moveItem(at: index, offset: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Color.secondary.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .opacity(index == 0 ? 0.32 : 1)
                .accessibilityLabel("上移 \(item.title)")

                Button {
                    moveItem(at: index, offset: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Color.secondary.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(index == enabledItems.count - 1)
                .opacity(index == enabledItems.count - 1 ? 0.32 : 1)
                .accessibilityLabel("下移 \(item.title)")

                Button {
                    removeItem(item)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(enabledItems.count > 1 ? Color.red : Color.secondary.opacity(0.35))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(enabledItems.count <= 1)
                .accessibilityLabel("移除 \(item.title)")
            }
        }
        .padding(.vertical, 2)
    }

    private func availableRow(_ item: PlayerActionBarItem) -> some View {
        HStack(spacing: 12) {
            if item == .mv {
                Text("MV")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: item.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Button {
                addItem(item)
            } label: {
                Label("添加", systemImage: "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("添加 \(item.title)")
        }
        .padding(.vertical, 2)
    }

    private func addItem(_ item: PlayerActionBarItem) {
        var next = settings.playerActionBarItems
        guard !next.contains(item) else { return }
        next.append(item)
        withAnimation(.easeInOut(duration: 0.2)) {
            settings.playerActionBarItems = next
        }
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
