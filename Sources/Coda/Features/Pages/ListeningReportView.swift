import Charts
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

enum ListeningReportSourceFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case localOnly = "本机"
    case cloudOnly = "云端"

    var id: String { rawValue }
}

/// The listening report: how much, what and when this device (or every synced
/// device) listened in a week, month, year or all time, with a shareable card.
struct ListeningReportView: View {
    @ObservedObject private var log: ListeningLog
    @ObservedObject private var importer = ListeningHistoryImporter.shared
    @ObservedObject private var cloudSync = PlatformCloudSyncManager.shared
    @State private var period: ListeningReportPeriod = .month
    @State private var sourceFilter: ListeningReportSourceFilter = .all
    @State private var offset = 0
    /// Nil for every device.
    @State private var deviceID: String?
    @State private var palette = ReportGradient.fallback
    @State private var sharing = false
    @State private var showImportSheet = false
    @State private var confirmsClear = false
    @State private var exportURL: URL?
    @State private var showExportShare = false
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.openDestination) private var openDestination
    @Environment(\.dismiss) private var dismiss
    var showsDoneButton = false
    private var phoneLayout = PhonePageLayout()
    private let player = PlayerService.shared

    init(log: ListeningLog? = nil, showsDoneButton: Bool = false) {
        _log = ObservedObject(wrappedValue: log ?? .shared)
        self.showsDoneButton = showsDoneButton
    }

    private var hasImportedEvents: Bool {
        log.devices.contains(where: \.isImportedSource) || importer.hasImportedData
    }

    static func filterEvents(
        _ events: [ListeningEvent],
        eventDevices: [UUID: String],
        ownDeviceID: String,
        filter: ListeningReportSourceFilter
    ) -> [ListeningEvent] {
        switch filter {
        case .all:
            return events
        case .localOnly:
            return events.filter { event in
                guard let devID = eventDevices[event.id] else { return true }
                return devID == ownDeviceID
            }
        case .cloudOnly:
            return events.filter { event in
                guard let devID = eventDevices[event.id] else { return false }
                return devID != ownDeviceID || devID.hasPrefix(ListeningLog.importedDevicePrefix)
            }
        }
    }

    private var filteredEvents: [ListeningEvent] {
        if let id = deviceID {
            return log.events.filter { log.eventDevices[$0.id] == id }
        }
        return Self.filterEvents(
            log.events,
            eventDevices: log.eventDevices,
            ownDeviceID: log.device.id,
            filter: sourceFilter
        )
    }

    private var localEvents: [ListeningEvent] {
        Self.filterEvents(log.events, eventDevices: log.eventDevices, ownDeviceID: log.device.id, filter: .localOnly)
    }

    private var cloudEvents: [ListeningEvent] {
        Self.filterEvents(log.events, eventDevices: log.eventDevices, ownDeviceID: log.device.id, filter: .cloudOnly)
    }

    private var report: ListeningReport {
        ListeningReport(events: filteredEvents, tracks: log.tracks, period: period, offset: offset)
    }

    /// The first period with listening, so the back arrow stops there.
    private var oldestOffset: Int {
        guard period != .all, let first = log.events.first?.startedAt,
              let current = period.interval(offset: 0)?.start else { return 0 }
        let component: Calendar.Component
        switch period {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        case .all: return 0
        }
        let start = Calendar.current.dateInterval(of: component, for: first)?.start ?? first
        let value = Calendar.current.dateComponents([component], from: start, to: current).value(for: component) ?? 0
        return max(0, value)
    }

    var body: some View {
        let report = report
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                header(report)
                if !settings.listeningStatsEnabled {
                    HStack(spacing: 12) {
                        Image(systemName: "leaf.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("听歌统计当前已暂停（省电）")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("暂停期间不记录新增听歌时长；已有报告仍可浏览、点播与生成分享海报")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("重新开启") {
                            settings.listeningStatsEnabled = true
                            ToastCenter.shared.show("已重新开启听歌时长统计")
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .controlSize(.small)
                    }
                    .padding(14)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if log.isLoaded {
                    cloudSyncStatusStrip
                    sourceDurationCards
                    quickSummaryStrip
                }
                if !log.isLoaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 320)
                } else if report.isEmpty {
                    VStack(spacing: Theme.Spacing.component) {
                        EmptyStateView(icon: "chart.bar.xaxis", title: "这段时间还没有听歌记录",
                                       subtitle: "播放歌曲，或点击下方按钮一键同步网易云、酷狗、QQ、汽水等平台真实听歌记录")
                        Button {
                            showImportSheet = true
                        } label: {
                            Label("一键导入各平台真实听歌数据", systemImage: "square.and.arrow.down.on.square")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                    }
                    .frame(minHeight: 320)
                } else {
                    ListeningReportHero(report: report, label: periodLabel, palette: palette) { sharing = true }
                    ListeningTrendCard(report: report)
                    ListeningHoursCard(report: report)
                    topSongs(report)
                    topArtists(report)
                    if !report.albums.isEmpty { topAlbums(report) }
                    if !report.providers.isEmpty { ListeningProvidersCard(report: report) }
                    footer
                }
                if importer.hasImportedData {
                    ImportedListeningArchiveSection(importer: importer, onManage: { showImportSheet = true })
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, phoneLayout.contentInset)
            .pageHeaderTopPadding(Theme.Spacing.component)
            PlayerClearanceSpacer()
        }
        #if os(iOS)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .task { await log.load() }
        .task(id: report.songs.first?.track.album.picUrl) { await loadPalette(report.songs.first?.track.album.picUrl) }
        .onChange(of: period) { _ in offset = 0 }
        .sheet(isPresented: $sharing) {
            ListeningReportShareSheet(report: report, label: periodLabel, palette: palette)
        }
        .sheet(isPresented: $showImportSheet) {
            ListeningHistoryImportSheet(log: log, importer: importer)
        }
        .confirmationDialog("清除全部听歌记录？", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) { log.clear() }
        } message: {
            Text("听歌报告的统计会从头开始，此操作无法撤销。最近播放列表不受影响。")
        }
    }

    private var periodLabel: String { period.label(offset: offset) }

    // MARK: Header

    private func header(_ report: ListeningReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.component) {
            HStack(alignment: .center, spacing: Theme.Spacing.control) {
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    Text("听歌报告")
                        .font(Theme.Typography.pageTitle)
                    Text(deviceSubtitle)
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button { showImportSheet = true } label: { ReportIconLabel(icon: "square.and.arrow.down") }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("导入各平台听歌数据")
                Button { sharing = true } label: { ReportIconLabel(icon: "square.and.arrow.up") }
                    .buttonStyle(.pressable)
                    .disabled(report.isEmpty)
                    .opacity(report.isEmpty ? 0.4 : 1)
                    .accessibilityLabel("分享听歌报告")
                Menu { moreActions } label: { ReportIconLabel(icon: "ellipsis") }
                    #if os(macOS)
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    #endif
                    .buttonStyle(.plain)
                    .accessibilityLabel("更多操作")
            }
            .foregroundStyle(.primary)

            Picker("时间范围", selection: $period) {
                ForEach(ListeningReportPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)

            if deviceID == nil {
                Picker("数据来源", selection: $sourceFilter) {
                    ForEach(ListeningReportSourceFilter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 320)
            }

            if period != .all {
                HStack(spacing: Theme.Spacing.small) {
                    stepButton("chevron.backward", label: "上一个", enabled: offset < oldestOffset) { offset += 1 }
                    Text(periodLabel)
                        .font(.headline)
                        .monospacedDigit()
                        .frame(minWidth: 120)
                        .contentTransition(.numericText())
                    stepButton("chevron.forward", label: "下一个", enabled: offset > 0) { offset -= 1 }
                    Spacer(minLength: 0)
                    if offset > 0 {
                        Button("回到现在") { offset = 0 }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .aboveHorizontalScroller()
    }

    private var deviceSubtitle: String {
        guard log.devices.count > 1 else { return String(localized: "本机播放统计") }
        if let deviceID, let device = log.devices.first(where: { $0.id == deviceID }) {
            return device.id == log.device.id ? String(localized: "本机播放统计") : device.name
        }
        return String(localized: "\(log.devices.count) 台设备的播放统计")
    }

    private var sourceDurationCards: some View {
        let allRep = ListeningReport(events: log.events, tracks: log.tracks, period: period, offset: offset)
        let localRep = ListeningReport(events: localEvents, tracks: log.tracks, period: period, offset: offset)
        let cloudRep = ListeningReport(events: cloudEvents, tracks: log.tracks, period: period, offset: offset)
        let columns = [GridItem(.adaptive(minimum: phoneLayout.isEnabled ? 110 : 180), spacing: 10)]
        let cloudSubtitle: String = {
            if cloudRep.totalSeconds > 0 {
                let extra = importer.totalCumulativeSongs > 0 ? " · 累计 \(importer.totalCumulativeSongs) 首" : ""
                return "\(cloudRep.plays) 次\(extra)"
            }
            if importer.totalCumulativeSongs > 0 {
                return "平台累计 \(importer.totalCumulativeSongs) 首"
            }
            return "点此同步/导入"
        }()

        return LazyVGrid(columns: columns, spacing: 10) {
            sourceDurationTile(
                title: "全部听歌时长",
                value: ListeningReport.durationText(allRep.totalSeconds),
                subtitle: "\(allRep.plays) 次 · \(allRep.songCount) 首",
                icon: "infinity",
                tint: Theme.accent,
                selected: sourceFilter == .all && deviceID == nil
            ) {
                deviceID = nil
                sourceFilter = .all
            }
            sourceDurationTile(
                title: "本机听歌时长",
                value: ListeningReport.durationText(localRep.totalSeconds),
                subtitle: "\(localRep.plays) 次 · \(localRep.songCount) 首",
                icon: "iphone",
                tint: .blue,
                selected: sourceFilter == .localOnly && deviceID == nil
            ) {
                deviceID = nil
                sourceFilter = .localOnly
            }
            sourceDurationTile(
                title: "云端听歌时长",
                value: ListeningReport.durationText(cloudRep.totalSeconds),
                subtitle: cloudSubtitle,
                icon: "icloud.fill",
                tint: .teal,
                selected: sourceFilter == .cloudOnly && deviceID == nil
            ) {
                deviceID = nil
                if cloudRep.totalSeconds <= 0 && importer.totalCumulativeSongs <= 0 {
                    showImportSheet = true
                } else {
                    sourceFilter = .cloudOnly
                }
            }
        }
    }

    private func sourceDurationTile(
        title: String,
        value: String,
        subtitle: String,
        icon: String,
        tint: Color,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(value)
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                selected ? tint.opacity(0.14) : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? tint.opacity(0.55) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var quickSummaryStrip: some View {
        let today = log.todaySeconds()
        let week = log.trailingDaysSeconds(days: 7)
        let month = log.trailingDaysSeconds(days: 30)
        let streak = log.currentStreakDays()
        let columns = [GridItem(.adaptive(minimum: phoneLayout.isEnabled ? 145 : 165), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            summaryTile(title: "今日听歌", value: ListeningReport.durationText(today), icon: "sun.max.fill", tint: .orange)
            summaryTile(title: "近 7 天", value: ListeningReport.durationText(week), icon: "calendar", tint: Theme.accent)
            summaryTile(title: "近 30 天", value: ListeningReport.durationText(month), icon: "chart.line.uptrend.xyaxis", tint: .blue)
            summaryTile(
                title: "连续听歌",
                value: "\(streak) 天",
                subtitle: "累计已听 \(log.distinctTrackCount) 首歌",
                icon: "flame.fill",
                tint: .purple
            )
        }
    }

    private func summaryTile(title: String, value: String, subtitle: String? = nil, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let subtitle {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var moreActions: some View {
        Button { showImportSheet = true } label: {
            Label("导入各平台真实听歌数据", systemImage: "square.and.arrow.down.on.square")
        }
        Toggle(isOn: $settings.listeningStatsEnabled) {
            Label("记录听歌统计", systemImage: settings.listeningStatsEnabled ? "chart.bar.fill" : "leaf")
        }
        if log.devices.count > 1 {
            Picker("设备", selection: $deviceID) {
                Label("全部设备", systemImage: "rectangle.stack").tag(String?.none)
                ForEach(log.devices) { device in
                    Label(device.id == log.device.id ? String(localized: "本机") : device.name,
                          systemImage: device.icon).tag(Optional(device.id))
                }
            }
        }
        Button(role: .destructive) { confirmsClear = true } label: {
            Label("清除听歌记录", systemImage: "trash")
        }
        .disabled(log.events.isEmpty)
    }

    private func stepButton(_ icon: String, label: LocalizedStringKey, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(AppAnimation.standard) { action() }
        } label: {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                .background(Circle().fill(.quaternary.opacity(0.6)))
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    // MARK: Rankings

    private func topSongs(_ report: ListeningReport) -> some View {
        let songs = Array(report.songs.prefix(10))
        return VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            HStack(alignment: .firstTextBaseline) {
                Text("最常听的歌曲").font(Theme.Typography.sectionTitle)
                Spacer()
                Button {
                    player.play(tracks: songs.map(\.track), source: .none)
                } label: {
                    Label("播放", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.accent.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                .foregroundStyle(Theme.accent)
            }
            .aboveHorizontalScroller()
            ReportCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button {
                            player.play(tracks: songs.map(\.track), source: .none, startAt: song.track)
                        } label: {
                            ReportSongRow(rank: index + 1, song: song, featured: index == 0)
                        }
                        .buttonStyle(.plain)
                        if index < songs.count - 1 {
                            Divider().padding(.leading, index == 0 ? 116 : 96)
                        }
                    }
                }
            }
        }
    }

    private func topArtists(_ report: ListeningReport) -> some View {
        let artists = Array(report.artists.prefix(phoneLayout.isEnabled ? 6 : 8))
        return VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            Text("最常听的歌手").font(Theme.Typography.sectionTitle)
            ReportCard {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: Theme.Spacing.component, alignment: .top)],
                          spacing: Theme.Spacing.component) {
                    ForEach(Array(artists.enumerated()), id: \.element.id) { index, artist in
                        Button {
                            if let id = artist.artistID, id != 0 {
                                openDestination(.artist(id))
                            } else {
                                openArtistByName(artist.name)
                            }
                        } label: {
                            VStack(spacing: Theme.Spacing.small) {
                                CachedAsyncImage(url: artist.coverURL?.resizedImageURL(240))
                                    .frame(width: 72, height: 72)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.artist, style: .continuous))
                                    .overlay(alignment: .bottomTrailing) {
                                        Text("\(index + 1)")
                                            .font(.caption2.weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(.white)
                                            .frame(width: 22, height: 22)
                                            .background(Circle().fill(index < 3 ? Theme.accent : Color.gray))
                                            .overlay(Circle().stroke(.background, lineWidth: 2))
                                    }
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(artist.plays) 次 · \(ListeningReport.durationText(artist.seconds))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var cloudSyncStatusStrip: some View {
        HStack(spacing: 10) {
            Image(systemName: cloudSync.hasErrors ? "exclamationmark.icloud.fill" : "checkmark.icloud.fill")
                .font(.subheadline)
                .foregroundStyle(cloudSync.hasErrors ? .orange : .green)
            VStack(alignment: .leading, spacing: 1) {
                Text(cloudSync.totalPendingCount > 0
                     ? "云端双向同步 · 待重传 \(cloudSync.totalPendingCount) 条"
                     : (cloudSync.hasErrors ? "云端双向同步 · 部分平台待处理" : "云端双向同步 · 已同步 \(cloudSync.totalUploadedCount) 次"))
                    .font(.caption.weight(.semibold))
                if let summary = cloudSync.lastSyncSummary {
                    Text(summary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Button {
                Task {
                    let msg = await cloudSync.syncAllBidirectional(log: log, forcePull: true)
                    ToastCenter.shared.show(msg)
                }
            } label: {
                if cloudSync.isBidirectionalSyncing {
                    ProgressView().controlSize(.mini)
                } else {
                    Text("同步")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(cloudSync.isBidirectionalSyncing)

            Menu {
                Button {
                    exportBackupFile(format: .json)
                } label: {
                    Label("导出完整备份 JSON（v2）", systemImage: "curlybraces")
                }
                Button {
                    exportBackupFile(format: .csv)
                } label: {
                    Label("导出听歌明细 CSV", systemImage: "tablecells")
                }
                Button {
                    showImportSheet = true
                } label: {
                    Label("导入备份 / 平台数据", systemImage: "square.and.arrow.down")
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.caption.weight(.semibold))
                    .frame(width: 28, height: 26)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                    .contentShape(Capsule())
            }
            .accessibilityLabel("导出与备份听歌数据")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private enum ReportExportFormat { case json, csv }

    private func exportBackupFile(format: ReportExportFormat) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let stamp = formatter.string(from: Date())
        let tmp = FileManager.default.temporaryDirectory
        do {
            let fileURL: URL
            switch format {
            case .json:
                let data = try ListeningReportBackupCodec.encode(log: log, archives: importer.archives)
                fileURL = tmp.appendingPathComponent("Coda-听歌备份-\(stamp).json")
                try data.write(to: fileURL, options: .atomic)
            case .csv:
                let csv = ListeningReport.exportCSV(
                    events: log.events,
                    tracks: log.tracks,
                    eventDevices: log.eventDevices,
                    devices: log.devices
                )
                fileURL = tmp.appendingPathComponent("Coda-听歌记录-\(stamp).csv")
                try Data(csv.utf8).write(to: fileURL, options: .atomic)
            }
            #if os(iOS)
            guard let root = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)?.rootViewController else {
                ToastCenter.shared.show("已导出至临时文件：\(fileURL.lastPathComponent)")
                return
            }
            var presenter = root
            while let next = presenter.presentedViewController { presenter = next }
            let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
            if let pop = activity.popoverPresentationController {
                pop.sourceView = presenter.view
                pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            }
            presenter.present(activity, animated: true)
            #else
            let panel = NSSavePanel()
            panel.nameFieldStringValue = fileURL.lastPathComponent
            if panel.runModal() == .OK, let dest = panel.url {
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: fileURL, to: dest)
                ToastCenter.shared.show("已导出：\(dest.lastPathComponent)")
            }
            #endif
        } catch {
            ToastCenter.shared.show("导出失败：\(error.localizedDescription)")
        }
    }

    private func topAlbums(_ report: ListeningReport) -> some View {
        let albums = Array(report.albums.prefix(phoneLayout.isEnabled ? 6 : 8))
        return VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            Text("最常听的专辑").font(Theme.Typography.sectionTitle)
            ReportCard {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: Theme.Spacing.component, alignment: .top)],
                          spacing: Theme.Spacing.component) {
                    ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                        Button {
                            if let id = album.albumID, id != 0 {
                                openDestination(.album(id))
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                CachedAsyncImage(url: album.coverURL?.resizedImageURL(240))
                                    .frame(width: 96, height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(alignment: .topLeading) {
                                        Text("\(index + 1)")
                                            .font(.caption2.weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(.white)
                                            .frame(width: 20, height: 20)
                                            .background(Circle().fill(index < 3 ? Theme.accent : Color.black.opacity(0.65)))
                                            .padding(5)
                                    }
                                Text(album.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(album.artistName) · \(album.plays) 次")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if report.deduplicatedCount > 0 {
                Text("已自动合并去重 \(report.deduplicatedCount) 条跨设备/云端重复听歌记录")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(log.devices.count > 1
                 ? "统计包含已同步的设备与平台数据。播放满 30 秒（短歌曲为一半）计为一次播放。"
                 : "仅统计在本机播放的歌曲。播放满 30 秒（短歌曲为一半）计为一次播放。")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
        }
        .padding(.top, Theme.Spacing.small)
    }

    private func openArtistByName(_ name: String) {
        Task { @MainActor in
            let hits = await SongRecognitionService.searchAllFourPlatforms(query: name, fallbackTitle: name, limitPerProvider: 3)
            for hit in hits {
                if let matched = hit.track.artists.first(where: { $0.id != 0 && $0.name.localizedCaseInsensitiveContains(name) })
                    ?? hit.track.artists.first(where: { $0.id != 0 }) {
                    openDestination(.artist(matched.id))
                    return
                }
            }
            ToastCenter.shared.show("暂无「\(name)」的歌手详情页")
        }
    }

    private func loadPalette(_ cover: String?) async {
        guard let url = cover?.resizedImageURL(240), let image = await ImageCache.shared.image(for: url) else {
            palette = ReportGradient.fallback
            return
        }
        let colors = ArtworkPalette.extract(from: image, cacheKey: url.absoluteString)
        withAnimation(AppAnimation.standard) { palette = colors }
    }
}

// MARK: - Pieces

private struct ReportIconLabel: View {
    let icon: String

    var body: some View {
        Image(systemName: icon)
            .font(.body.weight(.semibold))
            .frame(width: 40, height: 40)
            #if os(macOS)
            .compatGlass(in: Circle())
            .contentShape(Rectangle())
            #else
            .compatGlass(interactive: true, in: Circle())
            // Legacy glass ignores hits: keep the whole circle tappable (iOS 16).
            .contentShape(Circle())
            #endif
    }
}

/// A rounded group on the page background.
struct ReportCard<Content: View>: View {
    var padding: CGFloat = Theme.Spacing.component
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                    .fill(.quaternary.opacity(0.45))
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
    }
}

private struct ListeningReportHero: View {
    let report: ListeningReport
    let label: String
    let palette: ArtworkColors
    let share: () -> Void

    private var dailyMinutes: Int? {
        guard report.activeDays > 0 else { return nil }
        return Int((report.totalSeconds / 60 / Double(report.activeDays)).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.component) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Text("共听歌")
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.9))
                }
                Spacer()
                if let type = report.listenerType {
                    Label(type.title, systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(.white.opacity(0.18)))
                        .foregroundStyle(.white)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(report.minutes)")
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("分钟")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            if let dailyMinutes {
                Text("约 \(ListeningReport.durationText(report.totalSeconds)) · 听歌的日子平均每天 \(dailyMinutes) 分钟")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
            }
            HStack(spacing: 0) {
                stat("\(report.plays)", "次播放")
                stat("\(report.songCount)", "首歌曲")
                stat("\(report.artistCount)", "位歌手")
                stat("\(report.activeDays)", "天")
            }
            .padding(.vertical, Theme.Spacing.control)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.12)))
            if report.longestStreak > 1 {
                Label("最长连续听歌 \(report.longestStreak) 天", systemImage: "flame.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            Button(action: share) {
                Label("生成分享卡片", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Capsule().fill(.white))
                    .foregroundStyle(palette.secondary)
                    .contentShape(Capsule())
            }
            .buttonStyle(.pressable)
        }
        .padding(22)
        .background { ReportGradient(palette: palette, cover: report.songs.first?.track.album.picUrl) }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: palette.primary.opacity(0.35), radius: 24, y: 12)
    }

    private func stat(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }
}

/// The artwork-tinted background shared by the hero and the share card.
struct ReportGradient: View {
    /// Before artwork is known, or for songs without one: the app's red, deepened.
    static let fallback = ArtworkColors(primary: Theme.accentDeep,
                                        secondary: Color(red: 0.22, green: 0.05, blue: 0.16))

    let palette: ArtworkColors
    var cover: String?
    /// Preloaded artwork for ImageRenderer, which cannot wait for downloads.
    var coverImage: PlatformImage?

    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.primary, palette.secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { proxy in
                let side = max(proxy.size.width, proxy.size.height) * 0.75
                Group {
                    if let coverImage {
                        Image(platformImage: coverImage).resizable().aspectRatio(contentMode: .fill)
                    } else if let cover {
                        CachedAsyncImage(url: cover.resizedImageURL(480)) { Color.clear }
                    }
                }
                .frame(width: side, height: side)
                .clipped()
                .opacity(0.35)
                .mask(RadialGradient(colors: [.black, .clear], center: .center, startRadius: side * 0.1, endRadius: side * 0.5))
                .position(x: proxy.size.width - side * 0.2, y: side * 0.2)
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
        }
    }
}

private struct ReportSongRow: View {
    let rank: Int
    let song: ListeningReport.SongRank
    let featured: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.control) {
            Text("\(rank)")
                .font(.system(size: featured ? 22 : 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                .frame(width: 28)
            CachedAsyncImage(url: song.track.album.picUrl?.resizedImageURL(featured ? 240 : 128))
                .frame(width: featured ? 64 : 44, height: featured ? 64 : 44)
                .clipShape(RoundedRectangle(cornerRadius: featured ? 12 : Theme.Radius.standard, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                if featured {
                    Text("最爱单曲")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.accent)
                }
                Text(song.track.name)
                    .font(featured ? .headline : Theme.Typography.trackTitle)
                    .lineLimit(1)
                Text(song.track.artistNames)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Spacing.small)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(song.plays) 次")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text(ListeningReport.durationText(song.seconds))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.component)
        .padding(.vertical, featured ? 14 : 10)
        .contentShape(Rectangle())
    }
}

private struct ListeningTrendCard: View {
    let report: ListeningReport

    private var unit: Calendar.Component {
        switch report.bucketUnit {
        case .hour: return .hour
        case .day: return .day
        case .month: return .month
        case .year: return .year
        }
    }

    private var peak: ListeningReport.Bucket? { report.buckets.max { $0.seconds < $1.seconds } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            Text("听歌趋势").font(Theme.Typography.sectionTitle)
            ReportCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    if let peak = report.peakDay {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("听得最多的一天")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(peak.date.formatted(.dateTime.month().day()))
                                .font(.subheadline.weight(.semibold))
                            Text(ListeningReport.durationText(peak.seconds))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    Chart(report.buckets) { bucket in
                        BarMark(x: .value("时间", bucket.start, unit: unit),
                                y: .value("分钟", bucket.seconds / 60))
                            .foregroundStyle(bucket.id == peak?.id
                                             ? AnyShapeStyle(Theme.accentGradient)
                                             : AnyShapeStyle(Theme.accent.opacity(0.4)))
                            .cornerRadius(4)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine().foregroundStyle(.quaternary)
                            AxisValueLabel { if let minutes = value.as(Double.self) { Text("\(Int(minutes))") } }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: axisValues) { _ in
                            AxisValueLabel(format: format)
                        }
                    }
                    .frame(height: 180)
                    Text("单位：分钟")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var axisValues: AxisMarkValues {
        switch (report.period, report.bucketUnit) {
        case (.day, _), (_, .hour): return .stride(by: .hour, count: 6)
        case (.week, _): return .stride(by: .day)
        case (_, .day): return .stride(by: .day, count: 7)
        case (_, .month): return .stride(by: .month, count: report.buckets.count > 12 ? 3 : 2)
        case (_, .year): return .stride(by: .year)
        }
    }

    private var format: Date.FormatStyle {
        switch report.bucketUnit {
        case .hour: return .dateTime.hour(.defaultDigits(amPM: .omitted))
        case .day: return report.period == .week ? .dateTime.weekday(.abbreviated) : .dateTime.day()
        case .month: return .dateTime.month(.abbreviated)
        case .year: return .dateTime.year()
        }
    }
}

private struct ListeningHoursCard: View {
    let report: ListeningReport

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            Text("听歌时段").font(Theme.Typography.sectionTitle)
            ReportCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.control) {
                    if let type = report.listenerType {
                        HStack(spacing: Theme.Spacing.control) {
                            Image(systemName: icon)
                                .font(.title2)
                                .foregroundStyle(Theme.accent)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Theme.accent.opacity(0.12)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(type.title).font(.headline)
                                Text(type.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    HourBars(hours: report.hours, highlighted: report.busiestHour)
                        .frame(height: 110)
                }
            }
        }
    }

    private var icon: String {
        switch report.busiestHour ?? 12 {
        case 5..<9: return "sunrise.fill"
        case 9..<18: return "sun.max.fill"
        case 18..<22: return "sunset.fill"
        default: return "moon.stars.fill"
        }
    }
}

/// 24 bars for the hours of the day, with a few hour labels under them.
private struct HourBars: View {
    let hours: [TimeInterval]
    let highlighted: Int?

    var body: some View {
        let peak = max(hours.max() ?? 0, 1)
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(hours.indices, id: \.self) { hour in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(hour == highlighted ? AnyShapeStyle(Theme.accentGradient)
                                                  : AnyShapeStyle(Theme.accent.opacity(hours[hour] > 0 ? 0.4 : 0.12)))
                        .frame(height: max(4, CGFloat(hours[hour] / peak) * 84))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18], id: \.self) { hour in
                    Text("\(hour)时").frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("24时")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(highlighted.map { "最常在 \($0) 点听歌" } ?? "")
    }
}

private struct ListeningProvidersCard: View {
    let report: ListeningReport

    var body: some View {
        let total = max(report.providers.reduce(0) { $0 + $1.seconds }, 1)
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            Text("平台分布").font(Theme.Typography.sectionTitle)
            ReportCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.component) {
                    GeometryReader { proxy in
                        HStack(spacing: 3) {
                            ForEach(report.providers) { share in
                                Rectangle()
                                    .fill(share.provider.palette[0])
                                    .frame(width: max(4, (proxy.size.width - CGFloat(report.providers.count - 1) * 3)
                                                      * share.seconds / total))
                            }
                        }
                    }
                    .frame(height: 14)
                    .clipShape(Capsule())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading,
                              spacing: Theme.Spacing.small) {
                        ForEach(report.providers) { share in
                            HStack(spacing: Theme.Spacing.small) {
                                Circle().fill(share.provider.palette[0]).frame(width: 10, height: 10)
                                Text(share.provider.shortName).font(.subheadline.weight(.medium))
                                Text("\(Int((share.seconds / total * 100).rounded()))% · \(share.plays)次 · \(share.songCount)首")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Cross-Platform Listening Archive & Import Sheet

private struct ImportedListeningArchiveSection: View {
    @ObservedObject var importer: ListeningHistoryImporter
    let onManage: () -> Void
    private let player = PlayerService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("全平台听歌档案 & 历史常听总榜")
                        .font(Theme.Typography.sectionTitle)
                    Text("已自动融合进「聚合漫游 2.0」口味推荐引擎，且独立保存不覆盖本机统计")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("管理导入", action: onManage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
            }

            // Per-platform archive summary pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(importer.archives) { archive in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(archive.providerName)
                                    .font(.subheadline.weight(.semibold))
                                if let level = archive.level, level > 0 {
                                    Text("Lv.\(level)")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Theme.accent.opacity(0.16), in: Capsule())
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            if let total = archive.listenSongsTotal, total > 0 {
                                Text("平台累计听歌 \(total) 首")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                            Text("最近 \(archive.recentEventCount) 条 · 常听 \(archive.topSongs.count) 首")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }

            let topSongs = Array(importer.allTopSongs.prefix(20))
            if !topSongs.isEmpty {
                let allTracks = topSongs.map(\.track)
                ReportCard {
                    VStack(spacing: 0) {
                        ForEach(Array(topSongs.enumerated()), id: \.element.id) { index, item in
                            Button {
                                player.play(tracks: allTracks, source: .none, startAt: item.track)
                            } label: {
                                HStack(spacing: 12) {
                                    Text("\(index + 1)")
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .foregroundStyle(index < 3 ? Theme.accent : .secondary)
                                        .frame(width: 24, alignment: .trailing)
                                    CachedAsyncImage(url: item.track.album.picUrl?.resizedImageURL(120), animated: false) {
                                        Color.primary.opacity(0.08)
                                    }
                                    .frame(width: 42, height: 42)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.track.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text("\(item.track.artistNames) · \(item.track.provider.shortName)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if item.playCount > 0 {
                                        Text("\(item.playCount) 次")
                                            .font(.caption.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    } else if item.score > 0 {
                                        Text("热度 \(item.score)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if index < topSongs.count - 1 {
                                Divider().padding(.leading, 78)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct ListeningHistoryImportSheet: View {
    @ObservedObject var log: ListeningLog
    @ObservedObject var importer: ListeningHistoryImporter
    @Environment(\.dismiss) private var dismiss
    @State private var showFileImporter = false
    @State private var statusBanner: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        Task {
                            let summary = await importer.importAllSignedInPlatforms(log: log)
                            if summary.succeededPlatforms.isEmpty {
                                statusBanner = "没有检测到可导入数据的已登录平台（请先登录网易云、酷狗、QQ、汽水、波点或 YouTube Music）"
                            } else {
                                statusBanner = "已同步 \(summary.succeededPlatforms.joined(separator: "、"))：新增/合并 \(summary.totalRecentEventsImported) 条最近播放、\(summary.totalTopSongsImported) 首常听榜"
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if importer.isImporting {
                                ProgressView().controlSize(.small)
                                Text(importer.activePlatformLabel.map { "正在同步 \($0)…" } ?? "正在同步各平台听歌记录…")
                            } else {
                                Label("一键同步全部已登录平台听歌数据", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                                    .font(.headline)
                            }
                        }
                    }
                    .disabled(importer.isImporting)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("导入外部历史文件（Spotify JSON / CSV / Coda 备份）", systemImage: "doc.badge.plus")
                    }
                    .disabled(importer.isImporting)

                    if let statusBanner {
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundStyle(Theme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("快速同步与导入")
                } footer: {
                    Text("自动拉取各已登录平台的最近播放历史、历史常听总榜与累计听歌数，以独立快照方式合并展示（绝不覆盖本机记录，重复同步自动去重），并立即喂给「聚合漫游 2.0」提升推荐精准度。")
                }

                let signedIn = importer.signedInImportableProviders()
                let signedInIDs = Set(signedIn.map(\.rawValue))
                if !signedIn.isEmpty {
                    Section("已登录且支持同步的平台") {
                        ForEach(signedIn, id: \.self) { provider in
                            let archive = importer.archives.first(where: { $0.id == provider.rawValue })
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(provider.name)
                                            .font(.subheadline.weight(.semibold))
                                        if let total = archive?.listenSongsTotal, total > 0 {
                                            Text("累计 \(total) 首")
                                                .font(.caption2.weight(.medium))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Theme.accent.opacity(0.14), in: Capsule())
                                                .foregroundStyle(Theme.accent)
                                        }
                                    }
                                    if let archive {
                                        Text("上次同步 \(archive.importedAt.formatted(date: .abbreviated, time: .shortened)) · 最近 \(archive.recentEventCount) 条 · 常听 \(archive.topSongs.count) 首")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("尚未导入历史数据")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 8)
                                HStack(spacing: 6) {
                                    Button("同步") {
                                        Task {
                                            statusBanner = await importer.importSinglePlatform(provider, into: log)
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(importer.isImporting)

                                    if let archive {
                                        Button("移除", role: .destructive) {
                                            Task {
                                                await importer.removeArchive(archive, from: log)
                                                statusBanner = "已移除「\(archive.providerName)」导入快照"
                                            }
                                        }
                                        .buttonStyle(.borderless)
                                        .font(.caption)
                                        .disabled(importer.isImporting)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                let externalArchives = importer.archives.filter { !signedInIDs.contains($0.id) }
                if !externalArchives.isEmpty {
                    Section("其他已导入快照（文件或已退出账号）") {
                        ForEach(externalArchives) { archive in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(archive.providerName)
                                        .font(.subheadline.weight(.medium))
                                    Text("最近播放 \(archive.recentEventCount) 条 · 常听榜 \(archive.topSongs.count) 首")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("移除", role: .destructive) {
                                    Task {
                                        await importer.removeArchive(archive, from: log)
                                        statusBanner = "已移除「\(archive.providerName)」导入快照"
                                    }
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("导入各平台真实听歌数据")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.json, .commaSeparatedText, .plainText],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    Task {
                        do {
                            let count = try await importer.importFile(at: url, into: log)
                            statusBanner = "已成功从「\(url.lastPathComponent)」导入 \(count) 条听歌记录"
                        } catch {
                            statusBanner = "导入失败：\(error.localizedDescription)"
                        }
                    }
                case .failure(let error):
                    statusBanner = "选择文件失败：\(error.localizedDescription)"
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
    }
}
