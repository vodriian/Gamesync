# 2026-12-10 — Multi-Platform Ownership, Switch List Importer, and PS5 Pull

## Outcome
- **Batch A (Core model & merge engine):**
  - Added `StorePlatform` (`steam`, `switch`, `ps5`), `PlatformAccessState` (`available`, `owned`), `CopyFormat` (`digital`, `physical`, `subscription`), `PlatformCopySource`, and `PersonalData.platformCopies` in `GameSyncCore/Models/Game.swift`.
  - Added `TitleNormalizer`, `SwitchListParser` (plain lines, Markdown bullets, `Title — Status`, CSV), and 3-bucket `MultiSourceImportEngine` (`matched`, `needsReview`, `newGames`) in `GameSyncCore/Engine/MultiSourceImporter.swift`.
  - Updated `SteamLibraryMerger` to match existing manual Switch/PS5 entries by normalized title and preserve non-Steam ownership and personal edits.
  - Added `.platforms` field-level sync conflict detection with `Keep Both` union merge in `SyncConflictEngine.swift` and `LibraryFilter.ownedPlatform` in `LibraryQuery.swift`.
- **Batch B (Platforms matrix & library filters):**
  - Added the 3-row **Platforms** matrix (`Steam`, `Switch`, `PS5` × `— | Available | Owned`, optional copy format menu) to macOS `GameDetailSheet.swift` and iOS `IOSGameDetailSheet.swift`.
  - Added subtle monochrome owned-platform glyphs on multi-platform tiles (and available-platform glyphs on Wishlist) plus Platform filters on macOS and iOS.
- **Batch C & D (Switch List Import + One-Time PS5 Pull):**
  - Built `PlayStationClient.swift` (`npsso` raw/JSON extraction, 2-step Sony mobile OAuth exchange, paginated played PS5/PS4 fetch, ISO-8601 duration parser, PS5+PS4 title dedupe) and added `SecretKey.psnNpsso` in `KeychainStore.swift`.
  - Built unified 2-step **Import & 3-Bucket Merge Preview** sheets on macOS (`MultiSourceImportSheet.swift` via File menu & Settings) and iOS (`IOSMultiSourceImportSheet.swift` via Library `+` menu & Settings), including background cover download for newly added PS5 titles.

## Checks
- `swift test --package-path apple/Packages/GameSyncCore`: **32 passed, 0 failed** (6 suites).
- `xcodebuild -scheme GameSyncIOS` (`iPhone 18 Pro`, iOS 27.2 Simulator): **BUILD SUCCEEDED** (0 errors, 0 warnings).
- `xcodebuild -scheme GameSyncMac`: **BUILD SUCCEEDED** (0 errors, 0 warnings).
- Visually verified on `iPhone 18 Pro` Simulator: *Hades* Platforms matrix, Library multi-platform glyphs, Import Switch List sheet, and Import from PS5 sheet.
- Note: Live network pull against Sony's PSN endpoint requires the user's real `npsso` token (not tested from this environment).
