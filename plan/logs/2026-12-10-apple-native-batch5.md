# Apple-native rewrite — Batch 5

Branch: `apple-native`.
Scope: iCloud sync (`CKSyncEngine`), deterministic 3-way field-level conflict engine, Conflict Review UI, iCloud Keychain toggle, SQLite schema v3, and entitlements template.

## Changes

- **3-way merge & conflict engine (`GameSyncCore/Sync/SyncConflictEngine.swift`):**
  - Cross-device target key (`steam:<appID>` or `game:<uuid>`).
  - Merges local vs remote `PersonalData` against the last mutually synced baseline: non-overlapping edits auto-apply; concurrent edits on the same field preserve local data and emit typed `SyncConflict` records with human-readable summaries (never raw JSON).
  - Supports `Keep This Mac`, `Use iCloud`, and `Keep Both` (notes joined with separator; tags unioned without duplicates), plus bulk resolution.
- **SQLite schema v3 (`GameSyncCore/Storage/LibraryDatabase.swift`):**
  - Migrates v2 → v3 cleanly: adds `sync_baseline_json` on `games`, `sync_conflicts` table (persists unresolved conflicts across restarts), and `sync_engine_state` table (`CKSyncEngine.State.Serialization` blob).
  - Adds `iCloudSyncEnabled` and `syncAPIKeysViaICloud` to `DevicePreferences`.
- **CloudKit `CKSyncEngine` coordinator (`GameSyncCore/Sync/CloudKitSyncCoordinator.swift`):**
  - Syncs `PersonalGame` (`PersonalData` + optional AI profile) and `LibraryDefinitions` (statuses, collections, devices) in private zone `GameSyncPersonalZone`. Steam metadata and covers stay device-local.
  - Handles `serverRecordChanged` by routing the server record through `SyncConflictEngine.merge`.
  - Checks embedded `com.apple.developer.icloud-container-identifiers` entitlements via `SecTaskCopyValueForEntitlement` before touching `CKContainer`, preventing crashes on locally ad-hoc signed debug builds.
- **macOS UI & entitlements template (`apple/GameSyncMac/`, `apple/GameSyncMac.entitlements.template`):**
  - `ConflictReviewSheet.swift`: Bear/Things-style field diff cards (`This Mac` vs `iCloud`), per-row and bulk actions, and empty resolved state.
  - Sidebar footer displays `"N to review"` amber pill whenever unresolved conflicts exist.
  - `SettingsView` → **iCloud Sync**: enable toggle, live CloudKit status, pending local edits, last synced time, Sync Now, Review Conflicts, iCloud Keychain API key toggle, signing instructions, and a Debug-only **Test Conflict Review** button.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2 (27B52), Swift 6.4.2.

- `swift test --package-path apple/Packages/GameSyncCore`: **22 passed, 0 failed** (0.013 s), including `SyncTests` (3-way non-overlapping merge, concurrent same-field conflicts + Keep Both / Use iCloud resolutions, and SQLite v3 conflict/baseline/state blob persistence).
- `xcodebuild -project apple/GameSync.xcodeproj -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED** (0 errors, 0 Swift warnings).
- Live runtime check: `GameSync.app` launched crash-free on an ad-hoc build (entitlement guard cleanly bypassed `CKContainer`) and migrated `library.sqlite` to `user_version = 3` (`collections`, `devices`, `games`, `library_meta`, `statuses`, `sync_conflicts`, `sync_engine_state`).
- Live two-device CloudKit transfer: **pending Apple Developer Team signing in Xcode** using `apple/GameSyncMac.entitlements.template`.

## Next (Batch 6)

1. Add native **iOS / iPadOS** app target (`GameSyncIOS`) to `apple/GameSync.xcodeproj`, sharing `GameSyncCore` (models, SQLite, Play now, Best on, Steam/AI, CloudKit sync).
2. Tailor iOS UX: TabView (`Home`, `Play now`, `Library`, `Settings`), gyro-tilted physical cards with Metal clear-coat shimmer, `.sensoryFeedback` haptics, quick rating/status/device sheets, and iOS Simulator build + test verification.
