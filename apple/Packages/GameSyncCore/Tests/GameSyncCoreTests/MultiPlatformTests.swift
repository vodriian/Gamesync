import Foundation
@testable import GameSyncCore
import Testing

@Suite("Multi-Platform Ownership, Availability, and Merge")
struct MultiPlatformTests {
    @Test("Title normalizer strips trademarks and trailing console tags")
    func titleNormalizer() {
        #expect(TitleNormalizer.strictKey(for: "Hades") == TitleNormalizer.strictKey(for: "Hades™ (PS5)"))
        #expect(TitleNormalizer.strictKey(for: "Hades") == TitleNormalizer.strictKey(for: "Hades - Nintendo Switch"))
        #expect(TitleNormalizer.relaxedKey(for: "Baldur's Gate 3") == TitleNormalizer.relaxedKey(for: "Baldur's Gate 3 Deluxe Edition"))
    }

    @Test("Switch list parser handles plain lines, bullets, statuses, and CSV")
    func switchListParsing() {
        let raw = """
        Title,Status,Format
        - Hades — Playing
        * Stardew Valley | Physical
        1. The Legend of Zelda: Tears of the Kingdom, Completed, Cartridge
        Balatro - Backlog
        hades
        """
        let candidates = SwitchListParser.parse(raw)
        #expect(candidates.count == 4)

        #expect(candidates[0].title == "Hades")
        #expect(candidates[0].suggestedStatusID == "playing")
        #expect(candidates[0].platform == .nintendoSwitch)

        #expect(candidates[1].title == "Stardew Valley")
        #expect(candidates[1].format == .physical)

        #expect(candidates[2].title == "The Legend of Zelda: Tears of the Kingdom")
        #expect(candidates[2].suggestedStatusID == "completed")
        #expect(candidates[2].format == .physical)

        #expect(candidates[3].title == "Balatro")
        #expect(candidates[3].suggestedStatusID == "backlog")
    }

    @Test("Multi-source import merges matching games without overwriting personal edits or other platforms")
    func multiSourceMergePreservesPersonalData() throws {
        let definitions = LibraryDefinitions()
        let existingHades = Game(
            title: "Hades",
            summary: "Roguelike",
            personal: PersonalData(
                statusID: "playing",
                rating: 10,
                favorite: true,
                notes: "Heat 16 clear",
                activeDeviceID: "steam-deck",
                installedDeviceIDs: ["steam-deck"],
                platformCopies: [
                    .steam: PlatformCopy(state: .owned, format: .digital, source: .steamSync, externalID: "1145360", playtimeMinutes: 1800)
                ]
            ),
            steam: SteamMetadata(appID: 1145360, playtimeMinutes: 1800)
        )
        let existingHollow = Game(
            title: "Hollow Knight",
            summary: "",
            personal: PersonalData(statusID: "paused")
        )
        var library = [existingHades, existingHollow]

        let candidates = [
            ImportCandidate(title: "Hades™ (PS5)", platform: .ps5, state: .owned, format: .physical, source: .psnImport, playtimeMinutes: 240),
            ImportCandidate(title: "Hollow Knight Definitive Edition", platform: .nintendoSwitch, state: .owned, source: .switchImport),
            ImportCandidate(title: "Astro Bot", platform: .ps5, state: .owned, format: .digital, source: .psnImport, playtimeMinutes: 480)
        ]

        let plan = MultiSourceImportEngine.planImport(candidates: candidates, existingGames: library)
        #expect(plan.matched.count == 1)
        #expect(plan.needsReview.count == 1)
        #expect(plan.newGames.count == 1)

        let decisions = MultiSourceImportEngine.defaultDecisions(for: plan)
        let summary = MultiSourceImportEngine.apply(plan: plan, decisions: decisions, into: &library, definitions: definitions)

        #expect(summary.mergedCount == 2)
        #expect(summary.addedCount == 1)
        #expect(library.count == 3)

        let hades = try #require(library.first { $0.id == existingHades.id })
        #expect(hades.personal.statusID == "playing")
        #expect(hades.personal.notes == "Heat 16 clear")
        #expect(hades.ownedPlatforms == [.steam, .ps5])
        #expect(hades.playtimeMinutes == 2040)
        #expect(hades.personal.installedDeviceIDs.contains("ps5"))

        let astro = try #require(library.first { $0.title == "Astro Bot" })
        #expect(astro.ownedPlatforms == [.ps5])
        #expect(astro.personal.installedDeviceIDs == ["ps5"])
    }

