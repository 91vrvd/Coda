import SwiftUI

struct CodaAIAssistantSheet: View {
    @ObservedObject private var service = CodaAIAssistantService.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openDestination) private var openDestination
    @State private var inputText = ""
    @State private var showKeyConfig = false
    @State private var draftBaseURL = ""
    @State private var draftAPIKey = ""
    @State private var draftModel = ""
    @State private var ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var statusText: String {
        let conn = service.activeConnection
        if conn.isCustomBYOK {
            return "自定义 API 模式（不限次数 · \(conn.model)）"
        }
        if conn.endpointURL.isEmpty {
            return "离线知识库秒答（点右上角 ⚙️ 填入 API Key 启用 AI）"
        }
        if conn.isUnlimited {
            return "个人版内置 AI（不限次数 · \(conn.model)）"
        }
        return "免费 AI 剩余 \(service.remainingDailyQuota)/\(CodaAIConfig.dailyLimitPerUser) 次（08:00 重置 · 点 ⚙️ 可填自己 Key）"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Status + optional BYOK panel + hot chips
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(statusText, systemImage: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer()
                        Button("清空") { service.clearHistory() }
                            .font(.caption)
                    }

                    if showKeyConfig {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("填入你自己的 OpenAI 兼容接口与 Key（存于系统钥匙串，不限次数、绝不随备份导出）：")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TextField("Base URL（如 https://api.megaseek.dev/v1）", text: $draftBaseURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                #endif
                            SecureField(service.hasCustomAPIKey ? "已保存 Key（留空保持不变）" : "API Key（如 msk-... / sk-...）", text: $draftAPIKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                            TextField("模型名（默认 deepseek-v4.1-flash）", text: $draftModel)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                #endif
                            HStack(spacing: 8) {
                                Button("保存并启用") {
                                    service.saveCustomConfig(baseURL: draftBaseURL, apiKey: draftAPIKey, model: draftModel)
                                    draftAPIKey = ""
                                    showKeyConfig = false
                                    ToastCenter.shared.show("已切换自定义 AI 接口（不限次数）")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                if service.hasCustomAPIKey || !service.customBaseURL.isEmpty {
                                    Button("恢复内置免费服务", role: .destructive) {
                                        service.clearCustomConfig()
                                        draftBaseURL = ""
                                        draftAPIKey = ""
                                        draftModel = ""
                                        showKeyConfig = false
                                        ToastCenter.shared.show("已恢复内置免费 7obuAI助手")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CodaAIAssistantService.hotQuestions, id: \.self) { q in
                                Button {
                                    Task { await service.ask(q) }
                                } label: {
                                    Text(q)
                                        .font(.caption)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)

                Divider()

                // Message list
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(service.messages) { msg in
                                messageBubble(msg)
                                    .id(msg.id)
                            }
                            if service.isAsking {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("7obuAI助手正在查找并整理步骤…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                            }
                        }
                        .padding(16)
                    }
                    .onChange(of: service.messages.count) { _ in
                        if let last = service.messages.last {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }

                Divider()

                // Composer + subtle author link
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        TextField("问功能怎么开 / 设置在哪里找…", text: $inputText)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { sendCurrent() }

                        Button {
                            sendCurrent()
                        } label: {
                            if service.cooldownRemaining > 0 && !service.activeConnection.isUnlimited && !service.activeConnection.endpointURL.isEmpty {
                                Text("\(service.cooldownRemaining)s")
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 44, height: 32)
                            } else {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.title2)
                            }
                        }
                        .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || service.isAsking)
                    }

                    Button {
                        CodaAIAssistantService.openAuthorGitHubPage()
                    } label: {
                        Text("关注作者 GitHub (91vrvd) · 持续更新好玩小工具与工具箱")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .navigationTitle("7obuAI助手")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        draftBaseURL = service.customBaseURL
                        draftModel = service.customModel
                        showKeyConfig.toggle()
                    } label: {
                        Image(systemName: showKeyConfig ? "gearshape.fill" : "gearshape")
                    }
                    .accessibilityLabel("自定义 AI API Key")
                }
            }
            .onAppear { service.refreshQuota() }
            .onReceive(ticker) { _ in
                if service.cooldownRemaining > 0 { service.refreshQuota() }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 540, minHeight: 560, idealHeight: 640)
        #endif
    }

    @ViewBuilder
    private func messageBubble(_ msg: CodaAIChatMessage) -> some View {
        VStack(alignment: msg.isUser ? .trailing : .leading, spacing: 6) {
            HStack {
                if msg.isUser { Spacer(minLength: 48) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(msg.text)
                        .font(.callout)
                        .textSelection(.enabled)
                        .foregroundStyle(msg.isUser ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            msg.isUser ? Theme.accent : Color.secondary.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                }
                if !msg.isUser { Spacer(minLength: 32) }
            }

            if !msg.isUser && !msg.actions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(msg.actions) { action in
                        Button {
                            perform(action)
                        } label: {
                            Label(action.label, systemImage: action.systemImage)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(Theme.accent.opacity(0.14), in: Capsule())
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func sendCurrent() {
        let q = inputText
        inputText = ""
        Task { await service.ask(q) }
    }

    private func perform(_ action: CodaAIActionID) {
        switch action {
        case .openGitHubIssue:
            CodaAIAssistantService.openGitHubIssuePage()
            return
        case .openAuthorGitHub:
            CodaAIAssistantService.openAuthorGitHubPage()
            return
        case .openListenTogether:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                ListenTogetherService.shared.isSheetPresented = true
            }
            return
        case .openSongRecognition:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                SongRecognitionController.shared.open()
            }
            return
        case .openCustomBackground:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.customBackground))
            }
        case .openDevices:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.playbackConvenience))
            }
        case .openLocalSync:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.sync))
            }
        case .openAudioStudio:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.audioStudio))
            }
        case .openLyricsStage:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.lyricsAndStage))
            }
        case .openWidget:
            dismiss()
            #if os(iOS)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.widget))
            }
            #endif
        case .openFeatureControls:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.featureControls))
            }
        case .openPlugins:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.plugins))
            }
        case .openCustomSources:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.customSources))
            }
        case .openStorage:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.settings(.storage))
            }
        case .openListeningReport:
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openDestination(.listeningReport)
            }
        }
    }
}

struct CodaAIHomeEntryCard: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Theme.accent.opacity(0.14), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("7obuAI助手 · 功能问答与一键直达")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("问高斯模糊 / 听歌识曲 / 锁屏封面 / 换机免重登迁移")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }
}
