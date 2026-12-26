import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct ListenTogetherSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = ListenTogetherService.shared
    @State private var inputCode = ""
    @State private var inputServerURL = ""
    @State private var inputLANAddress = ""
    @State private var chatText = ""
    @State private var showWorkerGuide = false

    private let quickEmojis = ["❤️", "🔥", "🎵", "👏", "✨"]

    var body: some View {
        NavigationStack {
            List {
                if service.isActive {
                    activeRoomSection
                    chatAndReactionsSection
                } else {
                    profileSection
                    lanSection
                    remoteSection
                }

                Section {
                    DisclosureGroup("自建远程房间服务指南（Cloudflare Worker）", isExpanded: $showWorkerGuide) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("同一 Wi-Fi 下无需任何服务器，直接点「创建局域网房间」即可 iPhone / iPad / Mac 互通。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("跨网络与好友一起听时，可将项目 Scripts/listen-together-worker.js 部署到 Cloudflare Workers（含 Durable Objects），然后将生成的 wss:// 地址填入上方即可。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("一起听")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                if inputServerURL.isEmpty {
                    inputServerURL = service.remoteServerURL
                }
                if !service.isActive {
                    service.startBrowsingNearby()
                }
            }
            .onDisappear {
                if !service.isActive {
                    service.stopBrowsingNearby()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 540)
        #endif
    }

    private var profileSection: some View {
        Section("我的房间昵称") {
            TextField("昵称", text: $service.nickname)
        }
    }

    private var lanSection: some View {
        Section {
            Button {
                service.hostLANRoom()
            } label: {
                Label("创建局域网房间（零服务器）", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(Theme.accent)
            }

            if service.nearbyRooms.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在搜索同一 Wi-Fi 下的 Coda 房间…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(service.nearbyRooms) { room in
                    Button {
                        service.joinLANRoom(room)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(room.hostName) 的房间")
                                    .foregroundStyle(.primary)
                                Text("房间号 \(room.roomCode)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("加入")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }

            HStack {
                TextField("或输入 IP:端口", text: $inputLANAddress)
                    .font(.subheadline.monospaced())
                Button("连接") {
                    service.joinLANRoom(address: inputLANAddress)
                }
                .disabled(inputLANAddress.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("局域网直连（同 Wi-Fi）")
        } footer: {
            Text(service.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var remoteSection: some View {
        Section {
            TextField("远程房间服务 (https://...workers.dev)", text: $inputServerURL)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                #endif
            TextField("6 位房间号（创建时可留空）", text: $inputCode)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            HStack(spacing: 12) {
                Button("创建远程房间") {
                    service.hostOrJoinRemoteRoom(serverURL: inputServerURL, roomCode: inputCode, asHost: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)

                Button("加入房间") {
                    service.hostOrJoinRemoteRoom(serverURL: inputServerURL, roomCode: inputCode, asHost: false)
                }
                .buttonStyle(.bordered)
                .disabled(inputCode.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("远程跨网房间（WebSocket）")
        } footer: {
            Text("适合异地好友同步听歌；连接成功后会自动同步切歌、播放/暂停与进度偏差。")
        }
    }

    private var activeRoomSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(service.role == .host ? "房间号 \(service.roomCode)（房主）" : "房间号 \(service.roomCode)（听众）")
                        .font(.headline.monospacedDigit())
                    Text(service.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !service.localAddressHint.isEmpty {
                        Text(service.localAddressHint)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                if let emoji = service.lastReaction {
                    Text(emoji.emoji)
                        .font(.title)
                        .id(emoji.id)
                }
            }

            if !service.syncedTrackTitle.isEmpty {
                LabeledContent("当前同步曲目") {
                    Text("\(service.syncedIsPlaying ? "播放中" : "已暂停") · \(service.syncedTrackTitle)")
                        .lineLimit(1)
                }
            }

            LabeledContent("房间成员 (\(service.members.count))") {
                Text(service.members.joined(separator: "、"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Button {
                let link = ListenTogetherService.makeInviteURL(serverURL: service.remoteServerURL, roomCode: service.roomCode)?.absoluteString ?? service.roomCode
                #if os(iOS)
                UIPasteboard.general.string = link
                #else
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
                #endif
                ToastCenter.shared.show("已复制房间邀请链接")
            } label: {
                Label("复制邀请链接", systemImage: "doc.on.doc")
            }

            Button(role: .destructive) {
                service.leaveRoom()
            } label: {
                Label("退出房间", systemImage: "rectangle.portrait.and.arrow.right")
            }
        } header: {
            Text("房间状态")
        }
    }

    private var chatAndReactionsSection: some View {
        Section("互动与弹幕") {
            HStack(spacing: 14) {
                ForEach(quickEmojis, id: \.self) { emoji in
                    Button(emoji) {
                        service.sendReaction(emoji)
                    }
                    .font(.title3)
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)

            ForEach(service.messages.suffix(20)) { msg in
                if msg.isSystem {
                    Text(msg.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(msg.sender)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text(msg.text)
                            .font(.subheadline)
                    }
                }
            }

            HStack {
                TextField("说点什么…", text: $chatText)
                    .submitLabel(.send)
                    .onSubmit {
                        service.sendChat(chatText)
                        chatText = ""
                    }
                Button("发送") {
                    service.sendChat(chatText)
                    chatText = ""
                }
                .disabled(chatText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

struct ListenTogetherHostModifier: ViewModifier {
    @ObservedObject private var service = ListenTogetherService.shared

    func body(content: Content) -> some View {
        content.sheet(isPresented: $service.isSheetPresented) {
            ListenTogetherSheet()
        }
    }
}
