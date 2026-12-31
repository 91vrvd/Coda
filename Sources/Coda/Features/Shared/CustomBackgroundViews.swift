import Combine
import SwiftUI
#if os(iOS)
import PhotosUI
import UIKit
#else
import AppKit
import UniformTypeIdentifiers
#endif

// MARK: - Settings Page

struct CustomBackgroundSettingsPage: View {
    @ObservedObject private var store = CustomBackgroundStore.shared
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @State private var pickerItem: PhotosPickerItem?
    @State private var pendingCropImage: CropRequest?
    @State private var isLoadingPhoto = false

    private struct CropRequest: Identifiable {
        let id = UUID()
        let image: UIImage
        let isNewImage: Bool
    }
    #endif

    var body: some View {
        SettingsPageForm {
            Section {
                Toggle("启用自定义背景", isOn: $store.enabled)
                    .tint(Theme.accent)
            } footer: {
                Text("浅色与深色模式共用一张图片，默认关闭；未选图片时保持系统底色，不会黑屏。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Section("背景图片") {
                if let preview = store.renderedImage ?? store.rawImage {
                    HStack {
                        Spacer()
                        previewImage(preview)
                            .frame(maxWidth: 260, maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                            )
                            .opacity(store.enabled ? max(0.15, store.opacity) : 0.65)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }

                #if os(iOS)
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    HStack {
                        Label(store.hasImage ? "更换背景图片" : "从相册选择图片", systemImage: "photo.on.rectangle.angled")
                        Spacer()
                        if isLoadingPhoto {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .onChange(of: pickerItem) { item in
                    guard let item else { return }
                    isLoadingPhoto = true
                    Task {
                        defer {
                            isLoadingPhoto = false
                            pickerItem = nil
                        }
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let image = UIImage(data: data) {
                            pendingCropImage = CropRequest(image: image, isNewImage: true)
                        } else {
                            ToastCenter.shared.show("无法读取所选图片")
                        }
                    }
                }

                if let existing = store.rawImage {
                    Button {
                        pendingCropImage = CropRequest(image: existing, isNewImage: false)
                    } label: {
                        Label("调整图片位置与缩放", systemImage: "crop")
                    }

                    Button {
                        store.beginHomeAdjust()
                        dismiss()
                        NotificationCenter.default.post(name: .codaDismissSettingsForBackgroundAdjust, object: nil)
                    } label: {
                        Label("在主页实时调整透明度与模糊", systemImage: "slider.horizontal.below.rectangle")
                    }
                }
                #else
                Button {
                    pickImageOnMac()
                } label: {
                    Label(store.hasImage ? "更换背景图片…" : "选择背景图片…", systemImage: "photo.on.rectangle.angled")
                }
                #endif

                if store.hasImage {
                    Button(role: .destructive) {
                        store.clearImage()
                        ToastCenter.shared.show("已清除自定义背景")
                    } label: {
                        Label("清除背景图片", systemImage: "trash")
                    }
                }
            }

            if store.hasImage {
                Section("显示效果") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("图片透明度")
                            Spacer()
                            Text("\(Int((store.opacity * 100).rounded()))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $store.opacity, in: CustomBackgroundStore.opacityRange, step: 0.01)
                            .tint(Theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("高斯模糊")
                            Spacer()
                            Text(String(format: "%.0f", store.blurRadius))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $store.blurRadius, in: CustomBackgroundStore.blurRange, step: 1.0)
                            .tint(Theme.accent)
                    }
                }
            }

            Section {
                Text("文字颜色跟随 Coda 设置里的深浅设置，自行调整。")
                    .font(Theme.Typography.caption.weight(.medium))
                    .foregroundStyle(.red)
                #if os(iOS)
                Text("iPhone 仅在竖屏生效，横屏自动恢复系统原样；设置页与播放页保持不透明。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                #endif
            }
        }
        .navigationTitle("自定义背景")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $pendingCropImage) { req in
            CustomBackgroundCropSheet(image: req.image, isNewImage: req.isNewImage) {
                pendingCropImage = nil
            }
            .ignoresSafeArea()
        }
        #endif
    }

    @ViewBuilder
    private func previewImage(_ image: PlatformImage) -> some View {
        #if os(iOS)
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
        #else
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
        #endif
    }

    #if os(macOS)
    private func pickImageOnMac() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "选择自定义背景图片"
        if panel.runModal() == .OK, let url = panel.url,
           let img = NSImage(contentsOf: url) {
            store.saveImage(img)
        }
    }
    #endif
}

// MARK: - iOS Wallpaper Host, Cropper & Home Floating Panel

#if os(iOS)
/// Installs the custom background wallpaper behind the window's root view controller and clears
/// opaque system base backgrounds ONLY outside presented sheets/modals (so Settings and Now
/// Playing remain fully opaque). Restores original colors when inactive or in iPhone landscape.
struct CustomBackgroundWindowHost: UIViewRepresentable {
    let isPhoneLandscape: Bool
    @ObservedObject private var store = CustomBackgroundStore.shared

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        let active = store.isActive && !isPhoneLandscape
        context.coordinator.update(
            window: uiView.window,
            active: active,
            image: store.renderedImage ?? store.rawImage,
            opacity: CGFloat(store.opacity),
            scale: store.scale,
            centerX: store.centerX,
            centerY: store.centerY,
            revision: store.imageRevision
        )
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.reattachIfNeeded(window: window)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            coordinator?.scheduleReapply(window: window)
        }
    }

