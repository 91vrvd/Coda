import CoreText
import SwiftUI

/// Cached strips of the original Core Text layout preserve shaping, wrapping,
/// emoji and ruby. Only compositing changes at playback cadence; no retypesetting.
@MainActor
struct KaraokeGlyphRenderer {
    struct Tile {
        let image: CGImage
        var glowImage: CGImage?
        let rect: CGRect
        let timings: [LyricTimingTextAttribute]
        /// Outside this span the glyph is wholly unsung or wholly settled.
        let begin: TimeInterval
        let finish: TimeInterval
        /// Blurred silhouette, rendered once per tile. Applying `setShadow` per
        /// frame made Core Graphics run a CPU Gaussian blur on the main thread.
        let glow = GlowCache()

        init(image: CGImage, rect: CGRect, timings: [LyricTimingTextAttribute]) {
            self.image = image
            self.glowImage = nil
            self.rect = rect
            self.timings = timings
            begin = timings.map { min($0.startTime, $0.syllableStartTime, $0.wordStartTime) }.min() ?? 0
            finish = timings.map { timing in
                let span = max(timing.wordEndTime - timing.wordStartTime,
                               timing.syllableEndTime - timing.syllableStartTime, 0)
                return max(timing.endTime, timing.syllableEndTime, timing.wordEndTime) + span * 0.55 + 1.2
            }.max() ?? 0
        }

        func phase(at time: TimeInterval, reduced: Bool) -> KaraokeGlyphVisualState.State {
            if timings.isEmpty { return .init(reveal: 1, lift: 0, emphasis: 0, glow: 0) }
            if time < begin { return .init(reveal: 0, lift: 0, emphasis: 0, glow: 0) }
            if time > finish { return .init(reveal: 1, lift: reduced ? 0 : 1, emphasis: 0, glow: 0) }
            if timings.count == 1 {
                let single = KaraokeGlyphVisualState.state(timing: timings[0], at: time)
                return reduced ? .init(reveal: single.reveal, lift: 0, emphasis: 0, glow: 0) : single
            }
            var revealSum = 0.0
            var maxLift = 0.0
            var maxEmphasis = 0.0
            var maxGlow = 0.0
            for timing in timings {
                let s = KaraokeGlyphVisualState.state(timing: timing, at: time)
                revealSum += s.reveal
                if !reduced {
                    if s.lift > maxLift { maxLift = s.lift }
                    if s.emphasis > maxEmphasis { maxEmphasis = s.emphasis }
                    if s.glow > maxGlow { maxGlow = s.glow }
                }
            }
            return .init(
                reveal: revealSum / Double(timings.count),
                lift: maxLift,
                emphasis: maxEmphasis,
                glow: maxGlow
            )
        }
    }
    /// Lazily built, shared by reference so tiles stay immutable values.
    final class GlowCache {
        struct Glow { let image: CGImage; let rect: CGRect }
        private var built = false
        private var value: Glow?

        func glow(for tile: Tile, blur: CGFloat, scale: CGFloat) -> Glow? {
            if built { return value }
            built = true
            let pad = ceil(blur * 1.6 * scale)
            let width = Int(ceil(tile.rect.width * scale) + pad * 2)
            let height = Int(ceil(tile.rect.height * scale) + pad * 2)
            guard width > 0, height > 0, width < 8192, height < 8192,
                  let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let drawRect = CGRect(x: pad, y: pad, width: CGFloat(tile.image.width),
                                  height: CGFloat(tile.image.height))
            // Two-pass pre-baked bloom (wide outer aura + tight luminous core)
            // rendered once per tile: zero extra per-frame CPU blur cost.
            bitmap.setShadow(offset: .zero, blur: blur * scale, color: CGColor(gray: 1, alpha: 0.85))
            bitmap.draw(tile.image, in: drawRect)
            bitmap.setShadow(offset: .zero, blur: blur * 0.42 * scale, color: CGColor(gray: 1, alpha: 0.90))
            bitmap.draw(tile.image, in: drawRect)
            guard let image = bitmap.makeImage() else { return nil }
            let inset = pad / scale
            value = Glow(image: image, rect: tile.rect.insetBy(dx: -inset, dy: -inset))
            return value
        }
    }

    private var lastPhases: [SIMD4<Int16>] = []
    private var cachedStates: [KaraokeGlyphVisualState.State] = []
    private var cachedStatesTime: TimeInterval = .nan
    private var cachedStatesReduced = false
    private var cachedScale: CGFloat = 0
    private var tiles: [Tile] = []

