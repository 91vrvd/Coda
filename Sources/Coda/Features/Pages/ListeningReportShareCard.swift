import SwiftUI
#if os(iOS)
import Photos
import UIKit
#elseif os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

/// Renders the report as a portrait card image with an editable custom signature,
/// and offers share, copy, Photos save (iOS), and PNG export (macOS).
struct ListeningReportShareSheet: View {
    let report: ListeningReport
    let label: String
    let palette: ArtworkColors
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = SettingsManager.shared
    @State private var rendered: PlatformImage?
    @State private var cachedImages: [URL: PlatformImage]?
    @State private var saveStatus: String = ""

    private var activeAuthorName: String {
        settings.effectiveReportPosterAuthorName
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.component) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("自定义海报署名", systemImage: "signature")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if activeAuthorName != AppAboutInfo.customAccountHandle {
                                Button("恢复 \(AppAboutInfo.customAccountHandle)") {
                                    settings.reportPosterAuthorName = AppAboutInfo.customAccountHandle
                                }
                                .font(.caption.weight(.medium))
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        TextField("输入你的署名（默认 \(AppAboutInfo.customAccountHandle)）", text: $settings.reportPosterAuthorName)
                            .textFieldStyle(.roundedBorder)
                    }
                    .frame(maxWidth: 340)

                    Group {
                        if let rendered {
                            Image(platformImage: rendered)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
                        } else {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(.quaternary.opacity(0.5))
                                .aspectRatio(ListeningReportShareCard.size.width / ListeningReportShareCard.size.height,
                                             contentMode: .fit)
                                .overlay(ProgressView())
                        }
                    }
                    .frame(maxWidth: 340)

                    if let rendered {
                        actions(for: rendered)
                    }

                    if !saveStatus.isEmpty {
                        Text(saveStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(Theme.Spacing.group)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("分享听歌报告")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 820)
        #endif
        .task(id: activeAuthorName) {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            rendered = await render(authorName: activeAuthorName)
        }
    }

    @ViewBuilder
    private func actions(for image: PlatformImage) -> some View {
        let picture = Image(platformImage: image)
        VStack(spacing: 10) {
            HStack(spacing: Theme.Spacing.control) {
                #if os(iOS)
                Button { saveToPhotos(image) } label: {
                    Label("保存相册", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule().fill(Theme.accent))
                        .foregroundStyle(.white)
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                #else
                Button { save(image) } label: {
                    Label("保存 PNG", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule().fill(Theme.accent))
                        .foregroundStyle(.white)
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                #endif

                Button { copyToPasteboard(image) } label: {
                    Label("复制", systemImage: "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                        .background(Capsule().fill(.quaternary))
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)

                ShareLink(item: picture, preview: SharePreview(String(localized: "\(activeAuthorName)的听歌报告 · \(label)"), image: picture)) {
                    Label("分享", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                        .background(Capsule().fill(.quaternary))
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
            }
        }
        .frame(maxWidth: 340)
    }

    /// Artwork is fetched once and cached for fast re-renders when the user edits their custom name.
    private func render(authorName: String) async -> PlatformImage? {
        let images: [URL: PlatformImage]
        if let cachedImages {
            images = cachedImages
        } else {
            var urls = report.songs.prefix(5).compactMap { $0.track.album.picUrl?.resizedImageURL(240) }
            urls += report.artists.prefix(3).compactMap { $0.coverURL?.resizedImageURL(240) }
            struct FetchedArtwork: @unchecked Sendable { let url: URL; let image: PlatformImage? }
            var loaded: [URL: PlatformImage] = [:]
            await withTaskGroup(of: FetchedArtwork.self) { group in
                for url in Set(urls) { group.addTask { FetchedArtwork(url: url, image: await ImageCache.shared.image(for: url)) } }
                for await item in group { loaded[item.url] = item.image }
            }
            cachedImages = loaded
            images = loaded
        }
        let card = ListeningReportShareCard(
            report: report,
            label: label,
            palette: palette,
            images: images,
            authorName: authorName
        )
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        #if os(macOS)
        return renderer.nsImage
        #else
        return renderer.uiImage
        #endif
    }

    private func copyToPasteboard(_ image: PlatformImage) {
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        #else
        UIPasteboard.general.image = image
        #endif
        saveStatus = "已复制高清海报到剪贴板"
        ToastCenter.shared.show("已复制听歌报告海报")
    }

    #if os(iOS)
    private func saveToPhotos(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    saveStatus = "请在系统设置中允许访问相册，或点「分享」保存"
                    return
                }
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                saveStatus = "已保存到系统相册"
                ToastCenter.shared.show("听歌报告已保存到相册")
            }
        }
    }
    #endif

    #if os(macOS)
    private func save(_ image: NSImage) {
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        let safeAuthor = activeAuthorName.replacingOccurrences(of: "/", with: "-")
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(safeAuthor)-听歌报告-\(label).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url, options: .atomic)
            saveStatus = "已保存：\(url.lastPathComponent)"
            ToastCenter.shared.show("已保存听歌报告海报")
        } catch {
            ToastCenter.shared.show(error.localizedDescription)
        }
    }
    #endif
}

