import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import Photos
import UIKit
#else
import AppKit
#endif

struct LyricExcerpt: Identifiable {
    static let maxCustomLines = 12

    let id = UUID()
    let track: Track
    let lines: [String]
    let anchor: Int

    /// Clamps a contiguous multi-line selection to at most `maxLines` lines (default 8).
    static func range(anchor: Int, end: Int, count: Int, maxLines: Int = 8) -> ClosedRange<Int>? {
        guard count > 0, (0..<count).contains(anchor) else { return nil }
        let span = max(0, maxLines - 1)
        let boundedEnd = min(count - 1, max(0, min(anchor + span, max(anchor - span, end))))
        return min(anchor, boundedEnd)...max(anchor, boundedEnd)
    }

    /// Free multi-line toggle across any lyric indices in the song.
    /// Returns updated selection and whether adding was rejected due to reaching `maxLines`.
    static func toggle(
        index: Int,
        in current: Set<Int>,
        count: Int,
        maxLines: Int = maxCustomLines
    ) -> (selection: Set<Int>, reachedLimit: Bool) {
        guard count > 0, (0..<count).contains(index) else { return (current, false) }
        var next = current
        if next.contains(index) {
            next.remove(index)
            return (next, false)
        }
        guard next.count < maxLines else { return (current, true) }
        next.insert(index)
        return (next, false)
    }

    /// Computes a balanced card height for the selected lines so short excerpts never leave
    /// awkward empty gaps while longer multi-line quotes remain generously framed.
    static func cardHeight(forLines lines: [String], extraVerticalPadding: CGFloat = 0) -> CGFloat {
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else { return 316 + extraVerticalPadding }
        let fontSize = lyricFontSize(for: nonEmpty)
        let avgCharsPerLine: CGFloat = max(10, floor(316 / max(12, fontSize * 0.94)))
        var visualLineCount: CGFloat = 0
        for line in nonEmpty {
            let weight: CGFloat = line.unicodeScalars.reduce(0) { sum, scalar in
                sum + (scalar.isASCII ? 0.56 : 1.0)
            }
            visualLineCount += max(1, ceil(weight / avgCharsPerLine))
        }
        let lineHeight = fontSize * 1.38 + 6
        let lyricBlock = visualLineCount * lineHeight + CGFloat(max(0, nonEmpty.count - 1)) * 7
        // Header (~82) + top/bottom padding (56) + spacing (36) + footer (~36) = ~210
        let raw = 212 + lyricBlock + extraVerticalPadding
        return min(680, max(306, raw.rounded()))
    }

    static func lyricFontSize(for lines: [String]) -> CGFloat {
        let count = max(1, lines.count)
        let totalChars = lines.reduce(0) { $0 + $1.count }
        if count <= 2 && totalChars <= 34 { return 26 }
        if count <= 3 && totalChars <= 68 { return 23 }
        if count <= 5 && totalChars <= 120 { return 20.5 }
        if count <= 8 && totalChars <= 200 { return 18 }
        return 16
    }
}

/// Unified share card theme featuring all 19 authentic real-time Folia WebGL stages.
enum LyricCardTheme: Hashable, Identifiable, Sendable {
    case folia(FoliaStageMode)

    static var allFoliaThemes: [LyricCardTheme] {
        FoliaStageMode.allCases.map { .folia($0) }
    }

    var foliaMode: FoliaStageMode {
        switch self {
        case .folia(let mode): return mode
        }
    }

    var id: String {
        switch self {
        case .folia(let mode): return "folia.\(mode.rawValue)"
        }
    }

    var shortName: String {
        switch self {
        case .folia(let mode): return "\(mode.badgeNumber) \(mode.shortName)"
        }
    }

    var displayName: String {
        switch self {
        case .folia(let mode): return "Folia · \(mode.displayName)"
        }
    }

    var icon: String {
        switch self {
        case .folia(let mode): return mode.icon
        }
    }

    var isLightCard: Bool {
        switch self {
        case .folia(.fume):
            return true
        default:
            return false
        }
    }

    var isCircularArtwork: Bool {
        switch self {
        case .folia(.monet), .folia(.pendolo), .folia(.claddagh):
            return true
        default:
            return false
        }
    }

    var extraVerticalPadding: CGFloat {
        switch self {
        case .folia(.cappella): return 64
        case .folia(.sonnet), .folia(.machi): return 34
        case .folia(.partita), .folia(.tilt): return 28
        default: return 12
        }
    }

    var stageTagText: String? {
        switch self {
        case .folia(let mode):
            return "FOLIA \(mode.badgeNumber) · \(mode.rawValue.uppercased())"
        }
    }
}

/// Long-press free multi-line lyric selection + authentic 19-mode live Folia WebGL card composer + enlarged preview exporter.
struct LyricShareStudio: View {
    let excerpt: LyricExcerpt
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var fonts = LyricFontLibrary.shared
    @ObservedObject private var settings = SettingsManager.shared
    @State private var selectedIndices: Set<Int>
    @State private var theme: LyricCardTheme
    @State private var foliaBackground: FoliaBackgroundMode
    @State private var focusOffset: Int = 0
    @State private var beatPhase: Int = 0
    @StateObject private var stageCapture = FoliaShareStageController()
    @State private var isCapturingExport = false
    @State private var cover: PlatformImage?
    @State private var colors: ArtworkColors = .fallback
    @State private var rendered: PlatformImage?
    @State private var status = ""
    @State private var filterText = ""
    @State private var showExpandedPreview = false

    private enum FocusField: Hashable {
        case signature
        case filter
    }
    @FocusState private var focusedField: FocusField?

    private let studioBg = Color(red: 0.08, green: 0.085, blue: 0.11)
    private let panelBg = Color.white.opacity(0.065)
    private let panelStroke = Color.white.opacity(0.11)
    private let cardWidth: CGFloat = 380
    private let foliaStageCanvasHeight: CGFloat = 410
    private let foliaCardFooterHeight: CGFloat = 114

