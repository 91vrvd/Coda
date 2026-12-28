import Foundation

/// Cross-version safe SF Symbols avoiding iOS 17+ / macOS 14+ missing-glyph blanks on iOS 16.
public enum CodaSymbols {
    /// Song recognition icon. `waveform.badge.magnifyingglass` requires iOS 17 / macOS 14;
    /// iOS 16 uses `waveform.and.magnifyingglass` (available since iOS 15).
    public static var songRecognition: String {
        if #available(iOS 17.0, macOS 14.0, *) {
            return "waveform.badge.magnifyingglass"
        }
        return "waveform.and.magnifyingglass"
    }

    public static func songRecognition(isIOS17OrLater: Bool) -> String {
        isIOS17OrLater ? "waveform.badge.magnifyingglass" : "waveform.and.magnifyingglass"
    }
}
