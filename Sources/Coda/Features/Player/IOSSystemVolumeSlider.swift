import SwiftUI
#if os(iOS)
import AVFAudio
import MediaPlayer
import UIKit
#endif

/// Cross-platform in-app volume bar with explicit `-` / slider / `+` buttons and visible thumb.
/// On iOS, this is only used when the user explicitly opts into independent in-app software gain
/// (or on macOS/Simulator). For real hardware/Bluetooth volume sync on iOS, use `IOSSystemVolumeSlider`.
struct InAppVolumeControlBar: View {
    @ObservedObject var player: PlayerService
    var trackHeight: CGFloat = NowPlayingSliderStyle.trackHeight
    var fillColor: Color = .white
    var trackColor: Color = .white.opacity(NowPlayingSliderStyle.trackOpacity)
    var buttonTint: Color = .white.opacity(0.88)
    var showsPercentage = true
    var buttonSize: CGFloat = 28
    var badgeText: String? = nil

    private let step: Float = 0.08

    var body: some View {
        HStack(spacing: 10) {
            if let badgeText, !badgeText.isEmpty {
                Text(badgeText)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(buttonTint.opacity(0.9))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(fillColor.opacity(0.14), in: Capsule())
                    .fixedSize()
            }

            Button {
                adjust(by: -step)
            } label: {
                Image(systemName: player.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.1.fill")
                    .font(.system(size: max(13, buttonSize * 0.48), weight: .semibold))
                    .foregroundStyle(buttonTint)
                    .frame(width: buttonSize, height: buttonSize)
                    .background(fillColor.opacity(0.12), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("减小音量")

            PlayerSlider(
                fraction: Double(player.volume),
                fillColor: fillColor,
                trackColor: trackColor,
                trackHeight: trackHeight,
                onChanged: { value in
                    player.volume = Float(min(max(value, 0), 1))
                }
            )
            .frame(height: max(28, buttonSize))
            .frame(maxWidth: .infinity)
            .layoutPriority(1)

            Button {
                adjust(by: step)
            } label: {
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: max(13, buttonSize * 0.48), weight: .semibold))
                    .foregroundStyle(buttonTint)
                    .frame(width: buttonSize, height: buttonSize)
                    .background(fillColor.opacity(0.12), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("增大音量")

            if showsPercentage {
                Text("\(Int((player.volume * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(buttonTint.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 38, alignment: .trailing)
            }
        }
    }

    private func adjust(by delta: Float) {
        let clamped = min(max(player.volume + delta, 0), 1)
        player.volume = (clamped * 100).rounded() / 100
    }
}

#if os(iOS)
/// Shared observer tracking `AVAudioSession.outputVolume` reliably across route changes,
/// interruptions, background→foreground returns, and media-server resets.
@MainActor
final class IOSSystemVolumeMonitor: ObservableObject {
    static let shared = IOSSystemVolumeMonitor()

    @Published private(set) var fraction: Double = Double(AVAudioSession.sharedInstance().outputVolume)
    private var observation: NSKeyValueObservation?
    private var notifications: [NSObjectProtocol] = []

    private init() {
        installKVO()
        installNotifications()
    }

    func refresh() {
        let latest = Double(AVAudioSession.sharedInstance().outputVolume)
        if abs(latest - fraction) > 0.0005 {
            fraction = latest
        }
    }

    private func installKVO() {
        observation?.invalidate()
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.initial, .new]) {
            [weak self] session, _ in
            let next = Double(session.outputVolume)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if abs(next - self.fraction) > 0.0005 {
                    self.fraction = next
                }
            }
        }
    }

    private func installNotifications() {
        let center = NotificationCenter.default
        let routeObs = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
                // Car Bluetooth AVRCP often publishes its synced absolute volume a beat after route switch.
                try? await Task.sleep(for: .milliseconds(250))
                self?.refresh()
            }
        }
        let interruptObs = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        let resetObs = center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.installKVO()
                self?.refresh()
            }
        }
        let fgObs = center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        let activeObs = center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        notifications = [routeObs, interruptObs, resetObs, fgObs, activeObs]
    }
}