    init(excerpt: LyricExcerpt) {
        self.excerpt = excerpt
        let validAnchor = min(max(0, excerpt.anchor), max(0, excerpt.lines.count - 1))
        if excerpt.lines.indices.contains(validAnchor) {
            _selectedIndices = State(initialValue: [validAnchor])
        } else {
            _selectedIndices = State(initialValue: [])
        }
        let storedFoliaRaw = UserDefaults.standard.string(forKey: SettingsManager.Keys.foliaStageMode) ?? "diorama"
        let activeFolia = FoliaStageMode.resolve(storedFoliaRaw)
        let storedBgRaw = UserDefaults.standard.string(forKey: SettingsManager.Keys.foliaBackgroundMode) ?? "latent"
        let resolvedBg = FoliaBackgroundMode.resolve(storedBgRaw)
        _theme = State(initialValue: .folia(activeFolia))
        _foliaBackground = State(initialValue: resolvedBg == .transparent ? .latent : resolvedBg)
    }

    private var activeFoliaStageMode: FoliaStageMode {
        FoliaStageMode.resolve(settings.foliaStageModeRaw)
    }

    private var activeCustomFont: LyricFontLibrary.Face? {
        guard let selectedID = fonts.selection else { return nil }
        return fonts.faces.first { $0.id == selectedID }
    }

    private var selectedFoliaMode: FoliaStageMode {
        theme.foliaMode
    }

    private var clampedFocusOffset: Int {
        guard !selectedLines.isEmpty else { return 0 }
        return min(max(0, focusOffset), selectedLines.count - 1)
    }

    private var foliaCardTotalHeight: CGFloat {
        foliaStageCanvasHeight + foliaCardFooterHeight
    }

    private var orderedSelectedIndices: [Int] {
        selectedIndices.filter { excerpt.lines.indices.contains($0) }.sorted()
    }

    private var selectedLines: [String] {
        orderedSelectedIndices
            .map { excerpt.lines[$0].trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var cardHeight: CGFloat {
        LyricExcerpt.cardHeight(forLines: selectedLines, extraVerticalPadding: theme.extraVerticalPadding)
    }

    private var filteredRowIndices: [Int] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        return excerpt.lines.indices.filter { idx in
            let line = excerpt.lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return false }
            if query.isEmpty { return true }
            return line.localizedCaseInsensitiveContains(query)
        }
    }

