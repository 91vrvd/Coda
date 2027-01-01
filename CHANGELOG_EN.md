# Changelog (Coda 7obu Enhanced · Coda 7obu 增强版 · 91vrvd Fork)

> Language: [中文](CHANGELOG.md) · **English**
> Forked from **[Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda)** (GNU AGPL-3.0). Public source and release builds ship strictly clean with zero bundled third-party audio sources or platform plugins.

---

## v1.7.4 (2026-12-31 · Cross-Platform Music Social, Performance & UX Overhaul, Full-Bleed Folia & macOS Speedups)

Major Apple platform release (macOS Build `147` / iOS & iPadOS Build `149`):

### iOS Hotfix (Build `149`, 2027-01-01)
- **Fixed Portrait Lyrics Scroll Bottom-Bar Flicker & Lyrics Bleed**: Added a `28pt` deliberate reverse-scroll threshold and `0.34s` transition cooldown to `LyricsScrollInterfaceVisibilityTracker` (filtering out finger-lift micro-jitter and rapid bounce reversals), aligned all 4 portrait playback control rows to zero-stagger synchronized animations (eliminating the bottom utility bar flashing away while the scrubber and transport buttons stayed frozen), stopped touch-release from force-popping already-collapsed controls, and upgraded the lyrics viewport fade mask to a true `Animatable` mask synchronized with control collapse/reveal so lyrics never bleed behind visible buttons.
- **Pinyin IME Composition Search Guard & Free-Signing Log Noise Reduction**: Skipped firing live search/suggestion requests while iOS Pinyin IME marked text contains `\u{2006}` (preventing Apple Music HTTP 429 rate-limit storms mid-typing), and deduplicated repeated `IntentsErrorDomain error 1901` donation warnings to once per session under free signing.

### iPadOS Hotfix (Build `148`)
- **Fixed iPad Settings Blank Black Screen & Stuck Back Button**: Removed the illegal nested `NavigationStack` inside `SettingsView`'s wide right pane (which was already pushed inside `MainWindow`'s outer `NavigationStack`), unifying iPad wide Settings onto the non-nested right-pane subpage stack with a dedicated back bar while keeping the left category rail visible. Routed Plugins, About, and Widget subpages cleanly through `openSettingsPage`, added the Quick Hub button to the iPad Settings rail, and aligned bottom-bar capsule accessibility frames with their touch surfaces.

### New Features
- **Cross-Platform Music Social**: Always-on User search tab, Feed, cross-platform Profiles (posts, playlists, listening rankings, works, followers/following), synced cross-platform follow store, and smart share-link/UID parsing with domain allowlisting.
- **Cross-Platform Cache/Download Reuse & Batch Cache-to-Local**: Exact recording matching across platforms (strictly distinguishing Live/Instrumental/Remix versions) plus batch Cache-to-Local saving with automatic duplicate cleanup.
- **Dedicated Audio & Lyrics Source Priority Pages**: Drag-to-reorder priority lists for multi-platform audio and lyric sources.
- **A–Z Index Bar & Artist Page Trio**: Right-side A–Z scrubber across playlists, Liked Songs, Downloads, Recents, and Cloud (temporarily sorts by title on tap without overwriting saved sort order), plus official Artist wordmark logo, Bio sheet, and Latest Release card.
- **Workflow-First 8-Category Settings & Action Bar Editor**: Accounts/login placed first, 8 clean primary cards with 1-level subpages, per-feature toggles, precision deep-link search, and a 4-group multi-select Now Playing toolbar editor with presets.
- **iOS Control Center & Lock Screen Media Suggestions**: Free Apple ID compatible (activates automatically when signed with Siri capability/TrollStore).
- **Cellular Motion-Cover Data Saver & Qishui Bidirectional Sync**: Option to pause motion covers on cellular; improved Qishui duration and taste sync.
- **4 macOS Desktop Upgrades**: Click-through locked desktop lyrics, trackpad/wheel micro-adjust for seek and volume, standalone fullscreen Space (Space 2, `Esc` to exit), and customizable download folder with one-click migration.