    @MainActor
    final class Coordinator {
        private final class OriginalColors: NSObject {
            let bg: UIColor?
            let layerBg: CGColor?
            init(bg: UIColor?, layerBg: CGColor?) {
                self.bg = bg
                self.layerBg = layerBg
            }
        }

        private weak var attachedWindow: UIWindow?
        private var backdropView: UIImageView?
        private var originalWindowColor: UIColor?
        private var clearedViews = NSMapTable<UIView, OriginalColors>.weakToStrongObjects()
        private var isCurrentlyActive = false
        private var lastApplyTime: CFAbsoluteTime = 0
        private var applyScheduled = false

        private var lastImage: UIImage?
        private var lastOpacity: CGFloat = 0.85
        private var lastScale: Double = 1.0
        private var lastCenterX: Double = 0.5
        private var lastCenterY: Double = 0.5
        private var settleTask: Task<Void, Never>?
        private var cancellables: Set<AnyCancellable> = []

        init() {
            let store = CustomBackgroundStore.shared
            // Opacity slider updates ONLY the image layer alpha — zero view tree traversal!
            store.$opacity
                .removeDuplicates()
                .sink { [weak self] newOpacity in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.lastOpacity = CGFloat(newOpacity)
                        if self.isCurrentlyActive {
                            self.backdropView?.alpha = self.lastOpacity
                        }
                    }
                }
                .store(in: &cancellables)

