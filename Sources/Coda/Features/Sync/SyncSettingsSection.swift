import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct SyncSettingsSection: View {
    @ObservedObject private var backup = LocalSyncBackupManager.shared
    @ObservedObject private var sync = SyncService.shared
    @ObservedObject private var cloudSync = PlatformCloudSyncManager.shared
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var plugins = PluginManager.shared
    @EnvironmentObject private var fileImporter: FilePicker
    @State private var localMessage: String?
    @State private var localError: String?
    @State private var connectionError: String?
    @State private var confirmsPlugins = false
    @State private var showAdvancedFolderSync = false
    @State private var showCloudCapabilities = false

    private var errorMessage: String? { connectionError ?? sync.errorMessage }

    var body: some View {
        // MARK: Primary — Music Platform Bidirectional Cloud Sync
        Section {
            Toggle(isOn: $settings.platformCloudSyncEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("音乐平台云端双向同步")
                        .font(.subheadline.weight(.semibold))
                    Text("播放真实听歌行为时自动上传至支持该能力的平台账号（离线自动入队重传），并定期增量拉取云端历史与常听榜")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accent)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已上报 \(cloudSync.totalUploadedCount) 次 · 待重试 \(cloudSync.totalPendingCount) 条")
                        .font(.caption.weight(.medium).monospacedDigit())
                    if let summary = cloudSync.lastSyncSummary {
                        Text(summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                Button {
                    Task {
                        let msg = await cloudSync.syncAllBidirectional(forcePull: true)
                        ToastCenter.shared.show(msg)
                    }
                } label: {
                    if cloudSync.isBidirectionalSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("立即同步")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.small)
                .disabled(cloudSync.isBidirectionalSyncing || !settings.platformCloudSyncEnabled)
            }

            DisclosureGroup("查看各平台同步能力与状态", isExpanded: $showCloudCapabilities) {
                ForEach(cloudSync.statuses()) { status in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(status.provider.name)
                                .font(.subheadline.weight(.semibold))
                            Text(status.isLoggedIn ? "已登录" : "未登录")
                                .font(.caption2)
                                .foregroundStyle(status.isLoggedIn ? .green : .secondary)
                            Spacer()
                            Text(status.capability.uploadLevelTitle)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    (status.capability.uploadsPlaybackLog ? Color.green : (status.capability.uploadsRecentPlay ? Color.orange : Color.secondary)).opacity(0.14),
                                    in: Capsule()
                                )
                                .foregroundStyle(status.capability.uploadsPlaybackLog ? .green : (status.capability.uploadsRecentPlay ? .orange : .secondary))
                        }
                        if let note = status.capability.limitationNote {
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if status.pendingCount > 0 || status.authPaused {
                            Text(status.authPaused ? "登录态已过期，请重新登录以恢复同步" : "离线待上传：\(status.pendingCount) 条")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        } else if let err = status.lastError {
                            Text("最近异常：\(err)")
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text("平台云端双向同步")
        } footer: {
            Text("仅向支持官方/协议上报的平台同步真实听歌数据；QQ 音乐、Spotify 等暂不支持行为上传的平台会如实标注，绝不伪造同步成功。")
        }

        // MARK: Local Export / Import (Zero Spinning)
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("一键导出与导入（免重登账号）", systemImage: "externaldrive.badge.timemachine")
                    .font(.headline)
                Text("如果不想换机或重装后重新登录账号，可直接把本机数据导出到本地文件夹（或备份文件），再在新装的 App 里点「导入本地数据」即可一键恢复全部账号登录、设置、歌单、听歌记录与自定义壁纸，无需重登账号。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)

            Button {
                pickFolderForExport()
            } label: {
                HStack {
                    Label("导出到本地文件夹", systemImage: "folder.badge.plus")
                    Spacer()
                    if backup.isBusy { ProgressView().controlSize(.small) }
                }
                .contentShape(Rectangle())
            }
            .disabled(backup.isBusy)

            Button {
                exportSingleBackupFile()
            } label: {
                Label("导出为单个备份文件（.codabackup）", systemImage: "square.and.arrow.up")
                    .contentShape(Rectangle())
            }
            .disabled(backup.isBusy)

            Button {
                pickFolderForImport()
            } label: {
                Label("从本地文件夹导入（含旧同步目录）", systemImage: "folder.badge.gearshape")
                    .contentShape(Rectangle())
            }
            .disabled(backup.isBusy)

            Button {
                pickFileForImport()
            } label: {
                Label("从备份文件导入（.codabackup / .json）", systemImage: "square.and.arrow.down")
                    .contentShape(Rectangle())
            }
            .disabled(backup.isBusy)

            if let msg = localMessage ?? backup.lastStatusMessage {
                Label(msg, systemImage: "checkmark.circle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.green)
            }
            if let err = localError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.red)
            }
        } header: {
            SettingsPageHeader("本地同步")
        } footer: {
            Text("导出内容含：所有已登录音乐平台凭据、全部设置开关、本地歌单与自定义音源、听歌记录、自定义壁纸及插件数据；不含缓存与已下载音频文件。备份文件包含登录态，请勿发给他人。")
        }

        // MARK: Secondary — Optional Live Folder Sync (Timeout-Guarded)
        Section {
            DisclosureGroup("文件夹自动同步（多设备进阶）", isExpanded: $showAdvancedFolderSync) {
                VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                    Toggle("启用文件夹自动同步", isOn: Binding(
                        get: { sync.enabled },
                        set: { enabled in
                            Task {
                                connectionError = nil
                                if enabled {
                                    do { if try await !sync.enable() { pickDirectory() } }
                                    catch is CancellationError { return }
                                    catch { connectionError = error.localizedDescription }
                                } else { await sync.disable() }
                            }
                        }
                    ))
                    Text("已修复旧版在云盘文件夹无限转圈问题（单次 15 秒超时保护）。日常迁移账号与设置优先使用上方「本地导出 / 导入」，更稳更快。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                choice("同步账号", detail: "在一台设备上登录或退出，其他设备会跟着改变。", isOn: sync.includesAccounts) { sync.setIncludesAccounts($0) }
                choice("同步插件", detail: "在一台设备上安装、卸载或停用，其他设备会跟着改变。", isOn: sync.includesPlugins) { sync.setIncludesPlugins($0) }
                if sync.connected {
                    waitingPlugins
                    manualButton("立即写入同步文件夹", systemImage: "arrow.up.doc", activity: .upload, done: "已写入同步文件夹") {
                        await sync.uploadNow()
                    }
                    manualButton("立即拉取合并", systemImage: "arrow.triangle.2.circlepath", activity: .sync, done: "同步完成") {
                        await sync.syncNow()
                    }
                    folderRow
                } else if sync.enabled || errorMessage != nil {
                    Button("重新选择同步文件夹") { pickDirectory() }
                    #if os(macOS)
                    .controlSize(.small)
                    #endif
                }
                if let error = errorMessage {
                    Text(error).font(Theme.Typography.caption).foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Local Backup Pickers

    private func pickFolderForExport() {
        #if os(iOS)
        let multi = true
        #else
        let multi = false
        #endif
        fileImporter.present([.folder], allowsMultipleSelection: multi) { result in
            switch result {
            case .success(let urls):
                guard let folder = urls.first else { return }
                guard urls.count == 1 else {
                    localError = "只能选择一个导出文件夹"
                    return
                }
                localError = nil
                do {
                    let summary = try backup.exportToFolder(folder)
                    localMessage = "导出完成：\(summary.conciseMessage)"
                    ToastCenter.shared.show("已导出到「\(summary.sourceDescription)」")
                } catch {
                    localError = error.localizedDescription
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    localError = error.localizedDescription
                }
            }
        }
    }

    private func exportSingleBackupFile() {
        localError = nil
        do {
            let (tempURL, summary) = try backup.exportToTempFile()
            localMessage = "已生成备份文件：\(summary.conciseMessage)"
            #if os(iOS)
            presentIOSShareSheet(url: tempURL)
            #else
            presentMacSavePanel(tempURL: tempURL)
            #endif
        } catch {
            localError = error.localizedDescription
        }
    }

    private func pickFolderForImport() {
        #if os(iOS)
        let multi = true
        #else
        let multi = false
        #endif
        fileImporter.present([.folder], allowsMultipleSelection: multi) { result in
            switch result {
            case .success(let urls):
                guard let folder = urls.first else { return }
                guard urls.count == 1 else {
                    localError = "只能选择一个导入文件夹"
                    return
                }
                localError = nil
                Task {
                    do {
                        let summary = try await backup.importFromURL(folder)
                        localMessage = "恢复完成：\(summary.conciseMessage)"
                        ToastCenter.shared.show("已恢复：\(summary.conciseMessage)")
                    } catch {
                        localError = error.localizedDescription
                    }
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    localError = error.localizedDescription
                }
            }
        }
    }

    private func pickFileForImport() {
        #if os(iOS)
        let multi = true
        let asCopy = true
        #else
        let multi = false
        let asCopy = false
        #endif
        fileImporter.present([.item], asCopy: asCopy, allowsMultipleSelection: multi) { result in
            switch result {
            case .success(let urls):
                guard let file = urls.first else { return }
                localError = nil
                Task {
                    do {
                        let summary = try await backup.importFromURL(file)
                        localMessage = "恢复完成：\(summary.conciseMessage)"
                        ToastCenter.shared.show("已恢复：\(summary.conciseMessage)")
                    } catch {
                        localError = error.localizedDescription
                    }
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    localError = error.localizedDescription
                }
            }
        }
    }

    #if os(iOS)
    private func presentIOSShareSheet(url: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        guard let presenter = top else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        presenter.present(sheet, animated: true)
    }
    #else
    private func presentMacSavePanel(tempURL: URL) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = tempURL.lastPathComponent
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let dest = panel.url {
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.copyItem(at: tempURL, to: dest)
                ToastCenter.shared.show("已保存备份文件到 \(dest.lastPathComponent)")
            } catch {
                localError = error.localizedDescription
            }
        }
    }
    #endif

    // MARK: - Advanced Folder Sync Helpers

    private func choice(_ title: LocalizedStringKey, detail: LocalizedStringKey, isOn: Bool,
                        set: @escaping (Bool) -> Void) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            Toggle(title, isOn: Binding(get: { isOn }, set: set))
            Text(detail)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var waitingPlugins: some View {
        let waiting = plugins.pluginsAwaitingApproval
        if !waiting.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                Button("启用同步的插件（\(waiting.count)）") { confirmsPlugins = true }
                Text(waiting.map(\.manifest.name.localized).joined(separator: "、"))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .confirmationDialog("启用其他设备同步的插件？", isPresented: $confirmsPlugins, titleVisibility: .visible) {
                Button("启用") { plugins.approveSyncedPlugins() }
            } message: {
                Text("你在其他设备上启用过这些插件。以后在其他设备上启用的插件和更新，也会在本机自动启用。插件的权限可在插件页查看。")
            }
        }
    }

    private func manualButton(_ title: LocalizedStringKey, systemImage: String, activity: SyncService.ManualActivity,
                              done: String.LocalizationValue, action: @escaping () async -> Bool) -> some View {
        Button {
            Task {
                let succeeded = await action()
                ToastCenter.shared.show(succeeded ? String(localized: done)
                                                  : sync.errorMessage ?? String(localized: "同步未完成，请稍后再试"))
            }
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                #if os(iOS)
                Spacer()
                #endif
                if sync.manualActivity == activity { ProgressView().controlSize(.small) }
            }
            .contentShape(Rectangle())
        }
        .disabled(sync.manualActivity != nil)
    }

    private var folderRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.micro) {
                if let name = sync.directoryName { Text("同步文件夹：\(name)") }
                if let date = sync.lastSyncedAt {
                    Text("上次同步：\(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("更换") { pickDirectory() }
                .buttonStyle(.borderless)
        }
    }

    private func pickDirectory() {
        #if os(iOS)
        let allowsMultipleSelection = true
        #else
        let allowsMultipleSelection = false
        #endif
        fileImporter.present([.folder], allowsMultipleSelection: allowsMultipleSelection) { result in
            switch result {
            case .success(let directories):
                guard let directory = directories.first else { return }
                guard directories.count == 1 else {
                    connectionError = String(localized: "只能选择一个同步文件夹，请重新选择")
                    return
                }
                connectionError = nil
                Task { await sync.connect(to: directory) }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    connectionError = error.localizedDescription
                }
            }
        }
    }
}
