import SwiftUI

struct SleepTimerMenu: View {
    @ObservedObject private var player: PlayerService
    @ObservedObject private var sleepTimer: SleepTimer
    var onOpenCustom: (() -> Void)?

    init(player: PlayerService, onOpenCustom: (() -> Void)? = nil) {
        _player = ObservedObject(wrappedValue: player)
        _sleepTimer = ObservedObject(wrappedValue: player.sleepTimer)
        self.onOpenCustom = onOpenCustom
    }

    var body: some View {
        Menu {
            if let activeStatus {
                Label(activeStatus, systemImage: "timer")
                    .disabled(true)
                Divider()
            }

            ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                Button(String(localized: "\(minutes) 分钟")) {
                    sleepTimer.schedule(afterMinutes: minutes)
                }
                .disabled(!player.hasCurrentTrack)
            }

            if let onOpenCustom {
                Button {
                    onOpenCustom()
                } label: {
                    Label("自定义时间 / 定时关闭…", systemImage: "slider.horizontal.3")
                }
            }

            Button {
                sleepTimer.scheduleAtEndOfCurrentTrack()
            } label: {
                Label("当前歌曲结束时停止", systemImage: "music.note")
            }
            .disabled(!player.hasCurrentTrack)

            if sleepTimer.state.isActive {
                Divider()
                Button("取消睡眠定时", role: .destructive) {
                    sleepTimer.cancel()
                }
            }
        } label: {
            Label(menuTitle, systemImage: sleepTimer.state.isActive ? "timer.circle.fill" : "timer")
        }
        .disabled(!player.hasCurrentTrack && !sleepTimer.state.isActive && onOpenCustom == nil)
    }

    private var menuTitle: String {
        switch sleepTimer.state {
        case .inactive:
            return String(localized: "睡眠定时")
        case .countdown:
            return String.localizedStringWithFormat(
                String(localized: "睡眠定时（剩余 %@）"),
                remainingDuration
            )
        case .endOfCurrentTrack:
            return String(localized: "睡眠定时（本曲结束）")
        }
    }

    private var activeStatus: String? {
        switch sleepTimer.state {
        case .inactive:
            return nil
        case .countdown:
            if let clock = sleepTimer.targetClockText {
                return "剩余 \(remainingDuration)（\(clock) 停止）"
            }
            return String.localizedStringWithFormat(
                String(localized: "剩余 %@"),
                remainingDuration
            )
        case .endOfCurrentTrack:
            return String(localized: "将在当前歌曲结束时停止")
        }
    }

    private var remainingDuration: String {
        sleepTimer.formattedRemaining()
    }
}

/// Interactive sheet for configuring custom countdown duration OR a target wall-clock stop time.
struct CustomSleepTimerSheet: View {
    @ObservedObject private var sleepTimer: SleepTimer
    @ObservedObject private var player: PlayerService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    enum Mode: String, CaseIterable, Identifiable {
        case duration = "倒计时"
        case targetClock = "指定时刻"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .duration
    @State private var hours: Int = 0
    @State private var minutes: Int = 30
    @State private var targetTime: Date = Calendar.current.date(byAdding: .minute, value: 45, to: Date()) ?? Date()

    init(player: PlayerService = .shared) {
        _player = ObservedObject(wrappedValue: player)
        _sleepTimer = ObservedObject(wrappedValue: player.sleepTimer)
    }

    private var totalSelectedMinutes: Int {
        max(1, hours * 60 + minutes)
    }

    private var sheetSurface: Color {
        colorScheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.13) : Color(red: 0.96, green: 0.96, blue: 0.98)
    }