            Publishers.Merge(
                store.$enabled.map { _ in () }.eraseToAnyPublisher(),
                store.$imageRevision.map { _ in () }.eraseToAnyPublisher()
            )
            .sink { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.isCurrentlyActive else { return }
                    self.scheduleImmediateDoublePass()
                }
            }
            .store(in: &cancellables)
        }

        func reattachIfNeeded(window: UIWindow?) {
            guard let window else { return }
            if attachedWindow !== window {
                restoreAll()
                attachedWindow = window
            }
            if isCurrentlyActive {
                scheduleImmediateDoublePass()
            }
        }

        func update(
            window: UIWindow?,
            active: Bool,
            image: UIImage?,
            opacity: CGFloat,
            scale: Double,
            centerX: Double,
            centerY: Double,
            revision: Int
        ) {
            if let window, attachedWindow !== window {
                restoreAll()
                attachedWindow = window
            }
            lastImage = image
            lastOpacity = opacity
            lastScale = scale
            lastCenterX = centerX
            lastCenterY = centerY
            let wasActive = isCurrentlyActive
            isCurrentlyActive = active

            if active {
                applyNow()
            } else if wasActive {
                restoreAll()
            }
        }

        private func scheduleImmediateDoublePass() {
            applyNow()
            settleTask?.cancel()
            settleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled, let self, self.isCurrentlyActive else { return }
                self.applyNow()
            }
        }

        func scheduleReapply(window: UIWindow?) {
            guard isCurrentlyActive else { return }
            if let window, attachedWindow !== window { attachedWindow = window }
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastApplyTime > 0.14 {
                applyNow()
                return
            }
            guard !applyScheduled else { return }
            applyScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                guard let self else { return }
                self.applyScheduled = false
                if self.isCurrentlyActive {
                    self.applyNow()
                }
            }
        }

        private func stopPeriodicPass() {
            settleTask?.cancel()
            settleTask = nil
        }

        private func applyNow() {
            guard let window = attachedWindow, let image = lastImage else { return }
            lastApplyTime = CFAbsoluteTimeGetCurrent()

            if originalWindowColor == nil {
                originalWindowColor = window.backgroundColor ?? .systemBackground
            }
            window.backgroundColor = .systemBackground

            let bgView: UIImageView
            if let existing = backdropView, existing.superview === window {
                bgView = existing
            } else {
                let iv = UIImageView()
                iv.isUserInteractionEnabled = false
                iv.contentMode = .scaleAspectFill
                iv.clipsToBounds = true
                iv.tag = 0xC0DA_B626
                window.insertSubview(iv, at: 0)
                backdropView = iv
                bgView = iv
            }

            if bgView.image !== image {
                bgView.image = image
            }
            bgView.alpha = lastOpacity
            bgView.frame = CustomBackgroundStore.imageFrame(
                imageSize: image.size,
                viewportSize: window.bounds.size,
                scale: lastScale,
                centerX: lastCenterX,
                centerY: lastCenterY
            )
            bgView.isHidden = false
            window.sendSubviewToBack(bgView)

            guard let rootVC = window.rootViewController else { return }
            var presentedRoots: [UIView] = []
            var presentedSet = Set<ObjectIdentifier>()
            var vc = rootVC.presentedViewController
            while let current = vc {
                if let view = current.viewIfLoaded {
                    presentedRoots.append(view)
                    presentedSet.insert(ObjectIdentifier(view))
                }
                vc = current.presentedViewController
            }
            collectPresentedViews(from: rootVC, into: &presentedRoots, set: &presentedSet)

            // Restore anything previously cleared inside now-presented modals/sheets
            // (Settings, NowPlaying, ListenTogether, Cinema stay 100% opaque).
            if !presentedRoots.isEmpty {
                let keys = clearedViews.keyEnumerator().allObjects.compactMap { $0 as? UIView }
                for view in keys {
                    let insidePresented = presentedRoots.contains { root in
                        view === root || view.isDescendant(of: root)
                    }
                    guard insidePresented, let orig = clearedViews.object(forKey: view) else { continue }
                    view.backgroundColor = orig.bg
                    view.layer.backgroundColor = orig.layerBg
                    clearedViews.removeObject(forKey: view)
                }
            }

            // Iterative walk over window.subviews matching CodaTweak v2.6:
            // clears BOTH view.backgroundColor AND view.layer.backgroundColor on page-sized
            // bases, scroll views, root containers, and opaque nav/tab bar backing layers.
            let winSize = window.bounds.size
            let trait = window.traitCollection
            var visited = 0
            var stack: [UIView] = Array(window.subviews)
            while let view = stack.popLast(), visited < 6000 {
                if view === bgView { continue }
                if presentedSet.contains(ObjectIdentifier(view)) { continue }
                visited += 1
                let cls = NSStringFromClass(type(of: view))
                if view is UIToolbar ||
                    view is UITableViewCell ||
                    view is UICollectionViewCell ||
                    view is UIControl ||
                    view is UILabel ||
                    cls.contains("Alert") {
                    continue
                }
                if cls.contains("UITransitionView") &&
                    view.subviews.contains(where: { presentedSet.contains(ObjectIdentifier($0)) }) {
                    continue
                }

                let frame = view.frame
                let pageSized = frame.width >= winSize.width * 0.85 && frame.height >= 80
                let isScroll = (view is UIScrollView) && frame.width >= winSize.width * 0.85
                let isRoot = (view === rootVC.view) || (view.superview === window)
                let isBar = (view is UINavigationBar) ||
                    (view is UITabBar) ||
                    (view.superview is UINavigationBar) ||
                    (view.superview is UITabBar)

                if pageSized || isScroll || isRoot || isBar {
                    let bg = view.backgroundColor
                    let layerBgColor: UIColor? = view.layer.backgroundColor.map { UIColor(cgColor: $0) }
                    let clearBg = bg.map { Self.isOpaqueSystemBaseColor($0, traitCollection: trait) } ?? false
                    let clearLayer = layerBgColor.map { Self.isOpaqueSystemBaseColor($0, traitCollection: trait) } ?? false
                    if (clearBg || clearLayer) && clearedViews.object(forKey: view) == nil {
                        clearedViews.setObject(OriginalColors(bg: bg, layerBg: view.layer.backgroundColor), forKey: view)
                    }
                    if clearBg { view.backgroundColor = .clear }
                    if clearLayer { view.layer.backgroundColor = nil }
                }

                for sub in view.subviews {
                    stack.append(sub)
                }
            }
        }

        private func collectPresentedViews(from vc: UIViewController, into list: inout [UIView], set: inout Set<ObjectIdentifier>) {
            if let presented = vc.presentedViewController {
                if let view = presented.viewIfLoaded {
                    let id = ObjectIdentifier(view)
                    if set.insert(id).inserted { list.append(view) }
                }
                collectPresentedViews(from: presented, into: &list, set: &set)
            }
            for child in vc.children {
                collectPresentedViews(from: child, into: &list, set: &set)
            }
        }

        private func restoreAll() {
            stopPeriodicPass()
            backdropView?.image = nil
            backdropView?.removeFromSuperview()
            backdropView = nil
            lastImage = nil
            if let window = attachedWindow, let orig = originalWindowColor {
                window.backgroundColor = orig
                originalWindowColor = nil
            }
            let enumerator = clearedViews.keyEnumerator()
            while let key = enumerator.nextObject() as? UIView {
                if let original = clearedViews.object(forKey: key) {
                    key.backgroundColor = original.bg
                    key.layer.backgroundColor = original.layerBg
                }
            }
            clearedViews.removeAllObjects()
        }

        private static func isOpaqueSystemBaseColor(_ color: UIColor, traitCollection: UITraitCollection) -> Bool {
            let resolved = color.resolvedColor(with: traitCollection)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
            guard a > 0.94 else { return false }
            let spread = max(r, g, b) - min(r, g, b)
            guard spread < 0.06 else { return false }
            return r > 0.90 || r < 0.14
        }

        deinit {
            settleTask?.cancel()
        }
    }
}

