import Combine
import CoreImage
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

extension Notification.Name {
    static let codaDismissSettingsForBackgroundAdjust = Notification.Name("coda.dismissSettingsForBackgroundAdjust")
}

/// Manages Coda's custom portrait background wallpaper (v2.6 parity with CodaTweak):
/// one image shared by light and dark appearances, pinch-zoom & pan transform,
/// opacity over the system base, and pre-rendered Gaussian blur (never blurred per frame).
@MainActor
final class CustomBackgroundStore: ObservableObject {
    static let shared = CustomBackgroundStore()

    nonisolated static let overscan: CGFloat = 4.0
    nonisolated static let opacityRange: ClosedRange<Double> = 0.0...1.0
    nonisolated static let blurRange: ClosedRange<Double> = 0.0...40.0
    nonisolated static let scaleRange: ClosedRange<Double> = 1.0...4.0

    private enum Keys {
        static let enabled = "settings.customBackground.enabled"
        static let opacity = "settings.customBackground.opacity"
        static let blurRadius = "settings.customBackground.blurRadius"
        static let scale = "settings.customBackground.scale"
        static let centerX = "settings.customBackground.centerX"
        static let centerY = "settings.customBackground.centerY"
    }

    @Published var enabled: Bool {
        didSet {
            guard oldValue != enabled else { return }
            UserDefaults.standard.set(enabled, forKey: Keys.enabled)
            if enabled {
                if rawImage != nil {
                    ensureRenderedImage(for: blurRadius)
                } else {
                    ensureImageLoadedAsync()
                }
            } else {
                // Release decoded bitmap memory while preserving the saved disk file.
                renderGeneration += 1
                rawImage = nil
                renderedImage = nil
                renderedBlurRadius = -1
                imageRevision &+= 1
            }
        }
    }

    @Published var opacity: Double {
        didSet {
            let clamped = Self.clamp(opacity, to: Self.opacityRange)
            if clamped != opacity { opacity = clamped; return }
            guard oldValue != opacity else { return }
            if !isHomeAdjusting {
                UserDefaults.standard.set(opacity, forKey: Keys.opacity)
            }
        }
    }

    @Published var blurRadius: Double {
        didSet {
            let clamped = Self.clamp(blurRadius, to: Self.blurRange)
            if clamped != blurRadius { blurRadius = clamped; return }
            guard oldValue != blurRadius else { return }
            if !isHomeAdjusting {
                UserDefaults.standard.set(blurRadius, forKey: Keys.blurRadius)
            }
            scheduleBlurRender(radius: blurRadius)
        }
    }

    @Published private(set) var scale: Double
    @Published private(set) var centerX: Double
    @Published private(set) var centerY: Double

    @Published private(set) var imageRevision: Int = 0
    @Published private(set) var isHomeAdjusting: Bool = false
    @Published private(set) var hasStoredImageFile: Bool = false
    @Published private(set) var rawImage: PlatformImage?
    @Published private(set) var renderedImage: PlatformImage?

    private var savedOpacityBeforeAdjust: Double = 0.85
    private var savedBlurBeforeAdjust: Double = 0.0
    private var renderGeneration: Int = 0
    private var renderedBlurRadius: Double = -1

    private static let blurQueue = DispatchQueue(label: "wow.caicai.coda.custom-bg.blur", qos: .userInitiated)
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    func reloadFromDisk(restoredImageData: Data? = nil) {
        if let restoredImageData {
            try? restoredImageData.write(to: Self.imageFileURL, options: .atomic)
        }
        let defaults = UserDefaults.standard
        let storedEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? false
        let storedOpacity = defaults.object(forKey: Keys.opacity) as? Double ?? 0.85
        let storedBlur = defaults.object(forKey: Keys.blurRadius) as? Double ?? 0.0
        let storedScale = defaults.object(forKey: Keys.scale) as? Double ?? 1.0
        let storedCX = defaults.object(forKey: Keys.centerX) as? Double ?? 0.5
        let storedCY = defaults.object(forKey: Keys.centerY) as? Double ?? 0.5

        scale = Self.clamp(storedScale, to: Self.scaleRange)
        centerX = Self.clamp(storedCX, to: 0.0...1.0)
        centerY = Self.clamp(storedCY, to: 0.0...1.0)
        opacity = Self.clamp(storedOpacity, to: Self.opacityRange)
        blurRadius = Self.clamp(storedBlur, to: Self.blurRange)
        enabled = storedEnabled

        hasStoredImageFile = FileManager.default.fileExists(atPath: Self.imageFileURL.path)
        if storedEnabled && hasStoredImageFile {
            ensureImageLoadedAsync()
        } else if !storedEnabled {
            renderGeneration += 1
            rawImage = nil
            renderedImage = nil
            renderedBlurRadius = -1
            imageRevision &+= 1
        }
    }

