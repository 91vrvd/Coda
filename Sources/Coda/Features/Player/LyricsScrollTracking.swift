import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Keeps `isUserScrolling` true while the person scrolls a lyrics list by hand
/// and for a few seconds after it comes to rest, so follow-the-song auto
/// scrolling does not yank the list back mid-read.
///
/// Uses `onScrollPhaseChange` on iOS 18+/macOS 15+, and a passive KVO observer
/// on `UIScrollView` on iOS 16–17 so zero competing gesture recognizers are
/// attached to the scroll view.
private struct LyricsScrollTracking: ViewModifier {
    @Binding var isUserScrolling: Bool
    let onResume: () -> Void

    @State private var resumeTimer = ScrollResumeDeadline()

    private static let holdSeconds: TimeInterval = 3.0

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 18, macOS 15, *) {
                content.onScrollPhaseChange { _, phase in
                    switch phase {
                    case .interacting, .decelerating:
                        resumeTimer.hold()
                        if !isUserScrolling { isUserScrolling = true }
                    case .tracking:
                        if isUserScrolling { resumeTimer.hold() }
                    case .idle, .animating:
                        if isUserScrolling { scheduleResume() }
                    @unknown default:
                        break
                    }
                }
            } else {
                #if os(iOS)
                content.background {
                    LegacyScrollViewPhaseProbe(
                        onUserScrollActivity: {
                            resumeTimer.hold()
                            if !isUserScrolling { isUserScrolling = true }
                            scheduleResume()
                        },
                        onUserScrollEnded: {
                            if isUserScrolling { scheduleResume() }
                        }
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                #else
                content
                #endif
            }
        }
        .onPreferenceChange(LyricsScrollOffset.self) { _ in
            // Inertia is still manual browsing. Extend the deadline in place
            // without cancelling/recreating a Task on every scroll frame.
            if isUserScrolling { scheduleResume() }
        }
        .onDisappear {
            resumeTimer.cancel()
            isUserScrolling = false
        }
    }

    private func scheduleResume() {
        resumeTimer.schedule(after: Self.holdSeconds) {
            guard isUserScrolling else { return }
            isUserScrolling = false
            onResume()
        }
    }
}

/// Deadline-based single-task timer so 120Hz scroll frames only bump a timestamp.
@MainActor
private final class ScrollResumeDeadline {
    private var deadline: TimeInterval = 0
    private var task: Task<Void, Never>?

    func hold() {
        task?.cancel()
        task = nil
        deadline = .infinity
    }

    func schedule(after seconds: TimeInterval, onFire: @escaping @MainActor () -> Void) {
        let next = ProcessInfo.processInfo.systemUptime + seconds
        deadline = next
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let remaining = self.deadline - ProcessInfo.processInfo.systemUptime
                if !remaining.isFinite {
                    self.task = nil
                    return
                }
                if remaining <= 0.02 {
                    self.task = nil
                    onFire()
                    return
                }
                let nanos = UInt64(max(0.05, remaining) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        deadline = 0
    }
}

#if os(iOS)
/// Observes the enclosing `UIScrollView`'s `contentOffset` via KVO without
/// installing any `UIGestureRecognizer` that could compete with scrolling.
private struct LegacyScrollViewPhaseProbe: UIViewRepresentable {
    let onUserScrollActivity: () -> Void
    let onUserScrollEnded: () -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onUserScrollActivity = onUserScrollActivity
        uiView.onUserScrollEnded = onUserScrollEnded
        uiView.attachIfNeeded()
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: Void) {
        uiView.detach()
    }

    final class ProbeView: UIView {
        var onUserScrollActivity: (() -> Void)?
        var onUserScrollEnded: (() -> Void)?
        private weak var scrollView: UIScrollView?
        private var offsetObservation: NSKeyValueObservation?
        private var wasUserMoving = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                attachIfNeeded()
            } else {
                detach()
            }
        }

        func attachIfNeeded() {
            guard scrollView == nil else { return }
            var cursor = superview
            while let current = cursor {
                if let sv = current as? UIScrollView {
                    scrollView = sv
                    offsetObservation = sv.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
                        Task { @MainActor [weak self, weak sv] in
                            guard let self, let sv else { return }
                            let moving = sv.isDragging || sv.isDecelerating
                            if moving {
                                self.wasUserMoving = true
                                self.onUserScrollActivity?()
                            } else if self.wasUserMoving {
                                self.wasUserMoving = false
                                self.onUserScrollEnded?()
                            }
                        }
                    }
                    return
                }
                cursor = current.superview
            }
        }

        func detach() {
            offsetObservation?.invalidate()
            offsetObservation = nil
            scrollView = nil
            wasUserMoving = false
        }
    }
}
#endif

extension View {
    /// Tracks manual scrolling of a lyrics list; see `LyricsScrollTracking`.
    /// `onResume` runs once the hold after a manual scroll runs out.
    func lyricsScrollTracking(
        isUserScrolling: Binding<Bool>,
        onResume: @escaping () -> Void = {}
    ) -> some View {
        modifier(LyricsScrollTracking(isUserScrolling: isUserScrolling, onResume: onResume))
    }
}

/// Read by the tracking modifier itself, so scroll frames do not re-render
/// the lyric column's entire row tree just to reset the idle timer.
struct LyricsScrollOffset: PreferenceKey {
    static let defaultValue: CGFloat? = nil

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}
