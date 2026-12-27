# Coda 7obu Enhanced · Full Features & Gallery

> Language: [中文](FEATURES.md) · **English** ｜ [Back to Home](../README_EN.md)

<p align="center">
  <img src="docs/assets/icon.png" width="128" alt="Coda Icon">
</p>

<h1 align="center">Coda 7obu Enhanced · Coda 7obu 增强版</h1>

<h3 align="center">Great Music, Without Walls · Pro DSP, Folia Dynamic Lyrics, Karaoke Studio & Chorus Surfing Edition (91vrvd Fork)</h3>

<p align="center">
  <a href="README.md">中文</a> · <b>English</b> · <a href="CHANGELOG.md">更新日志 (中文)</a> · <a href="CHANGELOG_EN.md">Changelog (EN)</a> · <a href="https://github.com/91vrvd/Coda/releases">Downloads</a> · <a href="https://github.com/91vrvd/Coda/issues/new/choose">🐛 Report Bug / Request Feature</a> · <a href="https://ifdian.net/a/91vrvd">❤️ Sponsor / Custom Dev (Afdian)</a>
</p>

<p align="center">
  Native SwiftUI music client for Mac, iPhone & iPad (macOS 15+ · iOS / iPadOS 16+ · Free & Open Source under GNU AGPL-3.0)
</p>

<p align="center">
  Forked from & built upon <a href="https://github.com/Wow-CaiCai/Coda"><b>Wow-CaiCai/Coda</b></a> · Maintainer: <a href="https://github.com/91vrvd"><b>91vrvd</b></a><br>
  Offline integration of <a href="https://github.com/chthollyphile/folia-major"><b>chthollyphile/folia-major</b></a> 19 kinetic lyric visualizers (AGPL-3.0)
</p>

<p align="center">
  <b>❤️ Public Acknowledgements</b><br>
  Special thanks to <b>爱发电用户_741f4</b> and <b>童先生</b> for supporting Coda!<br>
  <sub>🌟 If you enjoy Coda, please <b>Star</b> this repo & follow <a href="https://github.com/91vrvd"><b>github.com/91vrvd</b></a> to fuel continuous updates and new features!</sub>
</p>

> **Compliance Notice (Important)**
> This public repository and all official GitHub Release builds follow the exact same strict compliance baseline as upstream Coda: **NO bundled custom audio-source scripts, NO bundled third-party platform `.codaplugin` packages, NO pre-configured third-party source/plugin repository URLs**, and zero hardcoded credentials or personal tokens. After installation, users may optionally import their own lawful plugins or custom sources via **Settings → Plugins / Custom Sources**.

<p align="center">
  <a href="https://github.com/91vrvd/Coda/releases/download/v1.5.0/Coda-7obu-Enhanced-v1.5.0-Launch-1080p60.mp4">
    <img src="docs/assets/promo-v150-poster.jpg" width="88%" alt="Watch Coda 7obu Enhanced v1.5.0 1080p60 Launch Film">
  </a>
</p>
<p align="center"><sub>🎬 <a href="https://github.com/91vrvd/Coda/releases/download/v1.5.0/Coda-7obu-Enhanced-v1.5.0-Launch-1080p60.mp4"><b>Watch / Download v1.5.0 Official 1080p60 Launch Film (28s · Real Mac & iPhone Showcase)</b></a></sub></p>

<p align="center">
  <img src="docs/assets/screenshots/mac/folia-stage.png" width="88%" alt="Mac Folia 19 Kinetic Lyric Stages (05 Hanabi)">
</p>

<p align="center">
  <img src="docs/assets/screenshots/ios/feature-folia-lyrics.png" width="19%" alt="Folia 19 Kinetic Dynamic Lyrics">
  <img src="docs/assets/screenshots/ios/feature-karaoke.png" width="19%" alt="48kHz Karaoke Studio & Stem Separation">
  <img src="docs/assets/screenshots/ios/feature-pro-tuning.png" width="19%" alt="Pro Pitch & 0%-100% Stepless Varispeed Tuning">
  <img src="docs/assets/screenshots/ios/feature-driving-mode.png" width="19%" alt="Full-Bleed Driving Mode & Chorus Jump">
  <img src="docs/assets/screenshots/ios/feature-bluetooth-smart.png" width="19%" alt="Smart Bluetooth Classification & Apple CarPlay">
</p>
<p align="center"><sub>Mac Folia Kinetic Lyrics Stage · iPhone Highlights: Dynamic Effect Lyrics / Karaoke Studio / Pro Pitch Tuning / Driving Mode / Smart Bluetooth & CarPlay</sub></p>

---

## 🆕 Release Updates & Fix Log (At a Glance)

