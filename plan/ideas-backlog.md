# Ideas backlog

Scoped ideas to explore after the core macOS + iOS batches stabilize. Nothing here is implemented yet.

## Multi-device tracking (Steam Deck, Switch 2, PS5, Mac)

### Core pain
Knowing what you are actively playing on each device — and choosing a game for the device in your hands right now.

### Model: keep Devices separate from Services
- **Devices (where you play):** User-managed list in Settings (for example `Steam Deck`, `Switch 2`, `PS5`, `Mac`) with name, SF Symbol, and optional default service. Syncs across Mac and iOS via iCloud.
- **Services (where you own / sync it):** `Steam`, `PlayStation`, `Nintendo`, `Manual`. A single game can belong to multiple services (for example owned on both Steam and Switch 2) while keeping one personal rating, status, and notes.
- **Per-game fields:**
  - `installedDeviceIDs`: devices where the game is ready to play.
  - `activeDeviceID`: the device where you are currently playing it (shown as a subtle pill on active games).
- **UI surfaces (high leverage, low clutter):**
  - **Home:** "Currently Playing" grouped by device (`Steam Deck`, `Switch 2`, `PS5`).
  - **Sidebar → Smart:** automatic **Devices** group with live counts.
  - **Play now:** optional **Device** filter (for example "Switch 2 + 30m + Low energy").

### Service sync feasibility

| Service | Sync status | What is actually possible | Limits & risks |
| --- | --- | --- | --- |
| **Steam** | Official Web API | Owned games, exact playtime, per-platform playtime (Windows/Mac/Linux/Deck), last played, covers, wishlist, prices. | Requires Steam Web API key + public game details visibility. |
| **PlayStation (PSN)** | Unofficial (feasible) | Sony's mobile/web APIs (`m.np.playstation.com`) using the user's `npsso` token return played PS4/PS5 games, playtime, last played, trophies, and covers. | No official public OAuth. `npsso` expires periodically (~60 days) and Sony can change endpoints. Needs a clean re-auth flow and Keychain storage; treat as opt-in. |
| **Nintendo (Switch / Switch 2)** | Closed (no reliable full sync) | No official API. Unofficial Nintendo Account / Parental Controls endpoints are fragile and only expose recent play activity (~20 titles, coarse 5-hour buckets), not full ownership. | Do not rely on fragile scraping as a core dependency. Instead support **fast catalog add** (IGDB or eShop URL paste / iOS Share Extension) + manual status/device assignment + Play now session timer. |

### Suggested rollout order
1. **Devices first (zero external APIs):** Add user-defined Devices, `activeDeviceID` / `installedDeviceIDs`, Home "Playing by device", and Play now device filter. Solves most of the daily tracking pain immediately on Mac and iPhone.
2. **Fast non-Steam add:** Add IGDB / Nintendo eShop / PS Store URL lookup + iOS Share Extension so adding Switch 2 and PS5 games takes two seconds with real cover art.
3. **Opt-in PSN sync:** Explore `npsso`-based PlayStation sync as a clean, isolated adapter once Steam sync (Batch 4) establishes the multi-provider interface.
