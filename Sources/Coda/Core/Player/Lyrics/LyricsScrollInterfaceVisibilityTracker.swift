// SPDX-License-Identifier: GPL-3.0-only
// Adapted from MeloX, GPL-3.0-only. See ThirdPartyNotices/MeloX.md.
import CoreGraphics

struct LyricsScrollInterfaceVisibilityTracker {
    /// Minimum deliberate upward scroll distance (pt) required to reveal
    /// collapsed controls. Filters out sub-pixel/few-pixel finger-lift rebounds
    /// and deceleration micro-jitter right after crossing `hideThreshold`.
    static let defaultShowThreshold: CGFloat = 28
    /// Minimum dwell time (seconds) between visibility transitions so rapid
    /// back-and-forth scrolling cannot tear the controls/mask animations apart.
    static let defaultTransitionCooldown: Double = 0.34

    private var downwardDistance: CGFloat = 0
    private var upwardDistance: CGFloat = 0
    private var isInterfaceVisible = true
    private var lastTransitionTime: Double?

    mutating func begin(isInterfaceVisible: Bool) {
        downwardDistance = 0
        upwardDistance = 0
        self.isInterfaceVisible = isInterfaceVisible
    }

    /// Synchronizes tracker visibility with external host state without
    /// clearing an active post-transition cooldown window.
    mutating func sync(isInterfaceVisible: Bool) {
        guard self.isInterfaceVisible != isInterfaceVisible else { return }
        downwardDistance = 0
        upwardDistance = 0
        self.isInterfaceVisible = isInterfaceVisible
    }

    mutating func update(
        offsetDelta: CGFloat,
        hideThreshold: CGFloat,
        showThreshold: CGFloat = defaultShowThreshold,
        timestamp: Double? = nil,
        cooldown: Double = defaultTransitionCooldown
    ) -> Bool? {
        guard offsetDelta.isFinite, hideThreshold.isFinite, showThreshold.isFinite else { return nil }
        guard offsetDelta != 0 else { return nil }

        let inCooldown: Bool
        if let timestamp, let lastTransitionTime, cooldown > 0 {
            inCooldown = (timestamp - lastTransitionTime) < cooldown
        } else {
            inCooldown = false
        }

        if offsetDelta < 0 {
            downwardDistance = 0
            guard !isInterfaceVisible else {
                upwardDistance = 0
                return nil
            }
            upwardDistance += -offsetDelta
            guard !inCooldown, upwardDistance >= max(showThreshold, 1) else { return nil }
            upwardDistance = 0
            isInterfaceVisible = true
            lastTransitionTime = timestamp
            return true
        }

        upwardDistance = 0
        guard isInterfaceVisible else {
            downwardDistance = 0
            return nil
        }
        downwardDistance += offsetDelta
        guard !inCooldown, downwardDistance >= max(hideThreshold, 1) else { return nil }
        downwardDistance = 0
        isInterfaceVisible = false
        lastTransitionTime = timestamp
        return false
    }

    mutating func end() {
        downwardDistance = 0
        upwardDistance = 0
    }
}
