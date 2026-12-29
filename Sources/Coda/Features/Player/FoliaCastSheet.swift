import AVKit
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Sheet for projecting live 19-mode Folia dynamic lyrics onto nearby TVs, AirPlay displays,
/// projectors, tablets, or computers on the same Wi-Fi network — video/screen projection ONLY.
struct FoliaCastSheet: View {
    @ObservedObject private var cast = FoliaCastServer.shared
    @ObservedObject private var externalDisplay = FoliaExternalDisplayController.shared
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var copiedFeedback = false
    @State private var selectedDevice: FoliaCastDevice?
    @State private var isStartingForDevice = false

    private var activeStageMode: FoliaStageMode {
        FoliaStageMode.resolve(settings.foliaStageModeRaw)
    }

    var body: some View {
        NavigationStack {
            List {
                if let device = selectedDevice {
                    selectedDeviceSection(device)
                }
                appleScreenCastSection
                nearbyDevicesSection
                lanStageSection
                if cast.isRunning {
                    carRemoteControlSection
                }
                if cast.isRunning || externalDisplay.isProjectingOnExternalDisplay {
                    stageQuickControlSection
                }
            }
            .navigationTitle("Folia 舞台大屏投屏")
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
        .frame(minWidth: 500, idealWidth: 540, minHeight: 580, idealHeight: 680)
        #endif
        .onAppear {
            externalDisplay.activate()
            cast.isCastSheetOpen = true
            cast.startDeviceDiscovery()
        }
        .onDisappear {
            cast.isCastSheetOpen = false
            cast.stopDeviceDiscovery()
        }
    }

    // MARK: - 0. Active Target Device Guided Card (Shown Immediately on Tap)

    private func selectedDeviceSection(_ device: FoliaCastDevice) -> some View {
        let isConnected = cast.connectedClientsCount > 0 || (device.kind == .airPlay && cast.isExternalScreenConnected)
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: device.kind.icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(isConnected ? Color.green : Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.name)
                            .font(.headline)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(isConnected ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(isConnected
                                 ? "已成功投屏到大屏（实时同步中）"
                                 : (isStartingForDevice ? "正在准备大屏投屏通道…" : "尚未投上屏 · 请在电视打开地址或开启屏幕镜像"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(isConnected ? Color.green : .secondary)
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedDevice = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭设备引导卡片")
                }

                if let urlString = cast.castURLString {
                    HStack(alignment: .center, spacing: 14) {
                        if let qr = FoliaCastServer.makeQRCodeImage(from: urlString, scale: 7) {
                            Image(platformImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 104, height: 104)
                                .padding(6)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("大屏直连地址（已自动复制）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            Text(urlString)
                                .font(.system(.footnote, design: .monospaced).weight(.semibold))
                                .textSelection(.enabled)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            HStack(spacing: 8) {
                                Button {
                                    copyURL(urlString)
                                } label: {
                                    Label(copiedFeedback ? "已复制" : "复制地址",
                                          systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Theme.accent)
                                .controlSize(.small)

                                #if os(macOS)
                                if let url = URL(string: urlString) {
                                    Button {
                                        NSWorkspace.shared.open(url)
                                    } label: {
                                        Label("本机预览", systemImage: "safari")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                #endif
                            }
                        }
                    }
                } else if isStartingForDevice {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在启动局域网 Folia 动态舞台服务…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    if device.kind == .airPlay {
                        Text("投屏到「\(device.name)」（二选一）：")
                            .font(.caption.weight(.semibold))
                        #if os(iOS)
                        Text("1. 苹果原生大屏镜像（推荐）：点击下方「Apple 隔空投屏」图标或下拉控制中心点「屏幕镜像」选择「\(device.name)」，连上后电视自动全屏 16:9 独立渲染 Folia 歌词。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        #else
                        Text("1. 苹果隔空显示器镜像：在菜单栏「控制中心 → 屏幕镜像」连接「\(device.name)」，再点下方「独立全屏投到电视」。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        #endif
                        Text("2. 电视浏览器扫码/直连：在电视浏览器打开上方地址并点「全屏」，同样 1:1 实时同步 19 套舞台。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("操作步骤：")
                            .font(.caption.weight(.semibold))
                        Text("1. 确认「\(device.name)」与当前设备连在同一个 Wi-Fi。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("2. 在电视浏览器中输入上方地址（或扫码打开），点击画面右下角「全屏」即可实时同步 19 套动态歌词。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(.vertical, 4)
        } header: {
            Text("当前选中的投屏设备")
        }
    }

    // MARK: - 1. Apple Native Screen Mirroring & Video AirPlay Casting (Screen Projection ONLY)

    private var appleScreenCastSection: some View {
        Section {
            #if os(iOS)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(cast.isExternalScreenConnected ? Color.green : Color.secondary.opacity(0.45))
                            .frame(width: 8, height: 8)
                        Text(cast.isExternalScreenConnected
                             ? (externalDisplay.isProjectingOnExternalDisplay ? "电视独立全屏投屏中" : "已连接屏幕镜像")
                             : "Apple 隔空投屏与屏幕镜像")
                            .font(.subheadline.weight(.semibold))
                    }
                    if let summary = externalDisplay.externalDisplaySummary {
                        Text("\(summary) · 手机端仍可自由切歌与选曲")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Text("点击右侧苹果原生投屏图标选择 Apple TV / AirPlay 2 电视，或下拉控制中心开启「屏幕镜像」；连上后电视自动全屏 16:9 显示 Folia 动态歌词画面。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                FoliaAirPlayVideoPickerButton()
                    .frame(width: 40, height: 40)
            }
            .padding(.vertical, 2)

            Toggle(isOn: $settings.foliaExternalDisplayEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("屏幕镜像时电视独立全屏播放 Folia 歌词")
                        .font(.subheadline.weight(.medium))
                    Text("开启后连上电视屏幕镜像 / HDMI 立即满屏无黑边显示动态歌词，手机保持自由操作")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)
            #else
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(externalDisplay.isProjectingOnExternalDisplay ? Color.green : (externalDisplay.isExternalDisplayConnected ? Theme.accent : Color.secondary.opacity(0.45)))
                                .frame(width: 8, height: 8)
                            Text(externalDisplay.isProjectingOnExternalDisplay
                                 ? "独立大屏舞台窗口运行中"
                                 : "Mac 隔空显示器 / 电视画面投屏")
                                .font(.subheadline.weight(.semibold))
                        }
                        Text(externalDisplay.externalDisplaySummary
                             ?? "在菜单栏「控制中心 → 屏幕镜像」连接 Apple TV / AirPlay 2 电视后，点下方按钮直接把纯净全屏 Folia 舞台投到电视。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                }

                HStack(spacing: 10) {
                    Button {
                        externalDisplay.toggleMacStageWindow()
                    } label: {
                        Label(
                            externalDisplay.isProjectingOnExternalDisplay ? "关闭大屏舞台窗口" : "投到电视 / 全屏舞台窗口",
                            systemImage: externalDisplay.isProjectingOnExternalDisplay ? "xmark.rectangle" : "airplayvideo"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(externalDisplay.isProjectingOnExternalDisplay ? .secondary : Theme.accent)

                    Button("显示器 / 镜像设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 2)
            #endif
        } header: {
            Text("Apple 隔空投屏与屏幕镜像（画面投屏）")
        }
    }

    // MARK: - 2. Nearby Discovered Devices (Bonjour + SSDP with Friendly Names)

    private var nearbyDevicesSection: some View {
        Section {
            if cast.discoveredDevices.isEmpty {
                HStack(spacing: 10) {
                    if cast.isScanningDevices {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在扫描同一 Wi-Fi 下的电视与投屏设备…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundStyle(.secondary)
                        Text("暂未发现附近的 AirPlay / 智能电视设备（请确认处于同一 Wi-Fi 并允许本地网络权限）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            } else {
                ForEach(cast.discoveredDevices) { device in
                    let isSelected = selectedDevice?.id == device.id
                    Button {
                        handleDeviceTap(device)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: device.kind.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : Theme.accent)
                                .frame(width: 32, height: 32)
                                .background(
                                    isSelected ? Theme.accent : Theme.accent.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(device.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 6)

                            Text(isSelected ? "已选中" : "连接投屏")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isSelected ? .white : Theme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    isSelected ? Theme.accent : Theme.accent.opacity(0.12),
                                    in: Capsule()
                                )
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            HStack {
                Text("附近发现的电视与投屏设备")
                Spacer()
                Button {
                    cast.startDeviceDiscovery()
                } label: {
                    Label(cast.isScanningDevices ? "扫描中" : "重新扫描", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .disabled(cast.isScanningDevices)
            }
        }
    }

    // MARK: - 3. Built-in LAN WebGL Folia Stage Server (QR / URL Universal Cast)

    private var lanStageSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { cast.isRunning },
                set: { enabled in
                    if enabled {
                        cast.startCasting()
                    } else {
                        selectedDevice = nil
                        cast.stopCasting()
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("局域网二维码 / 链接投屏（通用电视浏览器）", systemImage: "tv.and.mediabox")
                        .font(.body.weight(.semibold))
                    Text("同一 Wi-Fi / 热点下车机或大屏直连实时同步 19 套舞台；关闭本页、切歌、暂停或短暂无连接不会销毁会话，仅手动关闭或退出 Folia 时结束。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if let error = cast.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if cast.isRunning {
                HStack(spacing: 10) {
                    Circle()
                        .fill(cast.connectedClientsCount > 0 ? Color.green : Color.orange)
                        .frame(width: 9, height: 9)
                    Text(cast.connectedClientsCount > 0
                         ? "已实际连上 · 实时同步 \(cast.connectedClientsCount) 台车机/大屏"
                         : "服务待连接（尚未连上接收端）· 请在车机 Folia App 点连接或扫码")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }

                if !cast.connectedReceivers.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(cast.connectedReceivers) { receiver in
                            HStack(spacing: 8) {
                                Image(systemName: receiver.supportsBidirectionalSeek ? "car.fill" : "tv.fill")
                                    .foregroundStyle(.green)
                                    .font(.caption.weight(.semibold))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(receiver.clientLabel)
                                        .font(.caption.weight(.semibold))
                                    Text("已接入地址：\(receiver.peerAddress)\(receiver.supportsBidirectionalSeek ? " · 支持双向进度拖动" : " · 旧版/只读接收端，不支持车机拖动进度")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let hotspotURL = cast.hotspotCastURLString, hotspotURL != cast.castURLString {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("车机连 iPhone 个人热点直连地址")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(hotspotURL)
                                .font(.system(.caption, design: .monospaced).weight(.semibold))
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button("复制热点地址") {
                            copyURL(hotspotURL, toastMessage: "已复制 iPhone 热点直连地址")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if selectedDevice == nil, let urlString = cast.castURLString {
                    VStack(spacing: 12) {
                        if let qr = FoliaCastServer.makeQRCodeImage(from: urlString, scale: 8) {
                            Image(platformImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 152, height: 152)
                                .padding(10)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                        }

                        Text(urlString)
                            .font(.system(.callout, design: .monospaced).weight(.semibold))
                            .textSelection(.enabled)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        HStack(spacing: 10) {
                            Button {
                                copyURL(urlString)
                            } label: {
                                Label(copiedFeedback ? "已复制投屏地址" : "复制投屏地址",
                                      systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)

                            #if os(macOS)
                            if let url = URL(string: urlString) {
                                Button {
                                    NSWorkspace.shared.open(url)
                                } label: {
                                    Label("浏览器打开", systemImage: "safari")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                            #endif
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        } header: {
            Text("局域网扫码 / 地址大屏投屏")
        } footer: {
            Text("只有当大屏真正连接上或电视屏幕镜像已接通时，顶部才会高亮显示「已投屏 / 镜像中」；未投上屏前仅提示「待连接」。")
        }
    }

    // MARK: - 3.5 Opt-In Car Headunit Remote Control (Default Read-Only)

    private var carRemoteControlSection: some View {
        Section {
            Toggle(isOn: $settings.carAutoInterconnectEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("连上车载蓝牙 / 热点自动开启车机互联", systemImage: "bolt.car.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("开启并完成一次配对信任后，以后上车连上车载蓝牙或开启热点时自动启动互联服务，车机直接打开 App 即可免二次操作双向同步（手机回普通页也不中断）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: Binding(
                get: { cast.remoteControlEnabled },
                set: { enabled in
                    cast.setRemoteControlEnabled(enabled)
                }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("允许车机反向控制（一次配对长期信任）", systemImage: "car.front.waves.up")
                        .font(.subheadline.weight(.semibold))
                    Text("首次需在车机输入下方 6 位配对码并由本机确认；信任后自动持久化保存，下次上车免输码直连，随时可一键撤销")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if cast.remoteControlEnabled {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("一次性 6 位配对码")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(cast.remotePairingCode)
                            .font(.system(.title3, design: .monospaced).weight(.bold))
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button {
                        cast.regenerateRemotePairingCode()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                ForEach(cast.pendingPairApprovals) { req in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("待确认车机配对：\(req.deviceName)（\(req.peerAddress)）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        HStack(spacing: 10) {
                            Button {
                                cast.approveRemotePairing(id: req.id)
                            } label: {
                                Text("同意配对")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                            .controlSize(.small)

                            Button(role: .destructive) {
                                cast.rejectRemotePairing(id: req.id)
                            } label: {
                                Text("拒绝")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                }

                HStack {
                    Text(cast.authorizedRemoteDevices.isEmpty
                         ? "当前已授权车机：0 台"
                         : "当前已授权车机：\(cast.authorizedRemoteDevices.count) 台（可随时撤销）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !cast.authorizedRemoteDevices.isEmpty {
                        Button(role: .destructive) {
                            cast.revokeAllRemoteDevices()
                        } label: {
                            Text("撤销全部授权")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                if !cast.diagnosticSummaryLines.isEmpty {
                    DisclosureGroup("脱敏连接诊断日志（无歌词 / 无令牌）") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(cast.diagnosticSummaryLines.prefix(10), id: \.self) { line in
                                Text(line)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .font(.caption.weight(.medium))
                }
            }
        } header: {
            Text("车机局域网反控授权（驻车测试）")
        }
    }

    // MARK: - 4. Remote Stage Switcher While Projecting

    private var stageQuickControlSection: some View {
        Section("大屏实时切换舞台与背景") {
            Picker("动态歌词舞台", selection: $settings.foliaStageModeRaw) {
                ForEach(FoliaStageMode.allCases) { mode in
                    Text("\(mode.badgeNumber) · \(mode.displayName)").tag(mode.rawValue)
                }
            }
            Picker("大屏背景风格", selection: $settings.foliaBackgroundModeRaw) {
                ForEach(FoliaBackgroundMode.allCases.filter { $0 != .transparent }) { bg in
                    Text(bg.displayName).tag(bg.rawValue)
                }
            }
            HStack {
                Image(systemName: activeStageMode.icon)
                    .foregroundStyle(Theme.accent)
                Text("当前投屏舞台：\(activeStageMode.badgeNumber) · \(activeStageMode.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private func handleDeviceTap(_ device: FoliaCastDevice) {
        withAnimation(.easeInOut(duration: 0.22)) {
            selectedDevice = device
        }
        isStartingForDevice = true
        Task { @MainActor in
            let url = await cast.ensureStartedAndURL()
            isStartingForDevice = false
            if let url {
                copyURL(url, toastMessage: "已为「\(device.name)」启动投屏并复制地址")
            } else {
                ToastCenter.shared.show(cast.lastError ?? "投屏服务启动失败，请检查本地网络权限")
            }
        }
    }

    private func copyURL(_ urlString: String, toastMessage: String = "已复制大屏投屏地址") {
        #if os(iOS)
        UIPasteboard.general.string = urlString
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urlString, forType: .string)
        #endif
        copiedFeedback = true
        ToastCenter.shared.show(toastMessage)
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            await MainActor.run { copiedFeedback = false }
        }
    }
}

#if os(iOS)
/// Apple native AirPlay video device picker prioritizing Apple TV / AirPlay 2 TV displays.
private struct FoliaAirPlayVideoPickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = UIColor(Theme.accent)
        picker.activeTintColor = UIColor(Theme.accent)
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif
