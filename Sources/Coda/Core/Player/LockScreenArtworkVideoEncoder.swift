#if os(iOS)
import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation
import ImageIO

/// Encodes static album artwork into a 1440×1920 3:4 BT.709 two-frame H.264 loop
/// for the iOS 26+ edge-to-edge full-screen Lock Screen artwork slot (ported from Heartbeat).
@available(iOS 26.0, *)
actor LockScreenArtworkVideoEncoder {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let size = CGSize(width: 1_440, height: 1_920)

    func previewData(fromVideoAt videoURL: URL) async throws -> Data {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        let (cgImage, _) = try await generator.image(at: .zero)
        try Task.checkCancellation()
        let ciImage = CIImage(cgImage: cgImage)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let preview = context.pngRepresentation(
                of: cropped(ciImage, detection: .center),
                format: .RGBA8,
                colorSpace: colorSpace,
                options: [:]
              ) else {
            throw URLError(.cannotDecodeContentData)
        }
        return preview
    }

    func squarePreviewData(fromVideoAt videoURL: URL) async throws -> Data {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        let (cgImage, _) = try await generator.image(at: .zero)
        try Task.checkCancellation()
        let ciImage = CIImage(cgImage: cgImage)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let preview = context.pngRepresentation(
                of: cropped(ciImage, detection: .center, targetSize: CGSize(width: 1_080, height: 1_080)),
                format: .RGBA8,
                colorSpace: colorSpace,
                options: [:]
              ) else {
            throw URLError(.cannotDecodeContentData)
        }
        return preview
    }

    /// Conforms a real Apple Music motion cover `.mp4` for the iOS 26+ Lock Screen 3:4 animated
    /// artwork slot (#28):
    /// - If the source is already a silent portrait ~3:4 MP4, copies it directly with zero re-encoding.
    /// - Otherwise, center-crops into a clean silent 1080×1440 3:4 H.264 `.mp4` using
    ///   hardware-accelerated `AVAssetExportSession` so MediaRemote accepts and loops it.
    func conformMotionVideo(from sourceURL: URL, to outputURL: URL) async throws {
        try await conformVideo(
            from: sourceURL,
            to: outputURL,
            targetSize: CGSize(width: 1_080, height: 1_440),
            passthroughAspectRange: 0.68...0.82
        )
    }

    /// Conforms a real Apple Music motion cover `.mp4` for the iOS 26+ 1:1 animated artwork slot
    /// (Lock Screen compact card / StandBy).
    func conformSquareMotionVideo(from sourceURL: URL, to outputURL: URL) async throws {
        try await conformVideo(
            from: sourceURL,
            to: outputURL,
            targetSize: CGSize(width: 1_080, height: 1_080),
            passthroughAspectRange: 0.92...1.08
        )
    }

    private func conformVideo(
        from sourceURL: URL,
        to outputURL: URL,
        targetSize: CGSize,
        passthroughAspectRange: ClosedRange<CGFloat>
    ) async throws {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceTrack = videoTracks.first else {
            throw URLError(.cannotDecodeContentData)
        }
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        let naturalSize = try await sourceTrack.load(.naturalSize)
        let preferredTransform = try await sourceTrack.load(.preferredTransform)
        let duration = try await asset.load(.duration)
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let displayWidth = abs(transformedRect.width)
        let displayHeight = abs(transformedRect.height)
        guard displayWidth > 0, displayHeight > 0 else {
            throw URLError(.cannotDecodeContentData)
        }

        let aspect = displayWidth / displayHeight
        // Only copy verbatim when container is MP4, aspect matches, and there is no audio track
        // (MediaRemote can reject animated artwork assets carrying audio tracks).
        if passthroughAspectRange.contains(aspect),
           sourceURL.pathExtension.lowercased() == "mp4",
           audioTracks.isEmpty {
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try? FileManager.default.removeItem(at: outputURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: outputURL)
            return
        }

        let composition = AVMutableComposition()
        guard let compTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw URLError(.cannotCreateFile)
        }
        try compTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceTrack, at: .zero)

        let scale = max(targetSize.width / displayWidth, targetSize.height / displayHeight)
        let scaledW = displayWidth * scale
        let scaledH = displayHeight * scale
        let tx = (targetSize.width - scaledW) / 2
        let ty = (targetSize.height - scaledH) / 2
        let normalizeOrigin = CGAffineTransform(translationX: -transformedRect.minX, y: -transformedRect.minY)
        let finalTransform = preferredTransform
            .concatenating(normalizeOrigin)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: tx, y: ty))

        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compTrack)
        layerInstruction.setTransform(finalTransform, at: .zero)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        instruction.layerInstructions = [layerInstruction]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = targetSize
        let nominalFPS = (try? await sourceTrack.load(.nominalFrameRate)) ?? 30
        let fps = max(24, min(60, Int32(nominalFPS.rounded())))
        videoComposition.frameDuration = CMTime(value: 1, timescale: fps > 0 ? fps : 30)
        videoComposition.instructions = [instruction]

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw URLError(.cannotCreateFile)
        }
        exporter.videoComposition = videoComposition
        exporter.shouldOptimizeForNetworkUse = true
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }
        try await exporter.export(to: outputURL, as: .mp4)
        try Task.checkCancellation()
    }

    func previewData(from data: Data, useFaceFraming: Bool) throws -> Data {
        try Task.checkCancellation()
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw URLError(.cannotDecodeContentData)
        }
        let detection = useFaceFraming ? framedDetection(data: data) : .center
        guard let preview = context.pngRepresentation(
            of: cropped(image, detection: detection),
            format: .RGBA8,
            colorSpace: colorSpace,
            options: [:]
        ) else {
            throw URLError(.cannotDecodeContentData)
        }
        return preview
    }

    func encode(previewData: Data, to url: URL) async throws {
        try Task.checkCancellation()
        guard let image = CIImage(data: previewData) else {
            throw URLError(.cannotDecodeContentData)
        }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        defer {
            if writer.status != .completed { writer.cancelWriting() }
        }
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height),
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 4_000_000,
                    AVVideoExpectedSourceFrameRateKey: 2,
                    AVVideoMaxKeyFrameIntervalKey: 2,
                ],
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
            ]
        )
        guard writer.canAdd(input) else { throw URLError(.cannotCreateFile) }
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<2 {
            try Task.checkCancellation()
            let buffer = try pixelBuffer(for: image)
            try await receiver.append(buffer, with: CMTime(value: Int64(frame), timescale: 2))
        }
        writer.endSession(atSourceTime: CMTime(value: 2, timescale: 2))
        receiver.finish()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else {
            throw writer.error ?? URLError(.cannotWriteToFile)
        }
    }

    private func cropped(_ image: CIImage, detection: ArtworkFraming.Detection, targetSize: CGSize? = nil) -> CIImage {
        let outSize = targetSize ?? size
        let bounds = image.extent
        let rect = ArtworkFraming.cropRect(
            imageSize: bounds.size,
            targetAspect: outSize.width / outSize.height,
            detection: detection
        )
        let ciRect = CGRect(
            x: bounds.minX + rect.minX,
            y: bounds.minY + (bounds.height - rect.maxY),
            width: rect.width,
            height: rect.height
        )
        let scale = outSize.width / rect.width
        return image
            .cropped(to: ciRect)
            .transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .cropped(to: CGRect(origin: .zero, size: outSize))
    }

    private func framedDetection(data: Data) -> ArtworkFraming.Detection {
        let key = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if let cached = ArtworkFraming.detection(forKey: key) {
            return cached
        }
        guard let cgImage = visionImage(from: data) else { return .center }
        if let cached = ArtworkFramingDedup.detection(matching: cgImage) {
            return cached
        }
        let detection = ArtworkFraming.detect(in: cgImage, cacheKey: key)
        ArtworkFramingDedup.store(detection, for: cgImage)
        return detection
    }

    private func visionImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1_024,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func pixelBuffer(for image: CIImage) throws -> CVReadOnlyPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(size.width),
            Int(size.height),
            kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw URLError(.cannotCreateFile)
        }
        context.render(image, to: buffer)
        return CVReadOnlyPixelBuffer(unsafeBuffer: buffer)
    }
}
#endif
