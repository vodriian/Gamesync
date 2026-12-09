# Apple-native rewrite — Batch 2

Branch: `apple-native`.
Scope: SQLite persistence, legacy `GameSync.library` importer, JSON/Markdown export, native `UndoManager`, manual game creation, and collection management.

## Changes

- **Zero-dependency SQLite persistence (`GameSyncCore/Storage/LibraryDatabase.swift`):**
  - Built on Apple's `SQLite3` (`WAL` mode, foreign keys, `user_version = 1`, atomic transactions).
  - Keeps `personal_json` separate from `steam_json`, indexes `steam_app_id`, and tracks `personal_dirty` for incremental iCloud sync in Batch 5.
  - Persists `LibraryDefinitions` (statuses, collections), all games, and `DevicePreferences` (sort, grouping, grid options, per-section view modes, appearance, hidden-sidebar toggle, reduce motion).
- **Legacy importer & portable exporter:**
  - `LegacyLibraryImporter.swift` reads `GameSync.library` / `Steam.library` (`library.json`, `games/*.json`, `media/`) read-only, skips tombstones, copies covers into `Covers/`, and deduplicates idempotently by Game UUID or Steam App ID.
  - `LibraryExporter.swift` exports portable JSON and Markdown.
- **macOS app integration (`apple/GameSyncMac/`):**
  - `AppStore` loads and persists to `~/Library/Application Support/GameSync/library.sqlite` (separate from the Rust app's `app.GameSync.GameSync` directory).
  - `CoverImageCache` loads both imported local covers (`local:<filename>`) and bundled demo covers with ImageIO downsampling.
  - Wired native `UndoManager` (`⌘Z` / `⇧⌘Z`) for personal edits, collection edits, and manual game additions.
  - Added `AddGameSheet` (`⌘N`), sidebar collection Rename/Delete context menus, File menu Import/Export commands (`⇧⌘I`), and a real Settings → General tab (Show in Finder, detected legacy library one-click import, Import Folder, Export JSON/Markdown, Reset to Sample).
- **Hygiene:** Added SwiftPM `.build/` and Xcode `xcuserdata/` to `.gitignore` and removed the two tracked `.build/` tag files from Batch 1.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2 (27B52), Swift 6.4.2.

- `swift test --package-path apple/Packages/GameSyncCore`: **10 passed, 0 failed** (0.011 s), covering SQLite round-trip + restart reopen + dirty flags, idempotent legacy import + cover copy + tombstones, and JSON/Markdown export.
- `xcodebuild -project apple/GameSync.xcodeproj -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED** (0 errors, 0 Swift warnings).
- Live runtime check: `GameSync.app` launched and created `~/Library/Application Support/GameSync/library.sqlite` (WAL mode active) with 12 seeded games and `initialized = '1'`.

## Next (Batch 3)

1. Full **Play now** deterministic recommendation engine (effort/session scoring, unknown/estimated flags, profile editor inside Game Detail, feedback separation, and timed session polish).
2. Full **Best on** suitability engine and UI (Steam Deck / Mac / PC fit breakdown, blockers, setup preferences).
3. Keyboard navigation polish in Grid/Cards (arrow keys, Return/Space to open, `⌘⌫` to hide).
