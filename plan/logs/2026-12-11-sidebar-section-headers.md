# Sidebar section headers — December 11

Branch: `apple-native`. Scope: macOS sidebar (`GameSyncMac`).

## Changes

- Added `SidebarSectionHeader`: the chevron sits next to the section title. The chevron and the add control show only on pointer hover (and stay visible while the New Collection popover is open).
- Replaced the plain `plus` with a filled `plus.circle.fill` (`SidebarAddButton`, 22 pt hit area, gray circle, cut-out plus). The header has an 11 pt trailing inset. Without it, the plus sat past the row counts.
- Collections and Smart now use a plain `Section` with a custom header. This removes the trailing macOS disclosure control.
- Smart is open on first launch. Its groups (Devices, Rating, …) are closed on first launch. Section and group expansion persist per Mac in `UserDefaults` (`sidebar.*` keys). They do not sync with the library.
- Sidebar icons use `.listItemTint(.monochrome)` (gray) instead of the accent tint. The modifier must be on each row; on the `List` it has no effect.
- Collapse and expand respect Reduce Motion.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2.

- `xcodebuild -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED**.
- Live run, default state: Smart open, all groups closed, gray icons, selected row icon white. Checked in a screenshot.
- Hover state (chevron, plus circle) and plus alignment: confirmed by the user in the running app.
- Collapse animation and state restore after relaunch: not separately checked.
