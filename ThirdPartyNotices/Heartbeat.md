# Heartbeat Attribution & License Notice

Selected visual and audio recognition components in this build are adapted from
`5suodiaowei/Heartbeat` (https://github.com/5suodiaowei/Heartbeat, licensed under
GNU AGPL-3.0 / GPL-3.0-compatible components):

1. **iOS 26+ Full-Screen Static Lock Screen Artwork Pipeline** (`ArtworkFraming.swift`,
   `ArtworkFramingDedup`, `LockScreenArtworkRequest.swift`,
   `LockScreenArtworkVideoEncoder.swift`, `LockScreenArtworkStore.swift`, and atomic
   publishing + next-track pre-warming in `NowPlayingManager.swift`) — Vision face &
   saliency framing with 1440×1920 3:4 BT.709 two-frame H.264 loop encoding.
2. **Metal Ripple Cover Transition & Ripple 2.0** (`RippleCoverTransition.swift` and
   `NowPlayingPortraitArtwork.swift`) — adapted from Heartbeat and
   `eujinco/ripple-image-transition` (MIT License, Copyright Eujin Nam).
3. **Official NetEase WASM Audio Fingerprint Engine**
   (`NeteaseAudioFingerprintGenerator.swift`, `AudioFingerprint/afp.js`,
   `AudioFingerprint/afp.wasm.js`) — adapted from Heartbeat / NeteaseCloudMusicApi
   (see `Sources/Coda/Core/Recognition/AudioFingerprint/NeteaseAudioFingerprint-NOTICE.txt`
   and `NeteaseAPI-LICENSE.txt`) and fused in parallel with Coda's Shazam dual engine.