/// The fixed-size card that becomes the shared picture. Everything it draws must
/// be ready up front: no materials, no async images.
struct ListeningReportShareCard: View {
    static let size = CGSize(width: 360, height: 640)

    let report: ListeningReport
    let label: String
    let palette: ArtworkColors
    let images: [URL: PlatformImage]
    var authorName: String = SettingsManager.shared.effectiveReportPosterAuthorName

    private func image(_ string: String?) -> PlatformImage? {
        string?.resizedImageURL(240).flatMap { images[$0] }
    }

    private var brandName: String {
        let trimmed = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AppAboutInfo.customAccountHandle : trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(brandName.uppercased())
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .tracking(3)
                Spacer()
                Text(label)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("我的听歌报告")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(report.minutes)")
                        .font(.system(size: 60, weight: .heavy, design: .rounded))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("分钟")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                HStack(spacing: 14) {
                    stat(report.plays, "次播放")
                    stat(report.songCount, "首歌")
                    stat(report.artistCount, "位歌手")
                    stat(report.activeDays, "天")
                }
                if report.longestStreak > 1 {
                    Text("最长连续听歌 \(report.longestStreak) 天")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                        .padding(.top, 2)
                }
            }

            if let top = report.songs.first {
                HStack(spacing: 14) {
                    cover(image(top.track.album.picUrl), size: 84, radius: 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("最爱单曲")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                        Text(top.track.name)
                            .font(.system(size: 19, weight: .bold))
                            .lineLimit(2)
                        Text(top.track.artistNames)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                        Text("听了 \(top.plays) 次")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("TOP 歌曲")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.6))
                ForEach(Array(report.songs.dropFirst().prefix(4).enumerated()), id: \.element.id) { index, song in
                    HStack(spacing: 10) {
                        Text("\(index + 2)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .frame(width: 18)
                            .foregroundStyle(.white.opacity(0.7))
                        cover(image(song.track.album.picUrl), size: 34, radius: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(song.track.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(song.track.artistNames).font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text("\(song.plays) 次")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }

            if !report.artists.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("最爱歌手")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.6))
                    HStack(spacing: 12) {
                        ForEach(report.artists.prefix(3)) { artist in
                            HStack(spacing: 6) {
                                cover(image(artist.coverURL), size: 26, radius: 13)
                                Text(artist.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .bottom) {
                if let type = report.listenerType {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(type.title).font(.system(size: 15, weight: .bold))
                        Text(type.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(AppAboutInfo.fixedGitHubWatermark)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                    Text("由 \(brandName) 本地生成")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(26)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        // Square corners: chat apps fill transparent corners with black.
        .background {
            ReportGradient(palette: palette, coverImage: image(report.songs.first?.track.album.picUrl))
        }
        .clipped()
    }

    private func stat(_ value: Int, _ title: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("\(value)").font(.system(size: 15, weight: .bold, design: .rounded))
            Text(title).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
        }
    }

    private func cover(_ image: PlatformImage?, size: CGFloat, radius: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(.white.opacity(0.15))
            if let image {
                Image(platformImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
