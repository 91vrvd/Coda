import Foundation

/// The three controls edit the same ten gains stored with all existing
/// presets. Merely opening this editor never flattens a custom curve.
enum StudioToneBand: String, CaseIterable {
    case bass, middle, treble

    var title: String {
        switch self {
        case .bass: return String(localized: "低频 · 32–125 Hz")
        case .middle: return String(localized: "中频 · 250 Hz–2 kHz")
        case .treble: return String(localized: "高频 · 4–16 kHz")
        }
    }

    private var indices: Range<Int> {
        switch self {
        case .bass: return 0..<3
        case .middle: return 3..<7
        case .treble: return 7..<10
        }
    }

    func level(in gains: [Float]) -> Float {
        guard gains.count == 10 else { return 0 }
        return gains[indices].reduce(0, +) / Float(indices.count)
    }

    func adjusting(_ gains: [Float], to level: Float) -> [Float] {
        guard gains.count == 10, level.isFinite else { return gains }
        let delta = min(12, max(-12, level)) - self.level(in: gains)
        var result = gains
        for index in indices {
            result[index] = min(12, max(-12, gains[index] + delta))
        }
        return result
    }
}
