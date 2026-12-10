# 2026-12-10 — Inspector Redesign, Statuses, Desktop Vibe Stage, Search-First Add, and Start Fresh

## Outcomes
- **Inspector & About Tab (macOS + iOS):**
  - Removed `Best on` from UI surfaces while preserving underlying core models/tests.
  - Reordered Game Detail tabs to `About → Personal → Play now` (`About` default).
  - Simplified `Play now` editor to one Complexity slider (`Chill / Balanced / Deep`), four Time slot chips, and Activity chips.
  - Simplified `Personal` with quiet `Avail` / `Owned` platform pills and multi-device `Playing on` toggles (`Home` surfaces active games under all selected devices).
  - Added cached `About` metadata enrichment (`Steam Store`, `OpenCritic`, optional `RAWG` and `IGDB`), persistent disk + memory image caching (`RemoteMediaImageCache` / `IOSRemoteMediaCache`), and an original **Critics Consensus** card (`Certified Hit / Fresh Pick / Mixed / Rough`) with direct critic review links.
- **Statuses, Kanban, Table, & Playtime:**
  - Updated default statuses to `Wishlist`, `On shelf`, `Playing`, `On pause`, `Finished`, and `Dropped` with SQLite schema v5 non-destructive migration.
  - Added Kanban column drag-and-drop reordering and `Move Left / Move Right` menu persisted to SQLite + iCloud.
  - Added `Devices` and `Collections` columns to macOS Table view.
  - Hid empty playtime everywhere; manual sessions log to `personal.manualPlaytimeMinutes`.
- **Desktop Vibe Stage `Play now` & Card Opacity Fix:**
  - Adapted the adaptive Light/Dark **Vibe Stage** (cover-art aura, 3-card fan, hero CTA, custom popover 4-cell filter dock) to `GameSyncMac`.
  - Fixed semi-transparent bleed-through on pressed/transitioning fan cards on both macOS and iOS using custom opaque press-scale button styles and clipped dim overlays.
- **Search-First Add Game (macOS) & Start Fresh (macOS + iOS):**
  - Added `SecretKey.rawgAPIKey` in Keychain and RAWG search/detail parsing alongside IGDB and zero-key Steam Store Search.
  - Added `LibraryDuplicateMatcher` and rebuilt macOS `AddGameSheet` as a 2-step live search + quick-confirm sheet with inline `In library` badges and one-click `+ Platform` / `Open` actions.
  - Added **Clear Library (Start Fresh)** in macOS and iOS Settings so sample data can be deleted cleanly without re-seeding on relaunch before real iCloud sync testing.

## Checks
- `GameSyncCore` unit tests (`swift test`): **37 passed, 0 failed** (6 suites).
- `xcodebuild -scheme GameSyncMac`: **BUILD SUCCEEDED** (0 Swift warnings).
- `xcodebuild -scheme GameSyncIOS` (iOS Simulator `iPhone 18 Pro`): **BUILD SUCCEEDED** (0 Swift warnings); visually verified `About`, `Personal`, and `Critics Consensus` screens in Simulator.
