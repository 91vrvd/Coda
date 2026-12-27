import Foundation
import QuartzCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Adaptive ProMotion (120Hz) & low-power / thermal frame-rate policy shared across
/// karaoke lyrics, Metal cover transitions, marquee scroll animations, fluid
/// artwork backdrops, and interactive liquid-glass surfaces.
enum DisplayRefreshPolicy {
    enum Workload: Sendable, Equatable {
        /// Precision interactive motion: karaoke syllable sweep, water-ripple cover transition,
        /// and liquid-glass tab lens. Targets 120Hz on ProMotion displays when cool & normal power.
        case interactive
        /// Smooth horizontal text glide (runs inside Core Animation render server).
        case marquee
        /// Active artwork/darkness crossfade on Now Playing fluid backdrop (60Hz on ProMotion).
        case fluidBackdropTransition
        /// Calm ambient drift on Now Playing fluid backdrop (40Hz ProMotion = 120/3 divisor, 24Hz eco).
        case fluidBackdropIdle
    }

    struct Cadence: Sendable, Equatable {
        let minimumFPS: Int
        let maximumFPS: Int
        let preferredFPS: Int

        var frameRateRange: CAFrameRateRange {
            CAFrameRateRange(
                minimum: Float(minimumFPS),
                maximum: Float(maximumFPS),
                preferred: Float(preferredFPS)
            )
        }

        /// Forgiving minimum elapsed wall-clock gate for manual `step` throttling so callbacks
        /// arriving a fraction early on ProMotion aren't dropped into half-rate judder.
        var minStepInterval: TimeInterval {
            1.0 / Double(max(1, preferredFPS) + 4)
        }
    }

    /// Pure policy decision (fully unit-testable across hardware, power & thermal states).
    static func cadence(
        for workload: Workload,
        displayMaxFPS: Int,
        appLowPowerMode: Bool,
        systemLowPowerMode: Bool,
        thermalState: ProcessInfo.ThermalState
    ) -> Cadence {
        let clampedMax = max(60, min(120, displayMaxFPS))
        let isProMotion = clampedMax >= 90
        let isConstrained = appLowPowerMode
            || systemLowPowerMode
            || thermalState == .serious
            || thermalState == .critical

        switch workload {
        case .interactive:
            // Preserve fluid 60fps interaction even in eco/low-power or serious thermal states;
            // only drop to 30fps under critical thermal pressure. Save power by pausing idle work.
            if thermalState == .critical {
                return Cadence(minimumFPS: 24, maximumFPS: 48, preferredFPS: 30)
            }
            if isConstrained {
                return Cadence(minimumFPS: 48, maximumFPS: 60, preferredFPS: 60)
            }
            if isProMotion {
                return Cadence(minimumFPS: 80, maximumFPS: clampedMax, preferredFPS: clampedMax)
            }
            return Cadence(minimumFPS: 48, maximumFPS: 60, preferredFPS: 60)

        case .marquee:
            if isConstrained {
                return Cadence(minimumFPS: 24, maximumFPS: 48, preferredFPS: 30)
            }
            if isProMotion {
                return Cadence(minimumFPS: 60, maximumFPS: clampedMax, preferredFPS: clampedMax)
            }
            return Cadence(minimumFPS: 48, maximumFPS: 60, preferredFPS: 60)

        case .fluidBackdropTransition:
            if isConstrained {
                return Cadence(minimumFPS: 24, maximumFPS: 36, preferredFPS: 30)
            }
            if isProMotion {
                return Cadence(minimumFPS: 40, maximumFPS: 60, preferredFPS: 60)
            }
            return Cadence(minimumFPS: 30, maximumFPS: 60, preferredFPS: 48)

        case .fluidBackdropIdle:
            if isConstrained {
                return Cadence(minimumFPS: 15, maximumFPS: 24, preferredFPS: 24)
            }
            if isProMotion {
                return Cadence(minimumFPS: 24, maximumFPS: 40, preferredFPS: 40)
            }
            return Cadence(minimumFPS: 20, maximumFPS: 30, preferredFPS: 30)
        }
    }

    @MainActor
    static func currentDisplayMaxFPS(windowScreenMaxFPS: Int? = nil) -> Int {
        if let explicit = windowScreenMaxFPS, explicit > 0 {
            return max(60, min(120, explicit))
        }
        #if os(iOS)
        return max(60, min(120, UIScreen.main.maximumFramesPerSecond))
        #elseif os(macOS)
        return max(60, min(120, NSScreen.main?.maximumFramesPerSecond ?? 60))
        #else
        return 60
        #endif
    }

    @MainActor
    static func currentCadence(
        for workload: Workload,
        windowScreenMaxFPS: Int? = nil
    ) -> Cadence {
        let settings = SettingsManager.shared
        // Pure Vanilla mode keeps full 120Hz/60Hz interaction smoothness; power saving only tracks `lowPowerMode`.
        let appLowPower = settings.lowPowerMode
        return cadence(
            for: workload,
            displayMaxFPS: currentDisplayMaxFPS(windowScreenMaxFPS: windowScreenMaxFPS),
            appLowPowerMode: appLowPower,
            systemLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermalState: ProcessInfo.processInfo.thermalState
        )
    }
}
