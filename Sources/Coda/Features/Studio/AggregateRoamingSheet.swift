import SwiftUI

/// Compact 1-tap banner for Cross-Platform Aggregate Roaming ("聚合漫游") on Home & Library.
struct AggregateRoamingBannerCard: View {
    @ObservedObject private var roaming = AggregateRoamingService.shared
    @ObservedObject private var settings = SettingsManager.shared
    @EnvironmentObject private var player: PlayerService

    @State private var showConfigSheet = false

    var body: some View {
        if settings.enhancedFeaturesEnabled && settings.aggregateRoamingEnabled {
            HStack(spacing: 12) {
                Button {
                    Task { await roaming.startRoaming(in: player) }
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
                            if roaming.isLoading {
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
                                    Text("漫游中")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Theme.accent.opacity(0.16), in: Capsule())
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            Text("融合 \(roaming.activeSourcesSummary) 推荐池，去重交错无限连播")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(roaming.isLoading)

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
                .help("配置聚合漫游平台与模式")
                .accessibilityLabel("配置聚合漫游平台与模式")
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

/// Configuration sheet for Cross-Platform Aggregate Roaming ("聚合漫游").
struct AggregateRoamingConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var roaming = AggregateRoamingService.shared
    @ObservedObject private var mode = AggregateMode.shared
    @ObservedObject private var settings = SettingsManager.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("把所有已启用音乐平台的私人 FM、每日推荐与猜你喜欢自动去重混合，一键开启全平台随机电台。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Button {
                                Task {
                                    await roaming.startRoaming(in: player)
                                    dismiss()
                                }
                            } label: {
                                Label(roaming.isLoading ? "正在混合曲库…" : "立即开始聚合漫游", systemImage: "play.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .disabled(roaming.isLoading)

                            if roaming.isActiveSession {
                                Button {
                                    Task { await roaming.appendMore(to: player) }
                                } label: {
                                    Label("续播一批", systemImage: "plus.circle")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(.primary)
                                }
                                .buttonStyle(.plain)
                                .disabled(roaming.isLoading)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 4)
                }

                Section("参与漫游的平台与模式") {
                    if mode.browsingProviders.isEmpty {
                        Text("当前没有启用的音乐平台，请先在设置中登录或启用音乐平台。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(mode.browsingProviders, id: \.rawValue) { provider in
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(isOn: Binding(
                                    get: { roaming.isProviderSelected(provider) },
                                    set: { roaming.setProvider(provider, selected: $0) }
                                )) {
                                    HStack(spacing: 8) {
                                        Text(provider.name)
                                            .font(.subheadline.weight(.semibold))
                                        if mode.userID(of: provider) != nil {
                                            Text("已登录")
                                                .font(.caption2)
                                                .foregroundStyle(.green)
                                        }
                                    }
                                }
                                .tint(Theme.accent)

                                if roaming.isProviderSelected(provider) {
                                    Picker("推荐来源", selection: Binding(
                                        get: { roaming.roamingMode(for: provider) },
                                        set: { roaming.setRoamingMode($0, for: provider) }
                                    )) {
                                        ForEach(PlatformRoamingMode.allCases) { item in
                                            Text(item.displayName).tag(item)
                                        }
                                    }
                                    .font(.caption)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("跨平台聚合漫游")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 460)
        #endif
    }
}
