# Detail drawer redesign (About tab) — December 11

Branch: `apple-native`. Scope: macOS game details drawer (`GameDetailSheet.swift`) and shared symbols in `GameSyncCore`. Source design: Sketch frame "Drawer · About Copy" and the verdict icon sheet.

## Changes

- Top bar floats over the content. It holds only the favorite, More and close buttons as glass circles: `glassEffect` on macOS 26 and later, thin material before that. The status and device line is gone from the top bar.
- Backdrop: faded key art behind the hero. It loads the Steam `library_hero.jpg` (from the app ID) first, then the first screenshot. If neither loads, it shows nothing. A gradient fades the image into the window background, so it works in light and dark mode. The image scrolls with the content.
- Hero: 106 pt cover with 20 pt corners, a 4 pt white mat and two shadows tinted by the cover's aura color. Under the title, in order: platforms · year · playtime; stars + status dot and name; genre and play-mode pills (moved here from About).
- The hero no longer has a Launch button. Launch stays in the More menu.
- More menu: added "Fix Match…" (it opens About and shows the match picker) and "Refresh Info". These replace the inline buttons. The match card got its own close button.
- About order: match card (when needed), Overview, screenshots, critic card, videos. Media corners are 20 pt. Fact spacing is 24 pt.
- Critic card: no icon tile. The glyph is 28 pt semibold, there are no dividers, padding is 16 pt, corners are 20 pt and the link is neutral gray. New verdict colors: Certified Hit amber, Fresh Pick green, Mixed blue, Rough warm gray (adapts to dark mode).
- Symbols, used app-wide (Mac and iOS):
  - Verdicts: Mixed is now `eyes`.
  - `StorePlatform`: Steam `dpad.fill`, Switch `formfitting.gamecontroller.fill`, PS5 `playstation.logo`.
  - Device symbols (`GamingDevice`) are unchanged.

## Follow-up fixes

- The hero and tabs are now pinned. Only the tab content scrolls, with a 12 pt fade where it meets the tabs. The backdrop is fixed behind the whole drawer.
- The More menu uses `.menuStyle(.button)` + `.buttonStyle(.plain)`. With `.borderlessButton` the menu shrank to the glyph, so its glass circle was smaller than the other two buttons.
- The screenshot and video carousels run to both drawer edges, and the pills run to the trailing edge (`bleedToDrawerEdge`). The first and last items still line up with the 24 pt column.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2.

- `xcodebuild -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED**.
- Steam `library_hero.jpg` URL returns HTTP 200 for app 1091500.
- Live visual check: skipped at the user's request. The user reported the follow-up bugs from their own screenshots.
- Follow-up fixes: `xcodebuild` **BUILD SUCCEEDED**. Not checked on screen.
- iOS target: not rebuilt. Its only change is the symbol strings.
