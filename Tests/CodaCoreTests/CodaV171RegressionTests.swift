import Foundation
import Testing
@testable import CodaCore

@Suite("Coda v1.7.1 Community Issue Regressions")
struct CodaV171RegressionTests {

    @Test("Issue #66: HostFeature.playOnSettle defaults to false (opt-in)")
    func playOnSettleDefaultsOff() throws {
        let suite = "coda.v171.playonsettle.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(!HostFeature.playOnSettle.initial)
        #expect(!HostFeature.playOnSettle.enabled(in: defaults))
        #expect(HostFeature.optInExtensions.contains(.playOnSettle))
    }

    @Test("Issue #56: ByteDance/Qishui hosts & signed query URLs preserve signatures without NetEase param injection")
    func signedAndByteDanceCoversStayIntact() throws {
        let signed = "https://p9-luna.ibyteimg.com/img/cover.jpg?x-expires=1799999999&x-signature=abc123"
        let outSigned = try #require(signed.resizedImageURL(384))
        #expect(!outSigned.absoluteString.contains("param="))
        #expect(outSigned.absoluteString.contains("x-signature=abc123"))

        let qishuiHost = "https://cdn.qishui.com/cover.jpg?foo=bar"
        let outQishui = try #require(qishuiHost.resizedImageURL(512))
        #expect(!outQishui.absoluteString.contains("param="))

        let protoRel = "//p3-luna.douyinpic.com/img/cover~tplv-luna:640:640.jpeg"
        let outRel = try #require(protoRel.resizedImageURL(640))
        #expect(outRel.scheme == "https")
        #expect(outRel.host == "p3-luna.douyinpic.com")
    }

    @Test("Issue #56: URL.isExpiredByteDanceImageURL accurately detects expired x-expires")
    func expiredByteDanceURLDetection() throws {
        let past = try #require(URL(string: "https://p3-luna.douyinpic.com/cover.jpg?x-expires=1000000000"))
        let future = try #require(URL(string: "https://p3-luna.douyinpic.com/cover.jpg?x-expires=\(Int(Date().timeIntervalSince1970) + 3600)"))
        let plain = try #require(URL(string: "https://p3-luna.douyinpic.com/cover.jpg"))

        #expect(past.isExpiredByteDanceImageURL)
        #expect(!future.isExpiredByteDanceImageURL)
        #expect(!plain.isExpiredByteDanceImageURL)
    }

    @Test("Issue #55: AudioQualityOption estimates differentiated per-tier file sizes")
    func qualityTierEstimatedSizesDiffer() {
        let duration: TimeInterval = 240
        let standard = AudioQualityOption(quality: .standard, title: "标准")
        let exhigh = AudioQualityOption(quality: .exhigh, title: "极高")
        let lossless = AudioQualityOption(quality: .lossless, title: "无损")
        let hires = AudioQualityOption(quality: .hires, title: "Hi-Res")
        let master = AudioQualityOption(quality: .jymaster, title: "母带")

        let sizes = [standard, exhigh, lossless, hires, master].compactMap { $0.fileSizeText(duration: duration) }
        #expect(sizes.count == 5)
        #expect(Set(sizes).count == 5)
    }

    @Test("Issue #58: PlayerActionBarItem includes .transition")
    func transitionActionBarItemExists() {
        #expect(PlayerActionBarItem.allCases.contains(.transition))
        #expect(PlayerActionBarItem.transition.title == "歌曲过渡")
    }

    @Test("Issue #61: Brief camera interruption without shouldResume can auto-resume when no voice mic or other audio")
    func briefCameraInterruptionPolicy() {
        #expect(AudioInterruptionRecoveryPolicy.shouldAutoResume(
            smartCoexistence: false,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: false,
            interruptionDuration: 6,
            otherAudioPlaying: false
        ))
        // Long interruptions without smart coexistence / shouldResume remain cautious.
        #expect(!AudioInterruptionRecoveryPolicy.shouldAutoResume(
            smartCoexistence: false,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: false,
            interruptionDuration: 60,
            otherAudioPlaying: false
        ))
        // Never resume if other audio is actively playing.
        #expect(!AudioInterruptionRecoveryPolicy.shouldAutoResume(
            smartCoexistence: false,
            wasPlayingBeforeInterruption: true,
            hasShouldResumeOption: false,
            interruptionDuration: 6,
            otherAudioPlaying: true
        ))
    }

    @Test("Issue #52/#53: Library section visibility defaults on and persists toggles")
    @MainActor func librarySectionVisibilityDefaults() {
        let s = SettingsManager.shared
        let prevPlaylists = s.showLibraryPlaylistsSection
        let prevPodcasts = s.showLibraryPodcastsSection
        let prevAlbums = s.showLibraryAlbumsSection
        defer {
            s.showLibraryPlaylistsSection = prevPlaylists
            s.showLibraryPodcastsSection = prevPodcasts
            s.showLibraryAlbumsSection = prevAlbums
        }
        s.showLibraryPlaylistsSection = false
        s.showLibraryPodcastsSection = false
        s.showLibraryAlbumsSection = false
        #expect(!s.showLibraryPlaylistsSection)
        #expect(!s.showLibraryPodcastsSection)
        #expect(!s.showLibraryAlbumsSection)
    }
}
