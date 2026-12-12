# Smart lists: Owned on vs Playing on — December 12

Branch: `apple-native`. Scope: smart groups (GameSyncCore), macOS sidebar, Playing on toggles (Mac and iOS).

## Problem

The Smart "Devices" group mixed three signals in one list:
- devices the user picked;
- import hints (Steam sync adds Steam Deck to every synced game);
- store ownership mapped to a device.

So "Steam Deck 359" did not say whether the user owns or plays those games.

## Decision

- Replace `SmartKind.device` with two groups:
  - **Owned on**: one row per store platform (Steam, Switch, PS5) where the game has an owned copy.
  - **Playing on**: one row per device the user picked.
- New `Game.playingDeviceIDs`. Importers set `installedDeviceIDs` but never `activeDeviceID`. Every user pick (Library tab capsules, context menu) sets `activeDeviceID`. So a game with no active device has no playing devices.
- This needs no new synced field and no migration. Existing games keep their data.
- A Playing on toggle now starts from the user's picks only. The first pick drops the import hint from `installedDeviceIDs`. Ownership still maps the game to the device through `matchesDevice`.
- In the macOS sidebar, Owned on and Playing on nest under one **Devices** row. Devices is closed on first launch, and its open state persists in `sidebar.devicesExpanded`. The two sub-groups have no icon; the other Smart groups keep theirs.
- `SmartRule.device` stays for filters, group-by-device, iOS, and Play now. Its match rules are unchanged.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2.

- `swift test` (GameSyncCore): 45/45 passed. The test `ownedOnVersusPlayingOn` replaces the old Steam Deck smart-group test.
- `xcodebuild` GameSyncMac and GameSyncIOS (simulator): **BUILD SUCCEEDED**.
- Sidebar nesting: `xcodebuild` GameSyncMac **BUILD SUCCEEDED**. Not checked on screen.
