import AVFoundation
import XCTest
@testable import DeckHarness

/// Exercises the real iOS manual-render adapter on macOS without starting
/// output hardware, the microphone or a source/network request.
final class DryRenderTests: XCTestCase {
    func testDryAndWetManualRender() throws {
        for sampleRate in [44_100.0, 48_000.0] {
            for mix: Float in [0, 12, 0] {
                let configuration = StudioRenderConfiguration(
                    fxEnabled: true, eqGains: [1] + [Float](repeating: 0, count: 9),
                    reverbKind: .studio, reverbWetMix: mix, antiClippingEnabled: false)
                try render(rate: sampleRate, configuration: configuration)
            }
            let zeroReverbWithSpatial = StudioRenderConfiguration(
                fxEnabled: true,
                eqGains: [Float](repeating: 0, count: 10),
                reverbKind: .off,
                reverbWetMix: 0,
                antiClippingEnabled: true,
                spatialSnapshot: StudioDSPSnapshot(
                    stereoWidth: 1.15, balance: 0, spatialMode: .surround3D, spatialDepth: 0.45,
                    headphoneCrossfeed: 0.18, bassPunch: 0.25, detailExciter: 0.2,
                    tubeWarmth: 0.2, transientClarity: 0.15, formantShift: 0,
                    dspVocalSuppression: 0, softLimiterEnabled: true
                )
            )
            try render(rate: sampleRate, configuration: zeroReverbWithSpatial)
            try render(rate: sampleRate, configuration: .bypass)
        }
    }

    private func render(rate: Double, configuration: StudioRenderConfiguration) throws {
        let interleaved = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32,
            sampleRate: rate, channels: 2, interleaved: true))
        let context = AudioPlayerContext()
        let renderer = AudioRendererContext(configuration: .default, outputAudioFormat: interleaved)
        defer { renderer.clean() }
        let processor = AudioPlayerRenderProcessor(playerContext: context, rendererContext: renderer,
                                                    outputAudioFormat: interleaved.basicStreamDescription)
        let source = SyntheticStream()
        let entry = AudioEntry(source: source, entryId: AudioEntryId(id: "tone"), outputAudioFormat: interleaved)
        context.audioPlayingEntry = entry
        context.audioReadingEntry = entry
        context.setInternalState(to: .playing)
        renderer.bufferContext.frameUsedCount = 8192
        let raw = try XCTUnwrap(renderer.audioBuffer.mData?.assumingMemoryBound(to: Float.self))
        for i in 0..<8192 {
            raw[2*i] = 0.15 * sin(Float(i) * 0.09)
            raw[2*i+1] = 0.2 * cos(Float(i) * 0.04)
        }
        let engine = AVAudioEngine(), chain = StudioAudioChain(includeOutputLimiter: true)
        try engine.enableManualRenderingMode(.realtime, format: interleaved, maximumFrameCount: maxFramesPerSlice)
        XCTAssertTrue(engine.inputNode.setManualRenderingInputPCMFormat(interleaved) {
            processor.inRender(inNumberFrames: $0)
        })
        chain.apply(configuration)
        let effects = chain.streamingNodes(for: configuration)
        effects.forEach(engine.attach)
        AudioPlayer.wire(engine: engine, format: interleaved, timePitch: nil, effects: effects)
        processor.renderBlock = engine.manualRenderingBlock
        engine.prepare()
        try engine.start()
        defer { engine.stop(); processor.renderBlock = nil; engine.disableManualRenderingMode() }
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: interleaved, frameCapacity: 1024))
        pcm.frameLength = 1024
        XCTAssertNotEqual(renderer.inputAudioBufferList[0].mBuffers.mData, pcm.mutableAudioBufferList.pointee.mBuffers.mData)
        var flags = AudioUnitRenderActionFlags()
        for _ in 0..<3 {
            XCTAssertEqual(processor.render(inNumberFrames: 1024, ioData: pcm.mutableAudioBufferList, flags: &flags), noErr)
            let samples = try XCTUnwrap(pcm.floatChannelData?[0])
            let peak = UnsafeBufferPointer(start: samples, count: 2048).reduce(Float.zero) { max($0,abs($1)) }
            XCTAssertGreaterThan(peak, 0.001)
            XCTAssertLessThan(peak, 1.0)
        }
        XCTAssertGreaterThan(entry.framesPlayed, 0)
    }
}

private final class SyntheticStream: CoreAudioStreamSource {
    var position = 0
    let length = 0
    let audioFileHint = kAudioFileWAVEType
    weak var delegate: AudioStreamSourceDelegate?
    let underlyingQueue = DispatchQueue(label: "coda.test.synthetic")
    func seek(at offset: Int) { position = offset }
    func close() {}
    func suspend() {}
    func resume() {}
}
