import SwiftUI

/// Coordinates opening the Quick Quality Popover from either the capsule Button
/// or the iOS 16 scrubber-row finger fallback tap.
@MainActor
final class QuickQualityPopoverPresenter: ObservableObject {
    static let shared = QuickQualityPopoverPresenter()
    @Published var isPresented = false
    @Published var track: Track?

    func open(for track: Track) {
        self.track = track
        self.isPresented = true
    }

    func dismiss() {
        isPresented = false
    }
}

/// The served-quality badge under the scrubber. Tapping it opens a crisp
/// Quick Quality Popover showing the active source's tiers and per-tier MB
/// file sizes, with a footer action to open the full 音源优选 picker.
/// While AutoMix hands over to the next song, the badge gives way to MeloX's
/// 混音中 status pill.
struct NowPlayingQualityControl: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var autoMix = PlayerService.shared.autoMixStatus
    @ObservedObject private var popoverPresenter = QuickQualityPopoverPresenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var currentQuality: AudioQuality? {
        player.servedQuality.flatMap(AudioQuality.init(rawValue:))
    }

    private var title: String {
        if player.audioQualityBadgeState == nil, player.currentTrack != nil {
            return String(localized: "音质")
        }
        switch player.audioQualityBadgeState {
        case .quality(let level):
            return AudioQuality(rawValue: level).map(qualityTitle) ?? String(localized: "音质")
        case .externalSource:
            return currentQuality.map(qualityTitle) ?? String(localized: "音质")
        case nil:
            return ""
        }
    }

    private func qualityTitle(_ quality: AudioQuality) -> String {
        quality.displayName
    }

    private var badgeQuality: AudioQuality? {
        switch player.audioQualityBadgeState {
        case .quality(let level): return AudioQuality(rawValue: level)
        case .externalSource: return currentQuality
        case nil: return nil
        }
    }

    var body: some View {
        ZStack {
            if autoMix.isActive {
                AutoMixStatusPill(status: autoMix)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else if !title.isEmpty {
                qualityButton
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: autoMix.isActive)
        .popover(
            isPresented: Binding(
                get: { popoverPresenter.isPresented && popoverPresenter.track?.id == player.currentTrack?.id },
                set: { if !$0 { popoverPresenter.dismiss() } }
            ),
            attachmentAnchor: .rect(.bounds),
            arrowEdge: .bottom
        ) {
            if let track = popoverPresenter.track ?? player.currentTrack {
                QuickQualityPopoverContent(
                    track: track,
                    onSwitchSource: {
                        popoverPresenter.dismiss()
                        DispatchQueue.main.async {
                            MeteredDownloadCenter.shared.playbackSourceRequest = DownloadSourceRequest(
                                track: track,
                                startsWithQuickQuality: false
                            )
                        }
                    },
                    onClose: { popoverPresenter.dismiss() }
                )
                .environmentObject(player)
                .modifier(QuickQualityCompactAdaptation())
            }
        }
        .onChange(of: player.currentTrack?.id) { _ in
            popoverPresenter.dismiss()
        }
        .onDisappear {
            popoverPresenter.dismiss()
        }
    }

    static let rowSpace = "nowPlayingScrubberRow"
    static let slotSize = CGSize(width: 148, height: 24)
    var visibleFrame: Binding<CGRect>? = nil

    /// Opens the quick quality popover for the current track; shared with the
    /// scrubber row's finger fallback (`NowPlayingScrubber`).
    @MainActor static func open(player: PlayerService) {
        guard let track = player.currentTrack, !player.isSwitchingAudioQuality,
              !player.autoMixStatus.isActive else { return }
        QuickQualityPopoverPresenter.shared.open(for: track)
    }

    private var qualityButton: some View {
        Button {
            Self.open(player: player)
        } label: {
            HStack(spacing: 4) {
                if player.isSwitchingAudioQuality {
                    ProgressView().controlSize(.mini).tint(.white)
                } else if let badgeQuality,
                          [AudioQuality.lossless, .hires, .jyeffect, .sky, .jymaster].contains(badgeQuality) {
                    QualityWaveMark()
                        .stroke(style: StrokeStyle(lineWidth: 0.85, lineCap: .round, lineJoin: .round))
                        .frame(width: 15, height: 11)
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.70))
            .padding(.horizontal, 7)
            .frame(height: 21)
            .overlay {
                Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.75)
            }
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Capsule())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.rowSpace)) } action: { frame in
                visibleFrame?.wrappedValue = frame
            }
            .frame(maxWidth: .infinity, minHeight: 24)
        }
        .buttonStyle(.plain)
        .disabled(player.currentTrack == nil || player.isSwitchingAudioQuality)
        .accessibilityLabel("当前音质")
        .accessibilityValue(title)
        .accessibilityHint("打开音质快捷切换浮层")
        .accessibilityIdentifier("nowPlayingAudioQuality")
    }
}