/// Native iOS system-volume slider backed by `MPVolumeView`.
/// - Stays strictly synchronized with iPhone hardware buttons and car Bluetooth AVRCP absolute volume.
/// - Honestly detects when an external route forbids software control (fixed CarPlay / USB DAC / HDMI)
///   and shows a read-only notice instead of faking a writable slider.
struct IOSSystemVolumeSlider: View {
    var trackHeight: CGFloat = NowPlayingSliderStyle.trackHeight
    var showsLevelIcon = false
    var showsStepButtons = true
    var showsPercentage = true
    @ObservedObject private var volume = IOSSystemVolumeMonitor.shared
    @ObservedObject private var bluetooth = BluetoothAudioMonitor.shared
    @State private var nudgeDelta: Float = 0
    @State private var nudgeToken: Int = 0
    @State private var sliderAvailable = true
    @State private var sliderWidth: Double = 200

    private var capability: AudioVolumeControlCapability {
        BluetoothVolumeRoutingPolicy.evaluate(
            ports: bluetooth.activePortKinds,
            deviceName: bluetooth.outputDeviceName,
            sliderIsEnabled: sliderAvailable,
            sliderIsHidden: false,
            sliderWidth: sliderWidth
        )
    }

    var body: some View {
        ZStack {
            // Keep MPVolumeView mounted even when reporting external control so iOS updates it
            // immediately if the route switches back to a controllable Bluetooth/speaker device.
            sliderRow
                .opacity(isExternalControlled ? 0.01 : 1)
                .allowsHitTesting(!isExternalControlled)
                .accessibilityHidden(isExternalControlled)

            if case let .externalHardwareControlled(deviceName, reason) = capability {
                HStack(spacing: 8) {
                    Image(systemName: bluetooth.isCarAudioConnected ? "car.fill" : "hifispeaker.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("音量由外设控制 · \(deviceName)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(reason)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.white.opacity(0.12), in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityLabel("音量由 \(deviceName) 控制，\(reason)")
            }
        }
        .onAppear {
            volume.refresh()
            bluetooth.refreshRoute(notifyIfActivated: false)
        }
    }

    private var isExternalControlled: Bool {
        if case .externalHardwareControlled = capability { return true }
        return false
    }

    private var routeBadge: String? {
        if case let .systemControllable(label) = capability { return label }
        return nil
    }

    private var sliderRow: some View {
        HStack(spacing: Theme.Spacing.control) {
            if let badge = routeBadge {
                Text(badge)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.15), in: Capsule())
                    .fixedSize()
            }

            if showsStepButtons {
                Button {
                    nudge(by: -0.0625)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("减小系统音量")
            }

            SystemVolumeBridge(
                trackHeight: trackHeight,
                nudgeDelta: nudgeDelta,
                nudgeToken: nudgeToken,
                onAvailabilityChange: { enabled, width in
                    if sliderAvailable != enabled { sliderAvailable = enabled }
                    if abs(sliderWidth - width) > 2 { sliderWidth = width }
                }
            )
            .frame(maxWidth: .infinity)
            .layoutPriority(1)

            if showsStepButtons {
                Button {
                    nudge(by: 0.0625)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("增大系统音量")
            }

            if showsLevelIcon {
                PlayerVolumeIcon(volume: volume.fraction)
            }

            if showsPercentage {
                Text("\(Int((volume.fraction * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 38, alignment: .trailing)
            }
        }
    }

    private func nudge(by delta: Float) {
        nudgeDelta = delta
        nudgeToken &+= 1
    }

    private struct SystemVolumeBridge: UIViewRepresentable {
        let trackHeight: CGFloat
        let nudgeDelta: Float
        let nudgeToken: Int
        let onAvailabilityChange: (Bool, Double) -> Void

        final class Coordinator {
            var lastToken = 0
        }

        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeUIView(context: Context) -> CompactVolumeView {
            let view = CompactVolumeView(trackHeight: trackHeight)
            view.onAvailabilityChange = onAvailabilityChange
            return view
        }

        func updateUIView(_ view: CompactVolumeView, context: Context) {
            view.onAvailabilityChange = onAvailabilityChange
            view.applyStyle(trackHeight: trackHeight)
            if context.coordinator.lastToken != nudgeToken {
                context.coordinator.lastToken = nudgeToken
                view.nudgeVolume(by: nudgeDelta)
            }
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView: CompactVolumeView,
                         context: Context) -> CGSize? {
            CGSize(width: proposal.width ?? 200, height: proposal.height ?? 44)
        }
    }

    private final class CompactVolumeView: MPVolumeView {
        private var styledTrackHeight: CGFloat?
        var onAvailabilityChange: ((Bool, Double) -> Void)?
        private var lastReportedEnabled: Bool?
        private var lastReportedWidth: Double = -1

        init(trackHeight: CGFloat) {
            super.init(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
            backgroundColor = .clear
            showsRouteButton = false
            showsVolumeSlider = true
            applyStyle(trackHeight: trackHeight)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect { bounds }

        override func layoutSubviews() {
            super.layoutSubviews()
            if let slider = findVolumeSlider(in: self) {
                slider.isContinuous = true
                slider.isUserInteractionEnabled = true
                slider.accessibilityLabel = "系统音量"
                reportAvailability(enabled: slider.isEnabled && !slider.isHidden, width: Double(slider.bounds.width))
            } else {
                reportAvailability(enabled: false, width: 0)
            }
        }

        private func reportAvailability(enabled: Bool, width: Double) {
            guard lastReportedEnabled != enabled || abs(lastReportedWidth - width) > 2 else { return }
            lastReportedEnabled = enabled
            lastReportedWidth = width
            DispatchQueue.main.async { [weak self] in
                self?.onAvailabilityChange?(enabled, width)
            }
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            bounds.insetBy(dx: -8, dy: -12).contains(point)
        }

        private func findVolumeSlider(in root: UIView) -> UISlider? {
            if let slider = root as? UISlider { return slider }
            for child in root.subviews {
                if let found = findVolumeSlider(in: child) { return found }
            }
            return nil
        }

        func nudgeVolume(by delta: Float) {
            guard let slider = findVolumeSlider(in: self), slider.isEnabled, !slider.isHidden else { return }
            let next = min(max(slider.value + delta, 0), 1)
            // Use `animated: false` so MPVolumeSlider commits programmatic adjustments immediately to iOS/AVRCP.
            slider.setValue(next, animated: false)
            slider.sendActions(for: .valueChanged)
            IOSSystemVolumeMonitor.shared.refresh()
            // Re-read committed AVAudioSession.outputVolume after MediaRemote/AVRCP IPC settles (~160ms).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                IOSSystemVolumeMonitor.shared.refresh()
            }
        }

        func applyStyle(trackHeight: CGFloat) {
            let height = max(1, trackHeight)
            guard styledTrackHeight != height else { return }
            styledTrackHeight = height
            let minimum = Self.trackImage(height: height, color: .white)
            let maximum = Self.trackImage(height: height,
                                          color: .white.withAlphaComponent(NowPlayingSliderStyle.trackOpacity))
            let normalThumb = Self.thumbImage(diameter: max(14, NowPlayingSliderStyle.hoveringThumbDiameter))
            let draggingThumb = Self.thumbImage(diameter: NowPlayingSliderStyle.draggingThumbDiameter)
            for state: UIControl.State in [.normal, .highlighted, .disabled] {
                setMinimumVolumeSliderImage(minimum, for: state)
                setMaximumVolumeSliderImage(maximum, for: state)
                setVolumeThumbImage(state == .highlighted ? draggingThumb : normalThumb, for: state)
            }
            findVolumeSlider(in: self)?.accessibilityLabel = "系统音量"
        }

        private static func trackImage(height: CGFloat, color: UIColor) -> UIImage {
            let size = CGSize(width: height * 2 + 1, height: height)
            return UIGraphicsImageRenderer(size: size).image { _ in
                color.setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size),
                             cornerRadius: height / 2).fill()
            }.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: height,
                                                        bottom: 0, right: height))
        }

        private static func thumbImage(diameter: CGFloat) -> UIImage {
            let inset: CGFloat = 3
            let size = CGSize(width: diameter + inset * 2, height: diameter + inset * 2)
            return UIGraphicsImageRenderer(size: size).image { renderer in
                renderer.cgContext.setShadow(
                    offset: CGSize(width: 0, height: NowPlayingSliderStyle.thumbShadowOffset),
                    blur: NowPlayingSliderStyle.thumbShadowRadius,
                    color: UIColor.black.withAlphaComponent(NowPlayingSliderStyle.thumbShadowOpacity).cgColor)
                UIColor.white.setFill()
                UIBezierPath(ovalIn: CGRect(x: inset, y: inset, width: diameter, height: diameter)).fill()
            }
        }
    }
}
#endif