### `v1.6.0` (2026-12-27 · Latest · Reorganized Settings, Full-App Custom Background, Widgets, 3-Scope Report, Listen Together & Crash Reporter)
- **Reorganized Settings & Exact Switch Search**: 4 clear sections, centralized collapsible Feature Controls page, and exact keyword search to unique live toggles.
- **Native Full-App Custom Background (OFF by Default)**: Opacity, blur, zoom, and framing rendered cleanly behind Home, Explore, Library, Search, track lists, and nav bars.
- **iOS / iPadOS Home Screen Widgets (Small / Medium / Large)**: Native `CodaWidget` (`group.wow.caicai.coda`) with blend/square covers, vinyl spin modes, and live lyrics.
- **Listening Report: All / Local / Cloud Scopes** + **Listen Together** (Bonjour LAN + WebSocket relay compatible with Windows & Android `v1.6.0`).
- **One-Tap Crash Reporter** (24h dedupe + mute toggle, pre-filled `91vrvd/Coda` GitHub Issue), **3-Mode Auto-Play**, **Plugin Capability Controls**, **Storage Budget**, **Local Playlist M3U/CUE**, and community fixes (#33 / #35 / #36 / #37 / #38).
- **Local Sync & One-Tap Backup/Restore**: Fixes spinning folder sync (15s timeout guard) and adds `.codabackup` / folder export & import restoring accounts, settings, playlists, and wallpaper without re-login.
- **Home 7obuAI助手**: 0-token offline knowledge base + pluggable `deepseek-v4.1-flash` proxy (`Scripts/coda-ai-worker.js`, 7/day resetting 08:00 BJT, 15s cooldown) with one-tap deep-link action buttons.

### `v1.5.0` (2026-12-21 · Multi-Platform Native HD MV Cinema, Listening History Import, Searchable Feature Guide & 10 Community Fixes)
- **New · Multi-Platform Native HD Music Video Engine (OFF by Default for Battery Safety)**:
  - **Opt-In Master Switch & Zero-RAM Lazy Lifecycle**: Top-level **Multi-Platform MV Master Switch** in **Settings → Appearance, Lyrics & Interaction** (OFF by default; **Auto-Follow MV on Next Track** also defaults to OFF). `AVPlayer` is lazily allocated only when watching an MV and destroyed back to `nil` on close, track switch, or switch-off — zero RAM, zero prefetch, zero heat when unused.
  - **Full-Bleed Landscape / iPad / Mac Cinema MV**: Tap the borderless `MV` button for edge-to-edge full-screen MV on pure black (zero colored side bars, zero lyrics clutter) with 1-tap **Fill / Original Aspect** toggle, multi-platform switcher, quality menu, native AirPlay casting, and a 2.5s auto-hiding Liquid Glass dock.
  - **Portrait Dual Mode (`MV + Synced Lyrics` ↔ `Pure Full-Screen MV`)**: Portrait pairs full-bleed MV with live scrolling lyrics; tapping `[❞]` hides lyrics AND fades out the square album cover for pure unobstructed portrait MV (with **Fill / Aspect / Landscape Fullscreen / Exit** pill & tap-to-hide controls).
  - **Cross-Platform Strict Matching & Quick Long-Press Menu**: Matches official studio MVs across NetEase, QQ Music, and Kugou; **long-press `MV` (right-click on macOS)** to switch **Follow Track Audio vs. MV Original Audio**, fine-tune per-track video offset (`±0.5s / ±2.0s`), or launch immersive fullscreen (2s auto-hide HUD + AirPlay). Eliminated cross-track dual audio and stale backdrop colors.
- **New · Cross-Platform Listening History Import (Feeds Aggregate Roaming 2.0)**:
  - Import recent plays and All-Time Top 100 directly from signed-in NetEase, Qishui, and Kugou accounts (plus Spotify JSON / CSV / Coda backups) via **Listening Report**, stored as deduplicated snapshots and fed directly into **Aggregate Roaming 2.0** for far sharper taste matching.
- **New · Searchable In-App Feature Guide (`Settings → Feature Guide`)**:
  - Instant keyword search, hot chips, and category filters across 24 feature guides & hidden gestures (long-press 🔥, long-press `MV`, 3-tap Version Pure Vanilla Easter Egg, etc.) — collapsed by default for clean browsing, ~35 KB static index with zero background memory or battery impact.
- **New · Auto-Resume on Launch, Battery-First Defaults & 4-Layer Chorus Locator**:
  - Added opt-in **Auto-Resume Playback on Launch** (OFF by default; yields to calls/mic). Multi-Platform MV, Song Transitions (Gapless/AutoMix), and Auto-Resume on Launch all default to **OFF** out of the box. Upgraded Chorus Locator to 4 layers (cross-platform official locked chorus → repeated-lyric structure → 1s RMS acoustic peaks → fallback).
- **Fixed & Enhanced · 10 Community GitHub Issues (#4 / #25–#32 / #34)**:
  - Fixed Lock Screen/Dynamic Island tap-to-return (`UIApplicationSceneManifest`, #4 / #25) and static Lock Screen artwork on animated-cover tracks (#28); fixed iOS 16.2 pass-through without breaking iPhone 17 Pro Max iOS 26/27 Liquid Glass taps & restored 3-part symmetric Apple Music collapsed bottom bar (#25 / #30); fixed Settings Quick Hub button not responding (#27); added 1-tap Album & Playlist detail favorites (#26); added Keychain-backed **GitHub Token** for Custom Source Subscriptions to resolve HTTP 403 rate limits (#32); added Highest-Quality Priority over low-bitrate races (#29); added Export buttons for Audio Cache & Offline Downloads (#31); split local AI stem model file vs. folder importers to fix unselectable files on iOS 17–27 / LiveContainer (#34).

### `v1.4.0` (2026-12-19 · Aggregate Roaming 2.0 Taste Engine, Safari Capsule Live Lyrics Fix & Full-App 120Hz ProMotion + Low-Power Smoothness Overhaul)
- **Upgraded · Aggregate Roaming 2.0 (Multi-Lane Taste Engine inspired by [mytv-android/myMusic](https://github.com/mytv-android/myMusic))**:
  - Pick **multiple channels per platform** (NetEase Heartbeat / Personal FM / Daily / Similar Taste; Qishui Default / Familiar / Fresh / Listening Scenes; QQ & more) with independent per-lane frequency weights (**Normal 1× / More 2× / Most 3×**) where deduplicated skips never waste a lane's quota.
  - Added a local cross-platform **`UserTasteProfile`** combining Liked Songs, completion signals (`≥65%` or `≥90s`), early-skip penalties (`<18s`), 4-hour recency cooldowns, and anti-clumping artist spread — alongside real NetEase Heartbeat (`intelligenceList`) seeding and real Qishui `played_media` duration feedback.
  - Concurrent streaming startup (independent 12s per-lane timeout), non-disruptive tail-only replacement on live edits / **Refresh Batch** (never interrupts current playback, history, or manually queued songs), and conservative `sameRecording` deduplication that preserves Live / Remix / Acoustic variants.
- **Fixed · Live Synced Lyrics in Safari Compact Capsule Bottom Bar**: Extracted an isolated leaf observer (`BottomBarLiveTrackLabels`) and lean `BottomBarPreferences` shared across Safari, Apple Music, and Standard bottom bars — live synced lyrics now display reliably in **both expanded and scroll-collapsed Safari capsule states**, and lyric advances only re-render the subtitle text without re-diffing the entire glass bar (`180ms` bar clock cadence).
- **Major Overhaul · Full-App 120Hz ProMotion & Low-Power Smoothness Architecture (Zero Features Removed)**:
  - Introduced adaptive `DisplayRefreshPolicy`: lifts 60Hz caps on Karaoke word-by-word lyrics, Metal water-ripple transitions, Marquee text, and Liquid Glass tab bars up to **120Hz** on ProMotion displays while automatically throttling down (`30Hz / 24Hz`) in Low Power Mode or warm thermal states; fluid artwork backdrops run at **60Hz** during track crossfades and settle smoothly to **40Hz** (`120 / 3`, judder-free & power-efficient) at rest.
  - **Eliminated `IOSMainWindow` 5-Singleton Root Re-Render Storms** (replaced broad root subscriptions & root-wide toast animation with minimal deduplicated slices; mirrored ambient layer isolation on macOS) so toasts, artwork color loads, and unrelated setting edits no longer re-diff the entire navigation hierarchy.
  - **Scroll & Home Smoothness Cleanup**: Isolated the 1Hz Chorus preview countdown chip, eliminated wasted offscreen blur layers on compact featured cards, added O(1) fast-path & `0.5pt` top-blur deduplication on 120Hz scroll KVO, enabled off-main-thread `preparingForDisplay()` thumbnail pre-decoding, removed permanent hidden placeholder overdraw, and duty-cycled `ScrollFrameMeter` sampling.

### `v1.3.0` (2026-12-19 · Metal Water-Ripple Transitions, Full-Screen Lock Screen Framing, Dual-Engine Recognition, Upgraded AI Stems & Zero-Hijack iOS Mic Fix)
- **New · Metal Water-Ripple Track Cover Transitions (1:1 Heartbeat Port · Issue #10)**: Pick from **Normal / Ripple / Ripple 2.0** in Settings; real-time Metal shader radiates ripples across the artwork while smoothly blending the fluid backdrop, with full parameter customization (duration, amplitude, frequency, reveal & feather) in Ripple 2.0.
- **New · Full-Screen Lock Screen Artwork Framing Pipeline (1:1 Heartbeat Port)**: Integrates Vision face/saliency smart framing (`ArtworkFraming`) and the 3:4 cinematic Lock Screen video artwork pipeline for iOS 26+.
- **New · Dual-Engine Song Recognition (NetEase WASM AFP + Apple Shazam)**: Bundles open-source lightweight NetEase acoustic fingerprinting (`afp.js` / `afp.wasm.js`) running in parallel with ShazamKit for significantly higher hit rates across Mandarin, Pop, and Live tracks on mic & macOS system audio.
- **Upgraded · Next-Gen Native AI Stems Engine (Linwf2004 AI Stems Architecture)**: Supports both local CoreML 4-stem separation (`htdemucs`: Vocals / Drums / Bass / Other) and free online separation with `hf-mirror.com` mirror-first downloads and fuzzy cross-provider stem cache matching (strictly opt-in).
- **New · Siri AppIntents & Top Community Requests (Issues #16 / #18 / #19 / #20 / #22)**: Added Cross-Platform Like Sync (auto-skipping unsigned platforms, #18), live synced lyrics inside Apple Music & Safari bottom bars (#22), **Lock Portrait Lyrics Controls** toggle (#20), 4 Chorus Scrubber Highlight styles + Hide Home Playlists/Radios toggle (#16), collapsible **Account Management** in Settings (#19), Siri voice playback controls, and a 1-tap **Next Theme (`»`)** button in the Folia stage header.
- **Critical Fix · Eliminated iOS Microphone / WeChat / QQ Voice & Dictation Hijacking**: Completely redesigned iOS `AVAudioSession` lifecycle via `AudioSessionActivationPolicy` — never activates on cold launch, deactivates cleanly when entering background idle, never steals `.playback` back on `.categoryChange`/`.override` route changes, synchronously stops `AURemoteIO` hardware (`0 ms`) on interruption, yields strictly to active voice/HFP mic routes, and cleanly releases mic sessions when Song Recognition or Karaoke stops. WeChat/QQ voice messages and system dictation now work reliably whether music is playing or paused, and music resumes smoothly afterward.
- **Critical Fixes · Symmetric Pro Pitch DSP, Floating Locate-Track Button & Issues #12–#24**: Upgraded `AVAudioUnitTimePitch` with studio peak-locking & transient preservation verified by real-signal FFT tests; restored the floating bottom-right **Locate Playing Track (`🎯`)** button across all playlists & local audio lists; rebuilt the **Safari Compact Capsule Bar** to eliminate iOS 27 scroll glass drift (#14 / #15); fixed Apple Music tab switching, duplicate Search tab & expand/collapse animations (#17 / #21); redesigned iPhone landscape lyrics into a full-height 2-column split and fixed landscape Folia top-bar hit-testing; fixed Driving Mode full-bleed safe-area clipping, Quick Hub crash on Action Bar settings (#23), blank Mac Home on launch (#24), iPad Home platform switcher truncation (#12), iOS 16.6.1 volume slider (#13), and favorite-artist errors (#17).

### `v1.2.1` (2026-12-17 · Hotfix for macOS 15–27 Launch Crash Outside Build Machine)
- **Critical Fix · Eliminated Immediate Launch & Folia Stage Crash on macOS 15 Sequoia through macOS 27**:
  - Fixed the fatal `EXC_BREAKPOINT (SIGTRAP)` crash in `PluginManager.bundledPluginURLs` and `FoliaBundleSchemeHandler` caused by calling SwiftPM's auto-generated `Bundle.module` directly (which only looks at `.app` root or the build machine's `.build` directory rather than `Contents/Resources/Coda_CodaCore.bundle`, crashing immediately on every other user's Mac across macOS 15.x and 26/27).
  - Introduced a unified, crash-safe `CodaResourceBundle` locator across all resource bundle call sites that resolves `Contents/Resources/Coda_CodaCore.bundle` (macOS) and `.app/Coda_CodaCore.bundle` (iOS) safely without touching `Bundle.module` inside packaged `.app` bundles.

### `v1.2.0` (2026-12-17 · macOS Universal Intel+ARM, AltStore Source, Apple Music Collapsible Bar, Smart Bluetooth & Background CPU Fix)
- **New · macOS Universal Binary (Apple Silicon + Intel) & AltStore / SideStore Source**: Ships **`Coda-1.2.0-macOS-Universal.zip`** natively supporting both M-series and Intel (`x86_64`) Macs, plus official **`altstore.json`** feeds for one-tap sideloading updates.
- **New · Pure Vanilla Mode (3-Tap Version Easter Egg)**: One toggle hides every enhanced feature for an ultra-lightweight stock experience; triple-tap the Version row in **Settings → About** anytime to bring enhanced controls back.
- **New · Apple Music (iOS 26) Collapsible Liquid Glass Bottom Bar + 3-Way Tab Bar Picker**: Rebuilt both Apple Music and Safari collapsible bottom bars as single continuous Liquid Glass morphing containers with synchronous scroll tracking and zero bottom-bounce jitter; pick **Standard / Apple Music / Safari Capsule** in Settings.
- **New · True 0 ms Gapless Playback, Click-Free S-Curve Ramps & Embedded Download Tags**: Upgraded the dual-deck audio engine for seamless gapless handoffs, instant cached seeks, and automatic cover art + ID3/FLAC metadata embedding on downloaded tracks.
- **New · Smart Bluetooth Classification (`🚗 Car vs 🎧 Headphones`) & CarPlay Lyrics**: Automatically distinguishes car audio from headphones with per-device manual overrides and session-wide dismissal locks so Driving Mode never pops up on earbuds or hijacks your screen; added live lyrics & a dedicated Lyrics tab to Apple CarPlay Now Playing.
- **New · iOS 26+ Full-Screen Animated Lock Screen Artwork & Multi-Region Motion Covers**: Added full-screen Lock Screen animated cover support, multi-region (`cn → hk → us`) Apple Music motion cover lookup, Mac/iPad support, and a subtle breathing fallback animation when no official video exists.
- **New · Real Device Local Audio Scanner (OFF by Default), Aggregate Roaming Radio & Custom Source Latency Probing**: Opt-in local audio scanning (`MP3/FLAC/M4A/WAV` + sidecar `.lrc`) and optional Library Recent Collections shelf (both default OFF for a clean Library); added cross-platform **Aggregate Roaming** radio; added one-tap concurrent latency probing & fastest-first auto-sorting for custom sources.
- **Improved & Fixed · Reorganized Settings, Built-In Afdian Sponsor Page & Major Stability Fixes**: Fixed iOS background 55% main-thread CPU spike from animated artwork, macOS 26 blank side bottom capsules, 581–847 ms Mac home flowing-cover stalls, tightened image cache caps, added `coda://` URL scheme & iOS 16–27/container hardening, enabled lyrics mini-cover tap back to large cover (preserving large cover → album navigation), polished the Folia bottom dock, and integrated the in-app Afdian Sponsor & Custom Dev (`≥ ¥100`) page.

### `v1.1.1` (2026-12-16 · Based on Upstream Coda v0.1.7)
- **New · Customizable Now Playing Utility Bar (15 Actions)**: Visit **Settings → Customize Player Action Bar** to preview live, add/remove, and reorder 15 practical mini-actions with 3 presets and 1-tap reset — adding **Pro EQ / Audio Studio, Karaoke Room, Sleep Timer, Similar Songs, Lyric Share Card, Speed Menu, 1-Tap A-B Loop, 1-Tap Download (with downloaded indicator), and Add to Playlist** alongside the 6 defaults (auto horizontal scroll on mobile when > 6).
- **New · Headphone Remove-to-Pause & Put-Back Auto-Resume (iPhone, iPad & Mac)**: Tracks AirPods, Bluetooth, USB, and wired headphone disconnections across iOS/iPadOS (`AVAudioSession` + ear detection) and macOS (CoreAudio + 3.5mm jack), auto-resuming within 15 minutes when worn back while strictly respecting manual pauses and other playing apps.
- **Fixed · Run Log Sheet Missing Exit Button & iPad Top-Bar Overlap**: Wrapped modal Run Log views in `NavigationStack` with Close/Done buttons and visible iPadOS navigation bar background.
- **Fixed · iPad Air 7 & Legacy Device Folia Stage Picker Freeze**: Consolidated 3 stacked `.sheet` modifiers into a single `ActiveSheet` state machine, paused live WebGL while modals are open, added device-aware pixel-budget capping (`<= 1.1M` px on iPad, low-power shaders & `<= 24 FPS` on `< 5 GB RAM` / iOS 16 legacy devices), plus WebContent crash-loop fallback protection.
- **Fixed · Overheating & Zero Background Folia Usage**: Strictly mounts Folia only when enabled & Now Playing is visible, actively invokes `WEBGL_lose_context` on teardown; gated 1024-pt FFT strictly on foreground active playback with a visible visualizer; wired Home flowing covers to Eco Mode and thermal pressure.
- **Fixed · Frozen Progress Bar While Audio Plays**: Guarded `AudioPlaybackDeck` `startAt > 0` seeks with the seek watchdog, isolated Folia's scrubber & clock readout into `PlaybackClock`-observing subviews without `WKWebView` re-renders, and hardened `NowPlayingScrubber`.

### `v0.1.7-studio.1` (2026-12-15 · First Public Compliant Release)
- **New**: Unified Cross-Platform Collection (Live Sync-Follow), 3-layer Chorus Locator & Automatic Chorus-Surfing Preview (iOS long-press / macOS right-click 🔥 menu), offline embedded `folia-major` (19 stages + 6 backgrounds) & pure video TV casting, 38 Pro Audio DSP presets + 10-band EQ, Stepless Varispeed Pitch Compensation (0%–100%), rebuilt 48 kHz Karaoke Studio, custom lyric font importer & real WebGL Folia Lyric Share Cards, Driving Mode & CarPlay, NetEase Podcasts, Direct-Like to origin platform, Safari capsule bottom bar, and configurable iOS portrait lyrics auto-fullscreen delay (default 15s).
- **Fixed**: iOS 17+ silent dry playback, flat/double-limited audio, pitch-down metallic artifacts, Folia freeze on background switch, Lyric Share `SIGABRT` crash, LiveContainer Lock Screen controls, Dynamic Island cover flicker, Song Recognition & repeated macOS Keychain password prompts.

---

## ✨ 22 Major Additions, Upgrades & Deep Fixes (Full Overview)

> Built atop [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) while keeping the clean Apple-native experience intact — **30 major feature areas / 75+ upgrades & real-device fixes** (latest release **`v1.5.0`**; full milestone history in [CHANGELOG_EN.md](CHANGELOG_EN.md), and searchable step-by-step guides built directly into **Settings → Feature Guide**):

1. **🎛️ 38 Pro Audio DSP Presets + 10-Band EQ**: Vocal enhance, deep bass, 3D/8D spatial soundstage, hall/studio/arena/cinema rooms, Apple Mastering Hi-Fi, Harman 2019, and iPhone/MacBook/AirPods calibrations — 100% local DSP with bit-transparent zero-overhead dry bypass when OFF.
2. **🎚️ Pro Pitch / Tempo Engine + Stepless Varispeed Compensation (0%–100%)**: Semitone pitch shifting, fine cents detuning (432 Hz), target BPM tempo solver, vocal formant shaping, L/R balance, per-track memory, A-B loop & metronome, plus continuous `AVAudioUnitVarispeed` compensation eliminating pitch-down metallic artifacts.
3. **🔥 1-Tap Music Chorus / Climax Jump (3-Layer Locator)**: Official millisecond chorus timestamps (NetEase) + universal offline repeated-chorus lyric detection walking back to beat 1 + golden-section instrumental fallback, with glowing scrubber highlights.
4. **⚡ Automatic Chorus-Surfing Preview Mode**: Custom chorus duration (`15s / 30s / 45s / 60s / 90s` presets or `10–180s` slider/stepper, default 30s) & scope (**All Playback** vs **Recommendations & Explore**); auto-skips straight from chorus to chorus! **Long-press 🔥 on iOS / Right-click 🔥 on macOS** anywhere for the native quick menu (toggle, Listen Full Track, switch duration).
5. **❤️ Unified Cross-Platform Collection (Live Sync-Follow)**: Auto-merges Liked Songs across all signed-in platforms into one native playlist that sync-follows account changes, refreshes, and heart toggles in real time; pick any playlist from any platform, deduplicate identical tracks (preserving Live/Remix), and choose 3 sort modes.
6. **🌈 Offline Embedded `folia-major` (19 Kinetic Lyric Stages + 6 Backgrounds)**: Offline [chthollyphile/folia-major](https://github.com/chthollyphile/folia-major) v0.8.4 WebGL/Canvas stages, edge-to-edge with zero black borders, customizable Full-Screen Immersive auto-hide (default 15s), and thermal GPU throttling.
7. **📺 Folia Pure Video Casting & Dedicated 16:9 TV Second Screen**: Apple AirPlay Video Mirroring (dedicated pure 16:9 full-screen TV stage on iOS leaving iPhone free; 1-tap full-screen external display on macOS) + LAN QR-code real-time SSE casting.
8. **🖼️ Long-Press Multi-Line Folia WebGL Lyric Share Cards**: Long-press any lyric line to pick multiple lines and render live WebGL frames across all 19 Folia styles with zoomed preview and customizable signature.
9. **🔤 Custom Lyric Font Importer**: Import local `.ttf / .otf / .ttc` font files with CoreText dynamic registration, live preview, restart persistence, and 1-tap reset.
10. **🎤 Instrumental Accompaniment, Opt-in Local AI Stems & Rebuilt Karaoke Studio**: Search matched online instrumentals with original synced lyrics (no model download required), optional local AI vocal separation, and a completely rebuilt 48 kHz PCM + `AVAudioEngine` + vDSP auto-aligned Karaoke Studio with countdown, pause/restart, bleed-free vocal/instrumental switching, live monitoring, reverb/denoise, isolated review lyrics & multitrack export.
11. **🚗 Blind-Touch Driving Mode + Car Bluetooth Lyrics Calibration + Apple CarPlay**: Auto-launches oversized controls on car Bluetooth connection with collapsible DSP/tuning, oversized chorus bar & queue drawer; fixes missing car metadata, broken skip controls, stalled next-track playback & Bluetooth lyric lag, adding offset calibration and CarPlay support.
12. **🏝️ Lock Screen, Control Center & Dynamic Island Fixes + LiveContainer Compatibility**: Restores Lock Screen/Control Center controls in LiveContainer, fixes stalled failed-track skips, splits text/cover lyric toggles to eliminate Dynamic Island cover flicker, adds long-press Dynamic Island floating HUD & smart multi-app audio coexistence recovery.
13. **🎙️ Song Recognition (Microphone + System Audio)**: Dedicated recognition button right in the search bar supporting external audio, humming, and internal system audio capture.
14. **📻 NetEase Podcasts & Direct-Like to Origin Platform**: Browse/play subscribed NetEase Podcasts directly in Library; Direct-Like saves hearts straight back to each song's origin platform.
15. **🔍 Search History, Audition-in-Place Similar Songs & Locate Playing Track**: Persistent local search history, audition Similar Songs without leaving lyrics + Add All to Up Next, locate currently playing track in long playlists, and collapsible/reorderable platform shelves.
16. **📱 Safari-Style Compact Capsule Bar & Two-Finger Quick Hub**: Collapses iPhone portrait bottom bar into a minimal capsule (Home / Library / swipe-up Explore / swipe-skip), two-finger long-press quick hub, and compact square reorderable featured cards.
17. **⏱️ Configurable iOS Portrait Lyrics Auto-Fullscreen Delay, Enhanced Report & Sleep Timer**: Replaces hardcoded 3s auto-collapse with configurable `3–60s` or **Never Auto-Fullscreen** (default 15s), plus in-app volume controls, battery-saving stats toggle, clickable top songs/artists, and custom sleep timer.
18. **🧩 Customizable Player Action Bar (15 Actions) & Headphone Auto-Resume (New in v1.1.1)**: Add, remove, and reorder up to 15 practical mini-actions in **Settings → Customize Player Action Bar** with live preview & 3 presets (Pro EQ, Karaoke, Sleep Timer, Similar Songs, Lyric Share, Speed Menu, 1-Tap A-B Loop, 1-Tap Download, Add to Playlist; auto horizontal scroll when > 6); iPhone, iPad & Mac automatically pause on headphone removal and auto-resume when worn back within 15 minutes.
19. **🍃 Low-Power Eco Mode, Thermal Overhaul & Legacy Device Hardening**: Strict on-demand Folia lifecycle with explicit `WEBGL_lose_context` GPU release when closed or on classic lyrics; demand/thermal-gated FFT eliminates idle heat; fixed iOS background 55% main-thread CPU spikes, Mac home flowing-cover 581–847 ms stalls, macOS 26 blank side capsules, iPad Air 7 & legacy device stage freezes, frozen progress bars, missing Run Log exit button, iOS 17+ silent dry playback, flat/double-limited audio, pitch-down distortion & repeated macOS Keychain prompts — verified across full macOS + iOS test suites.
20. **🧭 Apple Music (iOS 26) Continuous Liquid Glass Bottom Bar & Pure Vanilla Mode (New in v1.2.0)**: Choose **Standard / Apple Music / Safari Capsule** in iPhone Settings with single-container spring geometry morphing and zero bounce glitches; flip **Pure Vanilla Mode** to hide all enhanced modules for maximum battery life and triple-tap the Version row in **About** anytime to restore.
21. **🚗 Smart Bluetooth Classification (`Car vs Headphones`), iOS 26+ Full-Screen Animated Lock Screen & 0 ms Gapless (New in v1.2.0)**: Auto-classifies cars vs headphones with per-device overrides & session dismissal locks; adds live CarPlay Now Playing lyrics; supports iOS 26+ full-screen animated Lock Screen covers, multi-region (`cn→hk→us`) motion covers with breathing fallback, true 0 ms gapless playback, and automatic ID3/FLAC artwork embedding on downloads.
22. **📂 Device Local Audio Scanner, Cross-Platform Aggregate Roaming & Custom Source Latency Sorting (New in v1.2.0)**: Opt-in local audio scanner (`MP3/FLAC/M4A/WAV` + `.lrc`, default OFF), cross-platform **Aggregate Roaming** radio, and one-tap concurrent latency probing with fastest-first automatic custom source sorting.
23. **🌊 Metal Water-Ripple Track Transitions & Vision Full-Screen Lock Screen Framing (New in v1.3.0)**: 1:1 Heartbeat Metal water-ripple / Ripple 2.0 (4 custom tuning parameters) and Vision smart face/saliency 3:4 Lock Screen full-screen framing, plus Folia 1-tap **Next Theme (`»`)** and full-height iPhone landscape split lyrics.
24. **🎙️ Dual-Engine Song Recognition (NetEase WASM AFP + Shazam) & Upgraded AI Stems Engine (Upgraded in v1.3.0)**: Parallel open-source NetEase WASM acoustic fingerprinting + Apple ShazamKit for stronger Mandarin & Live recognition, plus Linwf2004 AI Stems architecture (local CoreML 4-stem + free online separation + `hf-mirror.com` mirror-first downloads + fuzzy cache matching).
25. **🛡️ Zero-Hijack iOS Mic/Voice Coexistence, Symmetric Pitch DSP & Community Customizations (Upgraded in v1.3.0)**: Eliminated iOS WeChat/QQ voice & dictation blocking whether playing or paused; upgraded studio-grade symmetric pitch-shifting DSP; added Cross-Platform Like Sync, live bottom-bar lyrics, Lock Portrait Lyrics Controls, 4 Chorus Highlight styles, Hide Home Playlists/Radios, collapsible Account Management, Siri AppIntents, and restored the floating bottom-right **Locate Playing Track (`🎯`)** button across all playlists.
26. **🧭 Aggregate Roaming 2.0 Multi-Lane Taste Engine (Upgraded in v1.4.0)**: Inspired by `mytv-android/myMusic` with per-platform multi-channel mixes, 1×–3× frequency weights, concurrent streaming startup, non-disruptive tail-only refresh, real NetEase Heartbeat / Qishui `played_media` feedback, and cross-platform `UserTasteProfile` ranking.
27. **⚡️ Full-App 120Hz ProMotion & Low-Power Smoothness Architecture (Upgraded in v1.4.0)**: Adaptive 120Hz ProMotion frame-rate policy with automatic eco/thermal downscaling across lyrics, ripples, marquees & fluid backdrops; eliminated iOS root re-render storms, off-main-thread thumbnail pre-decoding, scroll KVO optimizations, and live synced lyrics in both expanded & collapsed Safari capsule bar states.

---

## Table of Contents

- [1. Full Feature Additions, Upgrades & Deep Fixes by 91vrvd (With Entry Points & Usage)](#1-full-feature-additions-upgrades--deep-fixes-by-91vrvd-with-entry-points--usage)
  - [1.1 Pro Audio DSP, Pitch/Tempo Engine & Low-Level Audio Fixes](#11-pro-audio-dsp-pitchtempo-engine--low-level-audio-fixes)
  - [1.2 Instrumental Accompaniment, Optional Local AI Stems & Rebuilt Karaoke Studio](#12-instrumental-accompaniment-optional-local-ai-stems--rebuilt-karaoke-studio)
  - [1.3 Folia 19-Mode Kinetic Lyrics, TV Casting, Custom Fonts & Share Cards](#13-folia-19-mode-kinetic-lyrics-tv-casting-custom-fonts--share-cards)
  - [1.4 Music Chorus Locator & Automatic Chorus-Surfing Preview Mode](#14-music-chorus-locator--automatic-chorus-surfing-preview-mode)
  - [1.5 Unified Cross-Platform Collection (Live Sync-Follow), Podcasts, Song Recognition & Library UX](#15-unified-cross-platform-collection-live-sync-follow-podcasts-song-recognition--library-ux)
  - [1.6 Driving Mode, Car Bluetooth Lyrics Sync, Apple CarPlay, Lock Screen & Dynamic Island](#16-driving-mode-car-bluetooth-lyrics-sync-apple-carplay-lock-screen--dynamic-island)
  - [1.7 Minimalist Interactions, Power Saver Mode, Run Logs & Stability Engineering](#17-minimalist-interactions-power-saver-mode-run-logs--stability-engineering)
- [2. Native Apple Design Language (Inherited from Upstream Coda)](#2-native-apple-design-language-inherited-from-upstream-coda)
- [3. Download, Installation & First-Launch Guide](#3-download-installation--first-launch-guide)
- [4. Building from Source](#4-building-from-source)
- [5. Version Iteration History](#5-version-iteration-history)
- [6. Credits & Open-Source License (AGPL-3.0)](#6-credits--open-source-license-agpl-30)

---

## 1. Full Feature Additions, Upgrades & Deep Fixes by 91vrvd (With Entry Points & Usage)

Built incrementally atop [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) across `v0.1.4 → v0.1.5 → v0.1.6 → v0.1.7 Studio`, this fork preserves the clean, lightweight Apple-native experience while introducing **28+ real, thoroughly tested features and deep platform fixes**:

### 1.1 Pro Audio DSP, Pitch/Tempo Engine & Low-Level Audio Fixes

| Feature | Highlights & Engineering Details | Where to Find & How to Use |
| :--- | :--- | :--- |
| **38 Built-in Pro Audio Presets + 10-Band EQ** | Local real-time DSP engine featuring Vocal Enhance, Deep Bass, Spatial / 3D / 8D Soundstage, Concert Hall, Studio, Live Arena, Cinema, Apple Mastering Hi-Fi, Harman 2019, and acoustic calibration presets tuned for iPhone, MacBook, and AirPods; includes a 10-band EQ, peak-limiting clipping protection, and custom preset persistence. Bypasses cleanly to bit-transparent dry playback when switched off. | Player `···` → **Audio Effects & Pro Tuning**, or **Settings → Pro Audio, AI Stems & Karaoke** |
| **Pro Pitch / Speed Control + Stepless Varispeed Compensation (0%–100%)** | Semitone pitch shifting (time-preserving), fine cents detuning (including 432 Hz), variable playback rate with target BPM solver, vocal formant/timbre shaping, L/R balance, stereo width, per-track parameter recall, A-B loop, and practice metronome.<br>**Exclusive DSP Upgrade**: Integrates `AVAudioUnitVarispeed` **0%–100% stepless pitch-speed compensation** (0% strictly locks original tempo; 100% uses artifact-free pure varispeed with zero phase-vocoder coloration; intermediate values blend smoothly while preserving exact target pitch) with synced lyric/Folia/Lock-Screen clocks. | Player **Audio Effects & Pro Tuning → Pro Tuning**; also directly accessible via sliders & quick chips in **Driving Mode** |
| **Deep Low-Level Audio Fixes (iOS 16–27 & macOS)** | ① Eliminated silent playback on iOS 17+ devices during dry passthrough or zero-reverb presets;<br>② Fixed flat/compressed sound (`AUPeakLimiter` `PreGain` reset to `0.0`, removed double limiting and hidden iOS AutoMix compressor);<br>③ Increased `AVAudioUnitTimePitch.overlap` (`24` on iOS / `32` on macOS) to eliminate metallic pitch-down artifacts;<br>④ Fixed AutoMix overriding user speed, Eco Mode disabling manual tuning, and speed pill label rounding. | Active automatically out of the box |

### 1.2 Instrumental Accompaniment, Optional Local AI Stems & Rebuilt Karaoke Studio

| Feature | Highlights & Engineering Details | Where to Find & How to Use |
| :--- | :--- | :--- |
| **Online Instrumental Matching + Original Synced Lyrics** | Search and play matched instrumental tracks without downloading any AI model, automatically retaining the original track's beat-synced lyrics so singing stays locked to tempo. | Player **Audio Effects & Pro Tuning → Accompaniment & Stems** |
| **Optional Local AI Vocal Separation** | Strictly opt-in and zero-footprint when disabled (never auto-downloads models); exposes model size, hardware compatibility, download/delete/cache management, and independent Original / Instrumental / Vocal / Guide-Vocal track mixing. | **Settings → Pro Audio, AI Stems & Karaoke → Local AI Models** |
| **Rebuilt Karaoke Studio** | Re-engineered from the ground up with a unified 48 kHz PCM preparer and native `AVAudioEngine` capture graph: start countdown, pause/resume/restart, bleed-free switching among Original / Instrumental / Guide-Vocal, live low-latency monitoring, vocal reverb & noise reduction, automatic vDSP latency alignment, separate raw-vocal + backing storage, seekable playback review (with lyrics strictly isolated from background music), post-recording remixing, and local export. | Player `···` → **Karaoke**, or the **Karaoke** button inside the Audio Studio sheet |

### 1.3 Folia 19-Mode Kinetic Lyrics, TV Casting, Custom Fonts & Share Cards

| Feature | Highlights & Engineering Details | Where to Find & How to Use |
| :--- | :--- | :--- |
| **Offline Embedded `folia-major` (19 Stages + 6 Backgrounds)** | Offline bundle of [chthollyphile/folia-major](https://github.com/chthollyphile/folia-major) v0.8.4 supporting all **19 WebGL/Canvas kinetic lyric visualizers** and **6 shell backgrounds** (Latent, Common, Monet, Nomand, Sora, Transparent), seamlessly edge-to-edge with zero black borders; supports both a subtle bottom bar and **Full-Screen Immersive Mode** (instant hide on tap, customizable 3–120s auto-hide delay, default 15s); OFF by default to save battery, with GPU thermal throttling and background-switch clock re-locking. | Player bottom toolbar **`✨` Folia** icon, or **Settings → Appearance / General** |
| **Folia Pure Video Casting & Dedicated 16:9 TV Second Screen** | Supports **Apple AirPlay Video Mirroring** (automatically projects a dedicated pure 16:9 full-screen Folia stage onto Apple TV / external displays on iOS while leaving iPhone free; 1-tap full-screen external display projection on macOS) + **LAN QR-Code / URL Real-Time SSE Casting** (honest connection state, SSDP friendly TV names, auto-shutdown after 90s idle). | Top-right **Cast** button inside Folia stage |
| **Custom Lyric Font Importer** | Import local `.ttf / .otf / .ttc` font files, copied securely to persistent storage and dynamically registered via CoreText; live preview, instant switching, persistent across restarts, and 1-tap restore to system default. | **Settings → Appearance / General → Custom Lyric Fonts** |
| **Long-Press Multi-Line Folia WebGL Lyric Share Cards** | Long-press any lyric line to select multiple lines freely and capture real live WebGL frames across all 19 Folia styles; supports zoomed preview, custom signature on the right (defaults to `91vrvd`, editable/hidable), and a pinned non-editable **`GitHub:91vrvd`** author watermark on the left; fixed keyboard dismissal, iPhone preview overflow, and sheet-close `SIGABRT` crashes. | Long-press any line on the lyrics screen |
| **Enhanced Listening Report** | Builds on Coda 0.1.7's native Listening Report with an optional battery-saving stats toggle, clickable top songs & top artists, editable poster signature (defaults to `91vrvd`), and a pinned **`GitHub:91vrvd`** watermark. | **Library → Listening Report** |

### 1.4 Music Chorus Locator & Automatic Chorus-Surfing Preview Mode

| Feature | Highlights & Engineering Details | Where to Find & How to Use |
| :--- | :--- | :--- |
| **3-Layer Zero-Idle Chorus / Climax Jump** | Combines official millisecond chorus timestamps (NetEase), universal offline repeated-chorus lyric stanza detection (with beat-1 opening line walk-back across all platforms), and golden-section fallback for instrumentals; renders glowing chorus highlights on progress bars with 1-tap 🔥 jumping. | Bottom bar 🔥 in Now Playing & Folia, plus oversized blind-touch chorus bar in **Driving Mode** |
| **Chorus-Surfing Continuous Preview Mode** | Automatically seeks straight to each track's chorus and advances to the next track's chorus once your configured duration finishes (quick presets **15s / 30s / 45s / 60s / 90s**, plus **10–180s** slider/stepper, default 30s; includes iOS background transition keep-alive and zero idle timers when paused/off). Supports scope selection (**All Playback** vs **Recommendations & Explore Only**); manually scrubbing away from the chorus or tapping **Listen Full Track** lets that song finish completely and resumes chorus-surfing on the next song. | ① **Settings → Merged Collection & Chorus Preview**;<br>② 1-tap **`🔥 Chorus 30s`** pill at the top of Recommendations;<br>③ **Long-press 🔥 on iOS / Right-click 🔥 on macOS** anywhere to open the native quick menu |

### 1.5 Unified Cross-Platform Collection (Live Sync-Follow), Podcasts, Song Recognition & Library UX

| Feature | Highlights & Engineering Details | Where to Find & How to Use |
| :--- | :--- | :--- |
| **Unified Cross-Platform Collection (Live Sync-Follow)** | Automatically merges Liked Songs across all signed-in platforms into one native playlist that sync-follows account switches, refreshes, and heart/unheart toggles in real time; lets you check/uncheck **any playlist from any platform**, deduplicate identical cross-platform tracks (preserving Live/Remix versions), choose 3 sort modes (Interleaved / Platform Order / Title), filter by platform, search within tracks, and open instantaneously via credential-free local cache. | Pinned 2×2 cover collage card at the top of **Library** (macOS & iOS); manage in **Settings → Merged Collection & Chorus Preview** or inside the playlist |
| **Song Recognition (Microphone + System Audio)** | Overhauled anti-aliased resampling, multi-channel mixing, and iOS Bluetooth audio session recovery; recognizes speakers, humming, or internal system audio with a quick button right in the search bar. | Recognition button on the trailing side of the **Search** bar |
| **Search History & Audition-in-Place Similar Songs** | Persistent local search history (auto-dedup, recency-sorted, single delete & clear all); **Similar Songs** plays tracks in place without leaving the lyrics screen, supports **Add All to Up Next**, and lets you return to the previous lookup. | **Search** idle view; Player `···` → **Similar Songs** |
| **NetEase Podcasts & Direct-Like to Origin Platform** | Reads and plays subscribed NetEase Podcasts directly in Library; **Direct-Like** toggle saves/removes hearts directly on each song's own origin platform playlist. | **Library** podcast shelf; **Settings → Appearance / General** |
| **Library Productivity & Unified MP3 Downloads** | Collapsible per-platform playlist shelves, drag-to-reorder platform priority, credential-free instant playlist cold-start cache, locate-currently-playing-track button, and unified MP3 download export fix. | **Library** and playlist detail screens |

### 1.6 Driving Mode, Car Bluetooth Lyrics Sync, Apple CarPlay, Lock Screen & Dynamic Island

| Feature | Highlights & Engineering Details | Where to Find & How to Use |
| :--- | :--- | :--- |
| **Driving Mode (Blind-Touch UI)** | Optional auto-launch on car Bluetooth connection; oversized transport controls moved up, collapsible Pro DSP & streamlined pitch/speed controls, slide-over queue drawer, and oversized chorus jump + continuous-preview bar. | Player bottom bar **`🚗` Car** icon, or **Settings → Car Bluetooth, Lock Screen Lyrics & Stats** |
| **Car Bluetooth Lyrics Calibration & Apple CarPlay** | Fixed missing car track metadata, broken skip controls, stalled next-track playback, and multi-second Bluetooth lyric lag; added Bluetooth lyric lead/offset calibration and CarPlay connection dynamic-lyrics prompt. | **Settings → Car Bluetooth, Lock Screen Lyrics & Stats** |
| **Lock Screen, Control Center & Dynamic Island Fixes** | Restored Lock Screen/Control Center controls inside LiveContainer/zContainer with `coda://` URL scheme; supports iOS 26+ full-screen animated Lock Screen covers; fixed stalled background playback on failed tracks and background animated artwork CPU spikes; eliminated Dynamic Island artwork flickering by splitting text-lyric and cover-lyric toggles; enabled smart audio coexistence with automatic Lock Screen/Dynamic Island reclaim after third-party audio ends. | **Settings → Car Bluetooth, Lock Screen Lyrics & Stats** & **General** |

### 1.7 Minimalist Interactions, Power Saver Mode, Run Logs & Stability Engineering

| Feature | Highlights & Engineering Details | Where to Find & How to Use |
| :--- | :--- | :--- |
| **Customizable Player Action Bar (15 Actions)** | Live toolbar preview to add, remove, and reorder 15 practical mini-actions with 3 presets & 1-tap reset — adding **Pro EQ/Audio Studio, Karaoke, Sleep Timer, Similar Songs, Lyric Share, Speed Menu, 1-Tap A-B Loop, 1-Tap Download, and Add to Playlist** alongside the 6 defaults (auto horizontal scroll when > 6). | **Settings → Customize Player Action Bar** or Quick Hub |
| **Headphone Remove-to-Pause & Auto-Resume (iOS & macOS)** | Monitors AirPods, Bluetooth, USB, and wired headphones across iOS/iPadOS and macOS (CoreAudio + 3.5mm jack), auto-resuming within 15 minutes when worn back while strictly respecting manual pauses and other playing apps. | **Settings → Car Bluetooth, Lock Screen Lyrics & Stats** (ON by default) |
| **Safari-Style Compact Capsule Bar & Two-Finger Quick Hub** | Collapses iPhone portrait bottom bar into a minimal capsule (left: Home, right: Library, swipe up: Explore, swipe left/right: skip tracks, tap blank area to dismiss search keyboard); two-finger long-press anywhere or top-left Settings icon opens the quick control hub. | **Settings → General → Safari Compact Bottom Bar** |
| **Compact Featured Square Grid & Drag-to-Reorder** | Toggle Recommendations' featured shelf into a compact square grid with long-press drag reordering. | **Settings → Appearance / General** & Recommendations |
| **Configurable Portrait Lyrics Auto-Fullscreen Delay (iOS)** | Replaced the hardcoded 3-second collapse timer with a configurable setting (default **15s**, choices: `3 / 5 / 10 / 15 / 20 / 30 / 45 / 60s` or **Never Auto-Fullscreen**). | iOS **Settings → General → Portrait Lyrics Auto-Fullscreen Delay** |
| **In-App Volume Controls & Custom Sleep Timer** | Toggleable in-app volume slider synced with system volume HUD; custom minute countdown, target clock time, or end-of-current-track sleep timer. | Now Playing volume bar & Sleep Timer menu |
| **Thermal Overhaul, Legacy Hardening, Eco Mode & Run Logs** | Strict on-demand Folia mounting with explicit `WEBGL_lose_context` teardown; demand/thermal-gated FFT; iPad & `< 5 GB`/iOS 16 pixel-budget & crash-loop protection; fixed Run Log exit & iPad status-bar overlap, frozen progress bars, repeated macOS Keychain prompts, light/dark contrast & MacBook split-lyrics threshold. | **Settings → Performance & Eco Mode** & **Run Logs** |

---

## 2. Feature Showcase & Cross-Platform Gallery

Every enhancement follows clean native SwiftUI design and runs smoothly at 120Hz ProMotion while tucking pro controls neatly into dedicated panels:

<p align="center">
  <img src="docs/assets/screenshots/ios/feature-lyric-share.png" width="23%" alt="Folia WebGL Kinetic Lyric Share Card">
  <img src="docs/assets/screenshots/ios/feature-pro-eq.png" width="23%" alt="38 Pro DSP Presets & 10-Band EQ">
  <img src="docs/assets/screenshots/ios/feature-safari-bar.png" width="23%" alt="Safari Compact Capsule Bar & Song Recognition">
  <img src="docs/assets/screenshots/ios/feature-action-bar.png" width="23%" alt="Customizable 15-Action Player Bar">
</p>
<p align="center"><sub>Folia WebGL Lyric Share Cards · 38 Pro DSP Presets & 10-Band EQ · Safari Compact Bar & Song Recognition · Customizable Player Action Bar</sub></p>

<p align="center">
  <img src="docs/assets/screenshots/mac/studio-tuning.png" width="48%" alt="Mac Pro Audio DSP & 10-Band EQ Studio">
  <img src="docs/assets/screenshots/mac/karaoke-studio.png" width="48%" alt="Mac 48kHz Karaoke Studio">
</p>
<p align="center"><sub>macOS Pro DSP & 10-Band EQ Studio · 48kHz Karaoke Studio</sub></p>

<p align="center">
  <img src="docs/assets/screenshots/mac/roaming-2.png" width="48%" alt="Mac Aggregate Roaming 2.0 Multi-Lane Taste Engine">
  <img src="docs/assets/screenshots/mac/driving-mode.png" width="48%" alt="Mac Driving / Big-Control Mode & Chorus Jump">
</p>
<p align="center"><sub>macOS Aggregate Roaming 2.0 Multi-Lane Taste Engine · Big-Control Driving Mode & Chorus Jump</sub></p>

---

## 3. Download, Installation & First-Launch Guide

Download the clean, compliant builds from **[Releases](https://github.com/91vrvd/Coda/releases)**:

### macOS (Universal Apple Silicon + Intel `x86_64`, macOS 15+)
1. Download **`Coda-1.4.0-macOS-Universal.zip`** (native Universal binary for both Apple Silicon and Intel Macs, macOS 15–27), unzip it, and drag `Coda.app` into `/Applications`.
2. Because community builds are ad-hoc signed without Apple notarization, if macOS Gatekeeper warns on first launch, run this command once in Terminal:
   ```bash
   xattr -cr /Applications/Coda.app
   ```
   Or allow it in **System Settings → Privacy & Security**.

### iOS / iPadOS (iOS 16+ · AltStore / SideStore Source Ready)
- **Option 1 (Recommended — AltStore / SideStore Auto-Updating Source)**:
  Add either source JSON URL in AltStore / SideStore (**Sources → `+`**):
  - Release Permalink: `https://github.com/91vrvd/Coda/releases/latest/download/altstore.json`
  - Repo Raw Mirror: `https://raw.githubusercontent.com/91vrvd/Coda/main/altstore.json`
- **Option 2 (Manual IPA Sideloading)**:
  1. Download the unsigned **`Coda-1.4.0-iOS.ipa`**.
  2. Sideload with **AltStore**, **SideStore**, **TrollStore**, **LiveContainer**, or **zContainer**.

### Quick Tips
- **Clean Distribution**: Ships with zero bundled plugins or custom sources. Visit **Settings → Plugins** or **Settings → Custom Sources** (now with one-tap latency probing & fastest-first auto-sorting) to import your own lawful sources, or enable **Settings → Local Audio** to play local `MP3/FLAC/M4A/WAV` files right away.
- **Pure Vanilla Mode Easter Egg**: Toggle off **Enhanced Features** in **Settings → About** for an ultra-minimal stock experience; triple-tap the **Version** row in **About** anytime to bring enhanced features back.
- **Chorus Flame Gesture**: Tap **🔥** in the player bar to jump straight to the chorus; **long-press 🔥 on iPhone/iPad** or **right-click 🔥 on Mac** to open the quick menu for Chorus-Surfing Auto-Play, Listen Full Track, and 15s/30s/45s/60s/90s duration presets.

---

## 4. Building from Source

```bash
# 1. Clone repository
git clone https://github.com/91vrvd/Coda.git
cd Coda

# 2. Run all test suites
swift test --skip LyricsSynchronizationTests
swift test --filter LyricsSynchronizationTests
./Scripts/test-streaming-playback.sh

# 3. Build macOS Release app (.build/app/Coda.app)
./Scripts/build-app.sh release

# 4. Build iOS Release app (requires Xcode)
xcodebuild -project ios/CodaIOS.xcodeproj -scheme CodaIOS \
  -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

---

## 5. Version Iteration History

See the full, milestone-by-milestone engineering history from `v0.1.4-Studio` through `v0.1.7-studio.1`, `v1.1.1`, `v1.2.0`, `v1.2.1`, `v1.3.0`, and `v1.4.0`:
- English Changelog: [CHANGELOG_EN.md](CHANGELOG_EN.md)
- 中文更新日志: [CHANGELOG.md](CHANGELOG.md)

---

## ❤️ Sponsor & 1-on-1 Custom Development (Afdian)

Coda 7obu Enhanced is free and open-source. If you enjoy using it, you can support ongoing development on **Afdian (爱发电)** — or pick the **Custom Development** tier if you would like dedicated device optimization or personalized feature customization:

👉 **Afdian Page: [https://ifdian.net/a/91vrvd](https://ifdian.net/a/91vrvd)**

| Tier | Amount | Details |
| :--- | :--- | :--- |
| **☀️ Small Sun (小太阳)** | `¥5 / mo` | Buy me a drink to support ongoing development · Public thank-you list |
| **🌟 Big Sun (大太阳)** | `¥20 / mo` | Buy me a coffee to support continued work · Public thank-you list |
| **🛠️ Custom Dev (专属定制)** | `¥100 / mo` | Deep device optimization & custom feature upgrades tailored to your needs (message on Afdian after sponsoring) |
| **💖 Custom Amount (自选金额)** | `Any amount` | Repeatable custom-amount support; **any sponsorship of ¥100 or above qualifies for 1-on-1 custom feature development & device optimization** (message on Afdian after payment) |

> 💡 **Custom Dev Note:** Whether you pick the ¥100 Custom Dev tier or enter **¥100 or more** via Custom Amount, you qualify for 1-on-1 custom feature development and device optimization. Sponsorship is completely voluntary; the open-source releases remain 100% free.

---

## 6. Credits & Open-Source License (AGPL-3.0)

Standing on the shoulders of awesome open-source work (see [ThirdPartyNotices/README.md](ThirdPartyNotices/README.md) for full license texts and modification details):

| Repository | Role in Coda Studio | License |
| :--- | :--- | :--- |
| **[Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda)** | **Direct upstream project** (native SwiftUI architecture, Cover Flow, plugin runtime, aggregate library) | AGPL-3.0 |
| **[chthollyphile/folia-major](https://github.com/chthollyphile/folia-major)** | Embedded offline **19-mode kinetic lyric visualizer & 6 background renderers** (v0.8.4, see [Folia.md](ThirdPartyNotices/Folia.md)) & plugin capability schema | AGPL-3.0 |
| **[5suodiaowei/Heartbeat](https://github.com/5suodiaowei/Heartbeat)** | Metal water-ripple cover transitions, Vision full-screen Lock Screen framing & open-source NetEase WASM AFP recognition reference (see [Heartbeat.md](ThirdPartyNotices/Heartbeat.md)) | MIT / AGPL-3.0 |
| **[Linwf2004/Coda](https://github.com/Linwf2004/Coda)** | Local CoreML & online dual-path AI stem separation engine & mirror-first downloader (see [CodaAIStems.md](ThirdPartyNotices/CodaAIStems.md)) | AGPL-3.0 |
| [missuo/kumone](https://github.com/missuo/kumone) | Upstream ancestor project | LGPL-3.0 |
| [youshen2/MeloX](https://github.com/youshen2/MeloX) | Dual-deck playback engine, AutoMix, verbatim lyrics & scroll transitions | GPL-3.0-only |
| [mjhydri/BeatNet](https://github.com/mjhydri/BeatNet) | Beat-tracking Core ML model for AutoMix (converted via MeloX) | CC BY 4.0 |
| [dimitris-c/AudioStreaming](https://github.com/dimitris-c/AudioStreaming) | Core streaming audio pipeline | MIT |
| [amll-dev/amll-ttml-db](https://github.com/amll-dev/amll-ttml-db) | Verbatim TTML lyrics (fetched at runtime) | CC0-1.0 |
| [WXRIW/Lyricify-Lyrics-Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper) | Multi-provider lyrics fetching & KRC decoding | Apache-2.0 |
| [sodahub-org/libresoda](https://github.com/sodahub-org/libresoda) · [Mintcolour/bodian-music-api](https://github.com/Mintcolour/bodian-music-api) | Audio/lyric format decryption | AGPL-3.0 |
| [XIaodou0416/Beans-Music](https://github.com/XIaodou0416/Beans-Music) · [lucide-icons/lucide](https://github.com/lucide-icons/lucide) · [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) | Models, icons & macOS components | MIT / ISC |

Released under the **[GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE)** (adapted GPL-3.0 files retain their original license; see [COPYING](COPYING)). Secondary development & maintenance by **[91vrvd](https://github.com/91vrvd)**. All media rights belong to their respective copyright holders.