    @Test("Steam sync merges into existing manual Switch game by title without losing Switch copy")
    func steamSyncLinksManualSwitchGame() throws {
        let switchHades = Game(
            title: "Hades",
            summary: "",
            personal: PersonalData(
                statusID: "playing",
                rating: 9,
                notes: "Switch save",
                platformCopies: [
                    .nintendoSwitch: PlatformCopy(state: .owned, format: .physical, source: .switchImport)
                ]
            )
        )
        let merged = SteamLibraryMerger.mergeOwnedGames(
            [SteamOwnedGame(appID: 1145360, name: "Hades", playtimeMinutes: 600)],
            into: [switchHades],
            defaultStatusID: "backlog"
        )

        #expect(merged.addedCount == 0)
        #expect(merged.updatedCount == 1)
        #expect(merged.games.count == 1)

        let hades = try #require(merged.games.first)
        #expect(hades.personal.statusID == "playing")
        #expect(hades.personal.notes == "Switch save")
        #expect(hades.ownedPlatforms == [.steam, .nintendoSwitch])
        #expect(hades.steam?.appID == 1145360)
    }

    @Test("Library platform filter matches ownership in library and availability in wishlist")
    func platformFilterBehavior() throws {
        let demo = try DemoLibrary.load()
        let switchOwned = LibraryQuery.filteredAndSorted(
            games: demo.games,
            definitions: demo.definitions,
            scope: .all,
            filter: LibraryFilter(ownedPlatform: .nintendoSwitch),
            sort: .title,
            descending: false
        )
        #expect(switchOwned.map(\.title).contains("Hades"))
        #expect(switchOwned.map(\.title).contains("Stardew Valley"))
        #expect(!switchOwned.map(\.title).contains("Hollow Knight"))

        let switchWishlist = LibraryQuery.filteredAndSorted(
            games: demo.games,
            definitions: demo.definitions,
            scope: .wishlist,
            filter: LibraryFilter(ownedPlatform: .nintendoSwitch),
            sort: .title,
            descending: false
        )
        #expect(switchWishlist.map(\.title).contains("Outer Wilds"))
    }

    @Test("Sync conflict Keep Both unions platform ownership across devices")
    func platformConflictUnion() {
        let definitions = LibraryDefinitions()
        let base = PersonalData(
            platformCopies: [.steam: PlatformCopy(state: .owned, source: .steamSync)]
        )
        var local = base
        local.platformCopies[.nintendoSwitch] = PlatformCopy(state: .owned, source: .switchImport)
        var remote = base
        remote.platformCopies[.ps5] = PlatformCopy(state: .owned, source: .psnImport)

        let result = SyncConflictEngine.merge(
            gameID: UUID(),
            gameTitle: "Hades",
            local: local,
            remote: remote,
            baseline: base,
            definitions: definitions
        )
        #expect(result.conflicts.count == 1)
        #expect(result.conflicts.first?.field == .platforms)

        let resolved = SyncConflictEngine.resolve(
            conflict: result.conflicts[0],
            choice: .keepBoth,
            applyingTo: local
        )
        #expect(Set(resolved.platformCopies.keys) == Set([.steam, .nintendoSwitch, .ps5]))
    }

    @Test("PlayStation npsso extractor accepts raw strings and full ssocookie JSON")
    func psnTokenExtraction() {
        let token = String(repeating: "a1b2c3d4", count: 8)
        #expect(PlayStationClient.extractNpsso(from: token) == token)
        #expect(PlayStationClient.extractNpsso(from: "{\"npsso\":\"\(token)\"}") == token)
        #expect(PlayStationClient.extractNpsso(from: "  \"\(token)\"  ") == token)
        #expect(PlayStationClient.extractNpsso(from: "too-short") == nil)
    }

