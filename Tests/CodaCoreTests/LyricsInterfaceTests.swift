import CoreGraphics
import Testing
@testable import CodaCore

@Suite("Lyrics interface scrolling")
struct LyricsInterfaceTests {
    @Test func forwardBrowsingHidesAt200PointsAndIgnoresMicroJitterBeforeDeliberateReverse() {
        var tracker = LyricsScrollInterfaceVisibilityTracker()
        tracker.begin(isInterfaceVisible: true)
        #expect(tracker.update(offsetDelta: 120, hideThreshold: 200, timestamp: 1.0) == nil)
        #expect(tracker.update(offsetDelta: 79, hideThreshold: 200, timestamp: 1.1) == nil)
        #expect(tracker.update(offsetDelta: 1, hideThreshold: 200, timestamp: 1.2) == false)
        #expect(tracker.update(offsetDelta: 50, hideThreshold: 200, timestamp: 1.25) == nil)
        // Finger-lift micro-jitter (0.5pt..20pt) must NOT cancel collapse and flicker controls.
        #expect(tracker.update(offsetDelta: -0.5, hideThreshold: 200, timestamp: 1.28) == nil)
        #expect(tracker.update(offsetDelta: -10, hideThreshold: 200, timestamp: 1.60) == nil)
        #expect(tracker.update(offsetDelta: -17, hideThreshold: 200, timestamp: 1.65) == nil)
        // Crossing the 28pt deliberate upward threshold after cooldown reveals controls cleanly.
        #expect(tracker.update(offsetDelta: -1, hideThreshold: 200, timestamp: 1.70) == true)
    }

    @Test func cooldownPreventsRapidFlipFlopDuringTransitionAnimation() {
        var tracker = LyricsScrollInterfaceVisibilityTracker()
        tracker.begin(isInterfaceVisible: true)
        #expect(tracker.update(offsetDelta: 200, hideThreshold: 200, timestamp: 10.0) == false)
        // Immediate strong reversal within 0.34s cooldown does not tear the running hide animation.
        #expect(tracker.update(offsetDelta: -60, hideThreshold: 200, timestamp: 10.10) == nil)
        #expect(tracker.update(offsetDelta: -20, hideThreshold: 200, timestamp: 10.25) == nil)
        // Once cooldown expires, continued upward browsing reveals controls immediately.
        #expect(tracker.update(offsetDelta: -1, hideThreshold: 200, timestamp: 10.35) == true)
    }

    @Test func syncPreservesActiveCooldownWindow() {
        var tracker = LyricsScrollInterfaceVisibilityTracker()
        tracker.begin(isInterfaceVisible: true)
        #expect(tracker.update(offsetDelta: 200, hideThreshold: 200, timestamp: 5.0) == false)
        // SwiftUI's updateUIView syncing to the same collapsed state must not clear cooldown.
        tracker.sync(isInterfaceVisible: false)
        #expect(tracker.update(offsetDelta: -40, hideThreshold: 200, timestamp: 5.10) == nil)
        #expect(tracker.update(offsetDelta: -1, hideThreshold: 200, timestamp: 5.36) == true)
    }

    @Test func changingDirectionResetsAccumulatedDistance() {
        var tracker = LyricsScrollInterfaceVisibilityTracker()
        tracker.begin(isInterfaceVisible: true)
        #expect(tracker.update(offsetDelta: 150, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: -20, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: 150, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: 50, hideThreshold: 200) == false)
    }

    @Test func newGestureDoesNotInheritPreviousGestureDistance() {
        var tracker = LyricsScrollInterfaceVisibilityTracker()
        tracker.begin(isInterfaceVisible: true)
        #expect(tracker.update(offsetDelta: 180, hideThreshold: 200) == nil)
        tracker.end()
        tracker.begin(isInterfaceVisible: true)
        #expect(tracker.update(offsetDelta: 30, hideThreshold: 200) == nil)
    }

    @Test func reverseScrollRestoresAnAutomaticallyHiddenInterfaceAfterThreshold() {
        var tracker = LyricsScrollInterfaceVisibilityTracker()
        tracker.begin(isInterfaceVisible: false)
        #expect(tracker.update(offsetDelta: 50, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: -12, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: -16, hideThreshold: 200) == true)
        #expect(tracker.update(offsetDelta: -30, hideThreshold: 200) == nil)
    }

    @Test func invalidOrStationaryOffsetsDoNotChangeVisibility() {
        var tracker = LyricsScrollInterfaceVisibilityTracker()
        tracker.begin(isInterfaceVisible: true)
        #expect(tracker.update(offsetDelta: .nan, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: .infinity, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: 0, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: 200, hideThreshold: .nan) == nil)
        #expect(tracker.update(offsetDelta: 199, hideThreshold: 200) == nil)
        #expect(tracker.update(offsetDelta: 1, hideThreshold: 200) == false)
    }
}
