# Install & Build Guide (Coda 7obu Enhanced)

> Language: [中文](INSTALL.md) · **English** ｜ [Back to Home](../README_EN.md)

## iPhone / iPad (iOS 16+)

1. Download the latest `Coda-*-iOS.ipa` from the [downloads section](../README_EN.md#downloads) (unsigned IPA with bundled `CodaWidget` extension).
2. Install with AltStore, SideStore, TrollStore, or your preferred signing tool:
   - **Do NOT enable "Remove embedded / Remove extensions"**, or Home Screen widgets will stop working.
   - If you change the main Bundle ID, update the widget extension Bundle ID accordingly.
3. **AltStore / SideStore Source**: Add this URL for in-app update checks:
   ```text
   https://raw.githubusercontent.com/91vrvd/Coda/main/altstore.json
   ```

## macOS (macOS 15+, Apple Silicon & Intel Universal)

1. Download and unzip the latest `Coda-*-macOS-Universal.zip`.
2. Move `Coda.app` to `/Applications`.
3. On first launch, if macOS reports an unverified developer, allow it in System Settings › Privacy & Security, or run:
   ```bash
   xattr -cr /Applications/Coda.app
   ```

## Windows (Windows 10/11 x64)

- **Installer (`Setup.exe`)**: Standard installer with shortcuts and in-place upgrades.
- **Portable (`Portable.exe`)**: Zero-install standalone executable.
- If SmartScreen prompts on first run, click "More info › Run anyway".

## Android (Android 8.0+)

1. Download the latest `*.apk`.
2. Allow installing from your browser/file manager and install. Newer builds upgrade in place cleanly.

## First Launch & Local Migration

- This public edition ships with **no built-in third-party plugins or audio source scripts**. Install compliant plugins yourself under Settings › Plugins.
- Use **Settings › Local Sync** to export/import `.codabackup` files when switching devices or reinstalling (restores accounts, settings, playlists, history, and custom wallpaper).

## Build from Source (Apple)

```bash
git clone https://github.com/91vrvd/Coda.git
cd Coda

# Unit tests
swift test

# Build macOS Release bundle (.build/app/Coda.app)
Scripts/build-app.sh release

# Open iOS project in Xcode
open ios/CodaIOS.xcodeproj
```

## Build from Source (Windows / Android)

See the companion repository [91vrvd/Coda-CrossPlatform](https://github.com/91vrvd/Coda-CrossPlatform).
