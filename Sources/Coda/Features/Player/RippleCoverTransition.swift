// SPDX-License-Identifier: GPL-3.0-only
// Exact 1:1 port of Heartbeat's RippleCoverTransition (adapted from
// eujinco/ripple-image-transition, MIT License, Copyright Eujin Nam).
// Runs directly through MetalKit so it works identically on iOS 16–27.

import MetalKit
import QuartzCore
import SwiftUI
import os

/// Parameters for one ripple transition. Defaults are verbatim from
/// RippleDefaults.standard (duration 2.0, amplitude 25, frequency 20, decay 3.5, speed 1200)
/// and TransitionRevealTuning.standard (duration 0.45, feather 100).
/// `.ripple` uses these fixed values; `.ripple2` overrides strength (amplitude),
/// density (frequency), duration and softness (feather) from Settings sliders.
struct RippleCoverTransitionTuning: Equatable, Sendable {
    var rippleDuration: TimeInterval = 2.0
    var rippleAmplitude: Double = 25
    var rippleFrequency: Double = 20
    var rippleDecay: Double = 3.5
    var rippleSpeed: Double = 1200
    var revealDuration: TimeInterval { min(0.45, rippleDuration) }
    var revealFeather: CGFloat = 100

    static let standard = RippleCoverTransitionTuning()

    @MainActor
    static func fromSettings(_ settings: SettingsManager) -> RippleCoverTransitionTuning {
        guard settings.coverTransitionStyle == .ripple2 else { return .standard }
        return RippleCoverTransitionTuning(
            rippleDuration: min(max(settings.ripple2Duration, 0.6), 4.0),
            rippleAmplitude: min(max(settings.ripple2Strength, 5), 60),
            rippleFrequency: min(max(settings.ripple2Density, 5), 45),
            revealFeather: CGFloat(min(max(settings.ripple2Softness, 20), 240))
        )
    }
}

/// One song-change cover transition: from the cover currently on screen to the new song's cover.
struct RippleCoverTransition {
    let id = UUID()
    let fromImage: PlatformImage
    let toImage: PlatformImage
    let sourceKey: String?
    let toTrackID: Int
    var tuning: RippleCoverTransitionTuning = .standard
}

/// Queued newest cover if another track finishes downloading while a ripple is still in flight.
struct RipplePendingCover {
    let image: PlatformImage
    let sourceKey: String?
    let trackID: Int
}

#if os(iOS)
final class RippleCoverTransitionRenderer: @unchecked Sendable {
    private static let logger = Logger(subsystem: "wow.caicai.coda", category: "RippleCoverTransition")

    private static let preparation = Task.detached(priority: .userInitiated) { RippleCoverTransitionRenderer() }
    static func prepared() async -> RippleCoverTransitionRenderer { await preparation.value }

    let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?

    var isAvailable: Bool { pipeline != nil && queue != nil }

    private init() {
        let device = MTLCreateSystemDefaultDevice()
        self.device = device
        queue = device?.makeCommandQueue()
        do {
            let library = try device?.makeLibrary(source: Self.shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library?.makeFunction(name: "rippleCoverVertex")
            descriptor.fragmentFunction = library?.makeFunction(name: "rippleCoverFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device?.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            pipeline = nil
            Self.logger.error("Ripple cover pipeline failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func texture(from image: CGImage) throws -> MTLTexture? {
        guard let device else { return nil }
        let width = image.width
        let height = image.height
        if width > 0, height > 0,
           let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            if let data = context.data {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
                descriptor.usage = .shaderRead
                if let texture = device.makeTexture(descriptor: descriptor) {
                    texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                                    withBytes: data, bytesPerRow: width * 4)
                    return texture
                }
            }
        }
        return try MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
            .SRGB: false, .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
        ])
    }

