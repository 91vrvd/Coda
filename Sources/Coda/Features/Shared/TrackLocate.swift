import SwiftUI
#if os(iOS)
import UIKit
#endif

struct TrackLocateTarget: Equatable {
    let rowID: String
    let trackID: Int
}

enum TrackLocateHelper {
    static func findTarget(in tracks: [Track], rowIDs: [String]?, playingTrackID: Int?) -> TrackLocateTarget? {
        guard let playingTrackID,
              let idx = tracks.firstIndex(where: { $0.id == playingTrackID }) else { return nil }
        let rowID: String
        if let rowIDs, rowIDs.indices.contains(idx) {
            rowID = rowIDs[idx]
        } else {
            rowID = String(tracks[idx].id)
        }
        return TrackLocateTarget(rowID: rowID, trackID: tracks[idx].id)
    }
}

struct TrackLocateCandidateKey: PreferenceKey {
    static var defaultValue: TrackLocateTarget? { nil }

    static func reduce(value: inout TrackLocateTarget?, nextValue: () -> TrackLocateTarget?) {
        if value == nil, let next = nextValue() {
            value = next
        }
    }
}

@MainActor
final class TrackLocateCoordinator: ObservableObject {
    static let shared = TrackLocateCoordinator()

    @Published private(set) var highlightedTrackID: Int?
    private var clearTask: Task<Void, Never>?

    private init() {}

    func pulse(trackID: Int) {
        clearTask?.cancel()
        highlightedTrackID = trackID
        clearTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(1400))
            } catch {
                return
            }
            guard !Task.isCancelled, let self, self.highlightedTrackID == trackID else { return }
            self.highlightedTrackID = nil
        }
    }
}

struct TrackLocateHighlightOverlay: View {
    let trackID: Int
    @ObservedObject private var coordinator = TrackLocateCoordinator.shared

    private var isHighlighted: Bool {
        coordinator.highlightedTrackID == trackID
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Theme.accent.opacity(isHighlighted ? 0.16 : 0))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(isHighlighted ? 0.55 : 0), lineWidth: 1.25)
            )
            .animation(.easeInOut(duration: 0.25), value: isHighlighted)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct LocatePlayingTrackButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
            action()
        } label: {
            #if os(macOS)
            HStack(spacing: 5) {
                Image(systemName: "scope")
                    .font(.system(size: 13, weight: .semibold))
                Text("定位")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(.primary.opacity(0.10), lineWidth: 0.6)
            )
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
            #else
            Image(systemName: "scope")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 46, height: 46)
                .compatGlass(interactive: true, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(Theme.accent.opacity(0.28), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(0.20), radius: 10, y: 4)
            #endif
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .help("定位到当前播放的歌曲")
        #endif
        .accessibilityLabel("定位到当前播放的歌曲")
        .accessibilityIdentifier("locatePlayingTrackButton")
    }
}
