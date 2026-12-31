#if os(iOS)
import SwiftUI
import UIKit

struct WidgetSettingsPage: View {
    @ObservedObject private var bridge = WidgetSyncBridge.shared
    @Environment(\.openSettingsPage) private var openSettingsPage
    @State private var logPreview = ""

    var body: some View {
        SettingsPageForm {
            Section {
                Picker("小组件背景", selection: $bridge.backgroundMode) {
                    ForEach(WidgetBackgroundMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Text("融色模式会在播放时取封面主色生成柔和渐变；暂停时始终展示全屏封面。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)

                if let openSettingsPage {
                    Button {
                        openSettingsPage(.widgetSpin)
                    } label: {
                        HStack {
                            Text("播放转动")
                            Spacer()
                            Text(bridge.spinSummary)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                } else {
                    NavigationLink {
                        WidgetSpinSettingsPage()
                    } label: {
                        HStack {
                            Text("播放转动")
                            Spacer()
                            Text(bridge.spinSummary)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Toggle(isOn: $bridge.lyricsEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("小组件歌词显示")
                        Text("播放时显示当前歌词并预排整首时间线；暂停或间奏时回到真歌名。")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accent)
            } header: {
                Text("外观与交互")
            } footer: {
                Text("支持桌面小 / 中 / 大 / 超大号（iPad ExtraLarge）以及锁屏矩形 / 圆形 / 行内小组件；播放时支持切歌、切换 7 态播放模式、收藏红心与一键直达快捷歌单。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Section("同步与诊断") {
                Button {
                    bridge.reloadNow()
                    ToastCenter.shared.show("已通知桌面小组件刷新")
                } label: {
                    Label("立即刷新桌面小组件", systemImage: "arrow.clockwise")
                }

                HStack {
                    Text("共享组 (App Group)")
                    Spacer()
                    Text("\(bridge.resolvedGroupIDValue) (\(bridge.resolvedGroupSource))")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack {
                    Text("共享容器状态")
                    Spacer()
                    Text(bridge.isAppGroupContainerAccessible ? "正常可读写" : "未就绪（请检查签名权限）")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(bridge.isAppGroupContainerAccessible ? Color.green : Color.orange)
                }

                Toggle("小组件日志", isOn: $bridge.logEnabled)
                    .tint(Theme.accent)

                Button("复制小组件日志") {
                    let text = bridge.readLog()
                    UIPasteboard.general.string = text.isEmpty ? "（暂无小组件日志）" : text
                    ToastCenter.shared.show(text.isEmpty ? "暂无日志" : "已复制小组件日志")
                }

                Button("清空小组件日志", role: .destructive) {
                    bridge.clearLog()
                    logPreview = ""
                    ToastCenter.shared.show("已清空小组件日志")
                }

                if bridge.logEnabled && !logPreview.isEmpty {
                    Text(logPreview)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(12)
                }
            }

            Section {
                Text("安装提示：使用证书或 SideStore / AltStore 独立签名安装，不要开启「移除 embedded」。若修改主包 Bundle ID，请同步将 PlugIns/CodaWidget.appex 的 CFBundleIdentifier 改为「主包名.widget」。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("桌面小组件")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if bridge.logEnabled {
                let raw = bridge.readLog()
                logPreview = raw.split(separator: "\n").suffix(20).joined(separator: "\n")
            }
        }
    }
}

struct WidgetSpinSettingsPage: View {
    @ObservedObject private var bridge = WidgetSyncBridge.shared

    var body: some View {
        SettingsPageForm {
            Section {
                Picker("小号组件", selection: $bridge.smallSpinMode) {
                    ForEach([WidgetSpinMode.off, .regular, .faster]) { mode in
                        Text(mode.detailTitle(regularSeconds: 60, fasterSeconds: 45)).tag(mode)
                    }
                }
            } header: {
                Text("小号组件")
            } footer: {
                Text("保留中心唱片孔。选「稍快」时因小组件帧率限制，可能看起来有掉帧感。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("中号组件", selection: $bridge.mediumSpinMode) {
                    ForEach([WidgetSpinMode.off, .regular, .faster]) { mode in
                        Text(mode.detailTitle(regularSeconds: 50, fasterSeconds: 30)).tag(mode)
                    }
                }
                if bridge.mediumSpinMode == .off {
                    Toggle(isOn: $bridge.mediumSquareCover) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("中号组件方形封面")
                            Text("开启为三边等距圆角方形封面；关闭为圆形黑胶。")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Theme.accent)
                }
            } header: {
                Text("中号组件")
            } footer: {
                Text("中号组件不显示中心唱片孔。选「稍快」时因小组件帧率限制，可能看起来有掉帧感。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("大号组件", selection: $bridge.largeSpinMode) {
                    ForEach([WidgetSpinMode.off, .regular, .faster]) { mode in
                        Text(mode.detailTitle(regularSeconds: 150, fasterSeconds: 120)).tag(mode)
                    }
                }
            } header: {
                Text("大号组件（含 iPad 适配）")
            } footer: {
                Text("关闭转动时显示矩形圆角封面；转动时保留中心孔外阴影且孔内填充唱片底色。选「稍快」时因小组件帧率限制，可能看起来有掉帧感。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("播放转动")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
