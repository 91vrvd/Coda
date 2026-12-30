import Foundation

/// Cross-version safe SF Symbols avoiding iOS 17+/18+ missing-glyph blanks on iOS 16
/// and guarding iOS 16.1+ symbols on iOS 16.0.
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

    /// Playback speed icon (`gauge.with.dots.needle.67percent` requires iOS 17 / macOS 14).
    public static var playbackSpeed: String {
        if #available(iOS 17.0, macOS 14.0, *) {
            return "gauge.with.dots.needle.67percent"
        }
        return "gauge.medium"
    }

    public static func playbackSpeed(isIOS17OrLater: Bool) -> String {
        isIOS17OrLater ? "gauge.with.dots.needle.67percent" : "gauge.medium"
    }

    /// Song transition / AutoMix icon (`point.topleft.down.to.point.bottomright.curvepath` requires iOS 17 / macOS 14).
    public static var songTransition: String {
        if #available(iOS 17.0, macOS 14.0, *) {
            return "point.topleft.down.to.point.bottomright.curvepath"
        }
        return "arrow.triangle.merge"
    }

    public static func songTransition(isIOS17OrLater: Bool) -> String {
        isIOS17OrLater ? "point.topleft.down.to.point.bottomright.curvepath" : "arrow.triangle.merge"
    }

    /// Desktop lyrics toggle icon (`inset.filled.bottomthird.square` requires iOS 18 / macOS 15).
    public static var desktopLyrics: String {
        if #available(iOS 18.0, macOS 15.0, *) {
            return "inset.filled.bottomthird.square"
        }
        return "rectangle.bottomthird.inset.filled"
    }

    public static func desktopLyrics(isIOS18OrLater: Bool) -> String {
        isIOS18OrLater ? "inset.filled.bottomthird.square" : "rectangle.bottomthird.inset.filled"
    }

    /// Folia Tilt stage icon (`rectangle.portrait.rotate` requires iOS 17 / macOS 14).
    public static var foliaTiltStage: String {
        if #available(iOS 17.0, macOS 14.0, *) {
            return "rectangle.portrait.rotate"
        }
        return "rotate.right"
    }

    public static func foliaTiltStage(isIOS17OrLater: Bool) -> String {
        isIOS17OrLater ? "rectangle.portrait.rotate" : "rotate.right"
    }

    /// Music video unavailable icon (`film.slash` does not exist in SF Symbols).
    public static let musicVideoUnavailable = "video.slash"

    /// Driving mode icon (`steeringwheel` requires iOS 16.1).
    public static var steeringWheel: String {
        if #available(iOS 16.1, macOS 13.0, *) {
            return "steeringwheel"
        }
        return "car.fill"
    }

    /// Car cast control icon (`car.front.waves.up` requires iOS 16.1).
    public static var carCast: String {
        if #available(iOS 16.1, macOS 13.0, *) {
            return "car.front.waves.up"
        }
        return "car.fill"
    }
}
