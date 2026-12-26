import SwiftUI

struct PlaybackLifecycle: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var resumeGate = ForegroundResumeGate()

    func body(content: Content) -> some View {
        content
            .task {
                StorageBudgetController.shared.requestCheck()
                await SyncService.shared.start()
            }
            #if os(macOS)
            .onChange(of: scenePhase) { _, phase in transition(to: phase) }
            #else
            .onChange(of: scenePhase) { phase in transition(to: phase) }
            #endif
    }

    private func transition(to phase: ScenePhase) {
        if phase == .active { PlayerService.shared.refreshPlaybackPresentation() }
        #if os(iOS)
        if phase == .background { resumeGate.background() }
        if phase == .active, resumeGate.becameActive(enabled: HostFeature.resumeOnReturn.enabled()) {
            PlayerService.shared.scheduleAutomaticResume(returning: true)
        }
        #endif
        PlayerService.shared.checkpointPlayback()
        Task { await SyncService.shared.setForeground(phase == .active) }
    }
}