    func render(
        drawable: CAMetalDrawable,
        pass: MTLRenderPassDescriptor,
        from: MTLTexture,
        to: MTLTexture,
        uniforms: Uniforms
    ) {
        guard let pipeline, let queue else { return }
        guard let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = uniforms
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(from, index: 0)
        encoder.setFragmentTexture(to, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }

    struct Uniforms {
        var size: SIMD2<Float>
        var origin: SIMD2<Float>
        var time: Float
        var amplitude: Float
        var frequency: Float
        var decay: Float
        var speed: Float
        var revealDuration: Float
        var maxRadius: Float
        var feather: Float
        var oldAspect: Float
        var newAspect: Float
    }

    static func maxRadius(for size: CGSize, origin: CGPoint, feather: CGFloat) -> CGFloat {
        let safeFeather = max(feather, 0.0001)
        let corners = [
            CGPoint(x: 0, y: 0),
            CGPoint(x: size.width, y: 0),
            CGPoint(x: 0, y: size.height),
            CGPoint(x: size.width, y: size.height),
        ]
        let farthest = corners.map { hypot($0.x - origin.x, $0.y - origin.y) }.max() ?? 0
        return farthest + safeFeather
    }

    static func effectiveAmplitude(_ amplitude: Double) -> Double {
        let safeAmplitude = max(amplitude, 0)
        let softCap = 48.0
        guard safeAmplitude > softCap else { return safeAmplitude }
        return softCap + (safeAmplitude - softCap) * 0.35
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct RippleCoverVertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct RippleCoverUniforms {
        float2 size;
        float2 origin;
        float time;
        float amplitude;
        float frequency;
        float decay;
        float speed;
        float revealDuration;
        float maxRadius;
        float feather;
        float oldAspect;
        float newAspect;
    };

    vertex RippleCoverVertexOut rippleCoverVertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        RippleCoverVertexOut out;
        out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        out.uv = float2(p.x, 1.0 - p.y);
        return out;
    }

    float2 rippleCoverFillUV(float2 uv, float imageAspect, float2 size) {
        float viewAspect = size.x / size.y;
        if (imageAspect > viewAspect) {
            float fraction = viewAspect / imageAspect;
            return float2(0.5 + (uv.x - 0.5) * fraction, uv.y);
        }
        float fraction = imageAspect / viewAspect;
        return float2(uv.x, 0.5 + (uv.y - 0.5) * fraction);
    }

    fragment float4 rippleCoverFragment(
        RippleCoverVertexOut in [[stage_in]],
        texture2d<float> oldTexture [[texture(0)]],
        texture2d<float> newTexture [[texture(1)]],
        constant RippleCoverUniforms &u [[buffer(0)]]
    ) {
        constexpr sampler sampling(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 position = in.uv * u.size;
        float2 delta = position - u.origin;
        float distance = length(delta);
        float safeSpeed = max(fabs(u.speed), 0.0001);
        float delay = distance / safeSpeed;
        float t = max(0.0, u.time - delay);
        float rippleAmount = u.amplitude * sin(u.frequency * t) * exp(-u.decay * t);
        float2 direction = distance > 0.0001 ? (delta / distance) : float2(0.0);
        float2 samplePosition = position + rippleAmount * direction;
        float2 sampleUV = samplePosition / u.size;
        float safeDuration = max(u.revealDuration, 0.0001);
        float progress = clamp(u.time / safeDuration, 0.0, 1.0);
        float radius = progress * u.maxRadius;
        float d = distance;
        float alpha = smoothstep(radius + u.feather, radius - u.feather, d);
        float4 oldColor = oldTexture.sample(sampling, rippleCoverFillUV(sampleUV, u.oldAspect, u.size));
        float4 newColor = newTexture.sample(sampling, rippleCoverFillUV(sampleUV, u.newAspect, u.size));
        float4 color = mix(oldColor, newColor, alpha);
        float safeAmplitude = max(fabs(u.amplitude), 0.0001);
        color.rgb += 0.3 * (rippleAmount / safeAmplitude) * color.a;
        return color;
    }
    """
}

@MainActor
final class RippleCoverTransitionNativeView: MTKView, MTKViewDelegate {
    var transition: RippleCoverTransition? {
        didSet {
            guard transition?.id != oldValue?.id else { return }
            prepareTransition()
        }
    }

    private var renderer: RippleCoverTransitionRenderer?
    private var fromTexture: MTLTexture?
    private var toTexture: MTLTexture?
    private var preparation: Task<Void, Never>?
    private var elapsed: TimeInterval = 0
    private var lastDrawTime: CFTimeInterval?

    init(transition: RippleCoverTransition) {
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = DisplayRefreshPolicy.currentCadence(for: .interactive).preferredFPS
        enableSetNeedsDisplay = false
        isPaused = true
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        delegate = self
        self.transition = transition
        prepareTransition()
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit { preparation?.cancel() }

    private func prepareTransition() {
        preparation?.cancel()
        fromTexture = nil
        toTexture = nil
        renderer = nil
        elapsed = 0
        lastDrawTime = nil
        isPaused = true
        guard let transition else { return }
        preparation = Task { [weak self] in
            let renderer = await RippleCoverTransitionRenderer.prepared()
            guard !Task.isCancelled, let self, self.transition?.id == transition.id,
                  renderer.isAvailable else { return }
            guard let fromCG = transition.fromImage.cgImage,
                  let toCG = transition.toImage.cgImage else { return }
            let fromTexture = try? renderer.texture(from: fromCG)
            let toTexture = try? renderer.texture(from: toCG)
            guard !Task.isCancelled, self.transition?.id == transition.id,
                  let fromTexture, let toTexture else { return }
            self.renderer = renderer
            self.fromTexture = fromTexture
            self.toTexture = toTexture
            self.elapsed = 0
            self.lastDrawTime = nil
            self.preferredFramesPerSecond = DisplayRefreshPolicy.currentCadence(
                for: .interactive,
                windowScreenMaxFPS: self.window?.screen.maximumFramesPerSecond
            ).preferredFPS
            self.isPaused = false
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let renderer, let fromTexture, let toTexture else { return }
        let now = CACurrentMediaTime()
        if let lastDrawTime {
            elapsed += min(max(now - lastDrawTime, 0), 0.1)
        }
        lastDrawTime = now
        guard elapsed < (transition?.tuning.rippleDuration ?? RippleCoverTransitionTuning.standard.rippleDuration) else {
            isPaused = true
            return
        }
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor else { return }
        pass.colorAttachments[0].loadAction = .dontCare
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let origin = CGPoint(x: size.width / 2, y: size.height / 2)
        let tuning = transition?.tuning ?? .standard
        let uniforms = RippleCoverTransitionRenderer.Uniforms(
            size: SIMD2(Float(size.width), Float(size.height)),
            origin: SIMD2(Float(origin.x), Float(origin.y)),
            time: Float(elapsed),
            amplitude: Float(RippleCoverTransitionRenderer.effectiveAmplitude(tuning.rippleAmplitude)),
            frequency: Float(tuning.rippleFrequency),
            decay: Float(tuning.rippleDecay),
            speed: Float(tuning.rippleSpeed),
            revealDuration: Float(tuning.revealDuration),
            maxRadius: Float(RippleCoverTransitionRenderer.maxRadius(for: size, origin: origin, feather: tuning.revealFeather)),
            feather: Float(tuning.revealFeather),
            oldAspect: Float(fromTexture.width) / Float(max(fromTexture.height, 1)),
            newAspect: Float(toTexture.width) / Float(max(toTexture.height, 1)))
        renderer.render(drawable: drawable, pass: pass, from: fromTexture, to: toTexture, uniforms: uniforms)
    }
}

struct RippleCoverTransitionView: UIViewRepresentable {
    let transition: RippleCoverTransition

    func makeUIView(context: Context) -> RippleCoverTransitionNativeView {
        RippleCoverTransitionNativeView(transition: transition)
    }

    func updateUIView(_ view: RippleCoverTransitionNativeView, context: Context) {
        view.transition = transition
    }
}
#else
final class RippleCoverTransitionRenderer {
    var isAvailable: Bool { false }
    static func prepared() async -> RippleCoverTransitionRenderer { RippleCoverTransitionRenderer() }
}

struct RippleCoverTransitionView: View {
    let transition: RippleCoverTransition
    var body: some View { EmptyView() }
}
#endif
