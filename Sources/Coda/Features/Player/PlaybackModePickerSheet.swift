import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Clean bottom sheet / popover presenting all 7 mutually exclusive playback modes
/// with native symbol replace, bounce, spring highlight, and light haptic feedback.
struct PlaybackModePickerSheet: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var roaming = MusicRoamingEngine.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedBounceTrigger = 0
    @State private var dismissing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("播放模式")
                        .font(.headline.weight(.semibold))
                    Text("以下模式互斥，切换后立即生效并同步锁屏与全端")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: player.playbackMode.symbolName)
                        .modifier(PlayerSymbolTransition(symbol: player.playbackMode.symbolName))
                        .font(.caption.weight(.semibold))
                    Text(player.playbackMode.shortTitle)
                        .font(.caption.weight(.semibold))
                        .contentTransition(.opacity)
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.accent.opacity(0.14), in: Capsule())
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(PlaybackMode.allCases) { mode in
                        modeRow(mode)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
        }
        #if os(macOS)
        .frame(width: 340, height: 468)
        #else
        .presentationDetents([.height(500), .medium, .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private func modeRow(_ mode: PlaybackMode) -> some View {
        let isSelected = player.playbackMode == mode
        return Button {
            guard !dismissing else { return }
            selectedBounceTrigger &+= 1
            if reduceMotion {
                player.setPlaybackMode(mode, triggeredByUser: true)
            } else {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    player.setPlaybackMode(mode, triggeredByUser: true)
                }
            }
            dismissing = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                dismiss()
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Theme.accent.opacity(0.22) : Color.primary.opacity(0.07))
                        .frame(width: 36, height: 36)
                    Image(systemName: mode.symbolName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.accent : .primary)
                        .modifier(PlayerSymbolTransition(symbol: mode.symbolName))
                        .modifier(PlayerSymbolBounce(trigger: isSelected ? selectedBounceTrigger : 0))
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(mode.displayName)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                        if mode == .roaming, !roaming.lastEnrichSourceLabel.isEmpty {
                            Text(roaming.lastEnrichSourceLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(mode.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
                        .modifier(PlayerSymbolBounce(trigger: selectedBounceTrigger))
                } else {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1.5)
                        .frame(width: 19, height: 19)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isSelected ? Theme.accent.opacity(0.10) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent.opacity(0.32) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode.displayName)，\(mode.subtitle)")
        .accessibilityValue(isSelected ? "当前选中" : "未选中")
    }
}
