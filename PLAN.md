# dhamma-echo-apple — Execution Plan

Settled architectural decisions (all frontier rounds confirmed):

- **CarPlay**: Ship `CPTemplateApplicationSceneDelegate` wired behind opt-in `CARPLAY_ENABLED` build flag / `DhammaEcho-iOS-CarPlay.entitlements` (default off so Automatic Signing and Xcode Cloud stay green until Apple portal approval).
- **Catalogue DB**: Add `idx_media_collections_collection_track` and external-content FTS5 `media_fts` to `Resources/dhamma.db`, wire FTS5 ranked search in `CatalogueStore`, and add resumable opt-in `scripts/enrich-catalogue.py`.
- **macOS App Group & Distribution**: Use `$(TeamIdentifierPrefix)group.com.aungmyokyaw.dhammaecho` on macOS, install Release-signed native Swift 6 `Dhamma Echo.app` 1.0.0 into `/Applications`, add `scripts/package-macos-dmg.sh` and staged `scripts/dhamma-echo.cask.rb.template` (live `homebrew-tap` untouched until notarized release DMG is published).
- **Playable Default**: Default Explore and Home tiles to `playableOnly = true` (matching `README.md`), with an "Include Archival Formats" toggle in Settings.
- **Watch Entitlement**: Strip unused CloudKit entitlement from `DhammaEchoWatch.entitlements`; persist offline Watch resume locally and sync via `WatchConnectivity`.
- **Privacy, Support & Localization**: Live Privacy Policy and Support pages on `aungmyokyaw.com/apps/dhamma-echo/{privacy,support}` (`aungmyokyaw-com-redesign`), root `PRIVACY.md`, in-app `DATA_LICENSE.md` attribution sheet, full Myanmar (`my`) localization in `Localizable.xcstrings`, and `System / English / မြန်မာ` language selector in Settings.
- **Git Policy**: Atomic commits per wave on local `master` — no `git push` in either repo.

## Waves

- Wave 0: `PLAN.md`, `.gitignore` (`__pycache__/`, `*.pyc`), prose cleanup (`CLAUDE.md`, `scripts/youtube/README.md`), commit `scripts/youtube/*.py` + `requirements.txt` + `README.md`.
- Wave 1 (P0): `StateModels`/`UserStateStore` v2 migration + busy timeout + foreign keys, `CloudKitSyncManager` system fields/conflict resolution/zone recovery/orphan pruning, `AppModel` safe fallback without force-unwraps, `ScenarioMacCapturer` + `PlaybackController` preview KVO guard, `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`, `ci_post_clone.sh` strict SwiftLint.
- Wave 2 (P1): `DownloadManager` background/delegate chunked downloader + collection batch downloads, `WatchConnectivityManager` + Watch widgets + offline resume persistence, macOS Spacebar responder guard, `CatalogueModels`/`CatalogueStore` `playableOnly` URL filter, `PlayerViews` volume drag commit, macOS App Group entitlement, `PDFReaderSheetView` candidate fallback, `PlaybackController` audio session + `deinit` + artwork, `scripts/sync-assets.sh`.
- Wave 3 (P2): `scripts/index-catalogue.py` + `scripts/enrich-catalogue.py` + `Resources/dhamma.db` indexing/FTS5, `CatalogueStore` optimization + cache, `BaganTheme` WCAG AA + Dynamic Type + Reduce Motion + `>=44pt` iOS hit areas + `BaganFilterPill` dedup, queue pop/reorder/toast fixes, Watch entitlement cleanup, `aungmyokyaw.com` Privacy/Support pages + `PRIVACY.md` + `SettingsView` links.
- Wave 4 (P3): `DATA_LICENSE.md` path fix, dynamic Simulator UDID discovery in `scripts/capture-scenarios.py`, canonical `DESIGN.md` & `SECURITY.md`, Myanmar (`my`) localization + app language selector.
- Wave 5 (Opportunities & Tests): Study bookmarks & PDF page persistence, multiplatform `DhammaEchoWidgets` + `AppIntents`, `CarPlaySceneDelegate` (opt-in flag), comprehensive `DhammaCoreTests` suites + headless iOS `DhammaEchoUITests`, `scripts/package-macos-dmg.sh` + local `/Applications/Dhamma Echo.app` install.
- Wave 6: Update `BACKLOG.md`, commit regenerated `DhammaEcho.xcodeproj`, verify clean trees.