    /// Exposes baked glyph tiles for unit tests verifying glyph isolation (Issue #68).
    mutating func buildTilesForTesting(in bounds: CGRect, scale: CGFloat = 2) -> [Tile] {
        guard let attributed, bounds.width > 0, bounds.height > 0 else { return [] }
        return makeTiles(attributed, bounds: bounds, scale: scale)
    }
    private var cachedBounds: CGRect = .null
    private var attributed: NSAttributedString?
    private var timing: [LyricTimingTextAttribute] = []
    private var ranges: [NSRange] = []
    private var size: CGFloat = 0

    mutating func update(line: LyricLine, words: [LyricWord], segments: [RubySegment],
                         style: RubyAttributedString.Style) {
        attributed = RubyAttributedString.make(segments, style: style)
        size = style.size
        cachedBounds = .null
        cachedStatesTime = .nan
        cachedStates.removeAll(keepingCapacity: true)
        tiles = []
        let joined = words.map(\.text).joined()
        let source = TimedLyricTextBuilder.attributes(from: words.map {
            LyricSyllable(text: $0.text, startTime: $0.start, endTime: $0.end)
        })
        let leading = joined.count - joined.drop(while: \.isWhitespace).count
        if joined == line.text {
            timing = source
        } else if joined.trimmingCharacters(in: .whitespacesAndNewlines) == line.text {
            timing = Array(source.dropFirst(leading).prefix(line.text.count))
        } else {
            timing = [] // Unmatched source must never illuminate unrelated characters.
        }
        ranges = []
        var location = 0
        for segment in segments {
            // Keep a ruby annotation and its base together to avoid tearing readings.
            let pieces = segment.ruby == nil ? segment.text.map(String.init) : [segment.text]
            for piece in pieces {
                let length = (piece as NSString).length
                ranges.append(NSRange(location: location, length: length))
                location += length
            }
        }
    }

    private mutating func evaluateStates(at time: TimeInterval, reduced: Bool) {
        if cachedStatesTime == time, cachedStatesReduced == reduced, cachedStates.count == tiles.count {
            return
        }
        cachedStatesTime = time
        cachedStatesReduced = reduced
        if cachedStates.count != tiles.count {
            cachedStates = tiles.map { $0.phase(at: time, reduced: reduced) }
        } else {
            for i in tiles.indices {
                cachedStates[i] = tiles[i].phase(at: time, reduced: reduced)
            }
        }
    }

    /// Union of the glyphs whose visible state moved since the last call. Only
    /// these need repainting; nil when the frame would be identical.
    mutating func invalidatedRect(at time: TimeInterval) -> CGRect? {
        let reduced = Platform.isReduceMotionEnabled
        evaluateStates(at: time, reduced: reduced)
        guard lastPhases.count == tiles.count else {
            lastPhases = cachedStates.map { state in
                SIMD4<Int16>(
                    Int16((state.reveal * 256).rounded()),
                    Int16((state.lift * 256).rounded()),
                    Int16((state.emphasis * 256).rounded()),
                    Int16((state.glow * 256).rounded())
                )
            }
            return tiles.isEmpty ? nil : cachedBounds.insetBy(dx: -size, dy: -size)
        }
        var dirty = CGRect.null
        for index in tiles.indices {
            let state = cachedStates[index]
            let quantized = SIMD4<Int16>(
                Int16((state.reveal * 256).rounded()),
                Int16((state.lift * 256).rounded()),
                Int16((state.emphasis * 256).rounded()),
                Int16((state.glow * 256).rounded())
            )
            if quantized != lastPhases[index] {
                lastPhases[index] = quantized
                dirty = dirty.union(paintedRect(tiles[index]))
            }
        }
        return dirty.isNull ? nil : dirty.integral
    }

    /// Covers the glyph with its lift, swell and two-pass bloom halo so partial redraws never clip ghost pixels.
    private func paintedRect(_ tile: Tile) -> CGRect {
        tile.rect.insetBy(dx: -(size * 0.68 + tile.rect.width * 0.08 + 4),
                          dy: -(size * 0.76 + tile.rect.height * 0.08 + 4))
    }

    private static func glowPadding(for size: CGFloat) -> CGFloat {
        floor(size * 0.28 + 2)
    }