private struct QuickQualityCompactAdaptation: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, macOS 13.3, *) {
            content.presentationCompactAdaptation(.popover)
        } else {
            content
        }
    }
}

private struct QuickQualityPopoverContent: View {
    let track: Track
    let onSwitchSource: () -> Void
    let onClose: () -> Void

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var settings = SettingsManager.shared
    @StateObject private var search: DownloadSourceSearch
    @State private var options: [AudioQualityOption] = []
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var currentByteCount: Int64?

    init(track: Track, onSwitchSource: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.track = track
        self.onSwitchSource = onSwitchSource
        self.onClose = onClose
        _search = StateObject(wrappedValue: DownloadSourceSearch(track: track))
    }

    private var duration: TimeInterval {
        player.duration > 0 ? player.duration : track.duration
    }

    private var currentPin: CustomSourcePin? {
        guard player.currentTrack?.id == track.id,
              player.currentExternalSourceID == .custom,
              let pinned = player.pinnedSource,
              pinned.trackID == track.id else { return nil }
        return pinned.pin
    }

    private var servedQuality: AudioQuality? {
        if let served = player.servedQuality.flatMap(AudioQuality.init(rawValue:)) { return served }
        if case .quality(let level)? = player.audioQualityBadgeState { return AudioQuality(rawValue: level) }
        return nil
    }

