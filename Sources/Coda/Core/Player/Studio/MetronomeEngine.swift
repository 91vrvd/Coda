import AVFoundation
import Foundation
import os

/// Standalone, zero-idle-CPU synthesized practice metronome for music rehearsal.
/// Runs its own lightweight `AVAudioEngine` only while enabled and stops cleanly.
@MainActor
final class MetronomeEngine: ObservableObject {
    static let shared = MetronomeEngine()

    @Published var isRunning = false
    @Published var bpm: Double = 100 {
        didSet {
            let clamped = min(max(bpm, 40), 240)
            if bpm != clamped { bpm = clamped }
            syncParams()
        }
    }
    @Published var timeSignature: MetronomeTimeSignature = .fourFour {
        didSet { syncParams() }
    }
    @Published var volume: Float = 0.65 {
        didSet { syncParams() }
    }
    @Published private(set) var currentBeat: Int = 0

    private struct RenderParams: Sendable {
        var bpm: Double = 100
        var beatsPerBar: Int = 4
        var volume: Float = 0.65
    }

    private let paramsLock = OSAllocatedUnfairLock<RenderParams>(initialState: RenderParams())
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?

    private init() {}

    func toggle() {
        isRunning ? stop() : start()
    }

    func start() {
        guard !isRunning else { return }
        syncParams()
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let sr = format.sampleRate
        let lock = paramsLock

        var sampleCursor: Int64 = 0
        var beatIndex: Int = 0
        var clickRemaining: Int = 0
        var clickTotal: Int = 1
        var clickFreq: Double = 1400
        var clickPhase: Double = 0

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            let params = lock.withLock { $0 }
            let samplesPerBeat = max(Int64(sr * 60.0 / max(params.bpm, 40)), 2205)
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let left = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }

            for i in 0..<Int(frameCount) {
                if sampleCursor % samplesPerBeat == 0 {
                    let isAccent = (beatIndex % max(1, params.beatsPerBar)) == 0
                    clickTotal = Int(sr * 0.028) // crisp 28ms percussive woodblock tick
                    clickRemaining = clickTotal
                    clickFreq = isAccent ? 1560.0 : 1040.0
                    clickPhase = 0
                    let reportedBeat = (beatIndex % max(1, params.beatsPerBar)) + 1
                    beatIndex += 1
                    Task { @MainActor [weak self] in
                        self?.currentBeat = reportedBeat
                    }
                }
                var sample: Float = 0
                if clickRemaining > 0 {
                    let env = Float(clickRemaining) / Float(clickTotal)
                    let shaped = env * env * env
                    sample = Float(sin(clickPhase)) * shaped * params.volume * 0.75
                    clickPhase += (2.0 * Double.pi * clickFreq) / sr
                    clickRemaining -= 1
                }
                left[i] = sample
                right[i] = sample
                sampleCursor += 1
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
            self.engine = engine
            self.sourceNode = node
            isRunning = true
        } catch {
            engine.stop()
            isRunning = false
        }
    }

    func stop() {
        engine?.stop()
        engine = nil
        sourceNode = nil
        isRunning = false
        currentBeat = 0
    }

    private func syncParams() {
        let p = RenderParams(bpm: bpm, beatsPerBar: timeSignature.beatsPerBar, volume: volume)
        paramsLock.withLock { $0 = p }
    }
}