### Bug Fixes & Performance
- **Startup Deadlock Crash Fix (#79)**: Broke synchronous `PlayerService.shared` ↔ `FoliaCastServer.shared` initialization re-entrancy (`SIGTRAP`).
- **True Edge-to-Edge Folia Fullscreen**: Fixed square album artwork blowing out viewport width and removed outer safe-area clipping to restore 100% edge-to-edge rendering behind Dynamic Island and Home Indicator (0px top/bottom black bars).
- **macOS Desktop Responsiveness Speedups**: Precompiled `RecordingTitle` regexes, added pure-ASCII fast path and bounded cache to `RecordingMatcher`, deduplicated `DownloadManager` network updates with empty-library short-circuiting, cached filtered tracks and A–Z index in `PlaylistContent`, split focused Settings/Download slices for Sidebar/PlayerBar/Library/SplitPage, chunked catalog restoration, and tightened macOS tab switch to `0.16s`.
- **120Hz Smoothness, Memory & Thermals**: Fixed `AggregateRoamingService` 100% CPU loop caused by mutating `@Published` in view body, added iOS memory-warning & background image cache purging, fixed Safari compact bar hit-testing & keyboard misfire, full playlist pagination, and Library refresh timeout.
- **Audio, Playback & Lyrics Hardening**: Off-main-thread streaming cache backfill with 8MB OOM guard, manual quality switch protection, unified shuffle, smart short-interruption auto-resume, hardened lyrics cache freshness, removed hardcoded `CodaWidget/Info.plist` platform key, removed centered white heart overlay on Liked covers, and hardened custom lyric font state isolation (#74).

---

## v1.7.3 (2026-12-30 · Unified v1.7.3 · iOS 16 Compatibility, Folia Lyric Progression Fix, Playlist Multi-Select & Verbatim Glyph Isolation)

Unified release v1.7.3 across all 4 platforms (Apple Build 140), addressing the latest community issues:

### Bug Fixes
- **iOS 16.4 Folia Lyrics Stuck on First Switched Line (#76)**: Fixed `syncClock` skipping immediate `T(n)` updates while playing, removed `document.hidden` blocking in the rAF loop with a 150ms fallback timer, removed `duration` from `CodaFoliaBridge` effect dependencies, disabled faulty WebKit 16.4 `OffscreenCanvas` on iOS 16 with DOM `<canvas>` fallback, and guarded non-finite clock values (synced to CrossPlatform as well).
- **Verbatim Lyric `y`/`v` Top-Left Tip Lifting Early (#68)**: Replaced vertical bitmap slicing in `KaraokeGlyphRenderer` with per-glyph/ligature-cluster isolated rendering into padded tiles so negatively-kerned `y`/`v` arms never bleed into preceding character slices.
- **Quick Quality Popover Below Badge & Stuck After Collapse (#69 / #70)**: Anchored popover above the badge (`arrowEdge: .bottom`), paused portrait auto-collapse while presented, and auto-dismissed on track change, view disappear, or controls collapse.
- **iOS 16 Missing SF Symbols & Full Codebase Audit (#72)**: Added `CodaSymbols` cross-version fallbacks for playback speed, song transition, desktop lyrics, Folia tilt stage, and replaced nonexistent `film.slash` with `video.slash`.
- **Custom Lyric Font Import Unresponsive (#74)**: Replaced `.fileImporter` inside SwiftUI `Form` with `FilePicker` (`UIDocumentPickerViewController` `asCopy: true`), prioritized `CTFontManagerRegisterFontsForURL`, added duplicate re-selection handling and clear Toast feedback.
- **iOS 16 Download Fixes & Clear Guidance (#75)**: Routed Now Playing one-tap download through `MeteredDownloadCenter`, added explicit Toast errors when no custom source is imported/enabled, added iOS 16 alert-to-sheet presentation delay, and expanded TrollStore/sideload background-session fallback error codes (`-997`/`-3001`/`-1102`).
- **Unclickable "Multi-Select Download…" & Restored Playlist Multi-Select (#78)**: Hoisted batch download sheet out of `Menu` into `MeteredDownloadCenter`, and added full Playlist multi-select mode (batch remove from own playlists, batch add to playlist, batch play next, batch download).

### Enhancements
- **Visible Search Button in Safari Compact Bottom Bar (#77)**: Added a liquid-glass magnifying glass button alongside Library while keeping the swipe-up-to-Explore gesture.
- **Desktop Widget Controls & Paused Overlay (#71 / #73)**: Upgraded skip controls to crisp `backward.fill`/`forward.fill` capsule buttons and added a bottom gradient bar with song title + Prev/Play/Next controls while paused (upper artwork still opens the app without altering playback; note iOS 16 WidgetKit system rules still open the app on tap, whereas iOS 17+ skips in place).

---

## v1.7.1 (2026-12-30 · Community Fixes, iOS 16 Widgets & Folia Compatibility, Quick Transition Control & Quality Sizes)

Comprehensive fixes and enhancements based on community feedback (Build 139):

### Car Sync, Bluetooth Lyrics & 5.1 Surround Fixes
- **Folia Car Auto-Interconnect & Two-Way Remote Control**: Automatically reconnects to a previously paired car stage over Bluetooth / Wi-Fi / hotspot with live two-way sync of playback, progress, skips, lyrics, and audio settings.
- **Dedicated Bluetooth Lyrics Toggle (with Stale-Line Clearing)**: Added a standalone switch to disable Bluetooth AVRCP lyrics while clearing any lingering lyric line back to the real track title.
- **5.1 Surround Vocal Downmix Fix**: Fixed missing or recessed center-channel vocals when downmixing 5.1 surround streams to stereo.

### Bug Fixes
- **iOS 16 TrollStore Widgets Missing (#54)**: Lowered `CodaWidget` deployment target from `17.0` to `16.0`, guarded iOS 17-only `AudioPlaybackIntent` / `.symbolEffect` APIs with iOS 16 `coda-widget://` URL fallbacks, and added `MinimumOSVersion` + Mach-O `minos` verification gates in `Scripts/build-ios-ipa.sh`.
- **iOS 16.4 Folia Lyrics Stuck on One Line (#64)**: Replaced stale `scenePhase == .active` gating inside `OverFullScreenCover` with live `UIApplication` foreground state tracking, and kept `clockTimer` ticking gently in static/low-power mode so lyrics advance smoothly.
- **iOS 16 Download & Copy Link Crash (#67)**: Deferred menu/sheet toast and download-presenter mutations to the next RunLoop tick, eliminated duplicate `@ObservedObject` creation inside `TrackRow` menus, grouped menu items cleanly, fixed sheet-over-sheet collision and empty copy link in `NowPlayingTrackMoreMenu`, and used real `track.musicShareURL` instead of hardcoding NetEase links.
- **Music Not Auto-Resuming After WeChat Camera Photo (#61)**: Retained a dedicated `UIBackgroundTask` across the entire interruption-end retry loop, returned real activation status from `ensureAudioSessionActiveForPlayback()` so retries continue after transient `CannotInterruptOthers`, tracked mic/silence transitions when `.ended` isn't sent, and allowed brief camera interruptions to auto-resume while keeping all voice-mic coexistence guards intact.
- **Cover Flow Auto-Switching While Swiping During Playback (#66)**: Defaulted `HostFeature.playOnSettle` to `false` (matching upstream Coda) and exposed an opt-in toggle in Feature Controls.
- **Light Theme Status Bar Staying White (#65)**: Moved `.preferredColorScheme` to the outermost root, applied `.toolbarColorScheme` on tab navigation stacks, and recursively refreshed view controller `overrideUserInterfaceStyle` / `setNeedsStatusBarAppearanceUpdate()` on appear, appearance change, foreground return, and player dismissal.
- **Sticky Lyrics Scroll & Accidental Seek Taps (#63)**: Removed competing `.simultaneousGesture(LongPressGesture)` from lyric rows (replaced with native `.contextMenu`), throttled scroll-resume timers, and added scroll/deceleration cooldown guards before seeking.
- **Safari Compact Capsule Bottom Bar Responsiveness (#62)**: Disabled hit-testing on marquee UIKit hosts, switched drag tracking to `.simultaneousGesture` in global coordinates with latched collapse state, added velocity-aware swipe thresholds + swipe-down collapse, and enlarged collapsed touch targets.
- **Home Compact Square Grid Scroll Jump & Stutter (#59)**: Replaced nested `LazyVGrid` with a non-lazy fixed-geometry 3-column grid (eliminating iOS 16 `LazyVStack` height jumps), removed per-card `GeometryReader` and `drawingGroup()`, and isolated the roaming banner card from playback progress ticks.
- **Missing Cover Art in Qishui Playlists (#56)**: Expanded ByteDance/Qishui CDN host list, stopped injecting NetEase `&param=` onto signed URLs, normalized protocol-relative/template URLs, added `x-expires` detection & standard headers, and added metadata refresh + iTunes cover fallback.
- **Hidden Library Playlists & Podcasts Reappearing (#52)**: Consistently filtered hidden playlists across merged layout, platform sub-pages, sidebar, and Cover Flow, and filtered hidden NetEase podcasts inside the podcast section page with hide/unhide context menus.

### Enhancements
- **Library `...` Visibility Manager (#53)**: Added `LibraryVisibilitySheet` accessible from the Library header `...` menu and Settings to toggle whole sections, individual playlists, and NetEase podcasts/radios.
- **Direct Unlike Star in Liked Songs & Track Rows (#60)**: Made the favorite star interactive without triggering row playback, added Like/Unlike to context menus, enabled it on all liked-songs lists, and fixed secondary-platform `libraryRevision` refreshes.
- **Quick Song Transition Button in Now Playing (#58)**: Added `.transition` action-bar item and menu shortcut to switch Off / Gapless / AutoMix Smart / Fixed Crossfade in one tap, and fixed AutoMix re-planning reactivity when changing mode or duration.
- **Quick Quality Switcher Popover with File Sizes (#55)**: Tapping the quality pill now opens a compact popover listing all tiers for the active source with exact/estimated MB sizes (parsing plugin `size`/`bitrate` and differentiating per-tier bitrates) plus a "Switch Source >" footer.
- **Qishui Listening Duration Sync Readiness (#57)**: Honestly notes that Qishui's `recently-played-media` endpoint does not accept listening duration; updated `PlatformCloudSyncManager` to dynamically detect `reports@1.reportPlayback` and replay `.playbackLog` offline queue items once a plugin provides it.

---

## v1.7.0 (2026-12-28 · Car Bluetooth Volume Sync, Cloud Bidirectional Sync, Report v2 & iOS 16 / TrollStore Fixes)

A major maintenance and experience upgrade across car Bluetooth audio, cloud listening sync, reporting, and community-reported fixes (Build 138):

### Key Changes
- **True Car Bluetooth & System Volume Sync + Interruption Recovery (#44 / #49)**:
  - Defaults to real iOS system volume sync (`AVAudioSession.outputVolume`) with unity `1.0` in-app gain, removing the hidden `0.8` attenuation that desynced hardware keys and Car Bluetooth.
  - Adds 250ms AVRCP route-change re-reads, media-services-reset recovery, 5-step HFP→A2DP interruption recovery backoff with gentle fade-in after Siri/navigation/calls, and an honest "Controlled by external device" indicator when hardware forbids OS volume writes.
- **One-Tap 5-Mode Cycle in Driving Mode & CarPlay**:
  - Removed modal sheets in Driving Mode and CarPlay; tapping the mode icon directly cycles all 5 unified modes (Sequence / List Loop / Single Loop / Shuffle / Roaming) in sync with Now Playing & Lock Screen. Adds a Driving Mode volume card (long-press keeps direct selection).
- **Platform Cloud Bidirectional Sync Queue**:
  - Persistent offline outbox (`cloud_sync_outbox.json`, 500 cap / 7d TTL), UUID + 10s deduplication, account-switch isolation, and exponential backoff with automatic flush on reconnect.
  - Tracks real listened seconds (skips `<5s`) for NetEase (plugin `reports@1` + native `/feedback/weblog` fallback), KuGou, Bodian, Qishui, and YouTube Music. **QQ Music & Spotify expose no safe public play-history write API and are honestly degraded without faking success.**
- **Listening Report v2 & Backup/Export**:
  - Adds daily (`day`) period, hourly chart axis, Top Albums ranking, 10s cross-source deduplication, UTF-8 BOM CSV export, JSON v2 backup import/export, and an inline cloud-sync status strip.
- **Community Fixes & TrollStore Packaging Gate**:
  - **TrollStore Widgets & Live Activity Return (#45 / #48.2)**: Added `Scripts/build-ios-ipa.sh` to embed and verify `group.wow.caicai.coda` on both `CodaIOS.app` and `PlugIns/CodaWidget.appex`, aligning extension `CFBundleVersion` with the host app.
  - **iOS 16 Fixes (#46 / #47 / #48.1 / #48.3)**: Fixed Library collapse & NetEase podcast refresh taps swallowed by horizontal scrollers; fixed blank song-recognition symbol on iOS 16 (`waveform.and.magnifyingglass`); separated track row `...` menu from play tap; presented Settings Quick Hub from a local sheet.
  - **UX Improvements (#39 / #43 / #40)**: Added translucent "Show Controls" pill in collapsed portrait lyrics; added hide/restore for Library playlists & NetEase podcasts; added "Tap Cover to Toggle Lyrics" toggle; tightened single-source timeouts for faster failover.

---

## v1.6.3 (2026-12-28 · Persistent Foreign-Songs Plugin Sources in Audio Source Picker)

Improves how source-only (`foreignSongs: true`) streaming plugins appear in **PlaybackSourcePicker** (Build 136):

### Key Improvements
- **Keep enabled `foreignSongs` plugin sources persistent in the Audio Source Picker**:
  - Enabled, available `PluginManager.shared.foreignAudioSources` (such as region-switched Apple Music source-only plugins) now stay persistently listed in the Audio Source Picker instead of only appearing while actively serving the current track — remaining visible across track switches and app restarts, and disappearing automatically when the plugin is disabled or removed.
  - Preserves quick quality mode, file size labels, and automatic custom-source queries without changing automatic source-selection behavior.
- **Cleaner section headers for account-free plugin sources**:
  - Displays the platform display name directly instead of showing a misleading "Not Signed In" header when a source-only plugin has no platform account.

---

## v1.6.2 (2026-12-28 · Fix iOS Track-List MV `SIGTRAP` Crash & Remove AI Assistant)

A focused hotfix release resolving the iPhone/iPad `SIGTRAP` crash when playing an MV from track-list menus (Build 135):

### Key Changes
- **Fixed iOS / iPadOS `SIGTRAP` crash when tapping "Play MV" from track lists (#42, #36)**:
  - `MusicVideoPresentationHost` was mounted outside `IOSMainWindow`'s `.environmentObject(player)` scope, causing SwiftUI to trap on missing `PlayerService`. It now injects `PlayerService.shared` directly, and `MainWindow` no longer mounts a duplicate host on iPad.
- **Removed the built-in 7obu AI Assistant**:
  - Removed the Home entry card, Settings item, source/test files, and AI build config keys (`CodaAIEndpointURL` / `CodaAIAPIKey` / `CodaAIModel` / `CodaAIUnlimited`) for a cleaner, lighter public build. (AI vocal stem separation is untouched.)
- **Enhanced signal crash reporting**:
  - Added async-signal-safe backtrace capture (`backtrace` + `backtrace_symbols_fd`) for POSIX signal crashes and wired `CodaGitCommit` into the iOS build `Info.plist`.

---

## v1.6.1 (2026-12-27 · Hotfix: Public Build MV Playback & Traditional/Bilingual Track Matching)

An urgent hotfix release resolving Music Video playback failures reported on clean public builds (Build 134):

### Key Fixes
- **Fixed MV playback failing on public builds out of the box**:
  - Public builds ship without modified bundled plugins, and upstream community plugins do not advertise `media.mv@1`. Added a plugin-first, built-in native multi-platform MV fallback resolver (NetEase, guest-safe QQ Music `client_search_cp?t=12`, and KuGou preserving native HTTP CDN URLs) so public users can play MVs directly without swapping plugins.
- **Fixed Traditional Chinese, bilingual slash titles, and English artist alias matching**:
  - Added Apple ICU Traditional-to-Simplified normalization across search queries and match scoring (fixing Spotify/Apple Music HK/TW tracks and Traditional artist names); added `/` / `|` / ` - ` subtitle segment matching, common Chinese/English artist alias support, 13s promo bumper filtering, and cinematic MV duration tolerance.
- **Failover & Portrait Feedback**:
  - Added automatic failover to backup MV candidates when an `AVPlayerItem` fails, Toast error feedback with active-pill reset in iPhone portrait mode, localized Chinese provider badges even when plugins are absent, and concise MV diagnostic run logs.

---

## v1.6.0 (2026-12-27 · Reorganized Settings, Full-App Custom Background, Small/Medium/Large Widgets, 3-Scope Listening Report, Listen Together & One-Tap Crash Reporter)

A major cross-device quality, customization, and stability release (**strictly compliant — zero bundled third-party plugins or audio sources**):

### Major New Features
- **Reorganized Settings Home, Collapsible Feature Controls & Exact Switch Search**:
  - Grouped Settings into 4 clear sections with a centralized Feature Controls page and exact keyword search resolving directly to live switches.
- **Native Full-App Custom Background (OFF by Default)**:
  - Pick any photo with opacity, Gaussian blur, zoom, and pan framing rendered cleanly behind Home, Explore, Library, Search, track lists, and navigation bars while keeping Settings and Now Playing surfaces crisp and readable.
- **iOS / iPadOS Home Screen Widgets (Small / Medium / Large)**:
  - Added the native `CodaWidget` WidgetKit extension (`group.wow.caicai.coda`) with full Small, Medium, Large, and iPad support, blend/square cover modes, vinyl spin speed options, and live widget lyrics.
- **Listening Report: All / Local / Cloud Duration Scopes**:
  - Added dedicated **All / Local / Cloud** duration summary cards and filters to separate on-device listening history from synced and imported cloud history.
- **Listen Together Synced Playback Rooms (LAN + Remote WebSocket)**:
  - Direct Bonjour discovery (`_coda-together._tcp`) plus optional WebSocket relay (`Scripts/listen-together-worker.js`) compatible with Windows & Android `v1.6.0`, complete with 1.5s drift compensation, invite links, reactions, and live chat.
- **Automatic Crash Capture & One-Tap GitHub Issue Reporter**:
  - Async-signal-safe POSIX + `NSException` crash capture prompts users on next launch to copy the full log and open a pre-filled `91vrvd/Coda` GitHub Issue (with 24h per-fingerprint cooldown and a permanent mute toggle).
- **3-Mode Auto-Play, Safari Bar Polish, Plugin Capability Controls & Storage Budget**:
  - Added `Off / First Launch / Every Launch` Auto-Play with 4s verification retry, Safari capsule icon & radius polish, granular plugin capability controls, storage budget limits, and local M3U/M3U8/CUE playlist import/export.
- **Local Sync & One-Tap Backup/Restore (Zero Re-Login + Timeout Fix)**:
  - Replaced spinning iCloud Sync UI with **Local Sync**: one-tap export/import to a local folder or `.codabackup` file (restoring accounts, settings, playlists, history, wallpaper, and plugin data, plus rescuing legacy `Devices/` sync folders), with a 15-second timeout guard on live folder sync.
- **Home Screen 7obuAI助手 Product Assistant**:
  - Instant 0-token offline knowledge base plus pluggable `deepseek-v4.1-flash` Worker proxy (`Scripts/coda-ai-worker.js`, 7 free Q&A/day resetting 08:00 BJT, 15s cooldown) returning concise steps with one-tap deep-link buttons, GitHub Issue reporting, and author `91vrvd` profile links.

### Fixes & Reliability
- Wired `customFallbackOfficial` into `PlaybackSourceResolver` after a full dead-toggle audit.
- Cleared stale covers on track switch, stabilized Lock Screen controls, fixed roaming fallback and macOS post-scroll card clicks, and landed community fixes (#33 / #35 / #36 / #37 / #38).

---

## v1.5.0 (2026-12-21 · Multi-Platform Native HD MV Cinema, Cross-Platform Listening History Import, Searchable Feature Guide & 10 Community Fixes)

A major cross-platform release uniting native edge-to-edge MV cinema, listening-history migration into Aggregate Roaming 2.0, a zero-overhead searchable in-app Feature Guide, battery-first defaults, and 10 community fixes:

### Major New Features
- **Multi-Platform Native HD Music Video Engine (OFF by Default for Battery & Thermal Safety)**:
  - **Strict Opt-In & Zero-RAM Lazy Lifecycle**: Added a top-level **Multi-Platform MV Master Switch** in **Settings → Appearance, Lyrics & Interaction** (OFF by default; **Auto-Follow MV on Next Track** also defaults to OFF). `NowPlayingMVController` lazily allocates `AVPlayer` only while watching an MV and destroys it back to `nil` immediately on close, track switch, or switch-off — zero background RAM, zero network prefetch, zero heat when unused.
  - **Landscape / iPad / Mac Full-Bleed Cinema MV**: Tapping the borderless `MV` button fills the screen edge-to-edge on pure black (zero red/colored side pillars, zero lyrics clutter) with a 1-tap **Fill / Original Aspect** toggle, multi-platform source switcher, resolution picker (480P / 720P / 1080P), native AirPlay casting, and a floating Liquid Glass playback dock that auto-hides after 2.5s.
  - **Portrait Dual Mode (MV + Synced Lyrics / Pure Full-Screen MV)**: Portrait plays full-bleed MV behind scrolling lyrics; tapping `[❞]` hides lyrics AND smoothly fades out the square album cover so the unobstructed MV fills the portrait main screen (with top **Fill / Aspect / Landscape Fullscreen / Exit** controls and tap-to-hide playback HUD).
  - **Strict Cross-Platform Matching & Quick Long-Press Menu**: Matches official studio MVs across NetEase, QQ Music, and Kugou with strict title/artist/duration scoring and **Switch MV (N)** selection; long-press `MV` (right-click on macOS) to toggle **Follow Track Audio vs. MV Original Audio**, fine-tune per-track video offset (`±0.5s / ±2.0s`), or launch immersive fullscreen (2s auto-hide HUD + AirPlay). Eliminated all cross-track dual-audio races and stale backdrop artwork colors.
- **Cross-Platform Listening History Import (Feeds Aggregate Roaming 2.0)**:
  - Tap the import button in **Listening Report** to sync recent plays and All-Time Top 100 from signed-in NetEase, Qishui, and Kugou accounts, or import Spotify JSON / CSV / Coda backup files (stored as deduplicated per-platform snapshots without overwriting local stats).
  - Imported plays and Top 100 favorites feed directly into **Aggregate Roaming 2.0** (`UserTasteProfile`, Qishui `played_media`, and NetEase Heartbeat/Similar seed selection) for dramatically sharper recommendations.
- **Searchable In-App Feature Guide & Encyclopedia (`Settings → Feature Guide`)**:
  - Aggregates 24 feature tutorials and hidden gestures (long-press 🔥, long-press `MV`, portrait/landscape gestures, 3-tap Version Pure Vanilla Easter Egg, etc.) with real-time keyword search, hot tags, category filters, and collapsed-by-default clean cards (~35 KB static index, zero background memory or battery impact).
- **Auto-Resume Playback on Launch & Battery-First Defaults**:
  - Added optional **Auto-Resume Playback on Launch** (OFF by default; yields to calls/mic).
  - **Three Power-Saving Defaults**: Multi-Platform MV, Song Transitions (Gapless / AutoMix), and Auto-Resume on Launch all default to **OFF** so daily playback stays ultra-light and cool out of the box.
- **4-Layer High-Precision Chorus Locator**:
  - Combines cross-platform NetEase official locked chorus timestamps, long-range repeated-lyric structure analysis, 1-second RMS acoustic energy profiling, and fallback heuristics.

### 10 Community Fixes & Enhancements (Issues #4 / #25–#32 / #34)
- **Lock Screen / Dynamic Island Return & Animated Artwork Sync (#4 / #25 / #28)**: Added explicit `UIApplicationSceneManifest` & deep-link foregrounding, and pushed animated cover frames live to Lock Screen.
- **Apple Music Symmetric 3-Part Collapsed Bar & iPhone 17 Pro Max Touch Fix (#25 / #30)**: Resolved iOS 16.2 pass-through without breaking Liquid Glass button taps on iOS 26/27; restored the symmetric 3-part Apple Music collapsed bottom bar layout.
- **Settings Quick Hub Tap Fix (#27)**: Hosted the Quick Hub sheet directly inside Settings to resolve iOS 16–27 modal presentation conflicts.
- **1-Tap Album & Playlist Collection Favorites (#26)**: Added native favorite/unfavorite actions directly on Album and Playlist detail headers.
- **GitHub Token Support for Custom Source Subscriptions (#32)**: Store an optional GitHub Personal Access Token in system Keychain to eliminate HTTP 403 anonymous rate-limit failures.
- **Highest-Quality Priority Over Low-Bitrate Race (#29)**: Prevents fast low-bitrate sources from preempting lossless/high-res streams when highest quality is selected, plus per-track source memory.
- **Export Buttons for Audio Cache & Offline Downloads (#31)**: Export cached or downloaded audio tracks directly alongside the delete buttons in Storage Settings.
- **Fixed Local AI Stem Model Importer File Selection (#34)**: Split into dedicated **Import Model File (`.mlmodel / .mlpackage / .mlmodelc`)** and **Import Extracted Model Folder** actions with nested model discovery, fixing grayed-out picker items on iOS 17–27 / LiveContainer.

---

## v1.4.0 (2026-12-19 · Aggregate Roaming 2.0 Taste Engine, Safari Capsule Live Lyrics Fix & Full-App 120Hz ProMotion + Low-Power Smoothness Overhaul)

An architecture-level release focusing on personalized cross-platform roaming accuracy, consistent live bottom-bar lyrics, and effortless 120Hz ProMotion fluidity without removing any existing feature:

### Major Upgrades & Fixes
- **Aggregate Roaming 2.0 (Multi-Lane Taste Engine inspired by [mytv-android/myMusic](https://github.com/mytv-android/myMusic))**:
  - Combine multiple channels per signed-in platform (NetEase Heartbeat / Personal FM / Daily / Similar Taste; Qishui Default / Familiar / Fresh / Listening Scenes; QQ & more) with independent **Normal (1×) / More (2×) / Most (3×)** weights where deduplicated skips never waste a lane's quota.
  - Added cross-platform **`UserTasteProfile`** blending Liked Songs, completion depth (`≥65%` / `≥90s`), early-skip negative signals (`<18s`), 4-hour recency cooldowns, and anti-clumping artist spread — paired with real NetEase Heartbeat (`intelligenceList`) seeding and real Qishui `played_media` playback feedback.
  - Concurrent streaming startup (independent 12s per-lane timeouts), non-disruptive tail-only queue replacement on live config edits or **Refresh Batch**, and conservative `sameRecording` deduplication that keeps Live / Remix / Acoustic variants distinct.
- **Fixed Safari Compact Capsule Bottom Bar Live Synced Lyrics**:
  - Extracted an isolated leaf observer (`BottomBarLiveTrackLabels`) and lean `BottomBarPreferences` shared across Safari, Apple Music, and Standard bottom bars: Safari Compact Capsule now displays live synced lyrics cleanly in **both expanded and scroll-collapsed states**, and lyric advances only re-render the tiny subtitle leaf without re-diffing the outer glass bar (`180ms` bar clock cadence).

### Full-App 120Hz ProMotion & Low-Power Smoothness Overhaul
- **Adaptive 120Hz Refresh Policy (`DisplayRefreshPolicy`)**:
  - Lifts hardcoded 60Hz caps on Karaoke word-by-word lyrics (`KaraokeLyricLine`), Metal water-ripple transitions (`RippleCoverTransition`), Marquee text (`MarqueeText`), and Liquid Glass tab bars up to **120Hz** on ProMotion displays, stepping down gracefully to **30Hz** in Low Power Mode or warm thermal states.
  - `NowPlayingFluidBackground` dynamically steps up to **60Hz** during track/darkness crossfades and settles to **40Hz** (`120 / 3`, judder-free & power-efficient) at rest (**24Hz** in Low Power / warm states).
- **Eliminated `IOSMainWindow` 5-Singleton Root Re-Render Storms**:
  - Removed root `@StateObject` subscriptions on `SettingsManager`, `AccountStore`, `ToastCenter`, `IOSUpdater`, and `NowPlayingArtworkStore` plus the root-wide toast `.animation` modifier, replacing them with narrow deduplicated slices and isolated overlays (with matching macOS `MainWindowAmbientLayer` isolation).
- **Home & 120Hz Scroll Hot-Path Optimizations**:
  - Isolated the 1Hz Chorus preview countdown into `ChorusQuickToggleChip`; removed wasted offscreen Gaussian blur and stacked shadows from compact featured square cards.
  - Added O(1) fast-path & `0.5pt` top-blur deduplication to 120Hz scroll KVO; enabled background `preparingForDisplay()` thumbnail pre-decoding in `ImageCache`; removed permanent hidden placeholder overdraw in `CachedAsyncImage`; duty-cycled `ScrollFrameMeter` to short 1.5s bursts every 30s.

---

## v1.3.0 (2026-12-19 · Metal Water-Ripple Transitions, Full-Screen Lock Screen Framing, Dual-Engine Recognition, Upgraded AI Stems & Zero-Hijack iOS Mic Fix)

A comprehensive cross-platform release spanning visual shaders, acoustic fingerprinting, AI stem separation, core iOS audio-session engineering, and 15 community Issues:

### Major New Features & Upgrades
- **Metal Water-Ripple Track Cover Transitions (1:1 Heartbeat Port · Issue #10)**:
  - Choose between **Normal / Ripple / Ripple 2.0** in Settings; real-time Metal shader expands circular water ripples from cover center while smoothly cross-fading the fluid backdrop. Ripple 2.0 exposes duration, amplitude, frequency, reveal duration, and feather tuning sliders.
- **Full-Screen Lock Screen Artwork Framing Pipeline (1:1 Heartbeat Port)**:
  - Integrates Vision face & saliency framing (`ArtworkFraming`) with `LockScreenArtworkStore` / `LockScreenArtworkVideoEncoder` for natural 3:4 full-screen Lock Screen presentation on iOS 26+.
- **Dual-Engine Song Recognition (NetEase WASM AFP + Apple Shazam)**:
  - Bundles open-source lightweight NetEase audio fingerprinting (`afp.js` + `afp.wasm.js`) running concurrently with ShazamKit across microphone and macOS system audio capture for dramatically better Mandarin & Live recognition accuracy.
- **Upgraded Native AI Stems Engine (Linwf2004 AI Stems Architecture)**:
  - Combines local CoreML 4-stem separation (`htdemucs`: Vocals / Drums / Bass / Other) with free online separation, `hf-mirror.com` mirror-first downloads, and fuzzy cross-provider stem cache lookup (strictly opt-in).
- **Siri & Shortcuts Playback Control (AppIntents)**: Native iOS / iPadOS AppIntents voice playback control & Shortcuts automation bridge.
- **Community Requests Implemented (Issues #16 / #18 / #19 / #20 / #22)**:
  - **Cross-Platform Like Sync (#18)**: Syncs Liked hearts across all signed-in platforms while quietly skipping unsigned platforms.
  - **Live Synced Lyrics in Bottom Bars (#22)**: Optional live lyrics display inside both Apple Music Collapsible and Safari Compact bottom bars.
  - **Lock Portrait Lyrics Controls (#20)**: Keeps portrait lyrics controls permanently visible even when scrolling up through lyrics.
  - **4 Chorus Scrubber Highlight Styles + Hide Home Playlists/Radios (#16)**: Choose Classic Red, Subtle Gray/White, Start-Dot Only, or Hidden; optionally hide Home playlists & radio shelves.
  - **Collapsible Account Management (#19)**: Expand/collapse platform accounts in Settings for faster navigation.
  - **Folia 1-Tap Next Theme (`»`)**: Tap `»` beside the stage pill to cycle instantly to the next stage (long-press for quick background picker).

### Deep Audio, Layout & Community Bug Fixes
- **Eliminated iOS Microphone / WeChat / QQ Voice & System Dictation Blocking**:
  - Re-architected iOS `AVAudioSession` lifecycle via `AudioSessionActivationPolicy`: avoids cold-launch `setActive(true)`, cleanly deactivates when backgrounded idle (`setActive(false, options: .notifyOthersOnDeactivation)`), never hijacks `.playback` on `.categoryChange`/`.override` route notifications, synchronously stops `AURemoteIO` hardware (`0 ms`) on interruption `.began`, strictly yields to active voice/HFP mic routes, and cleanly deactivates recording sessions when Song Recognition or Karaoke stops. WeChat/QQ voice messages and dictation now work reliably whether music is playing or paused, with smooth auto-resume afterward.
- **Symmetric Studio-Grade Pitch-Shift DSP**: Configures `AVAudioUnitTimePitch` with `overlap = 12.0`, `EnablePeakLocking = 1.0`, and `Preserve Transients = 1.0` across all playback engines, eliminating pitch-up/down tonal imbalance and transient smearing (verified with real-signal FFT & crest-factor tests).
- **Restored Floating Locate-Playing-Track (`🎯`) Button**: Restored the bottom-right crosshair locate button across playlists, albums, Unified Collection, and local audio lists with smart bottom-bar clearance.
- **Mobile Bars, Landscape, Driving Mode & Issues #12–#24**:
  - Rebuilt the **Safari Compact Capsule Bar** with independent glass capsules to fix iOS 27 scroll glass drift (#14 / #15), keeping 3 curated bottom bar styles (**Standard / Apple Music / Safari Compact**).
  - Fixed Apple Music tab-switch unresponsiveness, duplicate Search tab & expand/collapse animations (#17 / #21).
  - Redesigned iPhone landscape default lyrics into a full-height 2-column split and fixed landscape Folia header hit-testing obstruction.
  - Fixed Driving Mode top/bottom safe-area clipping, Quick Hub crash on Action Bar customization (#23), blank Mac Home on initial load (#24), iPad Home platform switcher clipping (#12), iOS 16.6.1 in-app volume slider (#13), and favorite-artist error (#17).

---

## v1.2.1 (2026-12-17 · Hotfix: Eliminate Startup Crash on macOS 15–27 Outside the Build Machine)

Root-caused and resolved the startup `SIGTRAP` crash reported on macOS 15.7.7 and Issue #11 (macOS 27.3):

### Critical Fix
- **Fixed Fatal `NSBundle.module` Assertion Failure on Packaged macOS Apps (`macOS 15+`)**:
  - Root Cause: `PluginManager.bundledPluginURLs` (invoked unconditionally on launch) and `FoliaBundleSchemeHandler` evaluated SwiftPM's synthesized `Bundle.module` directly. Because macOS packaging embeds `Coda_CodaCore.bundle` inside `Contents/Resources/` rather than the `.app` root, `Bundle.module` fell back to the hardcoded build-machine `.build` path and fired `Swift.fatalError` on every end-user Mac running macOS 15 Sequoia through macOS 27.
  - Fix: Introduced `CodaResourceBundle` across all resource bundle call sites (`PluginManager`, `FoliaStageWebView`, `AutoMixAudioAnalyzer`, `ListeningModeCard`, `CustomSourceStore`) to resolve `Contents/Resources/Coda_CodaCore.bundle` (macOS) and `.app/Coda_CodaCore.bundle` (iOS) safely without ever invoking `Bundle.module` inside a packaged `.app`.

---

## v1.2.0 (2026-12-17 · macOS Universal Intel+ARM, AltStore Source, Apple Music Collapsible Bar, Smart Bluetooth & Background CPU Fix)

A major cross-platform release spanning macOS Universal (Apple Silicon + Intel), iOS / iPadOS 16–27, and Apple CarPlay, addressing top community requests and deep runtime bottlenecks:

### Major New Features
- **macOS Universal Binary (`arm64` + `x86_64`)**: Publishes `Coda-1.2.0-macOS-Universal.zip` so both Apple Silicon and Intel Mac users run natively out of the box.
- **AltStore / SideStore Official Source (`altstore.json`)**: Provides auto-updating sideloading feeds (`https://github.com/91vrvd/Coda/releases/latest/download/altstore.json` and `https://raw.githubusercontent.com/91vrvd/Coda/main/altstore.json`).
- **Pure Vanilla Mode (3-Tap Version Easter Egg)**: Switch off **Enhanced Features** in **Settings → About** to hide every extra module for maximum battery efficiency; triple-tap the **Version** row in **About** anytime to restore.
- **Apple Music (iOS 26) Collapsible Liquid Glass Bottom Bar & 3-Way Picker**: Rebuilt both Apple Music and Safari collapsible bars as single continuous Liquid Glass morphing containers with synchronous scroll dispatch and bottom-bounce guards; choose **Standard / Apple Music / Safari Capsule** in iPhone Settings.
- **True 0 ms Gapless Playback, Click-Free S-Curve Ramps & Embedded Download Tags**: Upgraded the dual-deck audio engine for seamless gapless transitions, instant cached seeks, and automatic cover artwork + ID3/FLAC metadata tagging on downloads.
- **Smart Bluetooth Classification (`🚗 Car vs 🎧 Headphones`) & CarPlay Lyrics**: Automatically distinguishes car head units from earbuds/headphones with per-device overrides and session dismissal locks so Driving Mode never hijacks headphone sessions; added live lyrics & a dedicated Lyrics tab to Apple CarPlay Now Playing.
- **iOS 26+ Full-Screen Animated Lock Screen Artwork & Multi-Region Motion Covers**: Added full-screen animated Lock Screen artwork, multi-region (`cn → hk → us`) Apple Music motion cover matching, Mac/iPad support, and a subtle breathing fallback effect when no official video is available.
- **Opt-In Device Local Audio Scanner, Offline Local Playlists & Cross-Platform Aggregate Roaming**: Scan device `MP3/FLAC/M4A/WAV` files + sidecar `.lrc` lyrics directly (OFF by default alongside the new Library **Recent Collections** toggle for a clutter-free Library); added cross-platform **Aggregate Roaming** radio across signed-in providers.
- **Custom Source Latency Probing & Fastest-First Auto-Sorting**: Concurrently benchmark all configured custom audio sources (ms) in **Settings → Custom Sources**, auto-sort fastest first, and fold measured latency into playback routing scores.
- **Reorganized Settings & In-App Afdian Sponsor / Custom Dev Page**: Grouped and cleaned up every Settings section with clear descriptions, and added a native Afdian Sponsor & Custom Dev (`¥5 / ¥20 / ¥100` + custom amount, `≥ ¥100` 1-on-1 custom dev) view in Settings & About.

### Key Fixes & Performance Engineering
- **Eliminated iOS Background 55% Main-Thread CPU Spike & GPU Crash**: Moved animated artwork decoding off `@MainActor`, blocked background frame extraction, paused video/breathing layers when backgrounded, and removed `URLComponents!` force-unwraps.
- **Fixed macOS 26 Blank Bottom Side Capsules & 581–847 ms Home Flowing-Cover Stalls**: Removed empty Mac landscape shortcut capsules, eliminated main-thread `FlowingMixArtwork` frame drops, and tightened `ImageCache` memory ceilings.
- **iOS 16–27 & Container Sideloading Hardening**: Added the `coda://` URL scheme and hardened launch/playback stability across iOS 16.6+ through iOS 27, LiveContainer, and zContainer.
- **Player Polish**: Tapping the mini-cover in lyrics view jumps cleanly back to the large cover (while preserving large cover → album page navigation); refined the Folia bottom dock and deduplicated Quick Hub controls.

---

## v1.1.1 (2026-12-16 · Based on Upstream Coda v0.1.7 · Thermal & Legacy Stability, iPad Air 7 Fix, Headphone Auto-Resume & Customizable Action Bar)

Addresses 6 real-device stability/thermal issues and introduces full Now Playing utility bar customization across iPhone, iPad, and macOS:

### New Features
- **Customizable Now Playing Utility Bar (15 Actions · Add / Remove / Reorder)**:
  - Open **Settings → Customize Player Action Bar** (or via the Quick Hub) to preview the live toolbar, toggle icons on/off, reorder them, apply one-tap presets (*Classic 6*, *Minimal 4*, *Pro Studio & Karaoke 7*), or reset to defaults.
  - Alongside the 6 defaults (Chorus Jump, Folia Stage, Driving Mode, Comments, Queue/History, Lyrics), 9 extra working quick actions can be added: **Pro EQ / Audio Studio**, **Karaoke Room**, **Sleep Timer**, **Similar Songs**, **Lyric Share Card**, **Playback Speed Menu**, **1-Tap A-B Loop**, **1-Tap Download (with downloaded indicator)**, and **Add to Playlist**.
  - Automatically switches to a smooth horizontal scroll strip when more than 6 actions are enabled, keeping layouts crisp on every iPhone, iPad, and Mac screen size.
- **Headphone Remove-to-Pause & Put-Back Auto-Resume (iOS, iPadOS & macOS)**:
  - Tracks AirPods, Bluetooth, USB, and wired headphone disconnections on both iOS (`AVAudioSession.routeChangeNotification` + ear-detection remote commands) and macOS (CoreAudio default output & 3.5mm jack data-source monitoring), automatically resuming within 15 minutes when worn back or reconnected — while strictly respecting manual pauses and other playing apps. Configurable in **Settings → Car Bluetooth, Lock Screen & Stats**.

### Key Fixes & Thermal Optimization
- **Fixed Run Log Modal Stuck Without Exit Button & iPad Status Bar Overlap**: Wrapped modal Run Log presentations in `NavigationStack` with explicit Close / Done buttons and enforced visible navigation bar background on iPadOS so scrolled entries never collide with the status bar clock.
- **Fixed iPad Air 7 & Legacy Device Folia Stage Picker Freeze**:
  - Consolidated 3 stacked `.sheet` modifiers on `FoliaSeamlessStageView` into a single `ActiveSheet` state machine, eliminating iPadOS / iOS 16–18 multi-sheet presentation deadlocks and pausing live WebGL while modals are open.
  - Upgraded `FoliaThermalBudget` with per-device pixel-budget capping (caps large iPad screens to `<= 1.1M` pixels / DPR `~1.0`; auto-enables low-power shaders & `<= 24 FPS` on `< 5 GB RAM` and iOS 16 legacy devices) plus WebContent crash-loop protection with automatic fallback to `.still` or classic lyrics.
- **Major Battery & Overheating Reduction**:
  - Strictly mounts `FoliaSeamlessStageView` only when `foliaKineticLyricsEnabled && player.showNowPlaying && !isDrivingModeActive`, actively invokes `WEBGL_lose_context` and clears the WebView on teardown so Folia consumes zero background GPU/heat when closed or switched back to classic lyrics.
  - Gated `AudioSpectrum` 1024-pt FFT strictly on foreground active playback with a visible visualizer (eliminating continuous background/browsing FFT CPU burn), relaxed playback clock sampling rates, and wired `FlowingMixArtwork` to honor both Eco Mode and thermal pressure.
- **Fixed Frozen Progress Bar While Audio Plays**:
  - Fixed `AudioPlaybackDeck` leaving `isSeeking == true` after `startAt > 0` resumes/quality switches/chorus starts when no second `.playing` transition fires (which caused `currentPlaybackTime` to return `nil` until the user tapped the scrubber).
  - Isolated Folia's progress bar and time readout into dedicated `PlaybackClock`-observing subviews with lightweight 4 Hz ticks so progress advances smoothly without triggering full `WKWebView` re-renders, and hardened `NowPlayingScrubber` visibility checks.

---

## v0.1.7-studio.1 (2026-12-15 · First Public Compliant Release)

Rebased cleanly onto upstream **Coda v0.1.7**, consolidating all Studio enhancements from `v0.1.4 → v0.1.7` with strict open-source compliance and full bilingual documentation.

### Major Additions
- **Unified Cross-Platform Collection (Live Sync-Follow)**:
  - Automatically merges Liked Songs across all signed-in platforms into one native playlist that updates in real time on account changes, library refreshes, and heart/unheart toggles.
  - Manage included playlists per platform via **Settings → Merged Collection & Chorus Preview** or the in-playlist **Manage** button; supports cross-platform title+artist deduplication (preserving Live/Remix versions), 3 sort modes (Interleaved / Platform Order / Title), platform filter chips, in-playlist search, and credential-free instant cold-start cache.
- **Music Chorus Locator & Automatic Chorus-Surfing Preview Mode**:
  - 3-layer zero-idle chorus resolution (NetEase official millisecond chorus timestamps → universal offline repeated-chorus lyric detector with beat-1 walk-back → golden-section fallback) with glowing scrubber highlights and 1-tap 🔥 jump buttons across Now Playing, Folia, and Driving Mode.
  - Customizable chorus listening duration (**15s / 30s / 45s / 60s / 90s** presets + **10–180s** slider/stepper, default 30s) and scope (**All Playback** vs **Recommendations & Explore Only**); auto-advances straight to the next song's chorus with iOS background transition keep-alive.
  - Scrubbing away from the chorus or choosing **Listen Full Track** lets the current track finish in full and resumes chorus-surfing on the next song.
  - Unified native **iOS long-press 🔥 / macOS right-click 🔥** quick dropdown menu across Now Playing, Folia, Driving Mode, and Recommendations, plus a clear gesture guide in Settings.
- **Offline Embedded `folia-major` (19 Visualizers + 6 Backgrounds) & Pure Video Casting**:
  - Embedded [chthollyphile/folia-major](https://github.com/chthollyphile/folia-major) v0.8.4 offline with seamless edge-to-edge rendering, normal HUD bar + instant-hide Full-Screen Immersive Mode (customizable 3–120s auto-hide, default 15s).
  - Dedicated 16:9 external-display / Apple TV second-screen Folia stage on iOS, 1-tap external display full-screen projection on macOS, restored native AirPlay video picker, and LAN QR-code real-time SSE casting with honest status detection and 90s idle shutdown.
- **Stepless Varispeed Pitch Compensation (0%–100%)**:
  - Added continuous `AVAudioUnitVarispeed` compensation across `AudioPlayer`, `StemMixerPlayer`, Audio Studio, and Driving Mode to eliminate phase-vocoder artifacts when pitching tracks down, keeping lyric/Folia/Lock-Screen clocks perfectly aligned.
- **Custom Lyric Fonts & Real WebGL Folia Lyric Share Cards**:
  - Import local `.ttf / .otf / .ttc` fonts with CoreText dynamic registration and persistent selection.
  - Long-press lyrics to multi-select lines and render live WebGL frames across all 19 Folia styles, with zoomed preview, editable right signature (default `91vrvd`), and a pinned non-editable **`GitHub:91vrvd`** watermark.
- **NetEase Podcasts, Direct-Like to Origin Platform & Locate Current Track**:
  - Browse and play subscribed NetEase Podcasts directly in Library; toggle Direct-Like to save hearts directly to each song's own origin platform; locate currently playing tracks inside long playlists.
- **Configurable iOS Portrait Lyrics Auto-Fullscreen Delay**:
  - Replaced the hardcoded 3-second idle collapse with a configurable setting (default **15s**; choices `3 / 5 / 10 / 15 / 20 / 30 / 45 / 60s` or **Never Auto-Fullscreen**).

### Deep Fixes & Engineering Improvements
- Fixed silent dry playback / zero-reverb preset silence on iOS 17+ devices.
- Fixed flat/over-compressed output (`AUPeakLimiter` `PreGain = 0.0`, removed double limiting and hidden iOS AutoMix compressor).
- Fixed pitch-down metallic distortion (`AVAudioUnitTimePitch.overlap` raised to 24 iOS / 32 macOS), AutoMix overwriting speed, and Eco Mode blocking manual tuning.
- Fixed Folia stage freeze on background switch/focus changes (removed `rAF` hijack, added clock re-lock pulses) and reduced thermal/GPU load.
- Fixed `SIGABRT` exclusivity crash when dismissing Lyric Share Studio, iPhone preview overflow, and keyboard dismissal.
- Overhauled song recognition resampling/channel mixing/iOS Bluetooth recovery and restored the search-bar button; filtered signed-out Spotify from aggregated search.
- Fixed MacBook split-lyrics width threshold (`1180 → 820`) and eliminated repeated macOS Keychain password prompts using local `0600` credential storage.
- Stripped all bundled custom audio-source JSONs, default source subscriptions, bundled `.codaplugin` packages, and preset plugin indexes for full public open-source compliance.

---

## v0.1.6-Studio (Historical Milestone)
- Integrated upstream v0.1.6 features: AMLL TTML verbatim lyrics, Listening Report poster export, custom source latency/success ranking, AutoMix hand-over badge, and Master/Atmos quality tiers.
- Fixed LiveContainer Lock Screen & Control Center playback controls, split text/cover lyric toggles to eliminate Dynamic Island cover flicker, added long-press Dynamic Island floating HUD, and introduced smart audio coexistence recovery.
- Added Safari-style compact capsule bottom bar, two-finger quick control hub, compact square featured cards with drag reordering, toggleable listening stats with clickable top songs/artists, and unified MP3 download export.

---

## v0.1.5-Studio (Historical Milestone)
- Merged upstream Coda v0.1.5 while preserving all Studio features and disabling upstream overwrite prompts.
- Completely rebuilt Karaoke Studio on a 48 kHz PCM preparer, native `AVAudioEngine` pipeline, and vDSP auto-alignment with countdown, pause/resume/restart, bleed-free vocal/instrumental switching, isolated review lyrics, and multitrack remix export.
- Added Car Bluetooth lyrics sync & offset calibration, Driving Mode with oversized controls, collapsible DSP/tuning cards, and slide-over queue drawer.
- Added system-audio song recognition, in-app volume controls, custom sleep timer, audition-in-place similar songs, background unplayable-track auto-skip, collapsible/reorderable platform library shelves, Low-Power Eco Mode, crash-safe Run Logs, and Apple-device Pro DSP presets.

---

## v0.1.4-Studio (Initial Studio Baseline)
- Established the Studio architecture atop Coda v0.1.4: Pro DSP engine & 10-band EQ, online accompaniment & optional local AI stem separation framework, initial Karaoke Studio, search history, semitone pitch & tempo tuning, and multi-platform song recognition.
- Fixed light/dark contrast glitches, NetEase login crash on iOS, and iOS runtime `TaskGroup` tuple crashes.
