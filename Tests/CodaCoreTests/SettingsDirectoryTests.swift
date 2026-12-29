import Testing
@testable import CodaCore

@Suite("Settings directory and switch search")
struct SettingsDirectoryTests {
    private func topics(_ query: String) -> [SettingsTopic] {
        SettingsTopic.groups(matching: SettingsSearch(query)).flatMap(\.items)
    }

    private func controls(_ query: String) -> [FeatureControl] {
        let search = SettingsSearch(query)
        return (FeatureControl.modes + FeatureControl.groups.flatMap(\.items))
            .filter { search.matches($0.rawValue) }
    }

    @Test func everyEntryHasExactlyOneHome() {
        let root = topics("  \n ")
        let switches = controls("")
        #expect(root.count == SettingsTopic.allCases.count)
        #expect(Set(root) == Set(SettingsTopic.allCases))
        #expect(switches.count == FeatureControl.allCases.count)
        #expect(Set(switches) == Set(FeatureControl.allCases))
        #expect(FeatureControl.modes == [.enhanced, .power])
        let sections = FeatureControl.groups
        #expect(Set(sections.map(\.title)).count == sections.count)
        #expect(sections.allSatisfy { !$0.items.isEmpty })
    }

    @Test func searchKeepsOneLiveSwitchAndSeparatesRelatedControls() {
        #expect(controls(" 卡顿 ") == [.recovery])
        #expect(controls("无间隙") == [.gapless])
        #expect(controls("automix") == [.autoMix])
        #expect(controls("mV") == [.mv])
        #expect(!topics("MV").contains(.mv))
        #expect(controls("歌词  下载") == [.downloadLyrics])
        #expect(controls("下载 批量管理") == [.batch])
        #expect(controls("M3U8") == [.playlistFiles])
        #expect(controls("ＣＵＥ") == [.cue])
        #expect(controls("wifi") == [.network])
        #expect(controls("3段 eq") == [.simpleEQ])
        #expect(controls("染色 强度") == [.ambient])
        #expect(controls("字号") == [.reading])
        #expect(controls("影视").isEmpty)
        #expect(controls("蓝牙设备显示歌词") == [.bluetoothLyrics])
        #expect(controls("省电") == [.power])
        #expect(!FeatureControl.hasMatch(SettingsSearch("找不到的功能")))
    }

    @Test func pageSearchAcceptsVisibleNamesAndDetailKeywords() {
        #expect(SettingsSearch("音乐账号").showsAccounts)
        #expect(SettingsSearch("功能开关").showsControlPage)
        #expect(!SettingsSearch("卡顿").showsAccounts)
        #expect(topics("耳机") == [.devices])
        #expect(topics("k歌") == [.studio])
        #expect(topics("音源优先级") == [.sources])
        #expect(topics("缓存") == [.storage])
        #expect(topics("使用说明") == [.guide])
        #expect(topics("自定义背景") == [.customBackground])
        #expect(topics("一起听") == [.listenTogether])
        #expect(topics("无此功能").isEmpty)
        #if os(macOS)
        #expect(topics("蓝牙、耳机与车载") == [.devices])
        #expect(topics("快捷键") == [.shortcuts])
        #expect(controls("桌面歌词") == [.desktop])
        #expect(controls("缩放") == [.scale])
        #expect(controls("Siri").isEmpty)
        #else
        #expect(topics("蓝牙、车载与锁屏") == [.devices])
        #expect(topics("小组件") == [.widget])
        #expect(controls("Siri") == [.siri])
        #expect(controls("锁屏 文字歌词") == [.lockLyrics])
        #expect(controls("蓝牙设备显示歌词") == [.bluetoothLyrics])
        #expect(controls("桌面歌词").isEmpty)
        #endif
    }
}
