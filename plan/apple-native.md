# GameSync Apple-native rewrite

Status: active on branch `apple-native`.

## Direction

GameSync targets **macOS** and **iOS / iPadOS** with native Apple frameworks and Bear/Things-level craft. Windows and Linux desktop targets are dropped from this track. The existing Rust/GPUI app in `desktop/` stays intact as a behavioral reference until the native app replaces it.

## Architecture

```text
apple/
  GameSync.xcodeproj/       # Xcode project (GameSyncMac now; GameSyncIOS later)
  Packages/
    GameSyncCore/           # Pure Swift 6 domain, queries, fixtures, integrations
  GameSyncMac/              # macOS app: SwiftUI + AppKit bridges + Metal shaders
```

### Core choices

- **Language:** Pure Swift 6 with Approachable Concurrency (`nonisolated` library APIs in `GameSyncCore`; `@MainActor` default isolation in UI targets).
- **UI:** SwiftUI for shell, forms, inspectors, Home, Play now, and Settings; targeted AppKit (`NSCollectionView` / `NSTableView` / `NSWindow`) where 10,000-game scrolling, marquee selection, or keyboard focus demand it; Metal shaders (`ShaderLibrary`) for physical card clear-coat reflections and 3D tilt.
- **Persistence (Batch 2):** Built-in Apple `SQLite3` (WAL mode, explicit transactions, zero third-party dependencies, dirty-field tracking ready for `CKSyncEngine`) with a read-only importer for existing `GameSync.library/` JSON folders and portable JSON/Markdown export.
- **Sync (Batch 5):** iCloud via `CKSyncEngine` (private database) for personal game data, statuses, collections, board order, AI analysis, and shared settings; iCloud Keychain (`kSecAttrSynchronizable`) for API keys. Steam metadata, covers, prices, and ProtonDB stay device-local.
- **Testing:** Swift Testing (`@Test`, `#expect`) for all domain, query, storage, and sync logic.

## Delivery batches

| Batch | Deliverable | Exit check |
| --- | --- | --- |
| 1 | `GameSyncCore` package + native macOS shell (Sidebar, Grid, Cards with Metal clear-coat shader, Table, Board, Home, Play now, Book detail, `⌘K` Quick Open, Settings) on bundled demo data | `swift test` passes; `xcodebuild` succeeds; running macOS app visually verified |
| 2 | `GRDB` SQLite storage, real library edits + undo/redo, and `GameSync.library/` JSON importer | Edits survive restart; importer brings in real library with zero data loss |
| 3 | Full Play now selector, timed sessions, profile editor, and Best on suitability | Deterministic selector tests pass; live session UI verified |
| 4 | Steam Web API sync, cover cache, wishlist prices, ProtonDB, AI analysis, and macOS Steam launch | Live Steam sync and launch verified |
| 5 | `CKSyncEngine` iCloud sync, conflict review UI, and iCloud Keychain secrets | Two-device iCloud sync and conflict review verified |
| 6 | Native iOS / iPadOS client sharing `GameSyncCore` & storage (gyro cards, haptics, Live Activity, Share Extension, Widgets) | Verified on iOS Simulator and physical iPhone |

## Ideas backlog

See [ideas-backlog.md](ideas-backlog.md) for post-MVP explorations, including multi-device tracking (`Steam Deck`, `Switch 2`, `PS5`, `Mac`) and PlayStation / Nintendo service sync feasibility.
