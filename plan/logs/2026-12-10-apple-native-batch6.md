# Apple-native rewrite — Batch 6

Branch: `apple-native`.
Scope: macOS toolbar title capsule fix + native iOS / iPadOS app (`GameSyncIOS`) sharing `GameSyncCore`.

## Changes

- **macOS toolbar fix (`GameSyncMac`):**
  - Added `ToolbarTitleItem.swift` applying `.sharedBackgroundVisibility(.hidden)` on macOS 26+ so non-interactive toolbar titles (`All games 10`, `Home`, `Play now`) no longer render inside a Liquid Glass button capsule.
- **Shared Core iOS compatibility (`GameSyncCore`):**
  - Updated `CloudKitEntitlementChecker` on iOS to read optional `GameSyncICloudContainerID` from `Info.plist` so unsigned Simulator builds run cleanly without crashing `CKContainer`.
- **Native iOS / iPadOS target (`apple/GameSyncIOS/` + `apple/GameSync.xcodeproj`):**
  - Added `GameSyncIOS` target (iOS 18+, universal iPhone & iPad, Swift 6, MainActor default isolation, `PBXFileSystemSynchronizedRootGroup`) sharing `GameSyncCore` and a 1024×1024 iOS AppIcon.
  - Adaptive `TabView` (`Home`, `Play now`, `Library`, `Settings` with `.tabViewStyle(.sidebarAdaptable)` and unresolved-conflict badge).
  - Couch-first **Play now** (`IOSPlayNowView`) with `.sensoryFeedback(.selection)` haptics, Time / Energy / Device / Activity / Brain dead controls, paging physical cards (`IOSPhysicalCardView`) powered by `CMMotionManager` gyroscope tilt + runtime-compiled Metal clear-coat shader (`IOSCardClearCoatView.swift`), live session progress banner, and explained empty states.
  - **Home** (`IOSHomeView`): stats grid, Playing by Device cards with 1-tap `Pick` jump to Play now, Continue Playing, and Favorites shelves.
  - **Library** (`IOSLibraryView`): Scope pills (All, Favorites, Wishlist, Collections, Devices), native `.searchable`, sort menu, adaptive portrait cover grid with downsampled `IOSCoverCache`, long-press context menus, and `+` Add Game sheet (Steam Store URL/App ID fetch or manual add).
  - **Detail & Settings** (`IOSGameDetailSheet`, `IOSSettingsView`, `IOSConflictReviewSheet`): Personal / Play now / Best on tabs, ProtonDB fetch, Steam Web API sync, Devices manager, iCloud Sync & Conflict Review.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2 (27B52), Swift 6.4.2, iOS 27.2 Simulator (`iPhone 18 Pro`).

- `swift test --package-path apple/Packages/GameSyncCore`: **22 passed, 0 failed** (0.013 s).
- `xcodebuild -project apple/GameSync.xcodeproj -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED** (0 errors, 0 Swift warnings).
- `xcodebuild -project apple/GameSync.xcodeproj -scheme GameSyncIOS -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build`: **BUILD SUCCEEDED** (0 errors, 0 Swift warnings).
- Live Simulator run & visual check (`iPhone 18 Pro`, iOS 27.2): installed and launched `dev.gamesync.ios`; inspected Play now screenshot (`ios-playnow.png`), then polished pill edge bleed and view-aligned card carousel snapping (`scrollClipDisabled` + `scrollTargetBehavior(.viewAligned)`) and re-verified (`ios-playnow-2.png`).
- Live macOS run: relaunched `GameSync.app` with `.sharedBackgroundVisibility(.hidden)` on `.navigation` toolbar titles.
- Physical iPhone gyro & live iCloud transfer: pending Apple Developer Team signing in `apple/GameSync.xcodeproj`.