    private var cardSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.075) : Color.white
    }

    private var cardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    activeStatusCard

                    Picker("定时方式", selection: $mode) {
                        ForEach(Mode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    if mode == .duration {
                        durationSection
                    } else {
                        targetClockSection
                    }

                    endOfTrackCard
                }
                .padding(20)
            }
            Divider()
            footer
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
        .background(sheetSurface.ignoresSafeArea())
        .onAppear {
            let saved = max(1, sleepTimer.lastCustomMinutes)
            hours = saved / 60
            minutes = saved % 60
            if hours == 0 && minutes == 0 { minutes = 30 }
        }
    }

    private var header: some View {
        HStack {
            Label("自定义睡眠定时", systemImage: "moon.zzz.fill")
                .font(.headline)
            Spacer()
            Button("关闭") { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var activeStatusCard: some View {
        if sleepTimer.state.isActive {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 12) {
                    Image(systemName: "timer.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        switch sleepTimer.state {
                        case .countdown:
                            Text("定时运行中 · 剩余 \(sleepTimer.formattedRemaining(at: context.date))")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            if let clock = sleepTimer.targetClockText {
                                Text("预计 \(clock) 自动暂停播放")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        case .endOfCurrentTrack:
                            Text("当前歌曲播完后自动暂停")
                                .font(.subheadline.weight(.semibold))
                        case .inactive:
                            EmptyView()
                        }
                    }
                    Spacer()
                    Button("取消定时", role: .destructive) {
                        sleepTimer.cancel()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(14)
                .background(Theme.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                stepperCard(title: "小时", value: $hours, range: 0...12, unit: "小时")
                stepperCard(title: "分钟", value: $minutes, range: 0...59, unit: "分钟")
            }

            HStack(spacing: 8) {
                quickAdjustButton("-10 分", delta: -10)
                quickAdjustButton("-5 分", delta: -5)
                quickAdjustButton("+5 分", delta: 5)
                quickAdjustButton("+10 分", delta: 10)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("常用时长")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 8)], spacing: 8) {
                    ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { preset in
                        let selected = (hours * 60 + minutes) == preset
                        Button {
                            hours = preset / 60
                            minutes = preset % 60
                        } label: {
                            Text(preset >= 60 && preset % 60 == 0 ? "\(preset / 60) 小时" : "\(preset) 分钟")
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    selected ? Theme.accent : cardSurface,
                                    in: RoundedRectangle(cornerRadius: 9)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9)
                                        .stroke(selected ? Color.clear : cardBorder, lineWidth: 0.75)
                                )
                                .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func stepperCard(title: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 14) {
                Button {
                    if value.wrappedValue > range.lowerBound { value.wrappedValue -= 1 }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Text("\(value.wrappedValue)")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 38)

                Button {
                    if value.wrappedValue < range.upperBound { value.wrappedValue += 1 }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            Text(unit)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 0.75))
    }

    private func quickAdjustButton(_ label: String, delta: Int) -> some View {
        Button(label) {
            let next = max(1, min(720, (hours * 60 + minutes) + delta))
            hours = next / 60
            minutes = next % 60
        }
        .font(.caption.weight(.medium))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 0.75))
        .buttonStyle(.plain)
    }

    private var targetClockSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("选择自动停止的具体时刻（如已过今日该时刻，将自动顺延到明天）")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                DatePicker(
                    "停止时间",
                    selection: $targetTime,
                    displayedComponents: [.hourAndMinute]
                )
                #if os(iOS)
                .datePickerStyle(.wheel)
                .labelsHidden()
                #else
                .datePickerStyle(.stepperField)
                #endif
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(cardSurface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 0.75))
        }
    }

    private var endOfTrackCard: some View {
        Button {
            sleepTimer.scheduleAtEndOfCurrentTrack()
            ToastCenter.shared.show("将在当前歌曲播完后自动暂停")
            dismiss()
        } label: {
            HStack {
                Image(systemName: "music.note")
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前歌曲播完后停止")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(player.currentTrack?.name ?? "等待播放歌曲")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(cardSurface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .disabled(!player.hasCurrentTrack)
    }

    private var footer: some View {
        HStack {
            if mode == .duration {
                Text("将在 \(totalSelectedMinutes) 分钟后暂停")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("到点自动暂停播放")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if mode == .duration {
                    sleepTimer.schedule(afterMinutes: totalSelectedMinutes)
                    ToastCenter.shared.show("已开启睡眠定时：\(totalSelectedMinutes) 分钟后停止")
                } else {
                    let target = sleepTimer.schedule(until: targetTime)
                    let formatter = DateFormatter()
                    formatter.dateFormat = "HH:mm"
                    ToastCenter.shared.show("已开启睡眠定时：将在 \(formatter.string(from: target)) 停止")
                }
                dismiss()
            } label: {
                Text("开始定时")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
