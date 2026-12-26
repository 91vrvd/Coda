import SwiftUI

struct PlaybackEnhancementSettingsSection: View {
    @ObservedObject private var settings = SettingsManager.shared
    @AppStorage(PlaybackEnhancements.quickQuality) private var quickQuality = false
    @AppStorage(PlaybackEnhancements.sizeLabels) private var sizeLabels = false
    @AppStorage(PlaybackEnhancements.automaticQueries) private var automaticQueries = false
    @AppStorage(PlaybackEnhancements.liveClock) private var liveClock = true
    @AppStorage(PlaybackEnhancements.recovery) private var recovery = false
    @AppStorage(PlaybackEnhancements.threshold) private var threshold = 3
    @AppStorage(PlaybackEnhancements.strategy) private var strategy = RebufferPolicy.Strategy.otherSource

    var body: some View {
        Section {
            Toggle("音质快捷浮层", isOn: $quickQuality)
                .accessibilityIdentifier("quickPlaybackQuality")
            Toggle("显示音质对应的文件大小", isOn: $sizeLabels)
            Toggle("按网络分别设置音质", isOn: $settings.splitPlaybackQuality)
            Toggle(isOn: $automaticQueries) {
                VStack(alignment: .leading) {
                    Text("打开音源优选时查询自定义音源")
                    Text("会向已启用的自定义源发送歌曲信息，可能消耗查询额度。快捷浮层不会自动查询。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("系统播放进度跟随实时歌词", isOn: $liveClock)
            Toggle("连续卡顿时自动换源或降级", isOn: $recovery)
                .accessibilityIdentifier("automaticBufferRecovery")
            if recovery {
                let count = min(5, max(2, threshold))
                Stepper("触发次数 · \(count) 次", value: Binding(get: { count }, set: { threshold = $0 }), in: 2...5)
                Picker("恢复策略", selection: $strategy) {
                    Text("优先其他音源的最高可用音质").tag(RebufferPolicy.Strategy.otherSource)
                    Text("优先降低当前音源的音质").tag(RebufferPolicy.Strategy.lowerTier)
                }
            }
        } header: {
            Text("播放与音质")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("点播放页音质徽标可查看当前音源。“约”表示按码率或音质估算的大小。关闭分网络设置后统一使用常规网络音质，保留原计费网络设置。")
                if recovery {
                    Text("仅处理 30 秒内反复缓冲的在线歌曲，跳过本地、缓存、试听和拖动进度。每首最多尝试两次，不改手选偏好。")
                }
            }
        }
    }
}
