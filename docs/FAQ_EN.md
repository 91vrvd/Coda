# FAQ (Coda 7obu Enhanced)

> Language: [中文](FAQ.md) · **English** ｜ [Back to Home](../README_EN.md)

### Why are no music services shown on first launch?
For strict compliance, this public edition ships with **no built-in third-party plugins (`.codaplugin`), no audio source scripts, and no preset external source repositories**. Add plugins yourself under Settings › Plugins.

### Why are iOS Home Screen widgets missing after sideloading?
- Make sure "Remove embedded / Remove extensions" is turned **off** when signing the IPA.
- If you modify the main Bundle ID, update the `CodaWidget` extension Bundle ID and App Group accordingly.
- v1.6.0 includes 120Hz smoothness and live cover-sync fixes for widgets.

### How do I switch devices or reinstall without logging in again?
Open **Settings › Local Sync**, export a `.codabackup` backup file, and import it on your new device or reinstall. It restores accounts, settings, playlists, history, and custom wallpaper, and rescues legacy `Devices/` sync folders.

### Is the built-in 7obu AI Assistant free?
Offline product FAQs are instant, local, and unlimited. Online AI answers offer 7 free queries per day (resetting daily at 00:00 UTC). You can also add your own compatible API key for unlimited usage. No API keys are hardcoded in the repository.

### Where did the classic separate shuffle/repeat buttons go?
v1.6.0 unifies them into a single clean 5-mode button (Sequence, List Loop, Single Loop, Shuffle, Roaming): tap to cycle, long-press for the menu. You can switch back to the classic two-button layout anytime in Settings.

### How does Music Roaming choose songs?
When listening inside a single platform, roaming uses that platform's own personalized recommendations. When started from your merged cross-platform favorites playlist, it runs cross-platform aggregate roaming while avoiding repeats and skipped tracks.

### How should I report crashes or bugs?
v1.6.0 automatically captures crashes and offers a one-tap prompt on next launch to copy the diagnostic log and open an issue in [this repository](https://github.com/91vrvd/Coda/issues/new/choose).

### License & Attribution
Enhanced fork of [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) under **AGPL-3.0-or-later**.
