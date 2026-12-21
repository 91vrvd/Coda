import SwiftUI

struct SourceRepositorySection: View {
    @ObservedObject private var subscriptions = SourceRepositorySubscriptions.shared
    @State private var adding = false
    @State private var address = ""
    @State private var editingToken = false
    @State private var tokenInput = ""
    @State private var error: String?

    var body: some View {
        Section {
            ForEach(subscriptions.repositories) { repo in
                Toggle(isOn: Binding(get: { repo.enabled }, set: { enabled in
                    subscriptions.setEnabled(repo.id, enabled)
                    if enabled && subscriptions.autoUpdateEnabled {
                        Task { await subscriptions.refresh() }
                    }
                })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: repo.id)
                        if let date = repo.lastSuccess {
                            Text("上次更新 \(date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let message = repo.message {
                            Text(verbatim: message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .tint(Theme.accent)
                .contextMenu {
                    Button("移除订阅", role: .destructive) { subscriptions.remove(repo.id) }
                }
            }

            Toggle(isOn: $subscriptions.autoUpdateEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("定时自动更新音源")
                    Text(subscriptions.autoUpdateEnabled
                         ? "开启状态：应用在前台时按下方周期自动检查更新"
                         : "已关闭（仅手动更新）：不自动联网检查，仅点「立即更新音源」时同步")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            if subscriptions.autoUpdateEnabled {
                Picker("自动检查周期", selection: $subscriptions.autoUpdateInterval) {
                    ForEach(SourceRepositorySubscriptions.AutoUpdateInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
            }

            Button {
                tokenInput = ""
                editingToken = true
            } label: {
                HStack {
                    Label("GitHub 访问令牌（可选 · 解决 403）", systemImage: subscriptions.hasGitHubToken ? "key.fill" : "key")
                    Spacer()
                    Text(subscriptions.hasGitHubToken ? "已配置（5000 次/时）" : "未配置（自动走 CDN）")
                        .font(.caption)
                        .foregroundStyle(subscriptions.hasGitHubToken ? .green : .secondary)
                }
            }

            Button { address = ""; adding = true } label: {
                Label("添加 GitHub 仓库", systemImage: "plus.circle")
            }

            Button { Task { await subscriptions.refresh(force: true) } } label: {
                Label(subscriptions.refreshing ? "正在实时检查音源…" : "立即更新音源", systemImage: "arrow.clockwise")
            }
            .disabled(subscriptions.refreshing || !subscriptions.repositories.contains(where: \.enabled))
        } header: {
            Text("GitHub 音源仓库订阅")
        } footer: {
            if subscriptions.autoUpdateEnabled {
                Text("当前已开启自动检查（\(subscriptions.autoUpdateInterval.title)），支持穿透缓存实时获取仓库最新提交；随时也可点「立即更新音源」手动同步。")
            } else {
                Text("当前为手动模式，不会定时后台检查以节省电量与流量；点击「立即更新音源」即可实时同步仓库最新脚本。")
            }
        }
        .alert("添加 GitHub 仓库", isPresented: $adding) {
            TextField("https://github.com/owner/repo", text: $address)
                #if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            Button("订阅") {
                do {
                    try subscriptions.add(address)
                    Task { await subscriptions.refresh(force: true) }
                } catch { self.error = error.localizedDescription }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("无法添加订阅", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
        .alert("配置 GitHub Personal Access Token", isPresented: $editingToken) {
            SecureField("ghp_... 或 github_pat_...", text: $tokenInput)
                .autocorrectionDisabled()
            Button("保存令牌") {
                let cleaned = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    subscriptions.saveGitHubToken(cleaned)
                    ToastCenter.shared.show("已安全保存到本机钥匙串（限额 5000 次/时）")
                }
                tokenInput = ""
            }
            if subscriptions.hasGitHubToken {
                Button("清除已保存令牌", role: .destructive) {
                    subscriptions.clearGitHubToken()
                    tokenInput = ""
                    ToastCenter.shared.show("已清除 GitHub 令牌")
                }
            }
            Button("取消", role: .cancel) { tokenInput = "" }
        } message: {
            Text("匿名访问 GitHub API 易触发每小时 60 次的 HTTP 403 限流。已内置 jsDelivr CDN 自动兜底；配置个人只读令牌（仅存系统钥匙串，绝不上传）后可稳定直连 GitHub 5000 次/时。")
        }
    }
}