    private var headerSourceName: String {
        if player.playsDownloadedCopy { return String(localized: "已下载文件") }
        if player.playsCachedCopy { return String(localized: "已缓存文件") }
        if let pin = currentPin {
            return "\(pin.sourceName) · \(CustomSourcePin.platformName(pin.platform))"
        }
        if let source = player.currentExternalSourceID {
            return source.displayName
        }
        return track.provider.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text(headerSourceName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if player.isSwitchingAudioQuality {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.45)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if let pin = currentPin {
                        customRows(for: pin)
                    } else if player.playsDownloadedCopy || player.playsCachedCopy {
                        localRow
                    } else {
                        standardRows
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 280)

            Divider().opacity(0.45)

            Button(action: onSwitchSource) {
                HStack {
                    Text("切换音源")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 264)
        .background(.ultraThinMaterial)
        .task {
            await loadActiveSourceAndSize()
        }
        .onDisappear {
            search.cancel()
        }
    }

    @ViewBuilder
    private var localRow: some View {
        let q = servedQuality ?? .standard
        let option = AudioQualityOption(quality: q, title: AudioQualityOption.unifiedTitle(quality: q), byteCount: currentByteCount)
        qualityRowButton(
            title: option.title,
            sizeText: option.fileSizeText(duration: duration),
            subtitle: player.playsDownloadedCopy ? String(localized: "离线文件") : String(localized: "缓存文件"),
            isCurrent: true,
            isLoading: false,
            disabled: true,
            action: {}
        )
    }

    @ViewBuilder
    private func customRows(for pin: CustomSourcePin) -> some View {
        let rows = search.sources.filter { $0.id == pin.sourceID }
            .flatMap(\.platforms).filter { $0.code == pin.platform }
            .flatMap(\.rows)
        if rows.isEmpty {
            Text("当前音源暂无其他档位")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        } else {
            ForEach(rows) { row in
                let requested = CustomSourcePin.quality(token: row.pin.token)
                let isCurrent = row.pin == pin
                let found: DownloadCandidateResult.Found? = if case .found(let value)? = row.result { value } else { nil }
                let bytes = found?.byteCount ?? (isCurrent ? currentByteCount : nil)
                let option = AudioQualityOption(
                    quality: found?.quality ?? requested,
                    title: CustomSourcePin.tokenTitle(row.pin.token),
                    byteCount: bytes,
                    bitrate: found?.bitrate
                )
                qualityRowButton(
                    title: option.title,
                    sizeText: option.fileSizeText(duration: duration),
                    subtitle: found == nil && !isCurrent && !row.isQuerying ? String(localized: "点按查询") : nil,
                    isCurrent: isCurrent,
                    isLoading: row.isQuerying,
                    disabled: isCurrent || row.isQuerying || player.isSwitchingAudioQuality
                ) {
                    if found != nil {
                        onClose()
                        Task { await player.switchSource(to: .custom(row.pin)) }
                    } else {
                        search.query(row.pin)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var standardRows: some View {
        if isLoading && options.isEmpty {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在获取档位…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        } else if let loadError, options.isEmpty {
            Text(loadError)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        } else {
            ForEach(options) { option in
                let isCurrent = servedQuality == option.quality && !player.playsDownloadedCopy && !player.playsCachedCopy
                let merged = AudioQualityOption(
                    quality: option.quality,
                    title: option.title,
                    byteCount: option.byteCount ?? (isCurrent ? currentByteCount : nil),
                    bitrate: option.bitrate,
                    restriction: option.restriction
                )
                qualityRowButton(
                    title: merged.title,
                    sizeText: merged.fileSizeText(duration: duration),
                    subtitle: merged.isPlayable || isCurrent ? nil : String(localized: "无权限"),
                    isCurrent: isCurrent,
                    isLoading: false,
                    disabled: isCurrent || !merged.isPlayable || player.isSwitchingAudioQuality
                ) {
                    onClose()
                    Task {
                        if let external = player.currentExternalSourceID {
                            await player.switchSource(to: .platform(external, option.quality))
                        } else {
                            await player.switchAudioQuality(to: option.quality, alwaysHighest: false)
                        }
                    }
                }
            }
        }
    }

    private func qualityRowButton(
        title: String,
        sizeText: String?,
        subtitle: String?,
        isCurrent: Bool,
        isLoading: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isCurrent ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isCurrent ? Theme.accent : .secondary.opacity(0.45))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                        .foregroundStyle(disabled && !isCurrent ? .secondary : .primary)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if isLoading {
                    ProgressView().controlSize(.mini)
                } else if let sizeText {
                    Text(sizeText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(isCurrent ? Theme.accent : .secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func loadActiveSourceAndSize() async {
        // Measure active stream byte size first when available.
        if let pin = currentPin,
           let known = CustomSourceResults.shared.found(AudioSourceQuery(track: track), pin)?.byteCount,
           known > 0 {
            currentByteCount = known
        } else if let url = player.currentAudioURL {
            currentByteCount = await PlaybackBitrate.byteCount(of: url)
        }
        guard !Task.isCancelled else { return }
        if player.playsDownloadedCopy || player.playsCachedCopy || currentPin != nil {
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded: [AudioQualityOption]
            if let source = player.currentExternalSourceID {
                loaded = try await AudioSourceResolver.qualityOptions(for: track, source: source)
            } else {
                loaded = try await MusicLibrary.songAudioQualityOptions(id: track.id)
            }
            guard !Task.isCancelled else { return }
            options = AudioQualityOption.unified(loaded)
        } catch {
            guard !Task.isCancelled else { return }
            loadError = PlaybackFailure.describe(error)
        }
    }
}

/// Three flowing strokes identify lossless/high-resolution audio without a
/// disclosure arrow. The mark remains crisp at the compact badge size.
private struct QualityWaveMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width * 0.72
        for wave in 0..<3 {
            let offset = CGFloat(wave) * rect.width * 0.14
            for step in 0...32 {
                let t = CGFloat(step) / 32
                let point = CGPoint(
                    x: rect.minX + offset + width * t,
                    y: rect.midY - sin(t * .pi * 2) * rect.height * 0.38
                )
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }
}

/// MeloX's AutoMix status: a waveform that keeps pulsing, 混音中, a short
/// progress bar and the percentage, in the quality badge's place.
private struct AutoMixStatusPill: View {
    @ObservedObject var status: AutoMixTransitionStatus

    private var percent: Int { status.percent ?? 0 }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "waveform")
                .font(.system(size: 9, weight: .semibold))
                .modifier(AutoMixWaveformPulse())
            Text("混音中")
                .lineLimit(1)
            AutoMixProgressBar(fraction: Double(percent) / 100)
                .frame(width: 30, height: 3)
            Text(verbatim: "\(percent)%")
                .monospacedDigit()
                .lineLimit(1)
                .frame(minWidth: 24, alignment: .trailing)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(.white.opacity(0.86))
        .padding(.horizontal, 8)
        .frame(height: 21)
        .background(Capsule().fill(.white.opacity(0.16)))
        .overlay { Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.75) }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, minHeight: 24)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("自动混音中")
        .accessibilityValue(accessibilityValue)
        .accessibilityIdentifier("nowPlayingAutoMixStatus")
    }

    private var accessibilityValue: String {
        if let title = status.incomingTitle, !title.isEmpty {
            return String(localized: "正在过渡到\(title)，\(percent)%")
        }
        return "\(percent)%"
    }
}

/// A thin track the same on every OS; the system linear `ProgressView`
/// draws differently on macOS and iPadOS 16.
private struct AutoMixProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white.opacity(0.9))
                    .frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
        .animation(.linear(duration: 0.12), value: fraction)
    }
}

/// The waveform's iterative variable-colour pulse (MeloX); on iPadOS 16,
/// which has no symbol effects, a gentle opacity breath stands in.
private struct AutoMixWaveformPulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            content
                .symbolEffect(.variableColor.iterative, options: .repeating.speed(1.2), isActive: !reduceMotion)
        } else {
            content
                .opacity(reduceMotion ? 1 : (dimmed ? 0.35 : 1))
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { dimmed = true }
                }
        }
    }
}