    @Test("PlayStation ISO-8601 duration parser and title deduplication")
    func psnPlayedTitlesParsing() throws {
        #expect(PlayStationClient.parseDurationMinutes("PT42H15M30S") == 2535)
        #expect(PlayStationClient.parseDurationMinutes("PT50M") == 50)
        #expect(PlayStationClient.parseDurationMinutes("PT3H") == 180)
        #expect(PlayStationClient.parseDurationMinutes(nil) == 0)

        let json = """
        {
          "titles": [
            {
              "titleId": "PPSA03355_00",
              "localizedName": "Hades™",
              "category": "ps5_native_game",
              "imageUrl": "https://example.com/hades-ps5.png",
              "playDuration": "PT10H30M0S",
              "playCount": 14
            },
            {
              "titleId": "CUSA27000_00",
              "name": "Hades (PS4)",
              "category": "ps4_game",
              "imageUrl": "https://example.com/hades-ps4.png",
              "playDuration": "PT2H0M0S",
              "playCount": 3
            },
            {
              "titleId": "PPSA21564_00",
              "localizedName": "ASTRO BOT",
              "category": "ps5_native_game",
              "imageUrl": "https://example.com/astro.png",
              "playDuration": "PT8H15M0S",
              "playCount": 9
            }
          ],
          "nextOffset": null
        }
        """

        let parsed = try PlayStationClient.parsePlayedTitlesResponse(Data(json.utf8))
        #expect(parsed.titles.count == 3)
        #expect(parsed.nextOffset == nil)

        let candidates = PlayStationClient.makeImportCandidates(from: parsed.titles)
        #expect(candidates.count == 2)
        #expect(candidates[0].title == "Hades")
        #expect(candidates[0].playtimeMinutes == 750)
        #expect(candidates[0].externalID == "PPSA03355_00")
        #expect(candidates[0].coverURLString == "https://example.com/hades-ps5.png")
        #expect(candidates[1].title == "ASTRO BOT")
        #expect(candidates[1].playtimeMinutes == 495)
    }

    @Test("IGDB and OpenCritic parsers extract screenshots, YouTube trailers, scores, and platform availability")
    func metadataEnrichmentParsers() throws {
        let igdbJSON = """
        [
          {
            "name": "Hades",
            "summary": "Defy the god of the dead.",
            "first_release_date": 1600300800,
            "aggregated_rating": 93.4,
            "platforms": [6, 130, 167],
            "genres": [{"name": "Role-playing (RPG)"}, {"name": "Indie"}],
            "game_modes": [{"name": "Single player"}],
            "involved_companies": [{"developer": true, "publisher": true, "company": {"name": "Supergiant Games"}}],
            "cover": {"image_id": "co39vc"},
            "screenshots": [{"image_id": "sc6abc"}],
            "videos": [{"name": "Launch Trailer", "video_id": "91t0ha9x0AE"}]
          }
        ]
        """
        let enriched = try #require(GameMetadataClient.parseIGDBGames(data: Data(igdbJSON.utf8), forTitle: "Hades"))
        #expect(enriched.availablePlatforms == [.steam, .nintendoSwitch, .ps5])
        #expect(enriched.about.releaseYear == "2020")
        #expect(enriched.about.developers == ["Supergiant Games"])
        #expect(enriched.about.screenshotURLs == ["https://images.igdb.com/igdb/image/upload/t_screenshot_big/sc6abc.jpg"])
        #expect(enriched.about.videos.first?.videoURL == "https://www.youtube.com/watch?v=91t0ha9x0AE")
        #expect(enriched.about.criticSummary?.score == 93)
        #expect(enriched.about.criticSummary?.tierLabel == "Certified Hit")
        #expect(enriched.coverImageURL == "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/co39vc.jpg")

        let ocDetail = """
        {"name": "Hades", "topCriticScore": 93.6, "percentRecommended": 97.8}
        """
        let oc = try #require(GameMetadataClient.parseOpenCriticDetail(data: Data(ocDetail.utf8), id: 10181))
        #expect(oc.score == 94)
        #expect(oc.recommendPercent == 98)
        #expect(oc.tierLabel == "Certified Hit")
        #expect(oc.url == "https://opencritic.com/game/10181/hades")
        #expect(oc.resolvedURL(for: "Hades")?.absoluteString == "https://opencritic.com/game/10181/hades")
    }