    /// Pre-bakes the soft white Gaussian glow halo once at 1x point resolution so
    /// 60 fps display-link redraws only alpha-blend a tiny cached bitmap instead
    /// of running a 26 px software `CGContext.setShadow` convolution every frame.
    private static func makeGlowImage(for tile: Tile, size: CGFloat) -> CGImage? {
        let pad = glowPadding(for: size)
        let width = Int(ceil(tile.rect.width + pad * 2))
        let height = Int(ceil(tile.rect.height + pad * 2))
        guard width > 0, height > 0, width < 2048, height < 2048,
              let glowContext = CGContext(
                  data: nil, width: width, height: height,
                  bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let shift = CGFloat(width) + size + 16
        glowContext.setShadow(
            offset: CGSize(width: -shift, height: 0),
            blur: size * 0.24,
            color: CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        )
        glowContext.draw(
            tile.image,
            in: CGRect(x: pad + shift, y: pad, width: tile.rect.width, height: tile.rect.height)
        )
        return glowContext.makeImage()
    }

    mutating func draw(in bounds: CGRect, context: CGContext, at time: TimeInterval, scale tileScale: CGFloat = 2) {
        guard let attributed, bounds.width > 0, bounds.height > 0 else { return }
        if cachedBounds != bounds || cachedScale != tileScale {
            cachedBounds = bounds
            cachedScale = tileScale
            lastPhases = []
            cachedStatesTime = .nan
            tiles = makeTiles(attributed, bounds: bounds, scale: tileScale)
        }
        guard !tiles.isEmpty else {
            RubyAttributedString.draw(attributed, in: bounds, context: context)
            return
        }
        let reduced = Platform.isReduceMotionEnabled
        evaluateStates(at: time, reduced: reduced)
        let clip = context.boundingBoxOfClipPath
        for index in tiles.indices where paintedRect(tiles[index]).intersects(clip) {
            let state = cachedStates[index]
            let tileRect = tiles[index].rect
            context.saveGState()
            let activeGlow = state.glow > 0.004 ? state.glow : 0
            let scale = 1 + CGFloat(state.emphasis) * 0.095 + CGFloat(activeGlow) * 0.018
            context.translateBy(x: tileRect.midX, y: tileRect.midY + CGFloat(state.lift) * size * 0.12)
            context.scaleBy(x: scale, y: scale)
            let rect = CGRect(x: -tileRect.width / 2, y: -tileRect.height / 2,
                              width: tileRect.width, height: tileRect.height)
            context.setAlpha(0.28)
            context.draw(tiles[index].image, in: rect)
            if state.reveal > 0 {
                let tile = tiles[index]
                let glow = activeGlow > 0
                    ? tile.glow.glow(for: tile, blur: size * 0.36, scale: tileScale) : nil
                // Glow rect in the same translated/scaled space as `rect`.
                let glowRect = glow.map {
                    CGRect(x: $0.rect.minX - tile.rect.midX, y: $0.rect.minY - tile.rect.midY,
                           width: $0.rect.width, height: $0.rect.height)
                }
                context.setAlpha(1)
                if state.reveal >= 1 {
                    if let glow, let glowRect {
                        context.setAlpha(min(1, CGFloat(state.glow * 0.92)))
                        context.draw(glow.image, in: glowRect)
                    }
                    context.setAlpha(1)
                    context.draw(tile.image, in: rect)
                } else {
                    // The layer is composited with the alpha current at begin:
                    // reset it from the 0.28 unsung ink first.
                    context.setAlpha(1)
                    // Bounded: an open-ended layer covers the whole line per glyph.
                    context.beginTransparencyLayer(in: glowRect ?? rect, auxiliaryInfo: nil)
                    if let glow, let glowRect {
                        context.setAlpha(min(1, CGFloat(state.glow * 0.92)))
                        context.draw(glow.image, in: glowRect)
                    }
                    context.setAlpha(1)
                    context.draw(tile.image, in: rect)
                    context.setBlendMode(.destinationIn)
                    let feather = min(rect.width * 0.55, size * 0.30)
                    let front = rect.minX - feather + (rect.width + 2 * feather) * state.reveal
                    context.drawLinearGradient(Self.wipeGradient,
                        start: CGPoint(x: front - feather, y: 0), end: CGPoint(x: front + feather, y: 0),
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    context.endTransparencyLayer()
                }
            }
            context.restoreGState()
        }
    }

    private static let wipeGradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceGray(),
        colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray,
        locations: [0, 1])!

    private func makeTiles(_ string: NSAttributedString, bounds: CGRect, scale: CGFloat) -> [Tile] {
        let fitted = RubyAttributedString.fittedSize(string, width: bounds.width)
        let height = max(bounds.height, ceil(fitted.height))
        let width = bounds.width
        guard width.isFinite, height.isFinite, width < 8192, height < 16384 else { return [] }
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        let frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0),
            CGPath(rect: CGRect(x: 0, y: 0, width: width, height: height), transform: nil), nil)
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRangeMake(0, 0), &origins)
        var characterRanges: [NSRange] = []
        var offset = 0
        for character in string.string {
            let length = String(character).utf16.count
            characterRanges.append(NSRange(location: offset, length: length))
            offset += length
        }

        // Lazy whole-frame bitmap fallback, used ONLY for lines containing ruby annotations
        // (where base + reading share a single tile and have no Latin negative-kerning shear).
        var fallbackLineImage: CGImage?
        func wholeLineImage() -> CGImage? {
            if let fallbackLineImage { return fallbackLineImage }
            guard let bitmap = CGContext(data: nil, width: Int(ceil(width * scale)), height: Int(ceil(height * scale)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            bitmap.scaleBy(x: scale, y: scale)
            bitmap.textMatrix = .identity
            CTFrameDraw(frame, bitmap)
            fallbackLineImage = bitmap.makeImage()
            return fallbackLineImage
        }

        var result: [Tile] = []
        var top = height
        for (index, line) in lines.enumerated() {
            let origin = origins[index]
            var descent: CGFloat = 0
            CTLineGetTypographicBounds(line, nil, &descent, nil)
            let bottom = index == lines.count - 1 ? 0 : max(0, origin.y - descent - 1)
            let lineRange = CTLineGetStringRange(line)
            let nsLine = NSRange(location: lineRange.location, length: lineRange.length)

            if !lineHasRubyAnnotation(line),
               let isolated = makeIsolatedGlyphTiles(
                   for: line,
                   origin: origin,
                   nsLine: nsLine,
                   string: string,
                   characterRanges: characterRanges,
                   bounds: bounds,
                   frameHeight: height,
                   scale: scale
               ) {
                result.append(contentsOf: isolated)
                top = bottom
                continue
            }

            guard let image = wholeLineImage() else {
                top = bottom
                continue
            }
            for range in ranges {
                let intersection = NSIntersectionRange(range, nsLine)
                guard intersection.length > 0,
                      !(string.string as NSString).substring(with: intersection).allSatisfy(\.isWhitespace) else { continue }
                let first = CTLineGetOffsetForStringIndex(line, intersection.location, nil) + origin.x
                let last = CTLineGetOffsetForStringIndex(line, NSMaxRange(intersection), nil) + origin.x
                let left = max(0, floor(min(first, last) * scale))
                let right = min(CGFloat(image.width), ceil(max(first, last) * scale))
                let crop = CGRect(x: left, y: floor((height - top) * scale),
                                  width: right - left, height: ceil((top - bottom) * scale))
                guard crop.width > 0, crop.height > 0, let piece = image.cropping(to: crop) else { continue }
                let indices = characterRanges.indices.filter {
                    NSIntersectionRange(characterRanges[$0], intersection).length > 0
                }
                let times = indices.compactMap { $0 < timing.count ? timing[$0] : nil }
                result.append(Tile(image: piece,
                    rect: CGRect(x: bounds.minX + crop.minX / scale, y: bounds.maxY - crop.maxY / scale,
                                 width: crop.width / scale, height: crop.height / scale), timings: times))
            }
            top = bottom
        }
        return result
    }

    private func lineHasRubyAnnotation(_ line: CTLine) -> Bool {
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        for run in runs {
            let attrs = CTRunGetAttributes(run) as NSDictionary
            if attrs[kCTRubyAnnotationAttributeName as NSString] != nil {
                return true
            }
        }
        return false
    }

    private struct PositionedGlyph {
        let font: CTFont
        let glyph: CGGlyph
        let position: CGPoint
        let textMatrix: CGAffineTransform
        let fillColor: CGColor
        let boundingBox: CGRect
    }

    /// Renders each character/ligature cluster from its own exact Core Text glyph outlines
    /// instead of vertically slicing a pre-rasterized line bitmap. This prevents slanted or
    /// negatively-kerned letters (`y`, `v`, `w`, `T`, `Y`, `V`, etc.) from having their
    /// overhanging top-left tips sliced into the preceding character's tile (Issue #68).
    private func makeIsolatedGlyphTiles(
        for line: CTLine,
        origin: CGPoint,
        nsLine: NSRange,
        string: NSAttributedString,
        characterRanges: [NSRange],
        bounds: CGRect,
        frameHeight: CGFloat,
        scale: CGFloat
    ) -> [Tile]? {
        let nsText = string.string as NSString
        let lineRanges: [NSRange] = ranges.compactMap { range in
            let inter = NSIntersectionRange(range, nsLine)
            guard inter.length > 0 else { return nil }
            return inter
        }
        guard !lineRanges.isEmpty else { return [] }

        // Collect all shaped glyphs with their exact line-level kerning positions, grouped by range index.
        var buckets: [Int: [PositionedGlyph]] = [:]
        var bucketSpans: [Int: NSRange] = [:]
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        let defaultColor = CGColor(gray: 1, alpha: 1)

        for run in runs {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let attrs = CTRunGetAttributes(run) as NSDictionary
            guard let fontObj = attrs[kCTFontAttributeName as NSString] else { return nil }
            let font = fontObj as! CTFont
            let fillColor = Self.extractCGColor(from: attrs) ?? defaultColor
            let textMatrix = CTRunGetTextMatrix(run)

            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var stringIndices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRangeMake(0, count), &glyphs)
            CTRunGetPositions(run, CFRangeMake(0, count), &positions)
            CTRunGetStringIndices(run, CFRangeMake(0, count), &stringIndices)

            var bboxes = [CGRect](repeating: .zero, count: count)
            CTFontGetBoundingRectsForGlyphs(font, .default, glyphs, &bboxes, count)

            let runRange = CTRunGetStringRange(run)
            let runEnd = runRange.location + runRange.length

            // Determine string span owned by each glyph (handles ligatures like "fi" spanning 2+ chars).
            let sortedUniqueIndices = Array(Set(stringIndices)).sorted()
            var nextIndexMap: [CFIndex: CFIndex] = [:]
            for idxPos in sortedUniqueIndices.indices {
                let startIdx = sortedUniqueIndices[idxPos]
                let endIdx = (idxPos + 1 < sortedUniqueIndices.count) ? sortedUniqueIndices[idxPos + 1] : runEnd
                nextIndexMap[startIdx] = max(startIdx + 1, endIdx)
            }

            for k in 0..<count {
                let strIdx = stringIndices[k]
                guard let rangeIdx = lineRanges.firstIndex(where: { NSLocationInRange(strIdx, $0) }) else {
                    continue
                }
                let rawBox = bboxes[k]
                // Skip pure whitespace or zero-ink glyphs.
                if rawBox.width <= 0 || rawBox.height <= 0 { continue }
                let absPos = CGPoint(x: origin.x + positions[k].x, y: origin.y + positions[k].y)
                let transformedBox = textMatrix.isIdentity ? rawBox : rawBox.applying(textMatrix)
                let inkRect = CGRect(
                    x: absPos.x + transformedBox.minX,
                    y: absPos.y + transformedBox.minY,
                    width: transformedBox.width,
                    height: transformedBox.height
                )
                let item = PositionedGlyph(
                    font: font,
                    glyph: glyphs[k],
                    position: absPos,
                    textMatrix: textMatrix,
                    fillColor: fillColor,
                    boundingBox: inkRect
                )
                buckets[rangeIdx, default: []].append(item)

                let glyphEnd = nextIndexMap[strIdx] ?? (strIdx + 1)
                let glyphSpan = NSRange(location: strIdx, length: max(1, glyphEnd - strIdx))
                if let existing = bucketSpans[rangeIdx] {
                    bucketSpans[rangeIdx] = NSUnionRange(existing, glyphSpan)
                } else {
                    bucketSpans[rangeIdx] = NSUnionRange(lineRanges[rangeIdx], glyphSpan)
                }
            }
        }

        let pad: CGFloat = max(2.0, ceil(size * 0.08))
        var tiles: [Tile] = []
        tiles.reserveCapacity(buckets.count)

        for rangeIdx in buckets.keys.sorted() {
            guard let items = buckets[rangeIdx], !items.isEmpty else { continue }
            let span = bucketSpans[rangeIdx] ?? lineRanges[rangeIdx]
            let clampedSpan = NSIntersectionRange(span, nsLine)
            guard clampedSpan.length > 0,
                  !nsText.substring(with: clampedSpan).allSatisfy(\.isWhitespace) else { continue }

            var unionInk = CGRect.null
            for item in items {
                unionInk = unionInk.union(item.boundingBox)
            }
            guard !unionInk.isNull, unionInk.width > 0, unionInk.height > 0 else { continue }

            // Align tile origin and dimensions to exact device pixels so Core Graphics never
            // blurs glyphs with half-pixel resampling.
            let minX = floor((unionInk.minX - pad) * scale) / scale
            let minY = floor((unionInk.minY - pad) * scale) / scale
            let maxX = ceil((unionInk.maxX + pad) * scale) / scale
            let maxY = ceil((unionInk.maxY + pad) * scale) / scale
            let tileW = maxX - minX
            let tileH = maxY - minY
            let pxW = Int(round(tileW * scale))
            let pxH = Int(round(tileH * scale))
            guard pxW > 0, pxH > 0, pxW < 4096, pxH < 4096,
                  let ctx = CGContext(
                      data: nil,
                      width: pxW,
                      height: pxH,
                      bitsPerComponent: 8,
                      bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { continue }

            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.setAllowsFontSmoothing(true)
            ctx.setShouldSmoothFonts(false)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -minX, y: -minY)

            for item in items {
                ctx.saveGState()
                ctx.setFillColor(item.fillColor)
                ctx.textMatrix = item.textMatrix
                var g = item.glyph
                var p = item.position
                CTFontDrawGlyphs(item.font, &g, &p, 1, ctx)
                ctx.restoreGState()
            }

            guard let glyphImage = ctx.makeImage() else { continue }

            let indices = characterRanges.indices.filter {
                NSIntersectionRange(characterRanges[$0], clampedSpan).length > 0
            }
            let times = indices.compactMap { $0 < timing.count ? timing[$0] : nil }
            // Convert Core Text frame coordinates (origin bottom-left of `frameHeight`, top aligned to `bounds.maxY`)
            // into `bounds` coordinates so tile placement matches `CTFrameDraw` to the exact subpixel.
            let tileRect = CGRect(
                x: bounds.minX + minX,
                y: bounds.maxY - (frameHeight - minY),
                width: tileW,
                height: tileH
            )
            tiles.append(Tile(image: glyphImage, rect: tileRect, timings: times))
        }
        return tiles
    }

    private static func extractCGColor(from attrs: NSDictionary) -> CGColor? {
        if let color = attrs[NSAttributedString.Key.foregroundColor] as? PlatformColor {
            return color.cgColor
        }
        if let raw = attrs[kCTForegroundColorAttributeName as NSString] {
            let cf = raw as CFTypeRef
            if CFGetTypeID(cf) == CGColor.typeID {
                return (cf as! CGColor)
            }
            if let color = raw as? PlatformColor {
                return color.cgColor
            }
        }
        return nil
    }
}

