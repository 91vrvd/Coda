import SwiftUI
#if os(iOS)
import AVFAudio
import MediaPlayer
#endif

/// Cross-platform in-app volume bar with explicit `-` / slider / `+` buttons and visible thumb.
/// On iOS, because this view does NOT mount an `MPVolumeView`, pressing the iPhone physical
/// volume buttons always displays the native iOS system volume HUD.
struct InAppVolumeControlBar: View {
    @ObservedObject var player: PlayerService
    var trackHeight: CGFloat = NowPlayingSliderStyle.trackHeight
    var fillColor: Color = .white
    var trackColor: Color = .white.opacity(NowPlayingSliderStyle.trackOpacity)
    var buttonTint: Color = .white.opacity(0.88)
    var showsPercentage = true
    var buttonSize: CGFloat = 28

    private let step: Float = 0.08

    var body: some View {
        HStack(spacing: 10) {
            Button {
                adjust(by: -step)
            } label: {
                Image(systemName: player.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.1.fill")
                    .font(.system(size: max(13, buttonSize * 0.48), weight: .semibold))
                    .foregroundStyle(buttonTint)
                    .frame(width: buttonSize, height: buttonSize)
                    .background(fillColor.opacity(0.12), in: Circle())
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
            }
            .buttonStyle(.plain)
            .accessibilityLabel("增大音量")

            if showsPercentage {
                Text("\(Int((player.volume * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(buttonTint.opacity(0.85))
                    .frame(minWidth: 34, alignment: .trailing)
            }
        }
    }

    private func adjust(by delta: Float) {
        let clamped = min(max(player.volume + delta, 0), 1)
        player.volume = (clamped * 100).rounded() / 100
    }
}

#if os(iOS)
/// Native iOS system-volume slider backed by `MPVolumeView`.
/// NOTE: Mounting `MPVolumeView` intentionally replaces the system volume HUD while on screen;
/// when `SettingsManager.shared.preferSystemVolumeHUD` is true, prefer `InAppVolumeControlBar`
/// instead so iPhone hardware volume keys always display the system HUD.
struct IOSSystemVolumeSlider: View {
    var trackHeight: CGFloat = NowPlayingSliderStyle.trackHeight
    var showsLevelIcon = false
    var showsStepButtons = true
    @StateObject private var volume = SystemVolume()
    @State private var nudgeDelta: Float = 0
    @State private var nudgeToken: Int = 0

    var body: some View {
        HStack(spacing: Theme.Spacing.control) {
            if showsStepButtons {
                Button {
                    nudge(by: -0.0625)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("减小系统音量")
            }

            SystemVolumeBridge(trackHeight: trackHeight, nudgeDelta: nudgeDelta, nudgeToken: nudgeToken)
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
                }
                .buttonStyle(.plain)
                .accessibilityLabel("增大系统音量")
            }

            if showsLevelIcon {
                PlayerVolumeIcon(volume: volume.fraction)
            }
        }
    }

    private func nudge(by delta: Float) {
        nudgeDelta = delta
        nudgeToken &+= 1
    }

    /// Observation only drives the adjacent icon. MPVolumeView owns the slider's
    /// value, accessibility adjustments and complete touch sequence.
    private final class SystemVolume: ObservableObject {
        @Published private(set) var fraction = Double(AVAudioSession.sharedInstance().outputVolume)
        private var observation: NSKeyValueObservation?

        init() {
            observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.initial, .new]) {
                [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in
                    self?.fraction = Double(AVAudioSession.sharedInstance().outputVolume)
                }
            }
        }
    }

    private struct SystemVolumeBridge: UIViewRepresentable {
        let trackHeight: CGFloat
        let nudgeDelta: Float
        let nudgeToken: Int

        final class Coordinator {
            var lastToken = 0
        }

        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeUIView(context: Context) -> CompactVolumeView {
            CompactVolumeView(trackHeight: trackHeight)
        }

        func updateUIView(_ view: CompactVolumeView, context: Context) {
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
            guard let slider = findVolumeSlider(in: self) else { return }
            let next = min(max(slider.value + delta, 0), 1)
            slider.setValue(next, animated: true)
            slider.sendActions(for: .valueChanged)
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
            // Keep VoiceOver on the native adjustable control.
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