    @Test("Default statuses match canonical six columns and manual playtime hides when empty")
    func statusesAndOptionalPlaytime() {
        let names = StatusDefinition.defaults.map(\.name)
        #expect(names == ["Wishlist", "On shelf", "Playing", "On pause", "Finished", "Dropped"])

        var game = Game(title: "Hollow Knight", summary: "")
        #expect(!game.hasPlaytime)
        #expect(game.formattedPlaytimeOrNil == nil)

        game.personal.manualPlaytimeMinutes = 90
        #expect(game.hasPlaytime)
        #expect(game.formattedPlaytimeOrNil?.hasSuffix("h") == true)
        game.personal.manualPlaytimeMinutes = 45
        #expect(game.formattedPlaytimeOrNil == "45m")

        let fallbackCritic = CriticReviewSummary(sourceName: "Metacritic", score: 78)
        #expect(fallbackCritic.verdict == .freshPick)
        #expect(fallbackCritic.resolvedURL(for: "Hollow Knight")?.absoluteString.contains("metacritic.com") == true)

        let freshAbout = GameAboutMetadata(summary: "Cached", fetchedAt: Date())
        #expect(freshAbout.isCacheFresh)
        let staleAbout = GameAboutMetadata(summary: "Old", fetchedAt: Date().addingTimeInterval(-20 * 24 * 60 * 60))
        #expect(!staleAbout.isCacheFresh)
    }

    @Test("RAWG search, detail parser, suggestion merge, and library duplicate matcher")
    func rawgSearchAndDuplicateValidation() throws {
        let rawgSearchJSON = """
        {
          "results": [
            {
              "id": 274755,
              "name": "Hades",
              "released": "2020-09-17",
              "background_image": "https://media.rawg.io/media/games/hades.jpg",
              "metacritic": 93,
              "platforms": [
                {"platform": {"slug": "pc"}},
                {"platform": {"slug": "nintendo-switch"}},
                {"platform": {"slug": "playstation5"}}
              ],
              "genres": [{"name": "Action"}, {"name": "RPG"}]
            },
            {
              "id": 891234,
              "name": "Hades II",
              "released": "2025-09-25",
              "background_image": "https://media.rawg.io/media/games/hades2.jpg",
              "metacritic": 94,
              "platforms": [
                {"platform": {"slug": "pc"}},
                {"platform": {"slug": "nintendo-switch-2"}}
              ],
              "genres": [{"name": "Action"}]
            }
          ]
        }
        """
        let rawgHits = GameMetadataClient.parseRAWGSearchResults(data: Data(rawgSearchJSON.utf8))
        #expect(rawgHits.count == 2)
        #expect(rawgHits[0].availablePlatforms == [.steam, .nintendoSwitch, .ps5])
        #expect(rawgHits[0].releaseYear == "2020")
        #expect(rawgHits[1].availablePlatforms == [.steam, .nintendoSwitch])

        let steamSearchJSON = """
        {
          "items": [
            {"id": 1145360, "name": "Hades", "tiny_image": "https://cdn.steam/hades.jpg", "metascore": "93"}
          ]
        }
        """
        let steamHits = GameMetadataClient.parseSteamSearchSuggestions(data: Data(steamSearchJSON.utf8))
        let merged = GameMetadataClient.mergeSearchSuggestions(primary: rawgHits, secondary: steamHits, limit: 8)
        #expect(merged.count == 2)
        #expect(merged[0].steamAppID == 1145360)
        #expect(merged[0].availablePlatforms == [.steam, .nintendoSwitch, .ps5])

        let existing = [
            Game(
                title: "Hades",
                summary: "",
                personal: PersonalData(statusID: "playing"),
                steam: SteamMetadata(appID: 1145360)
            )
        ]
        #expect(LibraryDuplicateMatcher.match(title: "Hades", steamAppID: 1145360, in: existing)?.kind == .exact)
        #expect(LibraryDuplicateMatcher.match(title: "Hades™", in: existing)?.kind == .exact)
        #expect(LibraryDuplicateMatcher.match(title: "Hades (Switch)", in: existing)?.kind == .exact)
        #expect(LibraryDuplicateMatcher.match(title: "Hades: Definitive Edition", in: existing)?.kind == .similar)
        #expect(LibraryDuplicateMatcher.match(title: "Hades II", in: existing) == nil)

        let fallbacks = GameMetadataClient.fallbackQueries(for: "Diablo III: Eternal Collection")
        #expect(fallbacks.first == "Diablo III: Eternal Collection")
        #expect(fallbacks.contains("Diablo III"))
    }

