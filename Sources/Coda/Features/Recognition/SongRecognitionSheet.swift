import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import PhotosUI
#endif

/// Root-level presentation controller for Song Recognition so opening it from
/// Settings -> QuickHub never nests 3 modal sheets deep (Issue #38: prevents
/// iOS from auto-dismissing the sheet when returning from background).
@MainActor
final class SongRecognitionController: ObservableObject {
    static let shared = SongRecognitionController()
    @Published var isPresented = false

    func open() {
        isPresented = true
    }

    func close() {
        isPresented = false
    }
}

struct SongRecognitionHostModifier: ViewModifier {
    @ObservedObject private var controller = SongRecognitionController.shared

    func body(content: Content) -> some View {
        content.sheet(isPresented: $controller.isPresented) {
            SongRecognitionSheet()
                .environmentObject(PlayerService.shared)
        }
    }
}

/// Native, lightweight Song Recognition ("听歌识曲") modal matching Coda's visual language.
/// Dual-engine acoustic fingerprinting (NetEase Cloud Music + Shazam in parallel)
/// paired with 4-platform aggregated search & instant playback (网易云 / QQ / 酷狗 / 汽水).
struct SongRecognitionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var service = SongRecognitionService.shared
    @ObservedObject private var history = SongRecognitionHistoryStore.shared

    /// Optional callback to populate SearchView with the recognized song query.
    var onSearchQuery: ((String) -> Void)?

    @State private var showFileImporter = false
    @State private var pulsePhase = false
    @State private var selectedProviderFilter: MusicProvider? = nil
    @State private var lyricPhrase = ""
    #if os(iOS)
    @State private var pickedVideoItem: PhotosPickerItem?
    @State private var isLoadingPickedVideo = false
    #endif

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
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.section) {
                    stageCard
                    if case .matched(let primary, let alternates, let hits) = service.phase {
                        matchedResultCard(primary: primary, alternates: alternates, hits: hits)
                    }
                    lyricFallbackCard
                    if !history.items.isEmpty {
                        historySection
                    }
                }
                .padding(Theme.Spacing.component)
            }
            .scrollContentBackground(.hidden)
            .background(sheetSurface.ignoresSafeArea())
            .navigationTitle("听歌识曲")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        service.stop()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("音频/视频文件", systemImage: "doc.badge.plus")
                    }
                }
            }
        }
        .preferredColorScheme(colorScheme)
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 540, idealHeight: 640)
        #endif
        .onAppear {
            if case .idle = service.phase {
                service.startListening()
            }
        }
        .onDisappear {
            service.stop()
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.audio, .movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                selectedProviderFilter = nil
                service.recognizeAudioFile(at: url)
            }
        }
        #if os(iOS)
        .onChange(of: pickedVideoItem) { newItem in
            guard let newItem else { return }
            isLoadingPickedVideo = true
            selectedProviderFilter = nil
            Task { @MainActor in
                defer {
                    isLoadingPickedVideo = false
                    pickedVideoItem = nil
                }
                do {
                    if let imported = try await newItem.loadTransferable(type: PickedMediaTransferable.self) {
                        service.recognizeAudioFile(at: imported.url)
                    } else {
                        ToastCenter.shared.show("无法读取所选录屏/视频，请尝试从「文件」导入")
                    }
                } catch {
                    ToastCenter.shared.show("导入视频失败：\(error.localizedDescription)")
                }
            }
        }
        #endif
    }

    // MARK: - Listening Stage

    private var stageCard: some View {
        VStack(spacing: 14) {
            #if os(macOS)
            Picker("识曲音源", selection: Binding(
                get: { service.preferredInputMode },
                set: { newMode in
                    service.preferredInputMode = newMode
                    selectedProviderFilter = nil
                    service.startListening(mode: newMode)
                }
            )) {
                ForEach(SongRecognitionService.InputMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            #endif

            ZStack {
                if case .listening(_, let level, _) = service.phase {
                    let scale = 1.0 + CGFloat(level) * 0.45
                    Circle()
                        .fill(Theme.accent.opacity(0.14))
                        .frame(width: 140, height: 140)
                        .scaleEffect(pulsePhase ? scale * 1.12 : scale * 0.94)
                        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulsePhase)
                    Circle()
                        .fill(Theme.accent.opacity(0.22))
                        .frame(width: 108, height: 108)
                        .scaleEffect(scale)
                        .animation(.easeOut(duration: 0.12), value: level)
                }

                Button {
                    if case .listening = service.phase {
                        service.stop()
                    } else {
                        selectedProviderFilter = nil
                        service.startListening()
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(Theme.accentGradient)
                            .frame(width: 84, height: 84)
                            .shadow(color: Theme.accent.opacity(0.35), radius: 14, y: 4)
                        Image(systemName: isListening ? "waveform" : "waveform.badge.magnifyingglass")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
            }
            .frame(height: 144)
            .onChange(of: isListening) { active in
                pulsePhase = active
            }
            .onAppear {
                pulsePhase = isListening
            }

            VStack(spacing: 6) {
                switch service.phase {
                case .idle:
                    #if os(macOS)
                    Text(service.preferredInputMode == .systemAudio ? "点击按钮内录识别本机正在播放的声音" : "点击上方按钮开始麦克风识曲")
                        .font(Theme.Typography.cardTitle)
                    Text(service.preferredInputMode == .systemAudio
                         ? "无需外放！直接识别本机浏览器、短视频、播客或其他 App 正在播放的音乐（双声纹引擎并行）"
                         : "双声纹引擎并行（网易云华语/抖音热歌 + Shazam 全球曲库），识出后自动聚合四平台播放")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    #else
                    Text("点击上方按钮开始听歌识曲")
                        .font(Theme.Typography.cardTitle)
                    Text("双声纹引擎并行（网易云华语/抖音热歌 + Shazam 全球曲库），支持麦克风外放、相册录屏与当前歌曲识别")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    #endif

                case .listening(let elapsed, _, let status):
                    Text(status)
                        .font(Theme.Typography.cardTitle)
                    Text(elapsed > 0.5 ? "已聆听 \(Int(elapsed)) 秒 · 点击圆钮可停止" : "请保持音乐播放中…")
                        .font(Theme.Typography.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                case .matched(let song, _, _):
                    HStack(spacing: 6) {
                        Text(song.sourceEngine == .lyricSearch ? "歌词跨平台结果" : "识别成功")
                            .font(Theme.Typography.cardTitle)
                            .foregroundStyle(.green)
                        Text(song.sourceEngine.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.14), in: Capsule())
                            .foregroundStyle(Theme.accent)
                    }
                    Text("\(song.title) · \(song.artist)")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)

                case .notFound(let msg):
                    Text("未识别到匹配歌曲")
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.orange)
                    Text(msg)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    #if os(macOS)
                    if service.preferredInputMode == .systemAudio {
                        HStack(spacing: 8) {
                            Button("改用麦克风识曲") {
                                service.startListening(mode: .microphone)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                            .controlSize(.small)

                            Button("打开系统音频权限") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.top, 4)
                    }
                    #endif

                case .failed(let err):
                    Text("识曲失败")
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    #if os(macOS)
                    if service.preferredInputMode == .systemAudio {
                        HStack(spacing: 8) {
                            Button("改用麦克风识曲") {
                                service.startListening(mode: .microphone)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                            .controlSize(.small)

                            Button("打开系统音频权限") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.top, 4)
                    }
                    #endif
                }
            }

            // Quick local / screen-recording / current-track recognition actions
            HStack(spacing: 8) {
                #if os(iOS)
                PhotosPicker(selection: $pickedVideoItem, matching: .videos, photoLibrary: .shared()) {
                    Label(isLoadingPickedVideo ? "读取中…" : "相册录屏识曲", systemImage: "record.circle")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.accent.opacity(0.14), in: Capsule())
                        .foregroundStyle(Theme.accent)
                }
                .disabled(isLoadingPickedVideo)
                #endif

                Button {
                    showFileImporter = true
                } label: {
                    Label("视频/音频文件", systemImage: "film")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                if player.currentTrack != nil {
                    Button {
                        selectedProviderFilter = nil
                        service.recognizeCurrentPlayingTrack()
                    } label: {
                        Label("识别当前播放", systemImage: "music.note")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
            }

            #if os(iOS)
            Text("提示：iOS 沙盒禁止第三方 App 直接截取其他应用声音；识别抖音/B站等本机声音时，录屏 5 秒后点「相册录屏识曲」即可。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            #endif

            // Compact dual-engine capability indicator
            HStack(spacing: 6) {
                #if os(macOS)
                engineChip("本机系统内录")
                #endif
                engineChip("网易云声纹")
                engineChip("Shazam 声纹")
                engineChip("四平台聚合播")
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, Theme.Spacing.component)
        .frame(maxWidth: .infinity)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large).stroke(cardBorder, lineWidth: 0.75))
    }

    private func engineChip(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private var isListening: Bool {
        if case .listening = service.phase { return true }
        return false
    }

    // MARK: - Matched Song & 4-Platform Direct Playback

    private func matchedResultCard(primary: RecognizedSong, alternates: [RecognizedSong], hits: [PlatformTrackHit]) -> some View {
        let filteredHits = selectedProviderFilter == nil ? hits : hits.filter { $0.provider == selectedProviderFilter }
        let availableProviders = SongRecognitionService.searchProviders.filter { p in hits.contains { $0.provider == p } }

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                CachedAsyncImage(url: primary.coverURL.flatMap(URL.init(string:)))
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(primary.title)
                        .font(Theme.Typography.sectionTitle)
                        .lineLimit(2)
                    Text(primary.artist)
                        .font(Theme.Typography.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let album = primary.album, !album.isEmpty {
                        Text([album, primary.releaseYear].compactMap { $0 }.joined(separator: " · "))
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                if let first = filteredHits.first ?? hits.first {
                    Button {
                        service.playHit(first, in: hits)
                        service.stop()
                        dismiss()
                    } label: {
                        Label("立即播放", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                }
                if let onSearchQuery {
                    Button {
                        onSearchQuery(primary.searchQuery)
                        service.stop()
                        dismiss()
                    } label: {
                        Label("搜索此曲", systemImage: "magnifyingglass")
                            .frame(maxWidth: hits.isEmpty ? .infinity : nil)
                    }
                    .buttonStyle(.bordered)
                }
                Button("再识一首") {
                    selectedProviderFilter = nil
                    service.startListening()
                }
                .buttonStyle(.bordered)
            }

            // Alternate recognition candidates (e.g., original vs cover/remix returned by NetEase/Shazam)
            if !alternates.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("其他可能匹配（点按切换）")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(alternates) { alt in
                                Button {
                                    selectedProviderFilter = nil
                                    service.selectAlternateCandidate(alt, allCandidates: [primary] + alternates)
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(alt.title)
                                            .lineLimit(1)
                                        Text("· \(alt.sourceEngine == .netease ? "网易" : "Shazam")")
                                            .foregroundStyle(.secondary)
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if service.isSearchingPlatforms {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在同时检索 网易云 / QQ / 酷狗 / 汽水 四个平台…")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            } else if !hits.isEmpty {
                Divider().opacity(0.4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        providerFilterPill(title: "全部 (\(hits.count))", provider: nil)
                        ForEach(availableProviders) { p in
                            let count = hits.filter { $0.provider == p }.count
                            providerFilterPill(title: "\(shortProviderName(p)) (\(count))", provider: p)
                        }
                    }
                }

                VStack(spacing: 8) {
                    ForEach(filteredHits.prefix(8)) { hit in
                        Button {
                            service.playHit(hit, in: hits)
                            service.stop()
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                CachedAsyncImage(url: hit.track.album.picUrl?.resizedImageURL(96))
                                    .frame(width: 38, height: 38)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(hit.track.name)
                                            .font(Theme.Typography.trackTitle)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(shortProviderName(hit.provider))
                                            .font(.system(size: 9, weight: .semibold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(providerTint(hit.provider).opacity(0.16), in: Capsule())
                                            .foregroundStyle(providerTint(hit.provider))
                                    }
                                    Text(hit.track.artistNames)
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Theme.accent)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(Theme.Spacing.component)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large).stroke(cardBorder, lineWidth: 0.75))
    }

    private func providerFilterPill(title: String, provider: MusicProvider?) -> some View {
        let selected = selectedProviderFilter == provider
        return Button {
            selectedProviderFilter = provider
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(selected ? Theme.accent : Color.primary.opacity(0.07), in: Capsule())
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func shortProviderName(_ provider: MusicProvider) -> String {
        switch provider {
        case .netease: return "网易云"
        case .qq: return "QQ"
        case .kugou: return "酷狗"
        case .qishui: return "汽水"
        case .bodian: return "波点"
        default: return provider.shortName
        }
    }

    private func providerTint(_ provider: MusicProvider) -> Color {
        switch provider {
        case .netease: return .red
        case .qq: return .green
        case .kugou: return .blue
        case .qishui: return .mint
        case .bodian: return .orange
        default: return provider.palette.first ?? Theme.accent
        }
    }

    // MARK: - Quick All-Platform Lyric Phrase Fallback

    private var lyricFallbackCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("听词找歌（全平台同时搜）")
                .font(Theme.Typography.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("清唱或太吵识不到？输入听到的 1 句歌词…", text: $lyricPhrase)
                    .textFieldStyle(.plain)
                    .font(Theme.Typography.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    .onSubmit {
                        selectedProviderFilter = nil
                        service.searchByLyricPhrase(lyricPhrase)
                    }
                Button("四端搜") {
                    selectedProviderFilter = nil
                    service.searchByLyricPhrase(lyricPhrase)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.small)
                .disabled(lyricPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Theme.Spacing.component)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large).stroke(cardBorder, lineWidth: 0.75))
    }

    // MARK: - Recognition History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近识曲记录")
                    .font(Theme.Typography.cardTitle)
                Spacer()
                Button("清空") {
                    history.clearAll()
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }

            VStack(spacing: 8) {
                ForEach(history.items.prefix(10)) { item in
                    HStack(spacing: 10) {
                        Button {
                            selectedProviderFilter = nil
                            service.selectAlternateCandidate(item, allCandidates: [item])
                        } label: {
                            HStack(spacing: 10) {
                                CachedAsyncImage(url: item.coverURL.flatMap(URL.init(string:)))
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(Theme.Typography.trackTitle)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(item.artist) · \(item.sourceEngine.rawValue)")
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            history.remove(item.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(Theme.Spacing.component)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.large))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large).stroke(cardBorder, lineWidth: 0.75))
    }
}

#if os(iOS)
/// Copies a user-selected Photos video/screen recording into a temporary file URL so
/// `AVAssetReader` can extract its audio track cleanly inside the iOS sandbox.
private struct PickedMediaTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { item in
            SentTransferredFile(item.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("coda-recog-\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}
#endif