/// Floating live-adjust panel rendered over Home/Library when tweaking opacity & Gaussian blur.
struct CustomBackgroundFloatingAdjustPanel: View {
    @ObservedObject private var store = CustomBackgroundStore.shared

    var body: some View {
        if store.isHomeAdjusting {
            VStack(spacing: 12) {
                HStack {
                    Text("实时预览背景")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("取消") {
                        withAnimation(.easeOut(duration: 0.2)) {
                            store.cancelHomeAdjust()
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    Button("完成") {
                        withAnimation(.easeOut(duration: 0.2)) {
                            store.commitHomeAdjust()
                        }
                        ToastCenter.shared.show("已保存背景透明度与模糊度")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                }

                VStack(spacing: 8) {
                    HStack {
                        Text("透明度")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 54, alignment: .leading)
                        Slider(value: $store.opacity, in: CustomBackgroundStore.opacityRange, step: 0.01)
                            .tint(Theme.accent)
                        Text("\(Int((store.opacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                    HStack {
                        Text("模糊度")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 54, alignment: .leading)
                        Slider(value: $store.blurRadius, in: CustomBackgroundStore.blurRange, step: 1.0)
                            .tint(Theme.accent)
                        Text(String(format: "%.0f", store.blurRadius))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.22), radius: 18, y: 6)
            .padding(.horizontal, 14)
            .padding(.bottom, 96)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(90)
        }
    }
}

/// Wallpaper-style pinch-to-zoom & drag-to-position cropper matching CodaTweak v2.6.
struct CustomBackgroundCropSheet: UIViewControllerRepresentable {
    let image: UIImage
    let isNewImage: Bool
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> CropViewController {
        let vc = CropViewController()
        vc.image = image
        vc.isNewImage = isNewImage
        vc.onFinish = onFinish
        return vc
    }

    func updateUIViewController(_ uiViewController: CropViewController, context: Context) {}

    final class CropViewController: UIViewController, UIScrollViewDelegate {
        var image: UIImage!
        var isNewImage = true
        var onFinish: (() -> Void)?

        private var scrollView: UIScrollView!
        private var imageView: UIImageView!
        private var fillZoom: CGFloat = 0

        override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black

            scrollView = UIScrollView(frame: view.bounds)
            scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            scrollView.delegate = self
            scrollView.showsHorizontalScrollIndicator = false
            scrollView.showsVerticalScrollIndicator = false
            scrollView.bounces = false
            scrollView.bouncesZoom = false
            scrollView.contentInsetAdjustmentBehavior = .never
            view.addSubview(scrollView)

            imageView = UIImageView(image: image)
            imageView.frame = CGRect(origin: .zero, size: image.size)
            scrollView.contentSize = image.size
            scrollView.addSubview(imageView)

            let bar = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
            bar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(bar)

            let cancel = UIButton(type: .system)
            cancel.setTitle("取消", for: .normal)
            cancel.setTitleColor(.white, for: .normal)
            cancel.titleLabel?.font = .systemFont(ofSize: 17)
            cancel.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
            cancel.translatesAutoresizingMaskIntoConstraints = false
            bar.contentView.addSubview(cancel)

            let confirm = UIButton(type: .system)
            confirm.setTitle("确定", for: .normal)
            confirm.setTitleColor(.white, for: .normal)
            confirm.titleLabel?.font = .boldSystemFont(ofSize: 17)
            confirm.addTarget(self, action: #selector(confirmTapped), for: .touchUpInside)
            confirm.translatesAutoresizingMaskIntoConstraints = false
            bar.contentView.addSubview(confirm)

            let title = UILabel()
            title.text = "调整图片"
            title.textColor = .white
            title.font = .systemFont(ofSize: 17, weight: .semibold)
            title.textAlignment = .center
            title.translatesAutoresizingMaskIntoConstraints = false
            bar.contentView.addSubview(title)

            let hint = UILabel()
            hint.text = "双指缩放，单指拖动位置"
            hint.textColor = UIColor.white.withAlphaComponent(0.85)
            hint.font = .systemFont(ofSize: 14)
            hint.textAlignment = .center
            hint.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(hint)

            NSLayoutConstraint.activate([
                bar.topAnchor.constraint(equalTo: view.topAnchor),
                bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 52),
                cancel.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 16),
                cancel.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor, constant: -12),
                confirm.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -16),
                confirm.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor, constant: -12),
                title.centerXAnchor.constraint(equalTo: bar.contentView.centerXAnchor),
                title.centerYAnchor.constraint(equalTo: cancel.centerYAnchor),
                hint.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                hint.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            ])
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            guard fillZoom == 0 else { return }
            let screen = view.bounds.size
            let img = image.size
            guard screen.width > 0, img.width > 0, img.height > 0 else { return }
            let overscan = CustomBackgroundStore.overscan
            fillZoom = max(
                (screen.width + overscan * 2.0) / img.width,
                (screen.height + overscan * 2.0) / img.height
            )
            scrollView.minimumZoomScale = fillZoom
            scrollView.maximumZoomScale = fillZoom * 4.0
            let store = CustomBackgroundStore.shared
            let scale = isNewImage ? 1.0 : max(store.scale, 1.0)
            let cx = isNewImage ? 0.5 : store.centerX
            let cy = isNewImage ? 0.5 : store.centerY
            let zoom = fillZoom * CGFloat(scale)
            scrollView.zoomScale = zoom
            let rawOffset = CGPoint(
                x: CGFloat(cx) * img.width * zoom - screen.width / 2.0,
                y: CGFloat(cy) * img.height * zoom - screen.height / 2.0
            )
            scrollView.contentOffset = clampedOffset(rawOffset, zoom: zoom)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        private func clampedOffset(_ offset: CGPoint, zoom: CGFloat) -> CGPoint {
            let screen = view.bounds.size
            let img = image.size
            guard zoom > 0, img.width > 0, img.height > 0 else { return offset }
            let overscan = CustomBackgroundStore.overscan
            let minX = overscan / zoom
            let maxX = img.width - (screen.width + overscan) / zoom
            let minY = overscan / zoom
            let maxY = img.height - (screen.height + overscan) / zoom
            let outX = (maxX >= minX) ? min(max(offset.x, minX), maxX) : (minX + maxX) / 2.0
            let outY = (maxY >= minY) ? min(max(offset.y, minY), maxY) : (minY + maxY) / 2.0
            return CGPoint(x: outX, y: outY)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard fillZoom > 0 else { return }
            let clamped = clampedOffset(scrollView.contentOffset, zoom: scrollView.zoomScale)
            if clamped != scrollView.contentOffset {
                scrollView.contentOffset = clamped
            }
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollViewDidScroll(scrollView)
        }