    private var renderSignature: String {
        let joined = orderedSelectedIndices.map(String.init).joined(separator: ",")
        return "\(theme.id)|\(joined)|\(fonts.selection ?? "sys")|\(settings.effectiveLyricShareSignature)|\(AppAboutInfo.fixedGitHubWatermark)|\(cover != nil)"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                studioBg
                    .ignoresSafeArea()
                    .onTapGesture { dismissKeyboard() }

                #if os(macOS)
                desktopLayout
                #else
                mobileLayout
                #endif
            }
            .navigationTitle("歌词分享卡片")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(studioBg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismissKeyboard()
                        dismiss()
                    }
                    .foregroundStyle(.white.opacity(0.9))
                }
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        dismissKeyboard()
                    }
                    .fontWeight(.semibold)
                }
                #endif
            }
            .task {
                guard let url = excerpt.track.album.picUrl?.resizedImageURL(1200),
                      let image = await ImageCache.shared.image(for: url),
                      !Task.isCancelled else { return }
                colors = ArtworkPalette.extract(from: image, cacheKey: url.absoluteString)
                cover = image
            }
            .sheet(isPresented: $showExpandedPreview) {
                if let rendered {
                    LyricShareExpandedPreviewSheet(
                        trackName: excerpt.track.name,
                        themeName: theme.displayName,
                        image: rendered,
                        onSave: { save() },
                        onCopy: { copy() }
                    )
                }
            }
        }
        .preferredColorScheme(.dark)
        #if os(macOS)
        .frame(minWidth: 860, idealWidth: 920, minHeight: 620, idealHeight: 690)
        #endif
    }

    private func dismissKeyboard() {
        focusedField = nil
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #else
        NSApp.keyWindow?.makeFirstResponder(nil)
        #endif
    }

    // MARK: - Responsive Layouts

    #if os(macOS)
    private var desktopLayout: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                lyricPickerHeader
                lyricListView
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    previewStage
                    styleSelector
                    signatureControls
                    exportActions
                    statusFooter
                }
                .padding(.bottom, 12)
                .background(Color.clear.contentShape(Rectangle()).onTapGesture { dismissKeyboard() })
            }
            .frame(width: 410)
        }
        .padding(20)
    }
    #endif

    private var mobileLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                previewStage
                styleSelector
                signatureControls
                VStack(alignment: .leading, spacing: 10) {
                    lyricPickerHeader
                    lyricListView
                        .frame(height: 270)
                }
                exportActions
                statusFooter
            }
            .padding(16)
            .background(Color.clear.contentShape(Rectangle()).onTapGesture { dismissKeyboard() })
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    // MARK: - Free Multi-Line Lyric Selector

    private var lyricPickerHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label("自由勾选任意歌词", systemImage: "checklist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("已选 \(selectedLines.count) / \(LyricExcerpt.maxCustomLines) 句")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(selectedLines.isEmpty ? Color.orange : Theme.accent)
            }

            HStack(spacing: 8) {
                quickSelectionChip("连选 4 句", icon: "text.alignleft") {
                    dismissKeyboard()
                    selectContiguous(length: 4)
                }
                quickSelectionChip("仅当前句", icon: "scope") {
                    dismissKeyboard()
                    selectAnchorOnly()
                }
                quickSelectionChip("清空", icon: "trash") {
                    dismissKeyboard()
                    selectedIndices = []
                    invalidate()
                }
                Spacer(minLength: 0)
            }

            if excerpt.lines.count > 12 {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                    TextField("筛选歌词关键词…", text: $filterText)
                        .focused($focusedField, equals: .filter)
                        .submitLabel(.done)
                        .onSubmit { dismissKeyboard() }
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                    if !filterText.isEmpty {
                        Button {
                            filterText = ""
                            dismissKeyboard()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(panelBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(panelStroke, lineWidth: 0.75))
            }
        }
    }

    private func quickSelectionChip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(panelBg, in: Capsule())
                .overlay(Capsule().stroke(panelStroke, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    private var lyricListView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(filteredRowIndices, id: \.self) { index in
                        let isChosen = selectedIndices.contains(index)
                        let isAnchor = index == excerpt.anchor
                        Button {
                            dismissKeyboard()
                            toggleLine(index)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(isChosen ? Theme.accent : .white.opacity(0.38))

                                Text(excerpt.lines[index])
                                    .font(fonts.font(size: 14.5, weight: isChosen ? .semibold : .regular))
                                    .foregroundStyle(isChosen ? .white : .white.opacity(0.76))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if isAnchor {
                                    Text("当前")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.85))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.white.opacity(0.14), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isChosen ? Theme.accent.opacity(0.22) : Color.white.opacity(0.03))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(isChosen ? Theme.accent.opacity(0.65) : Color.clear, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding(8)
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .background(panelBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(panelStroke, lineWidth: 0.75))
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo(excerpt.anchor, anchor: .center)
                }
            }
        }
    }

    // MARK: - Live Card Preview & Controls

    private var previewStage: some View {
        VStack(spacing: 10) {
            // Exact aspect-locked preview box: prevents WKWebView/card from ever overflowing
            // onto the subtitle or focus controls below on any iPhone, iPad, or Mac screen size.
            Color.clear
                .aspectRatio(cardWidth / foliaCardTotalHeight, contentMode: .fit)
                .frame(maxWidth: maxPreviewWidth)
                .overlay {
                    GeometryReader { geo in
                        let scale = min(1.0, geo.size.width / cardWidth)
                        liveFoliaCard(mode: selectedFoliaMode)
                            .scaleEffect(scale, anchor: .topLeading)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                            .clipped()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture {
                    if focusedField != nil {
                        dismissKeyboard()
                    } else {
                        openExpandedSharePreview()
                    }
                }

            HStack(spacing: 6) {
                Image(systemName: theme.icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("\(theme.displayName) · 实时舞台原画")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.76))
                Spacer()
                if isCapturingExport {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text("点卡片放大预览")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(.horizontal, 4)

            foliaLiveStageControls
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.black.opacity(0.32))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(panelStroke, lineWidth: 0.75))
        )
    }

    private var maxPreviewWidth: CGFloat {
        #if os(macOS)
        return cardWidth
        #else
        return 326
        #endif
    }

    /// Interactive real-time controls for the authentic Folia WebGL card stage
    /// (5 stage backgrounds + focus line switcher + shader beat frame refresh).
    private var foliaLiveStageControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if selectedLines.count > 1 {
                    HStack(spacing: 4) {
                        Button {
                            dismissKeyboard()
                            focusOffset = (clampedFocusOffset - 1 + selectedLines.count) % selectedLines.count
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Text("焦点第 \(clampedFocusOffset + 1)/\(selectedLines.count) 句")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.84))

                        Button {
                            dismissKeyboard()
                            focusOffset = (clampedFocusOffset + 1) % selectedLines.count
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    dismissKeyboard()
                    beatPhase &+= 1
                } label: {
                    Label("换一帧特效", systemImage: "sparkles")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(FoliaBackgroundMode.allCases.filter { $0 != .transparent }) { bg in
                        let active = foliaBackground == bg
                        Button {
                            dismissKeyboard()
                            foliaBackground = bg
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: bg.icon)
                                    .font(.system(size: 10, weight: .semibold))
                                Text("背景·\(bg.shortName)")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(active ? .white : .white.opacity(0.68))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(active ? Theme.accent.opacity(0.85) : Color.white.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    /// Live interactive Folia WebGL card displayed in the Studio preview.
    private func liveFoliaCard(mode: FoliaStageMode) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.05, green: 0.055, blue: 0.08)
                FoliaShareStageWebView(
                    controller: stageCapture,
                    mode: mode,
                    backgroundMode: foliaBackground,
                    track: excerpt.track,
                    selectedLines: selectedLines,
                    focusOffset: clampedFocusOffset,
                    beatPhase: beatPhase,
                    palette: colors,
                    artworkImage: cover,
                    customFont: activeCustomFont
                )
                .frame(width: cardWidth, height: foliaStageCanvasHeight)
                .clipped()

                if !stageCapture.isStageReady {
                    VStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text("正在启动 Folia 实时舞台引擎…")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
            .frame(width: cardWidth, height: foliaStageCanvasHeight)

            foliaCardMetadataDock(mode: mode)
                .frame(width: cardWidth, height: foliaCardFooterHeight)
        }
        .frame(width: cardWidth, height: foliaCardTotalHeight)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
    }

    /// Final export poster compositing the captured GPU WebGL frame from `WKWebView.takeSnapshot`
    /// seamlessly with the high-resolution track & custom-signature metadata dock.
    private func compositedFoliaPoster(mode: FoliaStageMode, snapshot: PlatformImage) -> some View {
        VStack(spacing: 0) {
            Image(platformImage: snapshot)
                .resizable()
                .scaledToFill()
                .frame(width: cardWidth, height: foliaStageCanvasHeight)
                .clipped()

            foliaCardMetadataDock(mode: mode)
                .frame(width: cardWidth, height: foliaCardFooterHeight)
        }
        .frame(width: cardWidth, height: foliaCardTotalHeight)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .foregroundStyle(.white)
    }

    private func foliaCardMetadataDock(mode: FoliaStageMode) -> some View {
        let signature = settings.effectiveLyricShareSignature
        return ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.065, green: 0.07, blue: 0.10),
                    colors.primary.opacity(0.26),
                    Color(red: 0.045, green: 0.05, blue: 0.075),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Group {
                        if let cover {
                            Image(platformImage: cover)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "music.note")
                                .font(.title3)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color.white.opacity(0.12))
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.20), lineWidth: 0.75))

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(excerpt.track.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(excerpt.track.artistNames)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text("FOLIA \(mode.badgeNumber)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.86))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.11), in: Capsule())
                }

                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 0.75)

                HStack(spacing: 6) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 10, weight: .bold))
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(0.35)
                        .lineLimit(1)
                    Text("· \(mode.shortName)")
                        .font(.system(size: 10, weight: .medium))
                        .opacity(0.62)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !signature.isEmpty {
                        Text(signature)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .opacity(0.90)
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }

    private var styleSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Folia 实时特效画风 (19)", systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.86))

                Spacer(minLength: 4)

                // One-tap sync to currently selected Folia stage theme
                let syncedToActiveFolia = theme == .folia(activeFoliaStageMode)
                if !syncedToActiveFolia {
                    Button {
                        dismissKeyboard()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            theme = .folia(activeFoliaStageMode)
                        }
                        invalidate()
                    } label: {
                        Label("跟随当前舞台", systemImage: "sparkles")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            let items = LyricCardTheme.allFoliaThemes
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(items) { item in
                            let active = theme == item
                            Button {
                                dismissKeyboard()
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    theme = item
                                }
                                invalidate()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: item.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(item.shortName)
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(active ? .white : .white.opacity(0.76))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule().fill(active ? Theme.accent : Color.white.opacity(0.08))
                                )
                                .overlay(
                                    Capsule().stroke(active ? Color.white.opacity(0.32) : panelStroke, lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    proxy.scrollTo(theme.id, anchor: .center)
                }
            }
        }
    }

    private var signatureControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("自定义署名", systemImage: "signature")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.68))
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.caption2.weight(.bold).monospaced())
                }
                .foregroundStyle(.white.opacity(0.76))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.white.opacity(0.10), in: Capsule())
            }
            HStack(spacing: 8) {
                TextField("输入署名（默认 \(AppAboutInfo.customAccountHandle)，留空则隐藏）", text: $settings.lyricShareCustomSignature)
                    .focused($focusedField, equals: .signature)
                    .submitLabel(.done)
                    .onSubmit { dismissKeyboard() }
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(panelBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(focusedField == .signature ? Theme.accent.opacity(0.85) : panelStroke, lineWidth: focusedField == .signature ? 1.2 : 0.75)
                    )

                if focusedField == .signature {
                    Button("完成") {
                        dismissKeyboard()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .buttonStyle(.plain)
                } else if settings.effectiveLyricShareSignature != AppAboutInfo.customAccountHandle {
                    Button(AppAboutInfo.customAccountHandle) {
                        dismissKeyboard()
                        settings.lyricShareCustomSignature = AppAboutInfo.customAccountHandle
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(panelBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var exportActions: some View {
        HStack(spacing: 10) {
            Button {
                openExpandedSharePreview()
            } label: {
                Label(isCapturingExport ? "正在捕获特效…" : "预览并分享", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(selectedLines.isEmpty || isCapturingExport)

            Button {
                dismissKeyboard()
                Task {
                    await prepareExportImage()
                    save()
                }
            } label: {
                #if os(iOS)
                Label("存相册", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(height: 42)
                #else
                Label("存 PNG", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(height: 42)
                #endif
            }
            .buttonStyle(.bordered)
            .tint(.white)
            .disabled(selectedLines.isEmpty || isCapturingExport)

            Button {
                dismissKeyboard()
                Task {
                    await prepareExportImage()
                    copy()
                }
            } label: {
                Label("复制", systemImage: "doc.on.doc")
                    .font(.subheadline.weight(.semibold))
                    .frame(height: 42)
            }
            .buttonStyle(.bordered)
            .tint(.white)
            .disabled(selectedLines.isEmpty || isCapturingExport)
        }
    }

    private func openExpandedSharePreview() {
        dismissKeyboard()
        guard !selectedLines.isEmpty, !isCapturingExport else { return }
        Task {
            await prepareExportImage()
            if rendered != nil {
                showExpandedPreview = true
            }
        }
    }

    @ViewBuilder
    private var statusFooter: some View {
        if !status.isEmpty {
            Text(status)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))
        }
    }

    // MARK: - Selection Helpers

    private func toggleLine(_ index: Int) {
        let result = LyricExcerpt.toggle(index: index, in: selectedIndices, count: excerpt.lines.count)
        if result.reachedLimit {
            status = "最多可同时选择 \(LyricExcerpt.maxCustomLines) 句歌词，请先取消某一句"
            return
        }
        selectedIndices = result.selection
        invalidate()
    }

    private func selectContiguous(length: Int) {
        let nonEmpty = excerpt.lines.indices.filter { !excerpt.lines[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let pos = nonEmpty.firstIndex(of: excerpt.anchor) ?? nonEmpty.firstIndex(where: { $0 >= excerpt.anchor }) else {
            return
        }
        let slice = nonEmpty[pos..<min(nonEmpty.count, pos + length)]
        selectedIndices = Set(slice)
        invalidate()
    }

    private func selectAnchorOnly() {
        if excerpt.lines.indices.contains(excerpt.anchor) {
            selectedIndices = [excerpt.anchor]
        }
        invalidate()
    }

    private func invalidate() {
        rendered = nil
        status = ""
    }

    // MARK: - Poster Card Renderer (19 Folia Art Styles + 5 Classic Styles)

    private var poster: some View {
        let signature = settings.effectiveLyricShareSignature
        let isLight = theme.isLightCard
        let foreground: Color = isLight ? Color(red: 0.12, green: 0.115, blue: 0.13) : .white
        let fontSize = LyricExcerpt.lyricFontSize(for: selectedLines)

        return ZStack {
            posterBackground

            VStack(alignment: .leading, spacing: 18) {
                posterTopDecorations(foreground: foreground)

                // Album artwork + song identity header
                HStack(spacing: 14) {
                    Group {
                        if let cover {
                            Image(platformImage: cover)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "music.note")
                                .font(.title2)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(foreground.opacity(0.12))
                        }
                    }
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: theme.isCircularArtwork ? 29 : 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.isCircularArtwork ? 29 : 12, style: .continuous)
                            .stroke(foreground.opacity(0.22), lineWidth: 0.9)
                    )
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 4)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(excerpt.track.name)
                            .font(.system(size: 16, weight: .bold))
                            .lineLimit(2)
                        Text(excerpt.track.artistNames)
                            .font(.system(size: 12.5, weight: .medium))
                            .opacity(0.82)
                            .lineLimit(1)
                        if !excerpt.track.album.name.isEmpty {
                            Text(excerpt.track.album.name)
                                .font(.system(size: 10.5, weight: .regular))
                                .opacity(0.62)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }

                // Lyric stage body styled authentically per active Folia theme (fallback renderer)
                posterLyricsBody(foreground: foreground, fontSize: fontSize)

                Spacer(minLength: 4)

                // Footer bar (Pinned GitHub watermark + Folia stage tag + custom signature)
                Rectangle()
                    .fill(foreground.opacity(0.18))
                    .frame(height: 0.75)

                HStack(spacing: 6) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .tracking(0.35)
                        .lineLimit(1)
                    if let tag = theme.stageTagText {
                        Text("· \(tag)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .opacity(0.65)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !signature.isEmpty {
                        Text(signature)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .opacity(0.88)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, theme == .folia(.sonnet) ? 30 : 25)
        }
        .frame(width: cardWidth, height: cardHeight, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(foreground.opacity(isLight ? 0.12 : 0.16), lineWidth: 1)
        )
        .foregroundStyle(foreground)
    }

    @ViewBuilder
    private func posterTopDecorations(foreground: Color) -> some View {
        switch theme {
        case .folia(.machi):
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(Color.red).frame(width: 7, height: 7)
                    Text("REC · MACHI 35MM")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .tracking(1.3)
                }
                Spacer()
                Text("ISO 800 · 1/60")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .opacity(0.72)
            }
        case .folia(.tune):
            HStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 2.5) {
                    ForEach([7, 13, 9, 15, 11, 8, 14, 6], id: \.self) { h in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(colors.primary.opacity(0.95))
                            .frame(width: 3, height: CGFloat(h))
                    }
                }
                Text("TUNE // PIXEL SYNTH")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .opacity(0.76)
                Spacer()
            }
        case .folia(.sonnet):
            HStack {
                Text("SCENE 02 · SONNET")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .tracking(1.8)
                    .opacity(0.72)
                Spacer()
                Text("2.39:1")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .opacity(0.58)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func posterLyricsBody(foreground: Color, fontSize: CGFloat) -> some View {
        if selectedLines.isEmpty {
            Text("请勾选想要分享的歌词")
                .font(fonts.font(size: 18, weight: .semibold))
                .opacity(0.55)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            switch theme {
            case .folia(.cappella):
                // Authentic Folia Cappella alternating chat-bubble dialogue layout
                VStack(spacing: 8) {
                    ForEach(Array(selectedLines.enumerated()), id: \.offset) { idx, line in
                        let isRight = idx % 2 == 1
                        let isFeatured = idx == selectedLines.count - 1
                        HStack(alignment: .bottom, spacing: 6) {
                            if isRight { Spacer(minLength: 26) }
                            if !isRight {
                                Circle()
                                    .fill(Color.white.opacity(0.22))
                                    .frame(width: 18, height: 18)
                                    .overlay(Text("♪").font(.system(size: 9, weight: .bold)))
                            }
                            Text(line)
                                .font(fonts.font(size: max(14.5, fontSize - 3.5), weight: isFeatured ? .bold : .semibold))
                                .lineSpacing(3)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(isFeatured ? colors.primary.opacity(0.92) : Color.white.opacity(isRight ? 0.18 : 0.11))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(Color.white.opacity(isFeatured ? 0.34 : 0.14), lineWidth: 0.75)
                                )
                            if !isRight { Spacer(minLength: 26) }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

            case .folia(.partita):
                // Stepped rhythmic alignment with delicate vertical staff rule
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(colors: [colors.primary, colors.secondary, .clear], startPoint: .top, endPoint: .bottom))
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Array(selectedLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(fonts.font(size: max(15, fontSize - 1.5), weight: .bold))
                                .lineSpacing(4)
                                .padding(.leading, CGFloat((idx % 3) * 14))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

            case .folia(.nebbia):
                // Frosted glass mist card enclosing the verses
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(selectedLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(fonts.font(size: max(15, fontSize - 1), weight: .semibold))
                            .lineSpacing(4.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.11))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 0.9)
                )

            case .folia(.tilt):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(selectedLines.enumerated()), id: \.offset) { idx, line in
                        Text(line)
                            .font(fonts.font(size: fontSize, weight: .heavy))
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                            .shadow(color: colors.primary.opacity(0.45), radius: 8, y: 2)
                            .padding(.leading, idx % 2 == 1 ? 8 : 0)
                    }
                }
                .padding(.vertical, 6)
                .rotationEffect(.degrees(-2.2), anchor: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            case .folia(.metaphor), .folia(.fume):
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(selectedLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(fonts.selection == nil
                                  ? .system(size: fontSize, weight: .semibold, design: .serif)
                                  : fonts.font(size: fontSize, weight: .semibold))
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

            case .folia(.classic), .folia(.claddagh), .folia(.still), .folia(.hanabi):
                VStack(alignment: .center, spacing: 9) {
                    ForEach(Array(selectedLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(fonts.font(size: fontSize, weight: .bold))
                            .multilineTextAlignment(.center)
                            .lineSpacing(4.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)

            default:
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(selectedLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(fonts.font(size: fontSize, weight: .bold))
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                            .shadow(color: .black.opacity(0.22), radius: 5, y: 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Bespoke Artwork Layers for All 19 Folia Modes + 5 Classic Styles

    @ViewBuilder
    private var posterBackground: some View {
        switch theme {
        // 01. Tune — Pixel Dot-Matrix Synth Stage
        case .folia(.tune):
            Color(red: 0.055, green: 0.06, blue: 0.11)
            LinearGradient(
                colors: [colors.primary.opacity(0.45), colors.secondary.opacity(0.28), .clear],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
            Canvas { ctx, size in
                let step: CGFloat = 16
                for x in stride(from: step / 2, to: size.width, by: step) {
                    for y in stride(from: step / 2, to: size.height, by: step) {
                        let rect = CGRect(x: x, y: y, width: 1.6, height: 1.6)
                        ctx.fill(Path(rect), with: .color(.white.opacity(0.08)))
                    }
                }
            }

        // 02. Sonnet — Cinematic Widescreen Frame & Corner Crop Marks
        case .folia(.sonnet):
            LinearGradient(
                colors: [Color(red: 0.09, green: 0.085, blue: 0.105), colors.primary.opacity(0.48), Color(red: 0.05, green: 0.05, blue: 0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 0) {
                Color.black.opacity(0.68).frame(height: 16)
                Spacer()
                Color.black.opacity(0.68).frame(height: 16)
            }
            Canvas { ctx, size in
                let inset: CGFloat = 14
                let arm: CGFloat = 14
                var path = Path()
                // Top-left
                path.move(to: CGPoint(x: inset, y: inset + arm))
                path.addLine(to: CGPoint(x: inset, y: inset))
                path.addLine(to: CGPoint(x: inset + arm, y: inset))
                // Top-right
                path.move(to: CGPoint(x: size.width - inset - arm, y: inset))
                path.addLine(to: CGPoint(x: size.width - inset, y: inset))
                path.addLine(to: CGPoint(x: size.width - inset, y: inset + arm))
                // Bottom-left
                path.move(to: CGPoint(x: inset, y: size.height - inset - arm))
                path.addLine(to: CGPoint(x: inset, y: size.height - inset))
                path.addLine(to: CGPoint(x: inset + arm, y: size.height - inset))
                // Bottom-right
                path.move(to: CGPoint(x: size.width - inset - arm, y: size.height - inset))
                path.addLine(to: CGPoint(x: size.width - inset, y: size.height - inset))
                path.addLine(to: CGPoint(x: size.width - inset, y: size.height - inset - arm))
                ctx.stroke(path, with: .color(.white.opacity(0.32)), lineWidth: 1.2)
            }

        // 03. Tempera — Avant-Garde Color-Block Collage
        case .folia(.tempera):
            colors.primary
            GeometryReader { geo in
                Path { p in
                    p.move(to: CGPoint(x: geo.size.width * 0.42, y: 0))
                    p.addLine(to: CGPoint(x: geo.size.width, y: 0))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height * 0.56))
                    p.addLine(to: CGPoint(x: geo.size.width * 0.16, y: geo.size.height * 0.34))
                    p.closeSubpath()
                }
                .fill(colors.secondary.opacity(0.86))

                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height * 0.68))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height * 0.52))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                    p.addLine(to: CGPoint(x: 0, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(Color.black.opacity(0.42))
            }
            Color.black.opacity(0.24)

        // 04. Lumière — Volumetric Stage Spotlights
        case .folia(.lumiere):
            Color(red: 0.05, green: 0.055, blue: 0.09)
            GeometryReader { geo in
                Path { p in
                    p.move(to: CGPoint(x: geo.size.width * 0.12, y: 0))
                    p.addLine(to: CGPoint(x: geo.size.width * 0.38, y: 0))
                    p.addLine(to: CGPoint(x: geo.size.width * 0.92, y: geo.size.height))
                    p.addLine(to: CGPoint(x: geo.size.width * 0.36, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [colors.primary.opacity(0.68), .clear], startPoint: .top, endPoint: .bottom))

                Path { p in
                    p.move(to: CGPoint(x: geo.size.width * 0.72, y: 0))
                    p.addLine(to: CGPoint(x: geo.size.width * 0.95, y: 0))
                    p.addLine(to: CGPoint(x: geo.size.width * 0.45, y: geo.size.height))
                    p.addLine(to: CGPoint(x: geo.size.width * 0.08, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [colors.secondary.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom))
            }

        // 05. Hanabi — Firework Particle Bursts Over Midnight Sky
        case .folia(.hanabi):
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.045, blue: 0.11), Color(red: 0.08, green: 0.05, blue: 0.14), Color(red: 0.04, green: 0.04, blue: 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { ctx, size in
                let centers: [(CGPoint, CGFloat, Color)] = [
                    (CGPoint(x: size.width * 0.82, y: size.height * 0.18), 76, colors.primary),
                    (CGPoint(x: size.width * 0.16, y: size.height * 0.78), 64, colors.secondary),
                    (CGPoint(x: size.width * 0.76, y: size.height * 0.74), 48, .white),
                ]
                for (center, radius, tint) in centers {
                    let rays = 18
                    for i in 0..<rays {
                        let angle = (Double(i) / Double(rays)) * Double.pi * 2
                        let inner = CGPoint(x: center.x + cos(angle) * (radius * 0.22), y: center.y + sin(angle) * (radius * 0.22))
                        let outer = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                        var ray = Path()
                        ray.move(to: inner)
                        ray.addLine(to: outer)
                        ctx.stroke(ray, with: .color(tint.opacity(0.42)), lineWidth: 1.4)
                        let tip = CGRect(x: outer.x - 2, y: outer.y - 2, width: 4, height: 4)
                        ctx.fill(Path(ellipseIn: tip), with: .color(tint.opacity(0.85)))
                    }
                }
            }

        // 06. Machi — Street Photography Viewfinder & Urban Glow
        case .folia(.machi):
            LinearGradient(
                colors: [colors.primary.opacity(0.65), Color(red: 0.07, green: 0.08, blue: 0.11), colors.secondary.opacity(0.55)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Color.black.opacity(0.38)
            Canvas { ctx, size in
                // Rule-of-thirds viewfinder grid + center crosshair
                var grid = Path()
                for frac in [1.0 / 3.0, 2.0 / 3.0] {
                    grid.move(to: CGPoint(x: size.width * frac, y: 18))
                    grid.addLine(to: CGPoint(x: size.width * frac, y: size.height - 18))
                    grid.move(to: CGPoint(x: 18, y: size.height * frac))
                    grid.addLine(to: CGPoint(x: size.width - 18, y: size.height * frac))
                }
                ctx.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 0.75)

                let cx = size.width / 2, cy = size.height / 2
                var cross = Path()
                cross.move(to: CGPoint(x: cx - 10, y: cy))
                cross.addLine(to: CGPoint(x: cx + 10, y: cy))
                cross.move(to: CGPoint(x: cx, y: cy - 10))
                cross.addLine(to: CGPoint(x: cx, y: cy + 10))
                ctx.stroke(cross, with: .color(.white.opacity(0.24)), lineWidth: 1)
            }

        // 07. Nebbia — Misty Frosted Glass & Rain Droplets
        case .folia(.nebbia):
            LinearGradient(
                colors: [colors.primary.opacity(0.75), Color(red: 0.12, green: 0.14, blue: 0.19), colors.secondary.opacity(0.65)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color.white.opacity(0.24), .clear],
                center: UnitPoint(x: 0.25, y: 0.2),
                startRadius: 10,
                endRadius: 240
            )
            RadialGradient(
                colors: [Color.white.opacity(0.18), .clear],
                center: UnitPoint(x: 0.82, y: 0.82),
                startRadius: 10,
                endRadius: 220
            )
            Color.black.opacity(0.26)

        // 08. Metaphor — Sculptural Literary Quote & Golden Geometry
        case .folia(.metaphor):
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.075, blue: 0.095), Color(red: 0.13, green: 0.11, blue: 0.14)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .stroke(colors.primary.opacity(0.32), lineWidth: 1.2)
                .frame(width: 240, height: 240)
                .offset(x: 115, y: -90)
            Text("“")
                .font(.system(size: 210, weight: .bold, design: .serif))
                .foregroundStyle(colors.primary.opacity(0.18))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .offset(x: -14, y: -38)

        // 09. Classic — Radiant Breathing Multi-Stop Ambient Focus
        case .folia(.classic):
            LinearGradient(
                colors: [colors.primary.opacity(0.95), colors.secondary.opacity(0.85), Color(red: 0.07, green: 0.075, blue: 0.11)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [.white.opacity(0.22), .clear],
                center: .center,
                startRadius: 10,
                endRadius: 210
            )
            Color.black.opacity(0.24)

        // 10. Cadenza — Stage Light Pillars
        case .folia(.cadenza):
            Color(red: 0.055, green: 0.06, blue: 0.09)
            HStack(spacing: 14) {
                ForEach(0..<7, id: \.self) { i in
                    LinearGradient(
                        colors: [
                            (i % 2 == 0 ? colors.primary : colors.secondary).opacity(i == 3 ? 0.55 : 0.25),
                            .clear,
                            (i % 2 == 0 ? colors.secondary : colors.primary).opacity(0.22),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .blur(radius: 8)
            Color.black.opacity(0.30)

        // 11. Partita — Musical Staff Lines & Soft Accent Glow
        case .folia(.partita):
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.08, blue: 0.12), colors.primary.opacity(0.45), Color(red: 0.05, green: 0.06, blue: 0.09)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Canvas { ctx, size in
                let baseY = size.height * 0.58
                var staff = Path()
                for i in 0..<5 {
                    let y = baseY + CGFloat(i) * 14
                    staff.move(to: CGPoint(x: 0, y: y))
                    staff.addLine(to: CGPoint(x: size.width, y: y))
                }
                ctx.stroke(staff, with: .color(.white.opacity(0.08)), lineWidth: 0.8)
            }

        // 12. Fume — Editorial Fine-Art Letterpress Parchment
        case .folia(.fume):
            LinearGradient(
                colors: [Color(red: 0.965, green: 0.945, blue: 0.905), Color(red: 0.935, green: 0.905, blue: 0.855)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [colors.primary.opacity(0.14), .clear],
                center: .bottomTrailing,
                startRadius: 10,
                endRadius: 260
            )
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.black.opacity(0.12), lineWidth: 0.8)
                .padding(10)

        // 13. Tilt — Kinetic Diagonal Slash Tension
        case .folia(.tilt):
            Color(red: 0.065, green: 0.07, blue: 0.10)
            GeometryReader { geo in
                Path { p in
                    p.move(to: CGPoint(x: -20, y: geo.size.height * 0.25))
                    p.addLine(to: CGPoint(x: geo.size.width + 20, y: geo.size.height * 0.05))
                    p.addLine(to: CGPoint(x: geo.size.width + 20, y: geo.size.height * 0.78))
                    p.addLine(to: CGPoint(x: -20, y: geo.size.height * 0.94))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [colors.primary.opacity(0.72), colors.secondary.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            Color.black.opacity(0.28)

        // 14. Claddagh — 3D Tilted Elliptical Orbital Rings
        case .folia(.claddagh):
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.05, blue: 0.11), Color(red: 0.09, green: 0.06, blue: 0.15)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Ellipse()
                        .stroke(
                            LinearGradient(
                                colors: [colors.primary.opacity(0.65), .white.opacity(0.25), colors.secondary.opacity(0.55)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: i == 1 ? 1.5 : 0.9
                        )
                        .frame(width: CGFloat(280 + i * 44), height: CGFloat(104 + i * 24))
                        .rotationEffect(.degrees(Double(-16 + i * 9)))
                }
            }
            .opacity(0.85)

        // 15. Monet — Impressionist Oil-Painting Palette Blobs
        case .folia(.monet):
            LinearGradient(
                colors: [colors.primary.opacity(0.82), colors.secondary.opacity(0.78), Color(red: 0.16, green: 0.15, blue: 0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(colors.secondary.opacity(0.68))
                .frame(width: 240, height: 240)
                .blur(radius: 36)
                .offset(x: 110, y: -80)
            Circle()
                .fill(colors.primary.opacity(0.72))
                .frame(width: 220, height: 220)
                .blur(radius: 34)
                .offset(x: -110, y: 120)
            Color.black.opacity(0.22)

        // 16. Pendolo — Precision Mechanical Watch Dial & Ticks
        case .folia(.pendolo):
            LinearGradient(
                colors: [Color(red: 0.075, green: 0.07, blue: 0.065), Color(red: 0.04, green: 0.04, blue: 0.045)],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { ctx, size in
                let center = CGPoint(x: size.width * 0.86, y: size.height * 0.24)
                let radius: CGFloat = 135
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                    with: .color(Color(red: 0.85, green: 0.72, blue: 0.45).opacity(0.28)),
                    lineWidth: 1.2
                )
                for i in 0..<36 {
                    let angle = (Double(i) / 36.0) * Double.pi * 2
                    let len: CGFloat = i % 3 == 0 ? 12 : 6
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + cos(angle) * (radius - len), y: center.y + sin(angle) * (radius - len)))
                    tick.addLine(to: CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
                    ctx.stroke(tick, with: .color(Color(red: 0.88, green: 0.76, blue: 0.50).opacity(i % 3 == 0 ? 0.42 : 0.20)), lineWidth: 1)
                }
            }
            RadialGradient(colors: [colors.primary.opacity(0.24), .clear], center: .bottomLeading, startRadius: 8, endRadius: 260)

        // 17. Cappella — Soft Conversational Ambient Stage
        case .folia(.cappella):
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.085, blue: 0.13), colors.primary.opacity(0.55), Color(red: 0.06, green: 0.065, blue: 0.10)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Color.black.opacity(0.32)

        // 18. Diorama — 3D Vanishing Perspective Corridor
        case .folia(.diorama):
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.05, blue: 0.12), colors.primary.opacity(0.55), Color(red: 0.03, green: 0.035, blue: 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { ctx, size in
                let vp = CGPoint(x: size.width * 0.5, y: size.height * 0.44)
                var rays = Path()
                for i in 0...8 {
                    let x = size.width * CGFloat(i) / 8.0
                    rays.move(to: vp)
                    rays.addLine(to: CGPoint(x: x, y: size.height))
                    rays.move(to: vp)
                    rays.addLine(to: CGPoint(x: x, y: 0))
                }
                ctx.stroke(rays, with: .color(.white.opacity(0.09)), lineWidth: 0.8)

                for depth in [0.16, 0.34, 0.58, 0.84] {
                    let w = size.width * depth
                    let h = size.height * depth
                    let rect = CGRect(x: vp.x - w / 2, y: vp.y - h / 2, width: w, height: h)
                    ctx.stroke(Path(rect), with: .color(.white.opacity(0.11)), lineWidth: 0.8)
                }
            }
            RadialGradient(
                colors: [colors.secondary.opacity(0.45), .clear],
                center: UnitPoint(x: 0.5, y: 0.44),
                startRadius: 2,
                endRadius: 190
            )

        // 19. Still — Minimalist Zen Museum Frame
        case .folia(.still):
            LinearGradient(
                colors: [Color(red: 0.09, green: 0.095, blue: 0.11), Color(red: 0.065, green: 0.07, blue: 0.085)],
                startPoint: .top,
                endPoint: .bottom
            )
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
                .padding(11)
        }
    }

    // MARK: - Render & Export

    @MainActor
    private func prepareExportImage() async {
        guard !selectedLines.isEmpty else {
            rendered = nil
            return
        }
        isCapturingExport = true
        defer { isCapturingExport = false }
        if let snapshot = await stageCapture.captureSnapshot(targetWidth: cardWidth * 2.5) {
            let exportView = compositedFoliaPoster(mode: selectedFoliaMode, snapshot: snapshot)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: exportView)
            renderer.scale = 3
            #if os(iOS)
            rendered = renderer.uiImage
            #else
            rendered = renderer.nsImage
            #endif
            let pxW = Int(cardWidth * 3)
            let pxH = Int(foliaCardTotalHeight * 3)
            status = rendered == nil ? "生成失败，请稍后重试" : "已捕获原版 Folia 舞台原画 · \(pxW) × \(pxH) PNG"
            return
        }
        generateFallback()
    }

    @MainActor
    private func generateFallback() {
        guard !selectedLines.isEmpty else {
            rendered = nil
            return
        }
        let exportView = poster
            .environment(\.colorScheme, theme.isLightCard ? .light : .dark)
        let renderer = ImageRenderer(content: exportView)
        renderer.scale = 3
        #if os(iOS)
        rendered = renderer.uiImage
        #else
        rendered = renderer.nsImage
        #endif
        let pxW = Int(cardWidth * 3)
        let pxH = Int(cardHeight * 3)
        status = rendered == nil ? "生成失败，请减少选句后重试" : "高清卡片已就绪 · \(pxW) × \(pxH) PNG"
    }

    private func copy() {
        guard let rendered else { return }
        #if os(iOS)
        UIPasteboard.general.image = rendered
        status = "已复制图片到剪贴板"
        ToastCenter.shared.show("歌词卡片已复制")
        #else
        NSPasteboard.general.clearContents()
        let ok = NSPasteboard.general.writeObjects([rendered])
        status = ok ? "已复制图片到剪贴板" : "复制失败"
        if ok { ToastCenter.shared.show("歌词卡片已复制") }
        #endif
    }

    private func save() {
        guard let rendered else { return }
        #if os(iOS)
        guard let data = rendered.pngData() else { status = "PNG 编码失败"; return }
        Task { @MainActor in
            let grant = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard grant == .authorized || grant == .limited else {
                status = "请在系统设置中允许 Coda 添加照片"
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
                status = "已保存到系统相册"
                ToastCenter.shared.show("歌词卡片已保存到相册")
            } catch {
                status = "保存失败，请检查相册权限与剩余空间"
            }
        }
        #else
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let safeName = excerpt.track.name.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(safeName)-歌词卡片.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = rendered.tiffRepresentation,
              let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
            status = "PNG 编码失败"
            return
        }
        do {
            try png.write(to: url, options: .atomic)
            status = "已保存 PNG：\(url.lastPathComponent)"
            ToastCenter.shared.show("歌词卡片已保存")
        } catch {
            status = "保存失败，请确认目录可写"
        }
        #endif
    }
}

// MARK: - Enlarged High-Resolution Share Preview Sheet

/// Displays the full crisp rendered lyric card enlarged on a clean stage BEFORE invoking the
/// system share sheet so users can inspect every detail and choose where to share or save.
private struct LyricShareExpandedPreviewSheet: View {
    let trackName: String
    let themeName: String
    let image: PlatformImage
    let onSave: () -> Void
    let onCopy: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.055, green: 0.06, blue: 0.08).ignoresSafeArea()

                VStack(spacing: 16) {
                    ScrollView([.vertical], showsIndicators: false) {
                        VStack(spacing: 12) {
                            Image(platformImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .shadow(color: .black.opacity(0.55), radius: 26, y: 12)
                                .padding(.horizontal, 18)
                                .padding(.top, 12)

                            Text("\(themeName) · 高清 3× PNG")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.56))
                        }
                    }

                    VStack(spacing: 10) {
                        ShareLink(
                            item: Image(platformImage: image),
                            preview: SharePreview("\(trackName) · 歌词卡片", image: Image(platformImage: image))
                        ) {
                            Label("选择分享到微信 / 其他应用", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)

                        HStack(spacing: 10) {
                            Button {
                                onSave()
                            } label: {
                                #if os(iOS)
                                Label("保存到相册", systemImage: "square.and.arrow.down")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                #else
                                Label("保存为 PNG", systemImage: "square.and.arrow.down")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                #endif
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)

                            Button {
                                onCopy()
                            } label: {
                                Label("复制图片", systemImage: "doc.on.doc")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("预览与分享")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回编辑") { dismiss() }
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .preferredColorScheme(.dark)
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 620, idealHeight: 700)
        #endif
    }
}
