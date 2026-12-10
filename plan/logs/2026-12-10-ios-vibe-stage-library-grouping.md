# 2026-12-10 — iOS Vibe Stage & Library Grouping

## Outcome
- Reworked iOS `Play now` (`apple/GameSyncIOS/Views/PlayNow/IOSPlayNowView.swift`) into the **Vibe Stage** direction after comparing four directions in Sketch (`Cartridge Deck`, `Arcade Loadout`, `Vibe Stage`, and `Deck + RPG HUD`):
  - Respects both Light and Dark appearance (`@Environment(\.colorScheme)`) with a cached cover-art dominant-color radial aura (`IOSCoverCache.auraColor(for:)`).
  - Symmetric 3-card fan (`-8° / 0° / +8°`) with horizontal swipe, tap-to-focus, tap-to-inspect, and context menu (`Inspect game`, `Skip for now`).
  - Replaced stacked filter controls with a 4-cell adaptive Quick-Dock (`DEVICE | TIME | ENERGY | VIBE`) plus `Shuffle` and `Tune` (`PlayNowTuneSheet`).
  - Made missing-cover artwork fallbacks opaque (`IOSCoverArtwork`) and added `showsFallbackTitle` to prevent card bleed-through and duplicate titles.
- Added persisted Library grouping (**None**, **By Status**, **By Device**, **By Collection**) to `GameSyncIOS` (`IOSAppStore` + `IOSLibraryView`) with collapsible section headers, leading status dots / device symbols, and non-redundant card subtitles.
- Updated macOS `LibraryGridView` and `LibraryCardsView` section headers with matching status dots, device symbols, and count pills.
- Added Swift Testing coverage for status and device grouping in `GameSyncCoreTests.swift`.

## Checks
- `swift test --package-path apple/Packages/GameSyncCore`: **24 passed, 0 failed** (5 suites).
- `xcodebuild -scheme GameSyncIOS` (`iPhone 18 Pro`, iOS 27.2 Simulator): **BUILD SUCCEEDED** (0 errors, 0 warnings).
- `xcodebuild -scheme GameSyncMac`: **BUILD SUCCEEDED** (0 errors, 0 warnings).
- Simulator visual verification on `iPhone 18 Pro`:
  - Play now Vibe Stage in Light mode, Dark mode, and worst-case stress fixture (`--playnow-data=worstCase`).
  - Library grouped by Status (`--tab=library --library-group=status`) and by Device (`--tab=library --library-group=device`).
