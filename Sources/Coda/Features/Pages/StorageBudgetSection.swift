import SwiftUI

enum DownloadControlKeys {
    static let batchManagement = "settings.batchDownloadManagement"
    static let collectionDownload = "settings.collectionDownload"
}

@MainActor
struct StorageBudgetSection: View {
    @ObservedObject var model: StorageSpaceModel
    @ObservedObject private var controller = StorageBudgetController.shared
    @AppStorage(DownloadControlKeys.batchManagement) private var batchManagement = true
    @AppStorage(DownloadControlKeys.collectionDownload) private var collectionDownload = true

    var body: some View {
        Section {
            Toggle("歌单与专辑批量下载", isOn: $collectionDownload)
            Toggle("多选移除与批量管理下载任务", isOn: $batchManagement)
        } footer: {
            Text("关闭后仍可逐首管理，已下载内容和进行中的任务会保留。")
        }

        Section {
            Toggle("启用总占用上限", isOn: $controller.policy.enabled)
                .accessibilityIdentifier("storageBudgetEnabled")
                .onReceive(controller.$latest) { value in
                    if let value { model.acceptBudgetMeasurement(value) }
                }
            if controller.policy.enabled {
                Stepper(value: $controller.policy.limitMB, in: StorageBudget.allowedMB, step: 500) {
                    LabeledContent("总占用上限", value: format(controller.policy.limitBytes))
                }
                summary
                Toggle("超出上限时自动清理", isOn: $controller.policy.automatic)
                    .accessibilityIdentifier("storageBudgetAutomatic")
                if controller.policy.automatic && !controller.policy.canClean {
                    Text("没有勾选可清理的项目，只统计占用。").foregroundStyle(.secondary)
                }
                if controller.checking {
                    HStack { ProgressView(); Text("正在检查存储空间…") }
                }
            }
        } header: {
            Text("总占用管理")
        } footer: {
            Text("此上限独立于歌曲缓存上限。自动清理默认关闭。开启后，应用会在启动和写入缓存或下载后检查占用。")
        }

        if controller.policy.enabled {
            Section {
                ForEach(StorageBudgetCategory.allCases, id: \.self) { category in
                    categoryToggle(category)
                }
            } header: {
                Text("计入总占用上限")
            } footer: {
                Text("按列表顺序清理已勾选的可再生数据，达到上限即停止。保留下载及其封面、当前播放和预载歌曲、近期文件与未知文件。若剩余项目无法安全清理，占用可能仍高于上限。")
            }
        }
    }

    @ViewBuilder private var summary: some View {
        if let snapshot = model.snapshot {
            let total = controller.policy.counted(in: snapshot)
            LabeledContent("已计入", value: "\(format(total)) / \(format(controller.policy.limitBytes))")
                .monospacedDigit()
            if snapshot.partial || !snapshot.unavailableCategories.isEmpty {
                Text("统计不完整，已暂停本次自动清理。").foregroundStyle(.secondary)
            } else if total > controller.policy.limitBytes {
                Text("超出上限 \(format(total - controller.policy.limitBytes))").foregroundStyle(.orange)
            }
        }
    }

    private func categoryToggle(_ category: StorageBudgetCategory) -> some View {
        let selection = Binding<Bool>(
            get: { controller.policy.included.contains(category) },
            set: { enabled in
                if enabled { controller.policy.included.insert(category) }
                else { controller.policy.included.remove(category) }
            })
        return Toggle(isOn: selection) {
            VStack(alignment: .leading, spacing: 3) {
                Text(category.title)
                HStack(spacing: 6) {
                    if let snapshot = model.snapshot { Text(format(category.bytes(in: snapshot))).monospacedDigit() }
                    if !category.canEvict { Text("仅统计，不自动删除") }
                    #if os(macOS)
                    if category == .temporary { Text("不统计 Mac 共享临时目录") }
                    #endif
                }
                .foregroundStyle(.secondary)
                .font(.caption)
            }
        }
        .accessibilityIdentifier("storageBudget.\(category.rawValue)")
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private extension StorageBudgetCategory {
    var title: LocalizedStringKey {
        switch self {
        case .temporary: "临时文件"
        case .networkCache: "网络缓存"
        case .diagnostics: "诊断记录"
        case .library: "歌单与曲库快照"
        case .imageCache: "图片缓存"
        case .musicCache: "歌曲缓存"
        case .downloads: "已下载文件"
        case .offlineIndex: "下载索引与离线资料"
        case .account: "账号资料"
        case .application: "应用本体"
        case .other: "设置、模型与其他"
        }
    }
}
