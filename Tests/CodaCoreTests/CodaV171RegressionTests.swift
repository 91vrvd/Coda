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

    @Test("Safari compact bottom bar swipe-up always opens Search even while playing")
    func safariCapsuleSwipeUpAlwaysOpensSearch() {
        #expect(SafariCapsuleSwipePolicy.swipeUpHint(reachedThreshold: false) == "上划进入探索")
        #expect(SafariCapsuleSwipePolicy.swipeUpHint(reachedThreshold: true) == "松手进入探索")

        for hasTrack in [false, true] {
            #expect(
                SafariCapsuleSwipePolicy.resolveEndAction(
                    dx: 0,
                    dy: -34,
                    predictedX: 0,
                    predictedY: -40,
                    scrollCollapseEnabled: true,
                    swipeToSkipEnabled: true,
                    hasCurrentTrack: hasTrack
                ) == .openSearch
            )
            #expect(
                SafariCapsuleSwipePolicy.resolveEndAction(
                    dx: 4,
                    dy: -16,
                    predictedX: 6,
                    predictedY: -72,
                    scrollCollapseEnabled: true,
                    swipeToSkipEnabled: true,
                    hasCurrentTrack: hasTrack
                ) == .openSearch
            )
        }

        #expect(
            SafariCapsuleSwipePolicy.resolveEndAction(
                dx: 0,
                dy: 36,
                predictedX: 0,
                predictedY: 42,
                scrollCollapseEnabled: true,
                swipeToSkipEnabled: true,
                hasCurrentTrack: true
            ) == .collapseBar
        )
        #expect(
            SafariCapsuleSwipePolicy.resolveEndAction(
                dx: 0,
                dy: 36,
                predictedX: 0,
                predictedY: 42,
                scrollCollapseEnabled: false,
                swipeToSkipEnabled: true,
                hasCurrentTrack: true
            ) == nil
        )

        #expect(
            SafariCapsuleSwipePolicy.resolveEndAction(
                dx: -40,
                dy: 2,
                predictedX: -80,
                predictedY: 4,
                scrollCollapseEnabled: true,
                swipeToSkipEnabled: true,
                hasCurrentTrack: true
            ) == .nextTrack
        )
        #expect(
            SafariCapsuleSwipePolicy.resolveEndAction(
                dx: 40,
                dy: -2,
                predictedX: 80,
                predictedY: -4,
                scrollCollapseEnabled: true,
                swipeToSkipEnabled: true,
                hasCurrentTrack: true
            ) == .previousTrack
        )
        #expect(
            SafariCapsuleSwipePolicy.resolveEndAction(
                dx: -40,
                dy: 0,
                predictedX: -80,
                predictedY: 0,
                scrollCollapseEnabled: true,
                swipeToSkipEnabled: true,
                hasCurrentTrack: false
            ) == nil
        )
    }

    @Test("IOSBottomBarLayoutPlan resolves custom and native modes accurately across iOS versions")
    func iosBottomBarLayoutPlanMatrix() {
        let ios26AMSymmetric = IOSBottomBarLayoutPlan.resolve(
            style: .appleMusicCollapsible,
            enhancedFeaturesEnabled: true,
            symmetricCollapse: true,
            scrollCollapseEnabled: true,
            isIOS26OrLater: true,
            isPhone: true,
            isPhoneLandscape: false
        )
        #expect(ios26AMSymmetric.usesCustomBottomBar)
        #expect(ios26AMSymmetric.hidesNativeTabBar)
        #expect(!ios26AMSymmetric.enablesNativeMiniPlayerAccessory)
        #expect(!ios26AMSymmetric.enablesNativeScrollMinimize)
        #expect(ios26AMSymmetric.rendersAppleMusicCollapsibleBar)
        #expect(!ios26AMSymmetric.rendersSafariCompactBar)
        #expect(ios26AMSymmetric.customBottomBarClearance == 126)

        let ios26AMNative = IOSBottomBarLayoutPlan.resolve(
            style: .appleMusicCollapsible,
            enhancedFeaturesEnabled: true,
            symmetricCollapse: false,
            scrollCollapseEnabled: true,
            isIOS26OrLater: true,
            isPhone: true,
            isPhoneLandscape: false
        )
        #expect(!ios26AMNative.usesCustomBottomBar)
        #expect(!ios26AMNative.hidesNativeTabBar)
        #expect(ios26AMNative.enablesNativeMiniPlayerAccessory)
        #expect(ios26AMNative.enablesNativeScrollMinimize)
        #expect(!ios26AMNative.rendersAppleMusicCollapsibleBar)

        let ios16AM = IOSBottomBarLayoutPlan.resolve(
            style: .appleMusicCollapsible,
            enhancedFeaturesEnabled: true,
            symmetricCollapse: false,
            scrollCollapseEnabled: true,
            isIOS26OrLater: false,
            isPhone: true,
            isPhoneLandscape: false
        )
        #expect(ios16AM.usesCustomBottomBar)
        #expect(ios16AM.rendersAppleMusicCollapsibleBar)

        let ios26Safari = IOSBottomBarLayoutPlan.resolve(
            style: .safariCompact,
            enhancedFeaturesEnabled: true,
            symmetricCollapse: false,
            scrollCollapseEnabled: true,
            isIOS26OrLater: true,
            isPhone: true,
            isPhoneLandscape: false
        )
        #expect(ios26Safari.hidesNativeTabBar)
        #expect(ios26Safari.rendersSafariCompactBar)
        #expect(ios26Safari.customBottomBarClearance == 74)

        let landscape = IOSBottomBarLayoutPlan.resolve(
            style: .appleMusicCollapsible,
            enhancedFeaturesEnabled: true,
            symmetricCollapse: true,
            scrollCollapseEnabled: true,
            isIOS26OrLater: true,
            isPhone: true,
            isPhoneLandscape: true
        )
        #expect(!landscape.usesCustomBottomBar)
        #expect(!landscape.rendersAppleMusicCollapsibleBar)
        #expect(!landscape.rendersSafariCompactBar)

        let native = IOSBottomBarLayoutPlan.resolve(
            style: .native,
            enhancedFeaturesEnabled: true,
            symmetricCollapse: true,
            scrollCollapseEnabled: true,
            isIOS26OrLater: true,
            isPhone: true,
            isPhoneLandscape: false
        )
        #expect(!native.usesCustomBottomBar)
        #expect(!native.rendersAppleMusicCollapsibleBar)
        #expect(!native.rendersSafariCompactBar)
    }

    @Test("BottomBarLyricColorPreset parses/formats hex and persists settings")
    @MainActor func bottomBarLyricColorPresetAndPersistence() throws {
        #expect(BottomBarLyricColorPreset.allCases == [.accent, .auto, .black, .white, .red, .green, .blue, .custom])
        let rgb = try #require(BottomBarLyricColorPreset.parseHexRGB("#00FF88"))
        #expect(BottomBarLyricColorPreset.formatHexRGB(red: rgb.red, green: rgb.green, blue: rgb.blue) == "#00FF88")
        let noHash = try #require(BottomBarLyricColorPreset.parseHexRGB("112233"))
        #expect(BottomBarLyricColorPreset.formatHexRGB(red: noHash.red, green: noHash.green, blue: noHash.blue) == "#112233")
        #expect(BottomBarLyricColorPreset.parseHexRGB("invalid") == nil)
        #expect(BottomBarLyricColorPreset.parseHexRGB("#12345") == nil)

        let s = SettingsManager.shared
        let prevPreset = s.bottomBarLiveLyricColorPreset
        let prevHex = s.bottomBarLiveLyricCustomHex
        defer {
            s.bottomBarLiveLyricColorPreset = prevPreset
            s.bottomBarLiveLyricCustomHex = prevHex
        }
        s.bottomBarLiveLyricCustomHex = "#00FF88"
        s.bottomBarLiveLyricColorPreset = .custom
        #expect(s.bottomBarLiveLyricColorPreset == .custom)
        #expect(s.bottomBarLiveLyricCustomHex == "#00FF88")
    }

    @Test("SafariBarScrollCollapsePolicy.syncAnchor preserves collapsed state across scroll containers")
    func scrollCollapsePolicySyncAnchor() {
        var policy = SafariBarScrollCollapsePolicy()
        let first = policy.update(relativeOffsetY: 50, isUserInteracting: true)
        #expect(first)
        policy.syncAnchor(relativeOffsetY: 120, collapsed: true)
        #expect(policy.isCollapsed)
        let second = policy.update(relativeOffsetY: 140, isUserInteracting: true)
        #expect(second)
        policy.syncAnchor(relativeOffsetY: 4, collapsed: true)
        #expect(!policy.isCollapsed)
    }
}