    @Test("Home summary surfaces multi-device Playing games under every selected device")
    func multiDeviceHomeSummary() {
        let definitions = LibraryDefinitions()
        let game = Game(
            title: "Hades",
            summary: "",
            personal: PersonalData(
                statusID: "playing",
                activeDeviceID: "steam-deck",
                installedDeviceIDs: ["steam-deck", "switch-2"]
            )
        )
        let summary = LibraryQuery.homeSummary(from: [game], definitions: definitions)
        let groupIDs = summary.playingByDevice.map(\.device.id)
        #expect(groupIDs.contains("steam-deck"))
        #expect(groupIDs.contains("switch-2"))
    }

    @Test("Duplicate finder catches edition variants and trademark spacing while ignoring distinct sequels")
    func duplicateFinderAndMerger() throws {
        let doomBase = Game(
            title: "DOOM Eternal",
            summary: "",
            personal: PersonalData(
                statusID: "backlog",
                installedDeviceIDs: ["steam-deck"],
                platformCopies: [.steam: PlatformCopy(state: .owned, source: .steamSync, playtimeMinutes: 12)]
            ),
            steam: SteamMetadata(appID: 782330, playtimeMinutes: 12)
        )
        let doomDeluxe = Game(
            title: "DOOM® Eternal Deluxe Edition",
            summary: "Rip and tear.",
            coverResource: "local:doom.jpg",
            personal: PersonalData(
                statusID: "playing",
                rating: 9,
                favorite: true,
                tags: ["FPS"],
                notes: "Nightmare run",
                installedDeviceIDs: ["ps5"],
                platformCopies: [.ps5: PlatformCopy(state: .owned, source: .psnImport, playtimeMinutes: 5160)]
            )
        )
        let doomDarkAges = Game(
            title: "DOOM: The Dark Ages",
            summary: "",
            personal: PersonalData(
                platformCopies: [.steam: PlatformCopy(state: .owned, source: .steamSync)]
            )
        )
        let ace1 = Game(
            title: "ACE COMBAT 7: SKIES UNKNOWN",
            summary: "",
            personal: PersonalData(
                platformCopies: [.ps5: PlatformCopy(state: .owned, source: .psnImport, playtimeMinutes: 5)]
            )
        )
        let ace2 = Game(
            title: "ACE COMBAT™7: SKIES UNKNOWN",
            summary: "",
            personal: PersonalData(
                platformCopies: [.steam: PlatformCopy(state: .owned, source: .steamSync, playtimeMinutes: 48)]
            ),
            steam: SteamMetadata(appID: 502500, playtimeMinutes: 48)
        )

        let groups = LibraryDuplicateEngine.findDuplicates(in: [doomBase, doomDeluxe, doomDarkAges, ace1, ace2])
        #expect(groups.count == 2)

        let aceGroup = try #require(groups.first { $0.games.contains { $0.id == ace1.id } })
        #expect(aceGroup.reason == .exactTitle)
        #expect(aceGroup.games.count == 2)
        #expect(aceGroup.recommendedPrimaryID == ace1.id)

        let doomGroup = try #require(groups.first { $0.games.contains { $0.id == doomBase.id } })
        #expect(doomGroup.games.count == 2)
        #expect(!doomGroup.games.contains { $0.id == doomDarkAges.id })
        #expect(doomGroup.recommendedPrimaryID == doomBase.id)

        let merged = LibraryDuplicateEngine.merge(primary: doomBase, duplicates: [doomDeluxe])
        #expect(merged.removedGameIDs == [doomDeluxe.id])
        #expect(merged.mergedGame.title == "DOOM Eternal")
        #expect(merged.mergedGame.ownedPlatforms == [.steam, .ps5])
        #expect(merged.mergedGame.personal.statusID == "playing")
        #expect(merged.mergedGame.personal.rating == 9)
        #expect(merged.mergedGame.personal.favorite)
        #expect(merged.mergedGame.personal.tags == ["FPS"])
        #expect(merged.mergedGame.coverResource == "local:doom.jpg")
        #expect(merged.mergedGame.associatedDeviceIDs == Set(["steam-deck", "ps5"]))

        // Dismissed groups stay hidden.
        let afterDismiss = LibraryDuplicateEngine.findDuplicates(
            in: [doomBase, doomDeluxe, doomDarkAges, ace1, ace2],
            dismissedKeys: [doomGroup.id]
        )
        #expect(afterDismiss.count == 1)
    }
}
