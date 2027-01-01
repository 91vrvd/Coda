<div align="center">

<img src="docs/assets/icon.png" width="88" height="88" alt="Coda 7obu Enhanced icon">

# Coda 7obu Enhanced · Apple

Native SwiftUI music client for iPhone, iPad, and macOS (iOS 16+ · macOS 15+).

Enhanced fork of [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) (AGPL-3.0)

[中文](README.md) | **English**

[![AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue?style=flat-square)](LICENSE)
[![Platforms](https://img.shields.io/badge/Platform-iOS_%7C_iPadOS_%7C_macOS-black?style=flat-square)](#downloads)

</div>

---

## Downloads

<!-- DOWNLOADS:START -->
**Latest Release: v1.7.4 · Apple Platforms**

<table width="100%">
<tr>
<td width="50%" valign="top">
<b>iPhone / iPad</b><br>
iOS / iPadOS 16+ · Home Screen widgets included<br>
<a href="https://github.com/91vrvd/Coda/releases/download/v1.7.4/Coda-1.7.4-iOS.ipa"><b>Download IPA</b></a> · <a href="https://raw.githubusercontent.com/91vrvd/Coda/main/altstore.json">AltStore Source</a>
</td>
<td width="50%" valign="top">
<b>macOS</b><br>
macOS 15+ · Apple Silicon & Intel Universal<br>
<a href="https://github.com/91vrvd/Coda/releases/download/v1.7.4/Coda-1.7.4-macOS-Universal.zip"><b>Download Universal ZIP</b></a>
</td>
</tr>
</table>

<sub>Total downloads 4,083 · iOS 3,854 · macOS 229 · Updated daily</sub>
<!-- DOWNLOADS:END -->

> Looking for Windows 10/11 or Android 8.0+? Visit the standalone repository: [91vrvd/Coda-CrossPlatform](https://github.com/91vrvd/Coda-CrossPlatform)

<sub>iOS note: keep "Remove embedded" turned OFF when signing, and update the widget Bundle ID if you rename the main app ID. See [Install Guide](docs/INSTALL_EN.md).</sub>

## Features at a Glance

Built natively in SwiftUI for iPhone, iPad, and Mac, Coda 7obu Enhanced brings together: **unified 5-mode playback & quick playlist switching**, **merged multi-platform favorites & platform-aware Roaming 2.0**, **19 offline Folia kinetic lyric stages & WebGL lyric share cards**, **Folia car auto-interconnect remote control & Bluetooth lyrics toggle**, **5.1/7.1 surround vocal downmix**, **48kHz Karaoke Studio with local/online AI stem separation**, **pro pitch/stepless varispeed tuning & 38 DSP presets with 10-band EQ**, **on-demand multi-platform HD MV cinema**, **chorus detection & rapid chorus preview**, **dual-engine song recognition & local offline library scanning**, **Metal ripple transitions & custom app-wide wallpapers**, **Lock Screen controls, Dynamic Island & iOS 16+ 120Hz Home Screen widgets**, **true car Bluetooth system volume sync, interruption recovery & one-tap Driving/CarPlay mode cycling**, **platform cloud bidirectional sync queue**, **Listening Report v2 (daily view, Top Albums, cross-source dedup, CSV & JSON v2 backup)**, **Library visibility manager, inline unlike stars, quick song-transition switching & quality size popover**, **customizable Now Playing toolbar & 3 bottom bar styles**, **precision Settings search**, **re-login-free `.codabackup` local sync**, **cross-platform Listen Together rooms**, **Pure Original power-saving mode & one-tap crash reporting**.

**New in v1.7.4**: Major Apple platform release (macOS Build 147 / iOS & iPadOS Build 149 hotfix: fixed portrait lyrics scroll bottom-bar flicker & mask bleed, Pinyin IME search guard, and iPad Settings black screen) — **Added** Cross-Platform Music Social (always-on User search, Feed, Profiles, synced follows), Cross-Platform cache/download reuse & batch Cache-to-Local, dedicated drag-to-reorder Audio & Lyrics Source Priority pages, A–Z index bar across all song lists, Artist wordmark Logo / Bio / Latest Release cards, workflow-first 8-category Settings redesign & streamlined Now Playing toolbar editor, iOS Control Center / Lock Screen media suggestions (free Apple ID safe), cellular motion-cover data saver, Qishui bidirectional duration/taste sync, and 4 macOS desktop upgrades (click-through locked desktop lyrics, trackpad/wheel micro-adjust, standalone fullscreen Space, customizable download folder with migration). **Fixes & Performance**: Fixed startup singleton deadlock crash (#79); fixed Folia square-artwork horizontal overflow and restored 100% edge-to-edge fullscreen with 0px top/bottom bars; eliminated main-thread macOS desktop stalls (precompiled regexes, ASCII fast path & caches, `DownloadManager` dedup/short-circuit, focused SwiftUI state slices, chunked catalog restore, `0.16s` tab switch); fixed `AggregateRoamingService` 100% CPU loop, Safari compact bar hit-testing & keyboard misfire, streaming cache OOM guards, manual quality switching protection, smart short-interruption auto-resume, unified shuffle, lyrics cache freshness, and custom font state isolation (#74).

**New in v1.7.3**: Unified v1.7.3 release (Build 140) resolving 11 community issues — fixes iOS 16.4 Folia lyric progression stalling on the first switched line (#76), isolates verbatim lyric glyphs to prevent `y`/`v` top-left tip shear (#68), anchors the quality popover upward with auto-dismiss on collapse (#69/#70), audits and provides iOS 16 fallbacks for all SF Symbols (#72), fixes custom lyric font import via `UIDocumentPickerViewController` + `CTFontManagerRegisterFontsForURL` (#74), hardens iOS 16/TrollStore downloads & guidance (#75), adds a visible Search button to the Safari compact bottom bar (#77), fixes unclickable multi-select download and restores full Playlist multi-select batch actions (#78), and upgrades widget skip buttons plus a paused bottom control overlay (#71/#73).

**New in v1.7.1**: Merges **Folia car auto-interconnect & two-way remote control**, **dedicated Bluetooth lyrics toggle with stale-line clearing**, and **5.1 surround vocal downmix fix**; plus fixes 16 community reports — lowers `CodaWidget` minimum OS to iOS 16.0 (#54), fixes iOS 16.4 Folia lyrics freezing on one line (#64), hardens iOS 16 menu download/copy-link crashes (#67), fixes auto-resume after WeChat camera photos (#61), defaults Cover Flow swipe browsing off auto-play with an opt-in toggle (#66), fixes light-theme status bar contrast (#65), smooths lyrics scrolling against misfires (#63), improves Safari compact bottom bar responsiveness (#62), removes compact square grid scroll jumps (#59), fixes Qishui cover art signing/fallback (#56), fixes Library hidden playlists/podcasts with a new `...` visibility manager (#52/#53), enables direct unlike stars in lists (#60), adds quick song-transition switching (#58) and per-tier MB sizes in the quality popover (#55), and prepares dynamic plugin readiness for Qishui duration sync (#57).

**New in v1.7.0**: Defaults to real iOS system volume sync (fixing car Bluetooth/hardware-key desync) with 5-step interruption recovery and honest external fixed-volume indicators; one-tap 5-mode cycling in Driving Mode & CarPlay (no modal popup); persistent cloud bidirectional sync queue with offline retry (NetEase native fallback; honest degradation for QQ/Spotify); Listening Report v2 (daily scope, Top Albums, 10s cross-source dedup, BOM CSV & JSON v2); restores embedded `group.wow.caicai.coda` entitlement for TrollStore widgets & Live Activities, fixes iOS 16 scroller tap capture / blank mic icon / `...` menu fall-through / Settings Quick Hub, and adds collapsed lyrics "Show Controls" pill, hide/restore playlists & podcasts, and tap-cover-to-toggle-lyrics.

**Improved in v1.6.3**: Enabled `foreignSongs` plugin audio sources now stay persistently visible in the Audio Source Picker across track switches and restarts, with clean platform headers instead of "Not Signed In".

**Fix in v1.6.2**: Fixed the iPhone/iPad `SIGTRAP` crash when tapping "Play MV" from track list menus (#42, #36), removed the built-in AI Assistant feature and related config keys for a cleaner footprint, and added POSIX signal backtrace capture plus real Git commit reporting in iOS crash logs.

**Hotfix in v1.6.1**: Fixed Music Video playback failing on clean public builds using standard community plugins (added built-in native multi-platform MV fallback resolver with zero extra plugin setup); fixed Traditional Chinese titles/artists (e.g. Spotify / Apple Music HK/TW catalogs), bilingual slash titles, and English artist aliases failing to match; added portrait iPhone MV error feedback and automatic candidate failover.

**New in v1.6.0**: Redesigned Settings with precision search, native custom wallpapers across pages, Small/Medium/Large 120Hz iOS & iPadOS widgets, unified 5-mode controls & platform-aware roaming, All/Local/Cloud Listening Report scopes, `.codabackup` re-login-free local backup, cross-platform Listen Together rooms, one-tap crash reporting, and 3-tier autoplay policies.

## Preview

<p align="center">
  <img src="docs/assets/hero-mac.jpg" width="100%" alt="Coda 7obu Enhanced macOS interface">
</p>

<table width="100%">
<tr>
<td width="50%" align="center"><img src="docs/assets/hero-ios-1.jpg" width="260" alt="Dynamic lyrics view"></td>
<td width="50%" align="center"><img src="docs/assets/hero-ios-2.jpg" width="260" alt="Karaoke and playback view"></td>
</tr>
</table>

<p align="center">
  <a href="https://github.com/91vrvd/Coda/releases/tag/v1.5.0">
    <img src="docs/assets/promo-v150-poster.jpg" width="72%" alt="Watch v1.5.0 launch film on Release page">
  </a><br>
  <sub>Click poster to watch the v1.5.0 Launch Film (28s · real Mac & iPhone footage)</sub>
</p>

## Highlights

- **Unified 5-mode controls & quick playlist switcher**: Sequence, List Loop, Single Loop, Shuffle, and Roaming in one icon (tap to cycle, long-press for menu, classic mode toggle in Settings).
- **Platform-aware Music Roaming & merged favorites**: Uses the active service's own recommendations inside a single platform, and switches to cross-platform Roaming 2.0 from merged favorites.
- **Folia kinetic lyrics, Karaoke & Pro Audio DSP**: 19 offline dynamic lyric stages, 48kHz Karaoke Studio with AI stem separation, pitch/stepless varispeed tuning, and 38 presets + 10-band EQ.
- **Lock Screen controls, 120Hz widgets & CarPlay**: Native translucent Lock Screen mode switching, clean Dynamic Island, Small / Medium / Large widgets, smart Bluetooth classification, and CarPlay lyrics.
- **Local Sync & `.codabackup` backup**: Migrate accounts, settings, playlists, history, and custom wallpaper without signing in again.
- **3-scope Report & Listen Together**: All/Local/Cloud listening stats and rooms synced with Windows & Android.

<sub>Compliance: no third-party plugins, audio source scripts, or hardcoded API keys are bundled. Services come from plugins installed by the user.</sub>

## Requirements

| Platform | Minimum Version |
| --- | --- |
| iPhone / iPad | iOS / iPadOS 16+ |
| macOS | macOS 15+ (Apple Silicon / Intel Universal) |

## Documentation

- [Full Features & Gallery](docs/FEATURES_EN.md)
- [Install & Build Guide](docs/INSTALL_EN.md)
- [FAQ](docs/FAQ_EN.md)
- [Changelog](CHANGELOG_EN.md)
- [Windows / Android Standalone Repo](https://github.com/91vrvd/Coda-CrossPlatform)

---

<p align="center">
  <a href="LICENSE">AGPL-3.0</a> ·
  Based on <a href="https://github.com/Wow-CaiCai/Coda">Wow-CaiCai/Coda</a> ·
  <a href="https://github.com/91vrvd/Coda-CrossPlatform">Windows / Android Repo</a> ·
  <a href="https://github.com/91vrvd/Coda/issues">Issues</a> ·
  <a href="https://ifdian.net/a/91vrvd">Sponsor</a>
</p>