    var hasImage: Bool { rawImage != nil || hasStoredImageFile }
    var isActive: Bool { enabled && hasStoredImageFile }

    func ensureImageLoadedAsync() {
        let fileURL = Self.imageFileURL
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            hasStoredImageFile = false
            rawImage = nil
            renderedImage = nil
            renderedBlurRadius = -1
            return
        }
        hasStoredImageFile = true
        guard rawImage == nil else {
            ensureRenderedImage(for: blurRadius)
            return
        }
        renderGeneration += 1
        let gen = renderGeneration
        let targetBlur = blurRadius
        Self.blurQueue.async { [weak self] in
            guard let data = try? Data(contentsOf: fileURL),
                  let image = Self.decodeImage(from: data) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.renderGeneration == gen else { return }
                self.rawImage = image
                self.renderedImage = image
                self.renderedBlurRadius = targetBlur <= 0.1 ? 0 : -1
                self.imageRevision &+= 1
                if self.enabled && targetBlur > 0.1 {
                    self.scheduleBlurRender(radius: targetBlur)
                }
            }
        }
    }

    static var imageFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Coda", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("custom-background.jpg")
    }

    private init() {
        let defaults = UserDefaults.standard
        let storedEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? false
        let storedOpacity = defaults.object(forKey: Keys.opacity) as? Double ?? 0.85
        let storedBlur = defaults.object(forKey: Keys.blurRadius) as? Double ?? 0.0
        let storedScale = defaults.object(forKey: Keys.scale) as? Double ?? 1.0
        let storedCX = defaults.object(forKey: Keys.centerX) as? Double ?? 0.5
        let storedCY = defaults.object(forKey: Keys.centerY) as? Double ?? 0.5

        self.enabled = storedEnabled
        self.opacity = Self.clamp(storedOpacity, to: Self.opacityRange)
        self.blurRadius = Self.clamp(storedBlur, to: Self.blurRange)
        self.scale = Self.clamp(storedScale, to: Self.scaleRange)
        self.centerX = Self.clamp(storedCX, to: 0.0...1.0)
        self.centerY = Self.clamp(storedCY, to: 0.0...1.0)

        // Only decode the custom wallpaper file on cold launch when the feature is actually enabled.
        self.hasStoredImageFile = FileManager.default.fileExists(atPath: Self.imageFileURL.path)
        if self.enabled && self.hasStoredImageFile,
           let data = try? Data(contentsOf: Self.imageFileURL),
           let image = Self.decodeImage(from: data) {
            self.rawImage = image
            if self.blurRadius <= 0.1 {
                self.renderedImage = image
                self.renderedBlurRadius = 0
            } else {
                // Keep raw image immediately available, then swap in blurred copy once rendered.
                self.renderedImage = image
                self.renderedBlurRadius = -1
                scheduleBlurRender(radius: self.blurRadius)
            }
        }
    }

    // MARK: - Pure geometry helper

    nonisolated static func clampedCenter(
        scale: Double,
        centerX: Double,
        centerY: Double,
        imageSize: CGSize,
        viewportSize: CGSize,
        overscan: CGFloat = CustomBackgroundStore.overscan
    ) -> CGPoint {
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else {
            return CGPoint(x: 0.5, y: 0.5)
        }
        let safeScale = max(1.0, min(4.0, scale.isFinite ? scale : 1.0))
        let fillZoom = max(
            (viewportSize.width + overscan * 2.0) / imageSize.width,
            (viewportSize.height + overscan * 2.0) / imageSize.height
        )
        let zoom = fillZoom * CGFloat(safeScale)
        let minOffsetX = overscan / zoom
        let maxOffsetX = imageSize.width - (viewportSize.width + overscan) / zoom
        let minOffsetY = overscan / zoom
        let maxOffsetY = imageSize.height - (viewportSize.height + overscan) / zoom

        let safeCX = centerX.isFinite ? centerX : 0.5
        let safeCY = centerY.isFinite ? centerY : 0.5
        let rawOffsetX = CGFloat(safeCX) * imageSize.width - viewportSize.width / (2.0 * zoom)
        let rawOffsetY = CGFloat(safeCY) * imageSize.height - viewportSize.height / (2.0 * zoom)

        let clampedOffsetX: CGFloat = (maxOffsetX >= minOffsetX)
            ? min(max(rawOffsetX, minOffsetX), maxOffsetX)
            : (minOffsetX + maxOffsetX) / 2.0
        let clampedOffsetY: CGFloat = (maxOffsetY >= minOffsetY)
            ? min(max(rawOffsetY, minOffsetY), maxOffsetY)
            : (minOffsetY + maxOffsetY) / 2.0

        let outX = (clampedOffsetX + viewportSize.width / (2.0 * zoom)) / imageSize.width
        let outY = (clampedOffsetY + viewportSize.height / (2.0 * zoom)) / imageSize.height
        return CGPoint(
            x: max(0.0, min(1.0, outX)),
            y: max(0.0, min(1.0, outY))
        )
    }

    nonisolated static func imageFrame(
        imageSize: CGSize,
        viewportSize: CGSize,
        scale: Double,
        centerX: Double,
        centerY: Double,
        overscan: CGFloat = CustomBackgroundStore.overscan
    ) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0 else {
            return CGRect(origin: .zero, size: viewportSize)
        }
        let safeScale = max(1.0, min(4.0, scale.isFinite ? scale : 1.0))
        let fillZoom = max(
            (viewportSize.width + overscan * 2.0) / imageSize.width,
            (viewportSize.height + overscan * 2.0) / imageSize.height
        )
        let zoom = fillZoom * CGFloat(safeScale)
        let center = clampedCenter(
            scale: safeScale,
            centerX: centerX,
            centerY: centerY,
            imageSize: imageSize,
            viewportSize: viewportSize,
            overscan: overscan
        )
        let drawW = imageSize.width * zoom
        let drawH = imageSize.height * zoom
        let originX = viewportSize.width / 2.0 - center.x * drawW
        let originY = viewportSize.height / 2.0 - center.y * drawH
        return CGRect(x: originX, y: originY, width: drawW, height: drawH)
    }

    // MARK: - Actions

    func saveImage(_ image: PlatformImage) {
        let normalized = Self.downsampledImage(image, maxDimension: 2200)
        guard let jpegData = Self.encodeJPEG(normalized, quality: 0.9) else { return }
        try? jpegData.write(to: Self.imageFileURL, options: .atomic)
        hasStoredImageFile = true
        rawImage = normalized
        renderedBlurRadius = -1
        imageRevision += 1
        enabled = true
        if blurRadius <= 0.1 {
            renderedImage = normalized
            renderedBlurRadius = 0
        } else {
            renderedImage = normalized
            scheduleBlurRender(radius: blurRadius)
        }
    }

    func updateTransform(scale: Double, centerX: Double, centerY: Double) {
        let s = Self.clamp(scale, to: Self.scaleRange)
        let cx = Self.clamp(centerX, to: 0.0...1.0)
        let cy = Self.clamp(centerY, to: 0.0...1.0)
        self.scale = s
        self.centerX = cx
        self.centerY = cy
        let defaults = UserDefaults.standard
        defaults.set(s, forKey: Keys.scale)
        defaults.set(cx, forKey: Keys.centerX)
        defaults.set(cy, forKey: Keys.centerY)
        imageRevision += 1
    }

    func clearImage() {
        try? FileManager.default.removeItem(at: Self.imageFileURL)
        renderGeneration += 1
        hasStoredImageFile = false
        rawImage = nil
        renderedImage = nil
        renderedBlurRadius = -1
        scale = 1.0
        centerX = 0.5
        centerY = 0.5
        let defaults = UserDefaults.standard
        defaults.set(1.0, forKey: Keys.scale)
        defaults.set(0.5, forKey: Keys.centerX)
        defaults.set(0.5, forKey: Keys.centerY)
        enabled = false
        isHomeAdjusting = false
        imageRevision += 1
    }

    func beginHomeAdjust() {
        guard hasImage else { return }
        savedOpacityBeforeAdjust = opacity
        savedBlurBeforeAdjust = blurRadius
        if !enabled { enabled = true }
        isHomeAdjusting = true
    }

    func commitHomeAdjust() {
        let defaults = UserDefaults.standard
        defaults.set(opacity, forKey: Keys.opacity)
        defaults.set(blurRadius, forKey: Keys.blurRadius)
        isHomeAdjusting = false
    }

    func cancelHomeAdjust() {
        let revertOpacity = savedOpacityBeforeAdjust
        let revertBlur = savedBlurBeforeAdjust
        isHomeAdjusting = false
        opacity = revertOpacity
        blurRadius = revertBlur
    }

    func ensureRenderedImage(for radius: Double) {
        guard let rawImage else { return }
        if abs(renderedBlurRadius - radius) < 0.05, renderedImage != nil { return }
        scheduleBlurRender(radius: radius)
    }

    // MARK: - Pre-rendered Gaussian blur

    private func scheduleBlurRender(radius: Double) {
        guard let source = rawImage else {
            renderedImage = nil
            renderedBlurRadius = -1
            return
        }
        renderGeneration += 1
        let gen = renderGeneration
        let targetRadius = Self.clamp(radius, to: Self.blurRange)

        if targetRadius <= 0.1 {
            renderedImage = source
            renderedBlurRadius = 0
            imageRevision += 1
            return
        }

        // Work on a compact CGImage so scrubbing the slider stays fast and cool.
        guard let cgSource = Self.extractCGImage(from: source) else {
            renderedImage = source
            return
        }
        let maxWorkPx: CGFloat = 1100
        let workImage = CIImage(cgImage: cgSource)
        let extent = workImage.extent
        let scaleDown = min(1.0, maxWorkPx / max(extent.width, extent.height, 1.0))
        let scaledCI = scaleDown < 1.0
            ? workImage.transformed(by: CGAffineTransform(scaleX: scaleDown, y: scaleDown))
            : workImage
        let scaledExtent = scaledCI.extent
        let scaledRadius = targetRadius * Double(scaleDown)

        Self.blurQueue.async { [weak self] in
            guard let filter = CIFilter(name: "CIGaussianBlur") else { return }
            filter.setValue(scaledCI.clampedToExtent(), forKey: kCIInputImageKey)
            filter.setValue(scaledRadius, forKey: kCIInputRadiusKey)
            guard let output = filter.outputImage?.cropped(to: scaledExtent),
                  let cgOut = Self.ciContext.createCGImage(output, from: scaledExtent) else {
                return
            }
            let image = Self.wrapCGImage(cgOut, matching: source)
            Task { @MainActor [weak self] in
                guard let self, self.renderGeneration == gen else { return }
                self.renderedImage = image
                self.renderedBlurRadius = targetRadius
                self.imageRevision += 1
            }
        }
    }

    // MARK: - Platform image helpers

    private nonisolated static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private static func decodeImage(from data: Data) -> PlatformImage? {
        PlatformImage(data: data)
    }

    private static func encodeJPEG(_ image: PlatformImage, quality: CGFloat) -> Data? {
        #if os(iOS)
        return image.jpegData(compressionQuality: quality)
        #else
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
        #endif
    }

    private static func extractCGImage(from image: PlatformImage) -> CGImage? {
        #if os(iOS)
        if let cg = image.cgImage { return cg }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }.cgImage
        #else
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #endif
    }

    private nonisolated static func wrapCGImage(_ cg: CGImage, matching source: PlatformImage) -> PlatformImage {
        #if os(iOS)
        return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
        #else
        return NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height))
        #endif
    }

    private static func downsampledImage(_ image: PlatformImage, maxDimension: CGFloat) -> PlatformImage {
        #if os(iOS)
        let srcSize = image.size
        guard srcSize.width > 0, srcSize.height > 0 else { return image }
        let maxSide = max(srcSize.width, srcSize.height)
        let factor = maxSide > maxDimension ? (maxDimension / maxSide) : 1.0
        let targetSize = CGSize(width: floor(srcSize.width * factor), height: floor(srcSize.height * factor))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        // Re-draw into an upright .up orientation bitmap so cropping & blur always agree.
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        #else
        let srcSize = image.size
        guard srcSize.width > 0, srcSize.height > 0 else { return image }
        let maxSide = max(srcSize.width, srcSize.height)
        guard maxSide > maxDimension else { return image }
        let factor = maxDimension / maxSide
        let targetSize = NSSize(width: floor(srcSize.width * factor), height: floor(srcSize.height * factor))
        let out = NSImage(size: targetSize)
        out.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: targetSize))
        out.unlockFocus()
        return out
        #endif
    }
}
