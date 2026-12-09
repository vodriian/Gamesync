# Apple-native rewrite — Batch 4

Branch: `apple-native`.
Scope: Steam Web API sync, Store details & vertical cover downloads, optional ProtonDB fetch, macOS local Steam install detection & launch, Keychain API key storage, and AI profile analysis (OpenAI, Claude, Gemini, Grok, local Ollama).

## Changes

- **Secure storage (`GameSyncCore/Integrations/KeychainStore.swift`):**
  - Stores Steam and AI API keys in Apple Keychain (`Security.framework`, service `dev.gamesync.secrets`), never in SQLite or plists. Supports a `synchronizable` switch ready for Batch 5 iCloud Keychain.
- **Steam Web API & merger (`GameSyncCore/Integrations/SteamClient.swift`):**
  - Async `URLSession` client for account resolution (SteamID64, profile URL, vanity URL), owned games (`GetOwnedGames`), wishlist (`GetWishlist`), Store details & regional prices (`appdetails`), vertical cover downloads (`library_600x900_2x.jpg` with fallbacks), and `parseAppID(from:)`.
  - Pure `SteamLibraryMerger`: preserves all `PersonalData` fields across syncs, never infers personal status from playtime, clears wishlist state on purchase without duplicating, and fills missing store metadata incrementally.
- **ProtonDB (`GameSyncCore/Integrations/ProtonDBClient.swift`):**
  - Optional independent fetch for community ProtonDB tier, kept clearly distinct from Valve's Steam Deck assessment.
- **AI profile analysis (`GameSyncCore/Integrations/AIClient.swift`):**
  - Supports OpenAI, Claude (Anthropic Messages API), Gemini, Grok, and local Ollama (`http://localhost:11434/v1`) without silent cloud fallback.
  - Strict `AIProfileValidator` validates game UUID membership, effort/stopping enums, and minute bounds before saving; AI output never overwrites `personal.playNowOverride`.
- **macOS local Steam & UI (`apple/GameSyncMac/`):**
  - `LocalSteamService.swift` reads Steam `libraryfolders.vdf` + `appmanifest_*.acf` to detect installed macOS games and launches via `steam://rungameid/<id>`.
  - `SettingsView` → **Steam & AI**: full configuration, Keychain-backed SecureFields, Store region, Sync/Cancel with live progress, AI provider/model/endpoint picker, Test Connection, and Analyze Missing Profiles.
  - `AddGameSheet`: optional Steam Store URL / App ID lookup that pre-fills title, summary, genres, ProtonDB tier, and downloads cover art.
  - `GameDetailSheet`: **Launch in Steam** button when installed locally, **Analyze with AI** button in Play now tab, and **ProtonDB** fetch/display in Best on tab.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2 (27B52), Swift 6.4.2.

- `swift test --package-path apple/Packages/GameSyncCore`: **19 passed, 0 failed** (0.010 s), including `IntegrationsTests` (Steam URL parsing, personal-data preservation during Steam merge, wishlist-to-owned transition, AI JSON validation & rejection, and Ollama endpoint validation).
- `xcodebuild -project apple/GameSync.xcodeproj -scheme GameSyncMac -configuration Debug build`: **BUILD SUCCEEDED** (0 errors, 0 Swift warnings).
- Live runtime check: `GameSync.app` launched and stayed running.
- Live network checks (real Steam key, real AI provider key / local Ollama, and real macOS Steam launch): **pending user keys/runtime test**.

## Next (Batch 5)

1. iCloud sync engine (`CKSyncEngine` private database) pushing/pulling personal game data, definitions (statuses, collections, devices), and shared settings with explicit field-level conflict review UI.
2. iCloud Keychain toggle (`synchronizable: true`) + entitlements documentation for Apple Developer signing.