        @objc private func cancelTapped() {
            onFinish?()
        }

        @objc private func confirmTapped() {
            let screen = view.bounds.size
            let img = image.size
            let zoom = scrollView.zoomScale
            let scale = fillZoom > 0 ? Double(zoom / fillZoom) : 1.0
            let cx = img.width > 0
                ? Double(((scrollView.contentOffset.x + screen.width / 2.0) / zoom) / img.width)
                : 0.5
            let cy = img.height > 0
                ? Double(((scrollView.contentOffset.y + screen.height / 2.0) / zoom) / img.height)
                : 0.5
            let store = CustomBackgroundStore.shared
            if isNewImage {
                store.saveImage(image)
            }
            store.updateTransform(scale: scale, centerX: cx, centerY: cy)
            onFinish?()
        }
    }
}
#else
// MARK: - macOS Custom Background Layer

struct MacCustomBackgroundLayer: View {
    @ObservedObject private var store = CustomBackgroundStore.shared

    var body: some View {
        if store.isActive, let image = store.renderedImage ?? store.rawImage {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .opacity(store.opacity)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
#endif

// MARK: - Native SwiftUI Page Surface (guaranteed visible above system backgrounds)

/// Renders the user's custom background natively inside SwiftUI page roots (推荐, 探索, 音乐库,
/// and track list pages) so opaque SwiftUI colors never hide the wallpaper on iOS 16–27,
/// LiveContainer, iPad, or macOS. Automatically restores `fallback` when disabled, when no
/// image is chosen, or in iPhone landscape.
struct CustomBackgroundPageSurface: View {
    let fallback: Color
    var clearsOnMac: Bool = true

    @ObservedObject private var store = CustomBackgroundStore.shared
    @Environment(\.colorScheme) private var colorScheme
    #if os(iOS)
    @Environment(\.phoneLandscapeChrome) private var isPhoneLandscape
    #endif

    var body: some View {
        #if os(iOS)
        if store.isActive, !isPhoneLandscape, let image = store.renderedImage ?? store.rawImage {
            GeometryReader { geo in
                let frame = CustomBackgroundStore.imageFrame(
                    imageSize: image.size,
                    viewportSize: geo.size,
                    scale: store.scale,
                    centerX: store.centerX,
                    centerY: store.centerY
                )
                ZStack(alignment: .topLeading) {
                    Color(uiColor: .systemBackground)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                        .opacity(store.opacity)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            fallback.ignoresSafeArea()
        }
        #else
        if store.isActive {
            if clearsOnMac {
                Color.clear
            } else if let image = store.renderedImage ?? store.rawImage {
                GeometryReader { geo in
                    let frame = CustomBackgroundStore.imageFrame(
                        imageSize: image.size,
                        viewportSize: geo.size,
                        scale: store.scale,
                        centerX: store.centerX,
                        centerY: store.centerY
                    )
                    ZStack(alignment: .topLeading) {
                        fallback
                        Image(nsImage: image)
                            .resizable()
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            .opacity(store.opacity)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            } else {
                fallback.ignoresSafeArea()
            }
        } else {
            fallback.ignoresSafeArea()
        }
        #endif
    }
}

#if os(iOS)
/// Hides opaque NavigationBar and ScrollView backgrounds while the custom background is active
/// in portrait so the wallpaper extends seamlessly under the top title bar and bottom chrome.
struct CustomBackgroundNavBarModifier: ViewModifier {
    @ObservedObject private var store = CustomBackgroundStore.shared
    @Environment(\.phoneLandscapeChrome) private var isPhoneLandscape

    func body(content: Content) -> some View {
        let active = store.isActive && !isPhoneLandscape
        content
            .toolbarBackground(active ? .hidden : .automatic, for: .navigationBar)
            .scrollContentBackground(active ? .hidden : .automatic)
    }
}
#endif
