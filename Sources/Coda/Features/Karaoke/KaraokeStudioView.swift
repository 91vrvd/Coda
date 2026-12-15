import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Rebuilt Changba / WeSing-inspired Karaoke & Multitrack Recording Studio.
/// - Immersive full-height synced lyrics stage (tap any line to cue start position).
/// - Clean 3-row bottom console (scrubbable timeline, 原唱/纯伴奏/跟唱 3-way switch + Mixer drawer,
///   and hero Start / Pause / Resume / Restart / Finish controls with 3-2-1 countdown).
/// - Dedicated post-recording Review & Remix console with scrubbable audition, vocal FX chips,
///   Bluetooth latency calibration slider, and M4A/WAV export.
struct KaraokeStudioView: View {
    let track: Track?
    let reviewRecording: KaraokeRecording?

    init(track: Track) {
        self.track = track
        self.reviewRecording = nil
    }

    init(reviewRecording: KaraokeRecording) {
        self.track = nil
        self.reviewRecording = reviewRecording
    }

    private var activeReviewRecording: KaraokeRecording? {
        if case .review(let rec) = karaoke.phase { return rec }
        return nil
    }

    private var displayTitle: String { activeReviewRecording?.title ?? track?.name ?? reviewRecording?.title ?? "K 歌房" }
    private var displayArtist: String { activeReviewRecording?.artist ?? track?.artistNames ?? reviewRecording?.artist ?? "" }
    private var displayCoverURL: String? { activeReviewRecording?.coverURL ?? track?.album.picUrl ?? reviewRecording?.coverURL }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var karaoke = KaraokeAudioEngine.shared
    @ObservedObject private var accompaniment = AccompanimentCoordinator.shared
    @ObservedObject private var recordings = KaraokeRecordingStore.shared

    // Prepared canonical PCM dual-track sources
    @State private var preparedSources: KaraokePreparedSources?
    @State private var originalPCMBackup: KaraokeAudioPreparer.PreparedTrackInfo?
    @State private var vocalReducedPCMBackup: KaraokeAudioPreparer.PreparedTrackInfo?
    @State private var isPreparingAudio = false
    @State private var prepareStatusText = "正在解码准备 K 歌音轨…"

    // Online pure accompaniment candidates discovered in background
    @State private var matchedCandidates: [AccompanimentCandidate] = []
    @State private var isSearchingOnline = false
    @State private var activeOnlineCandidateID: String?

    // Lyrics override (ensures lyrics ALWAYS work even when singing an online accompaniment track)
    @State private var resolvedLyrics: ParsedLyrics?
    @State private var reviewLyrics: ParsedLyrics?
    @State private var reviewLyricsOwnerID: String?
    @State private var isLoadingReviewLyrics = false
    @State private var lyricTimingOffset: TimeInterval = 0

    // Scrubbing & modals
    @State private var isScrubbingTimeline = false
    @State private var scrubTime: TimeInterval = 0
    @State private var showMixerDrawer = false
    @State private var showAccompanimentPicker = false
    @State private var showRecordingsList = false
    @State private var showRestartConfirm = false

    // Export state
    @State private var exportFormat: KaraokeMixdownExporter.ExportFormat = .m4a
    @State private var isExporting = false
    @State private var exportMessage: String?
    #if os(iOS)
    @State private var shareExportURL: URL?
    #endif

    private var activeSingingParsedLyrics: ParsedLyrics? {
        if let resolvedLyrics, !resolvedLyrics.lines.isEmpty {
            return resolvedLyrics
        }
        if let track, player.currentTrack?.id == track.id,
           let playerLyrics = player.lyrics, !playerLyrics.lines.isEmpty {
            return playerLyrics
        }
        return nil
    }

