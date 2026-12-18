import CoreGraphics
import Foundation
import OSLog
import Vision

/// Face/saliency-aware smart framing for album artwork (ported from 5suodiaowei/Heartbeat, AGPL-3.0).
/// Computes a normalized top-left-origin anchor point so subjects/faces near the edge of a square
/// cover stay cleanly framed when cropped to a tall 3:4 Lock Screen or full-screen player backdrop.
enum ArtworkFraming {
    enum Source: Equatable, Sendable {
        case face
        case saliency
        case center
    }

    struct Detection: Equatable, Sendable {
        var point: CGPoint
        var source: Source
        var faceUnion: CGRect?
        var largestFaceCenter: CGPoint?

        static let center = Detection(
            point: CGPoint(x: 0.5, y: 0.5),
            source: .center,
            faceUnion: nil,
            largestFaceCenter: nil
        )
    }

    private static let logger = Logger(subsystem: "wow.caicai.coda", category: "ArtworkFraming")

    private static let cacheLock = NSLock()
    private static var cache: [String: Detection] = [:]
    private static var order: [String] = []

    static func detection(forKey key: String) -> Detection? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let detection = cache[key] else { return nil }
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
            order.append(key)
        }
        return detection
    }

    static func detect(in cgImage: CGImage, cacheKey: String) -> Detection {
        cacheLock.lock()
        if let cached = cache[cacheKey] {
            if let index = order.firstIndex(of: cacheKey) {
                order.remove(at: index)
                order.append(cacheKey)
            }
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        let detection = computeDetection(in: cgImage)
        cacheLock.lock()
        if let index = order.firstIndex(of: cacheKey) {
            order.remove(at: index)
        }
        order.append(cacheKey)
        cache[cacheKey] = detection
        while cache.count > 200, let oldest = order.first {
            order.removeFirst()
            cache.removeValue(forKey: oldest)
        }
        cacheLock.unlock()
        return detection
    }

    /// Computes the crop window inside `imageSize` at `targetAspect` (`width / height`),
    /// centered on the face/saliency anchor and clamped cleanly inside the image bounds.
    static func cropRect(
        imageSize: CGSize,
        targetAspect: CGFloat,
        detection: Detection
    ) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, targetAspect > 0 else {
            return CGRect(origin: .zero, size: imageSize)
        }
        let imageAspect = imageSize.width / imageSize.height
        let cropSize: CGSize
        if imageAspect > targetAspect {
            cropSize = CGSize(width: imageSize.height * targetAspect, height: imageSize.height)
        } else {
            cropSize = CGSize(width: imageSize.width, height: imageSize.width / targetAspect)
        }
        var anchor = detection.point
        if let union = detection.faceUnion {
            let unionSize = CGSize(width: union.width * imageSize.width, height: union.height * imageSize.height)
            if unionSize.width <= cropSize.width, unionSize.height <= cropSize.height {
                anchor = CGPoint(x: union.midX, y: union.midY)
            } else if let largest = detection.largestFaceCenter {
                anchor = largest
            }
        }
        let originX = min(max(anchor.x * imageSize.width - cropSize.width / 2, 0), imageSize.width - cropSize.width)
        let originY = min(max(anchor.y * imageSize.height - cropSize.height / 2, 0), imageSize.height - cropSize.height)
        return CGRect(origin: CGPoint(x: originX, y: originY), size: cropSize)
    }

    private static func computeDetection(in cgImage: CGImage) -> Detection {
        do {
            let request = VNDetectFaceRectanglesRequest()
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
            if let faces = request.results, !faces.isEmpty {
                let boxes = faces.map { flipToTopLeft($0.boundingBox) }
                guard let largest = boxes.max(by: { $0.width * $0.height < $1.width * $1.height }) else {
                    return .center
                }
                if boxes.count == 1 {
                    let c = center(of: largest)
                    return Detection(point: c, source: .face, faceUnion: nil, largestFaceCenter: c)
                }
                let union = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
                return Detection(point: center(of: union), source: .face, faceUnion: union, largestFaceCenter: center(of: largest))
            }
        } catch {
            logger.error("Face detection failed: \(String(describing: error), privacy: .public)")
        }

        do {
            let request = VNGenerateAttentionBasedSaliencyImageRequest()
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
            if let result = request.results?.first,
               let salient = result.salientObjects?.max(by: { $0.confidence < $1.confidence }) {
                let box = flipToTopLeft(salient.boundingBox)
                return Detection(point: center(of: box), source: .saliency, faceUnion: nil, largestFaceCenter: nil)
            }
        } catch {
            logger.error("Saliency detection failed: \(String(describing: error), privacy: .public)")
        }

        return .center
    }

    private static func flipToTopLeft(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func center(of rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }
}

/// Content-based thumbnail deduplication cache for `ArtworkFraming` (ported 1:1 from 5suodiaowei/Heartbeat).
/// Avoids running Vision face/saliency twice when the same cover arrives at different resolutions.
enum ArtworkFramingDedup {
    private static let thumbnailSize = 32
    private static let matchThreshold: Double = 4
    private static let maximumEntries = 64

    private static let lock = NSLock()
    private static var entries: [(signature: [UInt8], detection: ArtworkFraming.Detection)] = []

    static func detection(matching cgImage: CGImage) -> ArtworkFraming.Detection? {
        guard let signature = signature(for: cgImage) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let index = entries.firstIndex(where: {
            meanAbsoluteDifference($0.signature, signature) <= matchThreshold
        }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.detection
    }

    static func store(_ detection: ArtworkFraming.Detection, for cgImage: CGImage) {
        guard let signature = signature(for: cgImage) else { return }
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll(where: {
            meanAbsoluteDifference($0.signature, signature) <= matchThreshold
        })
        entries.append((signature: signature, detection: detection))
        while entries.count > maximumEntries {
            entries.removeFirst()
        }
    }

    private static func signature(for cgImage: CGImage) -> [UInt8]? {
        let pixelCount = thumbnailSize * thumbnailSize
        var rawData = [UInt8](repeating: 0, count: pixelCount * 4)
        guard let context = CGContext(
            data: &rawData,
            width: thumbnailSize,
            height: thumbnailSize,
            bitsPerComponent: 8,
            bytesPerRow: thumbnailSize * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: thumbnailSize, height: thumbnailSize))
        var rgb = [UInt8]()
        rgb.reserveCapacity(pixelCount * 3)
        for pixel in 0..<pixelCount {
            rgb.append(rawData[pixel * 4])
            rgb.append(rawData[pixel * 4 + 1])
            rgb.append(rawData[pixel * 4 + 2])
        }
        return rgb
    }

    private static func meanAbsoluteDifference(_ lhs: [UInt8], _ rhs: [UInt8]) -> Double {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return .infinity }
        var total: Int = 0
        for index in lhs.indices {
            total += abs(Int(lhs[index]) - Int(rhs[index]))
        }
        return Double(total) / Double(lhs.count)
    }
}
