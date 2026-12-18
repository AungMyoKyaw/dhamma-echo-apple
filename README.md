# Dhamma Echo (Apple Platforms)

**Dhamma, without the noise.** Native Swift 6 / SwiftUI listening room for Myanmar Dhamma audio, video, and eBook teachings across **macOS**, **iPhone**, **iPad**, and **Apple Watch**.

## Features

- **47,900+ catalogued teachings**: 29,070 MP3 audio talks, 14,474 MP4 videos, 2,486 PDF eBooks, 256 teachers, and 1,315 collections in a bundled strictly read-only SQLite catalogue (`Resources/dhamma.db`).
- **Bagan Manuscript Hybrid UI**: Warm Raw Cotton (Light) and Monastic Lacquer (Dark) canvas with bundled Source Serif 4 display typography, teacher portraits & deterministic monogram seals, paired with native macOS `NavigationSplitView`, iOS 26 `TabView` + `.tabViewBottomAccessory` mini-player, and watchOS OLED controls.
- **Native Apple Media**: Background audio, Lock Screen & Control Center Now Playing, AirPods & Bluetooth remote commands, AirPlay, MP4 video (`AVKit` + Picture-in-Picture), native `PDFKit` eBook reader, playback speed (`0.75×`–`2×`), and Sleep Timer.
- **Private iCloud Sync**: Optional, zero-account `CKSyncEngine` sync using your private Apple iCloud database for favorites, history, resume positions, queue, and settings.
- **Apple Watch Companion & Offline Audio**: Lightweight Watch app (no 27 MB DB bundled) with iPhone-synced Resume/Favorites/Queue, offline MP3 transfer via `WatchConnectivity`, direct Wi-Fi/LTE streaming, iPhone remote control, and Smart Stack resume widget.
- **Legacy Migration**: Sandboxed macOS read-only snapshot importer for migrating existing Rust/GPUI `state.sqlite` data.

## Requirements

- Xcode 26+ (verified on Xcode 27.2 / Swift 6.4)
- Deployment targets: macOS 26.0, iOS 26.0, watchOS 26.0
- XcodeGen (`brew install xcodegen`) when updating `project.yml`

## Build & Verify

```sh
make generate
make verify
```

## License

Code and original assets are licensed under [PolyForm Noncommercial 1.0.0](LICENSE). See [DATA_LICENSE.md](DATA_LICENSE.md) for catalogue metadata and source media terms.
