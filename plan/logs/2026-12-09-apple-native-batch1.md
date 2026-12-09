# Apple-native rewrite — Batch 1

Branch: `apple-native`, from `main` (`8903379`).
Scope: `GameSyncCore` Swift 6 package + native macOS app shell (`apple/GameSyncMac` + `apple/GameSync.xcodeproj`).

## Changes

- **Plan:** Recorded the macOS + iOS native direction and 6-batch roadmap in [apple-native.md](../apple-native.md) and linked it from [README.md](../README.md).
- **`GameSyncCore` (`apple/Packages/GameSyncCore/`):**
  - Pure Swift 6 value types (`Game`, `PersonalData`, `SteamMetadata`, `StatusDefinition`, `GameCollection`, `PlayNowProfile`, `BestOnAssessment`, `LibraryDefinitions`, `SidebarDestination`, `LibraryScope`, `LibraryViewMode`, `LibraryFilter`, `SmartGroup`).
  - Pure query engine (`LibraryQuery`: scope isolation, search, facet filtering, sorting, grouping, smart groups, Home summary).
  - Deterministic offline `PlayNowSelector` (excludes hidden, wishlisted, and non-recommendable statuses; enforces time budget, Brain dead, and activity).
  - Self-contained bundled demo library (`DemoLibrary`) with the 12 fixture games, Best on entries, Play now profiles, and cover artwork.
  - Swift Testing suite (`GameSyncCoreTests`).
- **`GameSyncMac` (`apple/GameSyncMac/` + `apple/GameSync.xcodeproj/`):**
  - Native macOS `NavigationSplitView` shell with collapsible sidebar (`Home`, `Play now` with live session timer, `Library`, `Collections` with create popover, `Smart` groups, fixed footer with subdued `GameSync` wordmark, animated Steam sync button, and Settings link).
  - Unified macOS toolbar with per-section view switcher (`Grid`, `Cards`, `Table`, `Board`; `Board` excluded in Wishlist), Display/Filter/Sort popover, and `.searchable`.
  - All 4 library views (`Grid`, `Cards`, `Table`, `Board` with drag-and-drop between status columns), `Home`, `Play now`, two-page Book detail sheet (`GameDetailSheet`), `⌘K` Quick Open palette, bottom-right completion toasts, and tabbed macOS `Settings` (`⌘,`).
  - Runtime-compiled Metal clear-coat specular + rim-light overlay (`CardClearCoatMetalView.swift`) mounted on demand while hovering physical cards — compiles via macOS's built-in Metal runtime compiler without requiring Xcode's separate MetalToolchain download.
  - Bounded `CoverImageCache` using `CGImageSourceCreateThumbnailAtIndex` downsampling.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2 (27B52), Swift 6.4.2.

- `swift test --package-path apple/Packages/GameSyncCore`: **7 passed, 0 failed** (0.005 s).
- `xcodebuild -project apple/GameSync.xcodeproj -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED** with 0 errors and 0 Swift warnings.
- Runtime launch: `/tmp/gs-derived/Build/Products/Debug/GameSync.app` launched and created an on-screen window (PID verified running).
- Visual screenshot check: **not captured by agent** (`screencapture` denied without Screen Recording permission); user visual inspection in the open macOS window is needed.

## Next (Batch 2)

1. Add `GRDB.swift` SQLite persistence in `GameSyncStorage` so personal edits, statuses, collections, board order, and settings survive restart.
2. Add a one-time read-only importer for existing `GameSync.library/` folders and JSON/Markdown export.
3. Add native `UndoManager` support and AppKit `NSCollectionView` / keyboard-navigation polish where needed.
