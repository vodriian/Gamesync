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
}