/// Timing is absolute: pause and seek never leave an independent animation running.
enum KaraokeGlyphVisualState {
    struct State {
        let reveal: Double
        let lift: Double
        let emphasis: Double
        let glow: Double
    }

    static func state(timing: LyricTimingTextAttribute, at time: TimeInterval) -> State {
        guard !timing.isWhitespace else { return State(reveal: time >= timing.startTime ? 1 : 0, lift: 0, emphasis: 0, glow: 0) }
        let reveal = LyricHighlightRevealProgress.progress(playbackTime: time, timing: timing,
            detectionMode: .character, durationThreshold: 0.95)
        let emphasis = LyricLongToneEmphasis.state(playbackTime: time, timing: timing,
            detectionMode: .character, durationThreshold: 0.95)
        // Buoyant ease-out rise on entry + extra float on held long tones.
        let liftSpan = max(0.24, (timing.endTime - timing.startTime) + 0.28)
        let liftProgress = min(1, max(0, (time - timing.startTime) / liftSpan))
        let baseLift = 1 - pow(1 - liftProgress, 2.8)
        let lift = baseLift + emphasis.envelope * 0.35
        // Smooth luminous attack & lingering bloom tail (Apple Music style).
        let attackRaw = min(1, max(0, (time - timing.startTime) / 0.10))
        let attack = 1 - pow(1 - attackRaw, 2.2)
        let tailRaw = min(1, max(0, 1 - (time - timing.endTime) / 0.68))
        let tail = tailRaw * tailRaw * (3 - 2 * tailRaw)
        return State(reveal: reveal, lift: lift,
                     emphasis: emphasis.envelope * emphasis.expansionAmount,
                     glow: max(emphasis.envelope * emphasis.glowAmount, attack * tail * 0.78))
    }
}