    private var effectiveLyricLines: [LyricLine] {
        // In review mode, NEVER fall back to `player.lyrics` (which belongs to whichever
        // other song the main music player is currently playing!).
        if case .review(let rec) = karaoke.phase {
            guard reviewLyricsOwnerID == rec.id else { return [] }
            return reviewLyrics?.lines ?? []
        }
        return activeSingingParsedLyrics?.lines ?? []
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.09, blue: 0.14),
                    Color(red: 0.05, green: 0.05, blue: 0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topBar
                switch karaoke.phase {
                case .idle, .countdown, .recording:
                    compactMonitorStrip
                    lyricsStage
                    singingBottomConsole
                case .review(let recording):
                    reviewAndRemixConsole(recording: recording)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, topInsetPadding)
            .padding(.bottom, 14)

            // 3-2-1 Countdown Overlay
            if case .countdown(let count) = karaoke.phase {
                countdownOverlay(count: count)
            }
        }
        .preferredColorScheme(.dark)
        #if os(macOS)
        .frame(minWidth: 620, idealWidth: 700, minHeight: 660, idealHeight: 760)
        #endif
        .task {
            karaoke.refreshAudioRoute()
            if let reviewRecording {
                karaoke.enterReview(recording: reviewRecording)
            } else {
                await prepareKaraokeSession()
            }
        }
        .task(id: activeReviewRecording?.id) {
            guard let rec = activeReviewRecording else {
                reviewLyrics = nil
                reviewLyricsOwnerID = nil
                isLoadingReviewLyrics = false
                return
            }
            await loadLyricsForReviewRecording(rec)
        }
        .onDisappear {
            karaoke.stopAll()
        }
        .sheet(isPresented: $showMixerDrawer) {
            mixerDrawerSheet
                .preferredColorScheme(.dark)
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #endif
        }
        .sheet(isPresented: $showAccompanimentPicker) {
            accompanimentPickerSheet
                .preferredColorScheme(.dark)
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #endif
        }
        .sheet(isPresented: $showRecordingsList) {
            recordingsLibrarySheet
                .preferredColorScheme(.dark)
        }
        #if os(iOS)
        .sheet(isPresented: Binding(
            get: { shareExportURL != nil },
            set: { if !$0 { shareExportURL = nil } }
        )) {
            if let url = shareExportURL {
                KaraokeActivityShareSheet(items: [url])
            }
        }
        #endif
        .alert("重新演唱？", isPresented: $showRestartConfirm) {
            Button("从头重唱", role: .destructive) {
                Task { await karaoke.restartRecording(fromStart: true) }
            }
            Button("从当前片段重唱") {
                Task { await karaoke.restartRecording(fromStart: false) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前未完成的录音片段将被放弃。")
        }
    }

    private var topInsetPadding: CGFloat {
        #if os(iOS)
        return 12
        #else
        return 16
        #endif
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                karaoke.stopAll()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("退出 K 歌房")

            CachedAsyncImage(url: displayCoverURL?.resizedImageURL(120))
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if !displayArtist.isEmpty {
                        Text(displayArtist)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    if !karaoke.phase.isRecordingOrPaused, activeReviewRecording == nil, reviewRecording == nil {
                        sourceBadgeButton
                    }
                }
            }

            Spacer(minLength: 4)

            if karaoke.phase.isRecordingOrPaused {
                HStack(spacing: 5) {
                    Circle()
                        .fill(karaoke.phase.isActivelyRecording ? Theme.accent : .orange)
                        .frame(width: 7, height: 7)
                    Text(karaoke.phase.isActivelyRecording ? "录制中 \(formatTime(karaoke.recordedDuration))" : "已暂停")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background((karaoke.phase.isActivelyRecording ? Theme.accent : Color.orange).opacity(0.26), in: Capsule())
            } else {
                Button {
                    showRecordingsList = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "music.note.list")
                            .font(.caption.weight(.semibold))
                        Text("作品 \(recordings.recordings.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var sourceBadgeButton: some View {
        Button {
            showAccompanimentPicker = true
        } label: {
            HStack(spacing: 4) {
                if isPreparingAudio {
                    ProgressView().controlSize(.mini)
                    Text(prepareStatusText)
                } else if let sources = preparedSources {
                    let badge: String = {
                        if sources.kind == .vocalReducedDualTrack, !matchedCandidates.isEmpty {
                            return "发现 \(matchedCandidates.count) 版纯伴奏 · 切换"
                        }
                        return sources.kind.rawValue
                    }()
                    Image(systemName: sources.kind == .onlineDualTrack || sources.kind == .aiStems ? "checkmark.seal.fill" : "waveform")
                        .font(.system(size: 9))
                        .foregroundStyle(sources.kind == .onlineDualTrack || sources.kind == .aiStems ? .green : Theme.accent)
                    Text(badge)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                } else {
                    Text("选择伴奏")
                }
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                (preparedSources?.kind == .vocalReducedDualTrack && !matchedCandidates.isEmpty)
                    ? Theme.accent.opacity(0.35)
                    : Color.white.opacity(0.12),
                in: Capsule()
            )
            .lineLimit(1)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Ultra-Slim Monitor Strip

    private var compactMonitorStrip: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: karaoke.routeKind == .wiredHeadphones ? "headphones" :
                        (karaoke.routeKind == .bluetooth ? "airpodspro" : "speaker.wave.2"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(karaoke.routeKind == .wiredHeadphones ? .green : .orange)
                Text(karaoke.routeKind.shortBadge)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            }

            if karaoke.phase.isRecordingOrPaused {
                Divider().frame(height: 12).overlay(.white.opacity(0.2))
                if karaoke.isMicMutedForOriginalGuide {
                    HStack(spacing: 4) {
                        Image(systemName: "mic.slash.fill")
                            .font(.system(size: 10))
                        Text("原唱导唱 · 防录原声")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(.orange)
                } else {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(karaoke.micSignalDetected ? .green : .orange)
                            .frame(width: 6, height: 6)
                        Text(karaoke.micSignalDetected ? "人声拾音中" : "等待唱歌")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(karaoke.micSignalDetected ? .green : .white.opacity(0.7))
                    }
                }
            }

            Spacer(minLength: 4)

            // Compact live pitch + level bar
            HStack(spacing: 6) {
                Text(karaoke.pitchReading.isPitched ? karaoke.pitchReading.noteName : "—")
                    .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(karaoke.pitchReading.isPitched ? Theme.accent : .white.opacity(0.4))
                    .frame(minWidth: 26, alignment: .trailing)

                ProgressView(value: karaoke.isMicMutedForOriginalGuide ? 0 : Double(karaoke.pitchReading.level))
                    .tint(karaoke.isMicMutedForOriginalGuide ? .orange : (karaoke.pitchReading.level > 0.1 ? .green : .white.opacity(0.45)))
                    .frame(width: 48)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.white.opacity(0.06), in: Capsule())
    }

    // MARK: - Full-Height Immersive Lyrics Stage

    private var lyricsStage: some View {
        let lines = effectiveLyricLines
        let displayTime = isScrubbingTimeline ? scrubTime : karaoke.currentTime
        let syncedTime = max(0, displayTime + lyricTimingOffset)
        let activeIdx = activeLyricIndex(in: lines, at: syncedTime)

        return ZStack(alignment: .bottomTrailing) {
            if isPreparingAudio && preparedSources == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(Theme.accent)
                        .scaleEffect(1.15)
                    Text(prepareStatusText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.82))
                    Text("正在转码为 48 kHz 高保真 PCM 音轨，确保伴奏与录音精准同步")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else if lines.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "music.mic")
                        .font(.system(size: 36))
                        .foregroundStyle(.white.opacity(0.35))
                    Text("暂无滚动歌词")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                    Text("可直接伴奏演唱或点右上切换伴奏版本")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 18) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                                let isActive = (idx == activeIdx)
                                VStack(spacing: 4) {
                                    karaokeLyricLineText(line: line, isActive: isActive, at: syncedTime)
                                    if let trans = line.translation, !trans.isEmpty {
                                        Text(trans)
                                            .font(.system(size: isActive ? 13 : 11.5))
                                            .foregroundStyle(.white.opacity(isActive ? 0.80 : 0.34))
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    // Tap any lyric line while idle to cue start position (e.g. jump straight to chorus!)
                                    if case .idle = karaoke.phase {
                                        let target = max(0, line.time - lyricTimingOffset)
                                        karaoke.cueTo(time: target, sources: preparedSources)
                                        ToastCenter.shared.show("已定位至 \(formatTime(target)) 起唱")
                                    }
                                }
                                .id(idx)
                            }
                        }
                        .padding(.vertical, 56)
                        .onChange(of: activeIdx) { newIdx in
                            guard let newIdx else { return }
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(newIdx, anchor: .center)
                            }
                        }
                    }
                }
            }

            // Subtle corner lyric timing nudge pill
            if !lines.isEmpty {
                HStack(spacing: 5) {
                    Button {
                        lyricTimingOffset -= 0.2
                    } label: {
                        Text("-0.2s")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        lyricTimingOffset = 0
                    } label: {
                        Text(abs(lyricTimingOffset) < 0.05 ? "歌词同步" : String(format: "%+.1fs", lyricTimingOffset))
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(abs(lyricTimingOffset) < 0.05 ? .white.opacity(0.55) : Theme.accent)
                    }
                    .buttonStyle(.plain)

                    Button {
                        lyricTimingOffset += 0.2
                    } label: {
                        Text("+0.2s")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.45), in: Capsule())
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 0.75))
    }

    // MARK: - Clean 3-Row Singing Bottom Console

    private var singingBottomConsole: some View {
        let totalDur = max(karaoke.duration, preparedSources?.duration ?? track?.duration ?? 1, 1)
        let displayedTime = min(max(0, isScrubbingTimeline ? scrubTime : karaoke.currentTime), totalDur)

        return VStack(spacing: 12) {
            // Row 1: Timeline Scrubber (interactive in idle to cue from any point / chorus)
            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { displayedTime },
                        set: { newVal in
                            guard case .idle = karaoke.phase else { return }
                            scrubTime = newVal
                            if !isScrubbingTimeline {
                                karaoke.cueTo(time: newVal, sources: preparedSources)
                            }
                        }
                    ),
                    in: 0...totalDur,
                    onEditingChanged: { editing in
                        guard case .idle = karaoke.phase else { return }
                        isScrubbingTimeline = editing
                        if editing {
                            scrubTime = karaoke.currentTime
                        } else {
                            karaoke.cueTo(time: scrubTime, sources: preparedSources)
                        }
                    }
                )
                .tint(Theme.accent)
                .disabled(karaoke.phase != .idle)

                HStack {
                    Text(formatTime(displayedTime))
                    Spacer()
                    if case .idle = karaoke.phase {
                        Text("可拖动进度或点歌词选起唱点")
                            .foregroundStyle(.white.opacity(0.45))
                    } else if let msg = karaoke.statusMessage {
                        Text(msg)
                            .foregroundStyle(.white.opacity(0.62))
                    }
                    Spacer()
                    Text(formatTime(totalDur))
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.white.opacity(0.65))
            }

            // Row 2: 原唱 / 纯伴奏 / 跟唱 3-Way Switch + Quick Key + Mixer Button
            HStack(spacing: 8) {
                guideModeSegment

                HStack(spacing: 4) {
                    Button {
                        karaoke.pitchShiftSemitones = max(-6, karaoke.pitchShiftSemitones - 1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 32)
                    }
                    .buttonStyle(.plain)
                    .disabled(karaoke.pitchShiftSemitones <= -6)
                    .accessibilityLabel("降一调")

                    Text(karaoke.pitchShiftSemitones == 0 ? "原调" : "\(karaoke.pitchShiftSemitones > 0 ? "+" : "")\(karaoke.pitchShiftSemitones)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .frame(minWidth: 26)

                    Button {
                        karaoke.pitchShiftSemitones = min(6, karaoke.pitchShiftSemitones + 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 32)
                    }
                    .buttonStyle(.plain)
                    .disabled(karaoke.pitchShiftSemitones >= 6)
                    .accessibilityLabel("升一调")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(height: 38)
                .background(.white.opacity(0.11), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 0.75))

                Button {
                    showMixerDrawer = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13, weight: .semibold))
                        Text("调音台")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(.white.opacity(0.13), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }

            if karaoke.phase.isRecordingOrPaused {
                HStack(spacing: 8) {
                    Image(systemName: karaoke.isMicMutedForOriginalGuide ? "mic.slash.fill" : "mic.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(karaoke.isMicMutedForOriginalGuide ? .orange : Theme.accent)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.12))
                            Capsule()
                                .fill(karaoke.inputLevel > 0.85 ? Color.orange : Theme.accent)
                                .frame(width: max(4, geo.size.width * CGFloat(karaoke.isMicMutedForOriginalGuide ? 0 : karaoke.inputLevel)))
                                .animation(.linear(duration: 0.08), value: karaoke.inputLevel)
                        }
                    }
                    .frame(height: 5)
                    Text(karaoke.isMicMutedForOriginalGuide ? "原唱防录保护中" : "实时人声电平")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.58))
                }
                .padding(.horizontal, 4)
            }

            if let error = karaoke.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Row 3: Hero Transport Controls (Changba / WeSing Layout)
            heroTransportRow
        }
        .padding(14)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 0.75))
    }

    private var guideModeSegment: some View {
        let supportsGuide = preparedSources?.supportsOriginalGuide ?? (karaoke.activeGuideTrackKind != .none)
        return HStack(spacing: 4) {
            guideButton(title: "原唱", mode: .original, enabled: supportsGuide)
            guideButton(title: "纯伴奏", mode: .accompaniment, enabled: true)
            guideButton(title: "跟唱", mode: .singAlong, enabled: supportsGuide)
        }
        .padding(3)
        .background(Color.black.opacity(0.32), in: Capsule())
    }

    private func guideButton(title: String, mode: StemListeningMode, enabled: Bool) -> some View {
        let selected = karaoke.guideMode == mode
        return Button {
            if !enabled {
                ToastCenter.shared.show("当前为单轨伴奏，点顶部伴奏标签可搜索关联原唱")
                showAccompanimentPicker = true
                return
            }
            withAnimation(.easeInOut(duration: 0.16)) {
                karaoke.guideMode = mode
            }
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .bold : .medium))
                .foregroundStyle(selected ? .white : (enabled ? .white.opacity(0.72) : .white.opacity(0.35)))
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(selected ? Theme.accent : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var heroTransportRow: some View {
        switch karaoke.phase {
        case .idle:
            HStack(spacing: 14) {
                Button {
                    if let sources = preparedSources {
                        karaoke.togglePreviewPlayback(sources: sources)
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: karaoke.isPreviewingBacking ? "stop.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 17, weight: .semibold))
                        Text(karaoke.isPreviewingBacking ? "停试听" : "试听伴奏")
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 74, height: 54)
                    .background(.white.opacity(karaoke.isPreviewingBacking ? 0.24 : 0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isPreparingAudio || preparedSources?.accompanimentPCMURL == nil)

                Button {
                    guard let track else { return }
                    let sources = preparedSources ?? KaraokePreparedSources(
                        kind: .acapella,
                        accompanimentPCMURL: nil,
                        guideVocalPCMURL: nil,
                        guideTrackKind: .none,
                        duration: track.duration,
                        guideSyncOffsetSeconds: 0,
                        sourceDetail: "清唱模式"
                    )
                    Task {
                        await karaoke.beginSinging(track: track, sources: sources, startAt: karaoke.currentTime)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 19, weight: .bold))
                        Text(karaoke.currentTime > 1 ? "从 \(formatTime(karaoke.currentTime)) 开始唱" : "开始唱")
                            .font(.headline.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Theme.accentGradient, in: Capsule())
                    .shadow(color: Theme.accent.opacity(0.4), radius: 12, y: 4)
                }
                .buttonStyle(.plain)
                .disabled(isPreparingAudio)

                Button {
                    showAccompanimentPicker = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 17, weight: .semibold))
                        Text("换伴奏")
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 74, height: 54)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isPreparingAudio)
            }

        case .countdown:
            Button {
                karaoke.cancelCountdown()
            } label: {
                Text("取消倒计时")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(.white.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)

        case .recording(let isPaused):
            HStack(spacing: 14) {
                Button {
                    showRestartConfirm = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 17, weight: .semibold))
                        Text("重唱")
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 74, height: 54)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    karaoke.togglePauseRecording()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 19, weight: .bold))
                        Text(isPaused ? "继续唱" : "暂停")
                            .font(.headline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(isPaused ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.18)), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    karaoke.finishRecording(lyrics: activeSingingParsedLyrics)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18, weight: .bold))
                        Text("完成")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 78, height: 54)
                    .background(Color.green.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }

        case .review:
            EmptyView()
        }
    }

    private func countdownOverlay(count: Int) -> some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                Text("\(count)")
                    .font(.system(size: 84, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: Theme.accent.opacity(0.7), radius: 18)
                Text("准备开唱…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(36)
            .background(.ultraThinMaterial, in: Circle())
        }
        .onTapGesture {
            karaoke.cancelCountdown()
        }
    }

    // MARK: - Studio Mixer Drawer (Keeps Singing Stage Clean!)

    private var mixerDrawerSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Label("K 歌调音台", systemImage: "slider.horizontal.3")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button("完成") { showMixerDrawer = false }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider().overlay(.white.opacity(0.12))

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Route & Latency advice
                    HStack(spacing: 10) {
                        Image(systemName: karaoke.routeKind == .wiredHeadphones ? "headphones" :
                                (karaoke.routeKind == .bluetooth ? "airpodspro" : "speaker.wave.2"))
                            .font(.title3)
                            .foregroundStyle(karaoke.routeKind == .wiredHeadphones ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(karaoke.routeKind.rawValue)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                            Text(karaoke.routeKind.adviceText)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.72))
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                    // Pitch & Speed
                    VStack(alignment: .leading, spacing: 10) {
                        Text("升降调与速度")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.65))
                        HStack(spacing: 12) {
                            HStack(spacing: 8) {
                                Text("升降调")
                                    .font(.subheadline)
                                Spacer()
                                Button("-") { karaoke.pitchShiftSemitones = max(-6, karaoke.pitchShiftSemitones - 1) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Text(karaoke.pitchShiftSemitones == 0 ? "原调" : "\(karaoke.pitchShiftSemitones > 0 ? "+" : "")\(karaoke.pitchShiftSemitones)")
                                    .font(.subheadline.bold().monospacedDigit())
                                    .frame(minWidth: 38)
                                Button("+") { karaoke.pitchShiftSemitones = min(6, karaoke.pitchShiftSemitones + 1) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                            .padding(10)
                            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                        }

                        HStack {
                            Button("回到原调原速") {
                                karaoke.pitchShiftSemitones = 0
                                karaoke.playbackSpeed = 1
                            }
                            Spacer()
                            Button("慢练 0.85×") { karaoke.playbackSpeed = 0.85 }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        mixSlider(
                            "伴奏速度",
                            abs(karaoke.playbackSpeed - 1.0) < 0.01 ? "原速 1.00x" : String(format: "%.2fx", karaoke.playbackSpeed),
                            $karaoke.playbackSpeed,
                            0.75...1.25
                        )
                    }

                    // Volumes & Reverb
                    VStack(alignment: .leading, spacing: 10) {
                        Text("音量与混响")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.65))

                        mixSlider(
                            "伴奏音量",
                            "\(Int(karaoke.mix.accompanimentVolume * 100))%",
                            Binding(get: { Double(karaoke.mix.accompanimentVolume) }, set: { karaoke.mix.accompanimentVolume = Float($0) }),
                            0...1.2
                        )

                        mixSlider(
                            "跟唱原声比例",
                            "\(Int(karaoke.singAlongGuideLevel * 100))%",
                            Binding(get: { Double(karaoke.singAlongGuideLevel) }, set: { karaoke.singAlongGuideLevel = Float($0) }),
                            0.15...0.70
                        )

                        HStack(spacing: 12) {
                            Button("弱导唱") { karaoke.singAlongGuideLevel = 0.20 }
                            Button("标准") { karaoke.singAlongGuideLevel = 0.36 }
                            Button("强导唱") { karaoke.singAlongGuideLevel = 0.60 }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        mixSlider(
                            "人声混响",
                            "\(Int(karaoke.mix.reverbWetMix))%",
                            Binding(get: { Double(karaoke.mix.reverbWetMix) }, set: { karaoke.mix.reverbWetMix = Float($0) }),
                            0...70
                        )
                    }

                    // Vocal Effects Chips
                    VStack(alignment: .leading, spacing: 8) {
                        Text("人声音效预设")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.65))
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(KaraokeVocalEffect.allCases) { eff in
                                let active = karaoke.mix.vocalEffect == eff
                                Button {
                                    karaoke.mix.vocalEffect = eff
                                    karaoke.mix.reverbWetMix = eff.defaultReverbWet
                                } label: {
                                    Text(eff.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(active ? Theme.accent : .white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Switches
                    VStack(spacing: 10) {
                        Toggle(isOn: $karaoke.muteMicDuringOriginalGuide) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("切「原唱」自动防录原声")
                                    .font(.subheadline)
                                Text("原唱导唱期间人声轨写入静音帧，绝不串录原唱")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .tint(.orange)

                        Toggle(isOn: $karaoke.countdownEnabled) {
                            Text("开唱前 3-2-1 准备倒计时")
                                .font(.subheadline)
                        }
                        .tint(Theme.accent)

                        Toggle(isOn: $karaoke.mix.noiseReductionEnabled) {
                            Text("人声高通降噪（滤除低频喷麦与环境底噪）")
                                .font(.subheadline)
                        }
                        .tint(Theme.accent)

                        Toggle(isOn: $karaoke.earReturnEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("实时耳返（仅推荐有线耳机开启）")
                                    .font(.subheadline)
                                if karaoke.routeKind != .wiredHeadphones {
                                    Text("当前为\(karaoke.routeKind.shortBadge)，为防啸叫与延迟建议保持关闭")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        .tint(.green)
                        .disabled(karaoke.routeKind != .wiredHeadphones)

                        if karaoke.earReturnEnabled && karaoke.routeKind == .wiredHeadphones {
                            mixSlider(
                                "耳返音量",
                                "\(Int(karaoke.monitorVolume * 100))%",
                                Binding(get: { Double(karaoke.monitorVolume) }, set: { karaoke.monitorVolume = Float($0) }),
                                0...1.0
                            )
                        }
                    }

                    // Dual-track sync offset (for online accompaniments with different intro length)
                    if preparedSources?.kind == .onlineDualTrack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("双轨对齐微调（在线伴奏与原唱前奏对齐）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.65))
                            mixSlider(
                                "原唱相对伴奏偏移",
                                String(format: "%+.2f 秒", karaoke.guideSyncOffsetSeconds),
                                $karaoke.guideSyncOffsetSeconds,
                                -6.0...6.0
                            )
                        }
                    }
                }
                .padding(16)
            }
        }
        .background(Color(red: 0.09, green: 0.09, blue: 0.12).ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 520, idealHeight: 600)
        #endif
    }

    // MARK: - Accompaniment Source Picker Sheet

    private var accompanimentPickerSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Label("伴奏与双轨音源", systemImage: "waveform")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                if let track {
                    Button {
                        Task { await searchOnlineAccompaniments(for: track, force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isSearchingOnline)
                }
                Button("完成") { showAccompanimentPicker = false }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider().overlay(.white.opacity(0.12))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let sources = preparedSources {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("当前使用：\(sources.kind.rawValue)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(sources.sourceDetail)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    }

                    // Built-in local fallback: Smart Vocal-Reduced Dual Track (instant, guaranteed beat-matched!)
                    if let orig = originalPCMBackup, let vred = vocalReducedPCMBackup {
                        Button {
                            karaoke.stopPreviewPlayback()
                            activeOnlineCandidateID = nil
                            let built = KaraokePreparedSources(
                                kind: .vocalReducedDualTrack,
                                accompanimentPCMURL: vred.pcmURL,
                                guideVocalPCMURL: orig.pcmURL,
                                guideTrackKind: .fullOriginalMix,
                                duration: max(orig.duration, vred.duration),
                                guideSyncOffsetSeconds: 0,
                                sourceDetail: "本地原曲实时生成智能消音伴奏，与原唱 100% 同拍无缝切换"
                            )
                            preparedSources = built
                            karaoke.configurePreparedDuration(built.duration, guideKind: built.guideTrackKind, guideOffset: 0)
                            showAccompanimentPicker = false
                            ToastCenter.shared.show("已切回本地同拍智能消音双轨")
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "waveform.path.ecg")
                                    .foregroundStyle(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("本地原曲 · 智能消音双轨（100% 节拍对齐）")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                    Text("保留低音鼓点并消除中置人声，随时秒切原唱/伴奏/跟唱")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                Spacer()
                                if activeOnlineCandidateID == nil && preparedSources?.kind == .vocalReducedDualTrack {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .padding(12)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }

                    // Online pure accompaniments across 4 platforms
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("全网在线纯伴奏（自动对齐原唱）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.7))
                            Spacer()
                            if isSearchingOnline {
                                ProgressView().controlSize(.mini)
                            }
                        }

                        if matchedCandidates.isEmpty && !isSearchingOnline {
                            Text("暂未搜到合适的在线纯伴奏，使用上方的本地智能消音双轨即可直接 K 歌；也可在设置中下载本地 AI 分轨模型。")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.55))
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        } else {
                            ForEach(matchedCandidates) { cand in
                                let isSelected = activeOnlineCandidateID == cand.id
                                Button {
                                    showAccompanimentPicker = false
                                    Task { await switchToOnlineAccompaniment(cand) }
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(cand.track.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            HStack(spacing: 6) {
                                                Text(providerBadgeName(cand.provider))
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1.5)
                                                    .background(Theme.accent.opacity(0.24), in: Capsule())
                                                    .foregroundStyle(Theme.accent)
                                                Text(cand.confidenceBadge)
                                                    .font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(cand.matchScore >= 80 ? .green : .orange)
                                                Text("\(cand.track.artistNames) · \(formatTime(cand.track.duration))")
                                                    .font(.caption2)
                                                    .foregroundStyle(.white.opacity(0.65))
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "arrow.down.circle")
                                            .foregroundStyle(isSelected ? Theme.accent : .white.opacity(0.6))
                                    }
                                    .padding(11)
                                    .background(isSelected ? Theme.accent.opacity(0.16) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .background(Color(red: 0.09, green: 0.09, blue: 0.12).ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 440, idealHeight: 540)
        #endif
    }

    // MARK: - Post-Recording Review & Studio Remix Console

    private func reviewAndRemixConsole(recording: KaraokeRecording) -> some View {
        let totalDur = max(karaoke.duration, 0.1)
        let displayedTime = min(max(0, isScrubbingTimeline ? scrubTime : karaoke.currentTime), totalDur)
        let lyricLines = effectiveLyricLines
        let lyricTime = max(0, recording.accompanimentStartOffset + displayedTime + lyricTimingOffset)

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Playback Card + Scrubbable Bar + Current Lyric
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Button {
                            karaoke.toggleReviewPlayback()
                        } label: {
                            Image(systemName: karaoke.isPlayingReview ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 46))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("试听与后期混音")
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(
                                karaoke.appliedAutoGainDB > 0
                                    ? "分轨干声已保存 · 自动人声增益 +\(Int(karaoke.appliedAutoGainDB.rounded())) dB"
                                    : "干声与伴奏已分别保存，参数可随时调整"
                            )
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                        }
                        Spacer()
                        if track != nil {
                            Button("再唱一版") {
                                isScrubbingTimeline = false
                                karaoke.stopAll()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    if !lyricLines.isEmpty, let idx = activeLyricIndex(in: lyricLines, at: lyricTime) {
                        VStack(spacing: 4) {
                            Text(lyricLines[idx].text)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.95))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            if idx + 1 < lyricLines.count {
                                Text(lyricLines[idx + 1].text)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.5))
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else if isLoadingReviewLyrics {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini).tint(.white.opacity(0.75))
                            Text("正在匹配本作品歌词…")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.05), in: Capsule())
                    }

                    VStack(spacing: 4) {
                        Slider(
                            value: Binding(
                                get: { displayedTime },
                                set: { val in
                                    scrubTime = val
                                    if !isScrubbingTimeline {
                                        karaoke.seekReview(to: val)
                                    }
                                }
                            ),
                            in: 0...totalDur,
                            onEditingChanged: { editing in
                                isScrubbingTimeline = editing
                                if editing {
                                    scrubTime = karaoke.currentTime
                                } else {
                                    karaoke.seekReview(to: scrubTime)
                                }
                            }
                        )
                        .tint(Theme.accent)

                        HStack {
                            Text(formatTime(displayedTime))
                            Spacer()
                            HStack(spacing: 12) {
                                Button {
                                    karaoke.seekReview(to: karaoke.currentTime - 5)
                                } label: {
                                    Label("-5秒", systemImage: "gobackward.5").font(.caption2.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Button {
                                    karaoke.seekReview(to: karaoke.currentTime + 5)
                                } label: {
                                    Label("+5秒", systemImage: "goforward.5").font(.caption2.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                            Spacer()
                            Text(formatTime(totalDur))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.68))
                    }
                }
                .padding(14)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Vocal FX Preset Chips
                VStack(alignment: .leading, spacing: 8) {
                    Text("人声音效")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(KaraokeVocalEffect.allCases) { eff in
                            let active = karaoke.mix.vocalEffect == eff
                            Button {
                                karaoke.mix.vocalEffect = eff
                                karaoke.mix.reverbWetMix = eff.defaultReverbWet
                            } label: {
                                Text(eff.rawValue)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(active ? Theme.accent : .white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Mix & Latency Alignment Sliders
                VStack(alignment: .leading, spacing: 12) {
                    mixSlider(
                        "人声音量",
                        "\(Int(karaoke.mix.vocalVolume * 100))%",
                        Binding(get: { Double(karaoke.mix.vocalVolume) }, set: { karaoke.mix.vocalVolume = Float($0) }),
                        0...2.0
                    )
                    mixSlider(
                        "伴奏音量",
                        "\(Int(karaoke.mix.accompanimentVolume * 100))%",
                        Binding(get: { Double(karaoke.mix.accompanimentVolume) }, set: { karaoke.mix.accompanimentVolume = Float($0) }),
                        0...1.2
                    )
                    mixSlider(
                        "人声混响",
                        "\(Int(karaoke.mix.reverbWetMix))%",
                        Binding(get: { Double(karaoke.mix.reverbWetMix) }, set: { karaoke.mix.reverbWetMix = Float($0) }),
                        0...70
                    )
                    mixSlider(
                        "人声时间对齐（修复蓝牙/耳机延迟）",
                        String(format: "%+.0f ms", karaoke.mix.vocalLatencyOffsetMS),
                        $karaoke.mix.vocalLatencyOffsetMS,
                        -300...300,
                        onCommit: { karaoke.reapplyReviewLatencyIfPlaying() }
                    )

                    Toggle("人声高通降噪", isOn: $karaoke.mix.noiseReductionEnabled)
                        .font(.subheadline)
                        .tint(Theme.accent)
                }
                .padding(14)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Export Bar
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Picker("格式", selection: $exportFormat) {
                            ForEach(KaraokeMixdownExporter.ExportFormat.allCases) { fmt in
                                Text(fmt.rawValue).tag(fmt)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    Button {
                        exportRecording(recording)
                    } label: {
                        HStack(spacing: 8) {
                            if isExporting {
                                ProgressView().controlSize(.small).tint(.white)
                                Text("正在离线混音导出…")
                            } else {
                                Image(systemName: "square.and.arrow.up")
                                Text("导出混音作品")
                            }
                        }
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Theme.accentGradient, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isExporting)

                    if let exportMessage {
                        Text(exportMessage)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                .padding(14)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var recordingsLibrarySheet: some View {
        VStack(spacing: 0) {
            HStack {
                Label("K 歌作品库（\(recordings.recordings.count)）", systemImage: "music.note.list")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button("完成") { showRecordingsList = false }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            Divider().overlay(.white.opacity(0.12))
            KaraokeRecordingsListView(onOpenInline: { rec in
                showRecordingsList = false
                karaoke.enterReview(recording: rec)
            })
            .environmentObject(player)
        }
        .background(Color(red: 0.09, green: 0.09, blue: 0.12).ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 460)
        #endif
    }

    // MARK: - Preparation Pipeline (Canonical 48 kHz PCM + Background Pure Accompaniment Search)

    private func prepareKaraokeSession() async {
        guard let track else { return }
        isPreparingAudio = true
        prepareStatusText = "正在加载音轨与歌词…"

        // 1. Ensure lyrics are available (inherit bound original lyrics if singing an accompaniment).
        if let binding = accompaniment.lyricsBinding(for: track.id),
           let boundLyrics = binding.parsedLyrics, !boundLyrics.lines.isEmpty {
            resolvedLyrics = boundLyrics
        } else {
            if player.currentTrack?.id == track.id {
                await player.loadCurrentLyricsIfNeeded()
                if let existing = player.lyrics, !existing.lines.isEmpty {
                    resolvedLyrics = existing
                }
            }
            if resolvedLyrics == nil {
                let lookupTrack = OnlineAccompanimentService.vocalLyricsLookupTrack(for: track) ?? track
                if let selection = try? await AlternativeLyricsAPI.resolve(track: lookupTrack, source: .automatic) {
                    let parsed = LyricsParser.parse(selection.response, track: lookupTrack)
                    if !parsed.lines.isEmpty {
                        resolvedLyrics = parsed
                    }
                }
            }
        }

        // 2. Priority 1: Cached AI separated stems (true pure accompaniment + isolated vocal stem).
        if case .ready(let result, let dir) = accompaniment.separationPhase {
            prepareStatusText = "正在准备 AI 分轨音轨…"
            let accompURL = result.url(in: dir, fileName: result.accompanimentFileName)
            let vocalURL = result.url(in: dir, fileName: result.vocalsFileName)
            let key = AccompanimentCoordinator.trackKey(for: track)
            if let accompPCM = try? await KaraokeAudioPreparer.prepareCanonicalPCM(from: accompURL, cacheKey: "\(key)_ai_acc"),
               let vocalPCM = try? await KaraokeAudioPreparer.prepareCanonicalPCM(from: vocalURL, cacheKey: "\(key)_ai_voc") {
                let built = KaraokePreparedSources(
                    kind: .aiStems,
                    accompanimentPCMURL: accompPCM.pcmURL,
                    guideVocalPCMURL: vocalPCM.pcmURL,
                    guideTrackKind: .aiIsolatedVocal,
                    duration: max(accompPCM.duration, vocalPCM.duration),
                    guideSyncOffsetSeconds: 0,
                    sourceDetail: "本地 AI 分轨（纯伴奏 + 独立人声轨，100% 同步）"
                )
                preparedSources = built
                karaoke.guideMode = .accompaniment
                karaoke.configurePreparedDuration(built.duration, guideKind: built.guideTrackKind, guideOffset: 0)
                isPreparingAudio = false
                return
            }
        }

        // 3. Download/locate local audio for the current track and decode to canonical 48 kHz PCM.
        prepareStatusText = "正在解码 48 kHz 伴奏音频…"
        let localCurrent = await accompaniment.ensureLocalAudioURL(for: track, resolveRemotelyIfNeeded: true)
        let isInst = OnlineAccompanimentService.isExplicitInstrumental(track)
        let key = AccompanimentCoordinator.trackKey(for: track)

        guard let localCurrent,
              let currentPCM = try? await KaraokeAudioPreparer.prepareCanonicalPCM(from: localCurrent, cacheKey: key) else {
            preparedSources = KaraokePreparedSources(
                kind: .acapella,
                accompanimentPCMURL: nil,
                guideVocalPCMURL: nil,
                guideTrackKind: .none,
                duration: max(track.duration, 1),
                guideSyncOffsetSeconds: 0,
                sourceDetail: "未获取到音频文件，可直接清唱录制"
            )
            karaoke.configurePreparedDuration(max(track.duration, 1), guideKind: .none, guideOffset: 0)
            isPreparingAudio = false
            return
        }

        // 4. Case A: Entered from a bound online pure accompaniment -> decode paired original vocal & auto-align!
        if let binding = accompaniment.lyricsBinding(for: track.id) {
            prepareStatusText = "正在关联原唱并自动对齐节拍…"
            let origLocal: URL? = await {
                if let cached = binding.originalLocalAudioURL, AccompanimentCoordinator.isReadableAudioFile(cached) {
                    return cached
                }
                return await accompaniment.ensureLocalAudioURL(
                    for: binding.originalTrack,
                    knownRemoteURL: binding.originalRemoteAudioURL,
                    resolveRemotelyIfNeeded: true
                )
            }()
            if let origLocal,
               origLocal.standardizedFileURL != localCurrent.standardizedFileURL,
               let origPCM = try? await KaraokeAudioPreparer.prepareCanonicalPCM(
                   from: origLocal,
                   cacheKey: AccompanimentCoordinator.trackKey(for: binding.originalTrack)
               ) {
                originalPCMBackup = origPCM
                let align = await KaraokeAudioPreparer.estimateAlignment(accompanimentPCM: currentPCM.pcmURL, guidePCM: origPCM.pcmURL)
                let built = KaraokePreparedSources(
                    kind: .onlineDualTrack,
                    accompanimentPCMURL: currentPCM.pcmURL,
                    guideVocalPCMURL: origPCM.pcmURL,
                    guideTrackKind: .fullOriginalMix,
                    duration: currentPCM.duration,
                    guideSyncOffsetSeconds: align.guideOffsetSeconds,
                    sourceDetail: abs(align.guideOffsetSeconds) >= 0.04
                        ? String(format: "在线纯伴奏 + 原唱双轨（已自动对齐 %+.2fs）", align.guideOffsetSeconds)
                        : "在线纯伴奏 + 原唱双轨就绪"
                )
                preparedSources = built
                karaoke.guideMode = .accompaniment
                karaoke.configurePreparedDuration(built.duration, guideKind: built.guideTrackKind, guideOffset: built.guideSyncOffsetSeconds)
                isPreparingAudio = false
                Task { await searchOnlineAccompaniments(for: binding.originalTrack, force: false) }
                return
            }

            let solo = KaraokePreparedSources(
                kind: .accompanimentOnly,
                accompanimentPCMURL: currentPCM.pcmURL,
                guideVocalPCMURL: nil,
                guideTrackKind: .none,
                duration: currentPCM.duration,
                guideSyncOffsetSeconds: 0,
                sourceDetail: "在线纯伴奏就绪"
            )
            preparedSources = solo
            karaoke.guideMode = .accompaniment
            karaoke.configurePreparedDuration(solo.duration, guideKind: .none, guideOffset: 0)
            isPreparingAudio = false
            return
        }

        // 5. Case B: Standalone instrumental track (no binding yet) -> load accompaniment & search original vocal in background.
        if isInst {
            let solo = KaraokePreparedSources(
                kind: .accompanimentOnly,
                accompanimentPCMURL: currentPCM.pcmURL,
                guideVocalPCMURL: nil,
                guideTrackKind: .none,
                duration: currentPCM.duration,
                guideSyncOffsetSeconds: 0,
                sourceDetail: "在线纯伴奏已就绪，正在后台匹配原唱导唱…"
            )
            preparedSources = solo
            karaoke.guideMode = .accompaniment
            karaoke.configurePreparedDuration(solo.duration, guideKind: .none, guideOffset: 0)
            isPreparingAudio = false
            Task { await resolveOriginalForStandaloneInstrumental(track: track, accompPCM: currentPCM) }
            return
        }

        // 6. Case C (Most Common): Entered from an original vocal song!
        // Generate instant band-limited Mid-Side vocal-reduced PCM accompaniment so user can sing IMMEDIATELY
        // with rock-solid 100% beat-locked 原唱/纯伴奏/跟唱, AND search 4 platforms for pure studio accompaniments in background!
        prepareStatusText = "正在生成同拍消音伴奏双轨…"
        originalPCMBackup = currentPCM
        if let vredPCM = try? await KaraokeAudioPreparer.generateVocalReducedAccompaniment(fromOriginalPCM: currentPCM.pcmURL, cacheKey: key) {
            vocalReducedPCMBackup = vredPCM
            let built = KaraokePreparedSources(
                kind: .vocalReducedDualTrack,
                accompanimentPCMURL: vredPCM.pcmURL,
                guideVocalPCMURL: currentPCM.pcmURL,
                guideTrackKind: .fullOriginalMix,
                duration: currentPCM.duration,
                guideSyncOffsetSeconds: 0,
                sourceDetail: "智能消音伴奏 + 原唱双轨就绪（100% 同拍）；点顶部标签可切在线纯伴奏"
            )
            preparedSources = built
            karaoke.guideMode = .accompaniment
            karaoke.configurePreparedDuration(built.duration, guideKind: built.guideTrackKind, guideOffset: 0)
        } else {
            let fallback = KaraokePreparedSources(
                kind: .accompanimentOnly,
                accompanimentPCMURL: currentPCM.pcmURL,
                guideVocalPCMURL: nil,
                guideTrackKind: .none,
                duration: currentPCM.duration,
                guideSyncOffsetSeconds: 0,
                sourceDetail: "原曲已就绪（点顶部可搜索纯伴奏）"
            )
            preparedSources = fallback
            karaoke.guideMode = .accompaniment
            karaoke.configurePreparedDuration(fallback.duration, guideKind: .none, guideOffset: 0)
        }
        isPreparingAudio = false

        // Non-blocking background search across all 4 platforms for genuine studio pure accompaniments.
        Task { await searchOnlineAccompaniments(for: track, force: false) }
    }

    private func searchOnlineAccompaniments(for targetTrack: Track, force: Bool) async {
        guard force || matchedCandidates.isEmpty else { return }
        isSearchingOnline = true
        defer { isSearchingOnline = false }
        let searchSeed = accompaniment.lyricsBinding(for: targetTrack.id)?.originalTrack ?? targetTrack
        let results = await OnlineAccompanimentService.searchAccompanimentsAllPlatforms(for: searchSeed)
        matchedCandidates = results
    }

    private func switchToOnlineAccompaniment(_ cand: AccompanimentCandidate) async {
        karaoke.stopPreviewPlayback()
        isPreparingAudio = true
        prepareStatusText = "正在下载并转码「\(cand.track.name)」…"
        defer { isPreparingAudio = false }

        guard let localFile = await accompaniment.ensureLocalAudioURL(for: cand.track, resolveRemotelyIfNeeded: true),
              let accompPCM = try? await KaraokeAudioPreparer.prepareCanonicalPCM(
                  from: localFile,
                  cacheKey: AccompanimentCoordinator.trackKey(for: cand.track)
              ) else {
            ToastCenter.shared.show("该在线伴奏暂不可用，请换另一版")
            return
        }

        if let origPCM = originalPCMBackup {
            prepareStatusText = "正在自动对齐纯伴奏与原唱节拍…"
            let align = await KaraokeAudioPreparer.estimateAlignment(accompanimentPCM: accompPCM.pcmURL, guidePCM: origPCM.pcmURL)
            let built = KaraokePreparedSources(
                kind: .onlineDualTrack,
                accompanimentPCMURL: accompPCM.pcmURL,
                guideVocalPCMURL: origPCM.pcmURL,
                guideTrackKind: .fullOriginalMix,
                duration: accompPCM.duration,
                guideSyncOffsetSeconds: align.guideOffsetSeconds,
                sourceDetail: abs(align.guideOffsetSeconds) >= 0.04
                    ? String(format: "%@纯伴奏 + 原唱双轨（已自动对齐 %+.2fs）", providerBadgeName(cand.provider), align.guideOffsetSeconds)
                    : "\(providerBadgeName(cand.provider))纯伴奏 + 原唱双轨就绪"
            )
            preparedSources = built
            activeOnlineCandidateID = cand.id
            karaoke.guideMode = .accompaniment
            karaoke.configurePreparedDuration(built.duration, guideKind: built.guideTrackKind, guideOffset: built.guideSyncOffsetSeconds)
            ToastCenter.shared.show("已切换至\(providerBadgeName(cand.provider))纯伴奏（双轨已对齐）")
        } else {
            let built = KaraokePreparedSources(
                kind: .accompanimentOnly,
                accompanimentPCMURL: accompPCM.pcmURL,
                guideVocalPCMURL: nil,
                guideTrackKind: .none,
                duration: accompPCM.duration,
                guideSyncOffsetSeconds: 0,
                sourceDetail: "\(providerBadgeName(cand.provider))纯伴奏就绪"
            )
            preparedSources = built
            activeOnlineCandidateID = cand.id
            karaoke.guideMode = .accompaniment
            karaoke.configurePreparedDuration(built.duration, guideKind: .none, guideOffset: 0)
            ToastCenter.shared.show("已切换至\(providerBadgeName(cand.provider))纯伴奏")
        }
    }

    private func resolveOriginalForStandaloneInstrumental(track: Track, accompPCM: KaraokeAudioPreparer.PreparedTrackInfo) async {
        let baseTitle = OnlineAccompanimentService.cleanTitle(track.name)
        let artist = track.artists.first?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = artist.isEmpty ? baseTitle : "\(baseTitle) \(artist)"
        let hits = await SongRecognitionService.searchAllFourPlatforms(query: query, fallbackTitle: baseTitle, limitPerProvider: 3)
        let vocalHits = hits.filter { !OnlineAccompanimentService.isExplicitInstrumental($0.track) }
        for hit in vocalHits.prefix(3) {
            if let local = await accompaniment.ensureLocalAudioURL(for: hit.track, resolveRemotelyIfNeeded: true),
               let origPCM = try? await KaraokeAudioPreparer.prepareCanonicalPCM(
                   from: local,
                   cacheKey: AccompanimentCoordinator.trackKey(for: hit.track)
               ) {
                originalPCMBackup = origPCM
                let align = await KaraokeAudioPreparer.estimateAlignment(accompanimentPCM: accompPCM.pcmURL, guidePCM: origPCM.pcmURL)
                if case .idle = karaoke.phase {
                    let built = KaraokePreparedSources(
                        kind: .onlineDualTrack,
                        accompanimentPCMURL: accompPCM.pcmURL,
                        guideVocalPCMURL: origPCM.pcmURL,
                        guideTrackKind: .fullOriginalMix,
                        duration: accompPCM.duration,
                        guideSyncOffsetSeconds: align.guideOffsetSeconds,
                        sourceDetail: "在线纯伴奏 + \(providerBadgeName(hit.provider))原唱双轨就绪"
                    )
                    preparedSources = built
                    karaoke.configurePreparedDuration(built.duration, guideKind: built.guideTrackKind, guideOffset: built.guideSyncOffsetSeconds)
                }
                return
            }
        }
    }

    /// Resolves lyrics strictly belonging to the reviewed recording:
    /// 1) Local `lyrics.json` saved alongside the recording (instant, 100% offline).
    /// 2) Current singing session's `resolvedLyrics` ONLY if title matches this recording.
    /// 3) Online search across all 4 platforms by recording's own title + artist, then caches to `lyrics.json`.
    /// Never falls back to `player.lyrics` of another song!
    private func loadLyricsForReviewRecording(_ recording: KaraokeRecording) async {
        reviewLyrics = nil
        reviewLyricsOwnerID = recording.id
        isLoadingReviewLyrics = false

        // 1. Offline local lyrics stored with this recording
        if let local = recordings.loadLyrics(for: recording.id), !local.lines.isEmpty {
            reviewLyrics = local
            return
        }

        // 2. Same-song singing session lyrics (e.g., just finished or re-opened same song)
        let recCleanTitle = OnlineAccompanimentService.cleanTitle(recording.title).lowercased()
        if let track,
           OnlineAccompanimentService.cleanTitle(track.name).lowercased() == recCleanTitle,
           let sessionLyrics = activeSingingParsedLyrics, !sessionLyrics.lines.isEmpty {
            reviewLyrics = sessionLyrics
            recordings.saveLyrics(sessionLyrics, for: recording.id)
            return
        }

        // 3. Legacy recording without saved lyrics.json -> search by recording's own title & artist
        let baseTitle = OnlineAccompanimentService.cleanTitle(recording.title)
        guard !baseTitle.isEmpty else { return }
        isLoadingReviewLyrics = true
        defer { isLoadingReviewLyrics = false }

        let primaryArtist = recording.artist
            .components(separatedBy: CharacterSet(charactersIn: "/,、"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = primaryArtist.isEmpty ? baseTitle : "\(baseTitle) \(primaryArtist)"
        let hits = await SongRecognitionService.searchAllFourPlatforms(
            query: query,
            fallbackTitle: baseTitle,
            limitPerProvider: 3
        )
        guard !Task.isCancelled, activeReviewRecording?.id == recording.id else { return }

        let vocalHits = hits.filter { !OnlineAccompanimentService.isExplicitInstrumental($0.track) }
        let orderedCandidates = vocalHits.isEmpty ? hits : vocalHits
        for hit in orderedCandidates.prefix(4) {
            guard !Task.isCancelled, activeReviewRecording?.id == recording.id else { return }
            if let selection = try? await AlternativeLyricsAPI.resolve(track: hit.track, source: .automatic) {
                let parsed = LyricsParser.parse(selection.response, track: hit.track)
                if !parsed.lines.isEmpty && !parsed.isInstrumental {
                    guard !Task.isCancelled, activeReviewRecording?.id == recording.id else { return }
                    reviewLyrics = parsed
                    recordings.saveLyrics(parsed, for: recording.id)
                    return
                }
            }
        }
    }

    // MARK: - Helpers & Export

    private func mixSlider(
        _ title: String,
        _ valueText: String,
        _ value: Binding<Double>,
        _ range: ClosedRange<Double>,
        onCommit: (() -> Void)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text(valueText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.accent)
            }
            Slider(value: value, in: range, onEditingChanged: { editing in
                if !editing { onCommit?() }
            })
            .tint(Theme.accent)
        }
    }

    @ViewBuilder
    private func karaokeLyricLineText(line: LyricLine, isActive: Bool, at time: TimeInterval) -> some View {
        if isActive, let words = line.words, !words.isEmpty {
            let built: Text = words.reduce(Text("")) { partial, word in
                let active: Bool
                if time >= word.end {
                    active = true
                } else if time >= word.start {
                    let progress = word.duration > 0 ? (time - word.start) / word.duration : 1
                    active = progress >= 0.22
                } else {
                    active = false
                }
                return partial + Text(word.text)
                    .foregroundColor(active ? .white : .white.opacity(0.42))
            }
            built
                .font(LyricFontLibrary.shared.font(size: 23, weight: .bold))
                .multilineTextAlignment(.center)
        } else {
            Text(line.text)
                .font(LyricFontLibrary.shared.font(size: isActive ? 22 : 16, weight: isActive ? .bold : .regular))
                .foregroundStyle(isActive ? .white : .white.opacity(0.45))
                .multilineTextAlignment(.center)
        }
    }

    private func exportRecording(_ recording: KaraokeRecording) {
        let vocalURL = recordings.vocalURL(for: recording)
        let accompURL = recordings.accompanimentURL(for: recording)
        let safeTitle = recording.title.replacingOccurrences(of: "/", with: "-")
        let fileName = "\(safeTitle)-K歌.\(exportFormat.fileExtension)"

        #if os(macOS)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        runExport(recording: recording, vocalURL: vocalURL, accompURL: accompURL, dest: dest)
        #else
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        runExport(recording: recording, vocalURL: vocalURL, accompURL: accompURL, dest: dest)
        #endif
    }

    private func runExport(recording: KaraokeRecording, vocalURL: URL, accompURL: URL?, dest: URL) {
        isExporting = true
        exportMessage = nil
        var latest = recording
        latest.mix = karaoke.mix
        Task {
            do {
                let output = try await KaraokeMixdownExporter.exportMix(
                    recording: latest,
                    vocalURL: vocalURL,
                    accompanimentURL: accompURL,
                    format: exportFormat,
                    destinationURL: dest
                )
                isExporting = false
                exportMessage = "导出成功：\(output.lastPathComponent)"
                ToastCenter.shared.show("混音作品已导出")
                #if os(iOS)
                shareExportURL = output
                #endif
            } catch {
                isExporting = false
                karaoke.stopReviewPlayback()
                exportMessage = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    private func providerBadgeName(_ provider: MusicProvider) -> String {
        switch provider {
        case .netease: return "网易云"
        case .qq: return "QQ"
        case .kugou: return "酷狗"
        case .qishui: return "汽水"
        case .bodian: return "波点"
        default: return provider.shortName
        }
    }

    private func activeLyricIndex(in lines: [LyricLine], at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        var match: Int?
        for (idx, line) in lines.enumerated() {
            if line.time <= time + 0.12 { match = idx } else { break }
        }
        return match ?? 0
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

#if os(iOS)
private struct KaraokeActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif

/// Local library of saved K歌 recordings for re-listening, remixing, exporting, and deletion.
struct KaraokeRecordingsListView: View {
    var onOpenInline: ((KaraokeRecording) -> Void)? = nil

    @ObservedObject private var store = KaraokeRecordingStore.shared
    @ObservedObject private var karaoke = KaraokeAudioEngine.shared
    @EnvironmentObject private var player: PlayerService
    @State private var selectedForReview: KaraokeRecording?

    var body: some View {
        Group {
            if store.recordings.isEmpty {
                EmptyStateView(icon: "mic.slash", title: "还没有 K 歌录音作品")
            } else {
                List {
                    ForEach(store.recordings) { rec in
                        HStack(spacing: 12) {
                            CachedAsyncImage(url: rec.coverURL?.resizedImageURL(96))
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rec.title)
                                    .font(Theme.Typography.trackTitle)
                                    .lineLimit(1)
                                Text("\(rec.artist) · \(Int(rec.duration))秒 · \(rec.mix.vocalEffect.rawValue)")
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("试听 / 混音") {
                                if let onOpenInline {
                                    onOpenInline(rec)
                                } else {
                                    karaoke.enterReview(recording: rec)
                                    selectedForReview = rec
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                store.delete(rec.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("K 歌作品库")
        .sheet(item: $selectedForReview) { rec in
            KaraokeStudioView(reviewRecording: rec)
                .environmentObject(player)
        }
    }
}
