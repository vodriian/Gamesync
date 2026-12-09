# Apple-native rewrite — Batch 3

Branch: `apple-native`.
Scope: Full Play now engine + profile editor + timed session progress, Best on suitability UI & personal overrides, lightweight multi-device tracking (`Steam Deck`, `Switch 2`, `PS5`, `Mac`), and keyboard navigation.

## Changes

- **Core (`GameSyncCore`):**
  - Added `GamingDevice`, `PlayStopping`, `ProfileSource`, `BestOnTarget`, `SetupPreference`, and backwards-compatible `PersonalData` fields (`activeDeviceID`, `installedDeviceIDs`, `setupPreference`, `playNowOverride`, `playNowExcluded`).
  - Implemented `BestOnAssessment.recommendation` matching the blocker and 15-point margin rules, with personal `setupPreference` kept separate from evidence.
  - Upgraded `PlayNowSelector.select` with scope (`All eligible`, `Playing`, `Unplayed`), favorites, device filtering, strict Brain dead criteria (low cognitive/narrative/onboarding, flexible stopping, setup ≤ 3m), manual override precedence, and structured `PlayNowRejection` counts for explained empty states.
  - Added `SmartKind.device`, `SmartKind.bestOn`, `GroupBy.device`, `LibraryFilter.deviceID`, and `HomeSummary.playingByDevice`.
  - Migrated `LibraryDatabase` cleanly from schema v1 to v2 (`devices` table).
- **macOS UI (`GameSyncMac`):**
  - **GameDetailSheet:** Segmented right page (`Personal` | `Play now` | `Best on`) with active/ready device selectors, full Play now profile editor (effort controls, stopping flexibility, minute steppers, activities, exclude toggle, reset to estimate), and Best on evidence cards with personal override picker.
  - **PlayNowView:** Added Scope, Device pills, Favorites pill, timed session progress bar + target summary, per-card profile source badge + `Edit Play now profile…` / `Exclude` menu, and actionable empty states with 1-click filter relaxation.
  - **HomeView:** Added "Playing by Device" grid with quick "Pick" shortcuts into Play now filtered to that device.
  - **Library views & Settings:** Added `Playing on` submenu to context menus, Device filter in Display popover, keyboard navigation (`←`/`→`/`↑`/`↓`, `Return`/`Space` to open, `F` to toggle favorite) in Grid and Cards, and a Devices manager in Settings → General.
- **Backlog:** Captured multi-device and PlayStation/Nintendo sync exploration in [ideas-backlog.md](../ideas-backlog.md).

## Checks

Host: macOS 27.3 arm64, Xcode 27.2 (27B52), Swift 6.4.2.

- `swift test --package-path apple/Packages/GameSyncCore`: **14 passed, 0 failed** (0.010 s), including `Batch3CoreTests` (Best on rules, personal overrides, Play now rejections/device filtering/manual overrides, and Home playing-by-device).
- `xcodebuild -project apple/GameSync.xcodeproj -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED** (0 errors, 0 Swift warnings).
- Live runtime check: `GameSync.app` launched and upgraded existing `library.sqlite` automatically to `user_version = 2` with all 12 games preserved.

## Next (Batch 4)

1. Steam Web API sync (`IPlayerService/GetOwnedGames`, Store details, cover download into `Covers/`, wishlist & prices) and optional ProtonDB fetch.
2. macOS local Steam install detection and `steam://rungameid/<id>` launch.
3. AI profile analysis (OpenAI, Anthropic, local Ollama) with strict ID/range validation, keeping personal overrides untouched.
4. Keychain storage for Steam and AI API keys (synchronizable via iCloud Keychain when entitlements are added in Batch 5).
