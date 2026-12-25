# Dhamma Echo (Apple Platforms)

Native Swift 6 / SwiftUI universal application for **macOS 26+**, **iOS / iPadOS 26+**, and **watchOS 26+** using the **Bagan Manuscript Hybrid** design system.

## Architecture

| Module | Responsibility |
|---|---|
| `Packages/DhammaCore` | Pure Swift 6 SPM core library (zero UI, tested via `swift test`). |
| `CatalogueStore` | Strictly read-only GRDB SQLite reader for `Resources/dhamma.db` (`PRAGMA query_only = true`, parameterized SQL only, FTS5 search). |
| `UserStateStore` | WAL SQLite `state.sqlite` for favorites, history, resume positions, bookmarks, queue, settings, local-only downloads, and `CKSyncEngine` tracking. |
| `CloudKitSyncManager` | Private CloudKit sync (`iCloud.com.aungmyokyaw.dhammaecho`, zone `DhammaUserState`) via `CKSyncEngine`, opt-outable in Settings. |
| `DownloadManager` | Host-allowlisted HTTPS downloader (`dhammadownload.com`, `www.dhammadownload.com`, `www.abhidhammafoundation.org`) with atomic `.part` staging and background collection downloads. |
| `PlaybackController` | Unified `AVPlayer` engine with `AVAudioSession`, `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`, `www.` fallback retry, queue progression, sleep timer, and Watch widget snapshots. |
| `WatchConnectivityManager` | iPhone and Watch library snapshot sync, offline MP3 `transferFile`, resume updates, and remote playback commands. |
| `Apps/DhammaEcho` | Multiplatform macOS + iOS/iPadOS SwiftUI app (`com.aungmyokyaw.dhammaecho`). |
| `Apps/DhammaEchoWidgets` | Multiplatform iOS/macOS `WidgetKit` extension (`com.aungmyokyaw.dhammaecho.widgets`). |
| `Apps/DhammaEchoWatch` | watchOS companion and offline player app (`com.aungmyokyaw.dhammaecho.watchkitapp`). |
| `Apps/DhammaEchoWatchWidgets` | watchOS Smart Stack `WidgetKit` extension (`com.aungmyokyaw.dhammaecho.watchkitapp.widgets`). |
| `Apps/DhammaEchoUITests` | Headless iOS Simulator XCUITest smoke and accessibility target. |

## Commands

| Task | Command |
|---|---|
| Regenerate `.xcodeproj` | `make generate` (`xcodegen generate`) |
| Core unit tests | `make test` (`cd Packages/DhammaCore && swift test`) |
| Strict SwiftLint | `make lint` (`swiftlint lint --strict`) |
| Build macOS / iOS / watchOS | `make build-macos`, `make build-ios`, `make build-watch` |
| Full verify | `make verify` |

## Xcode Cloud Rules

- Always commit regenerated `DhammaEcho.xcodeproj` and shared schemes under `DhammaEcho.xcodeproj/xcshareddata/xcschemes/`.
- Keep `Resources/dhamma.db` in plain Git (not Git LFS) so Xcode Cloud archives cleanly without LFS auth issues.
- Never write to `Resources/dhamma.db` or relax the HTTPS host allowlist.
- CarPlay audio (`CarPlaySceneDelegate.swift`) is opt-in: switch iOS `CODE_SIGN_ENTITLEMENTS` in `project.yml` to `Apps/DhammaEcho/DhammaEcho-iOS-CarPlay.entitlements` only after Apple approves `com.apple.developer.carplay-audio` for the App ID.
