import Foundation
import Testing
@testable import GameSyncCore

@Suite("GameSyncCore")
struct GameSyncCoreTests {
    @Test("Demo library loads all bundled games, covers, collections, and profiles")
    func demoLibraryLoads() throws {
        let demo = try DemoLibrary.load()
        #expect(demo.games.count == 12)
        #expect(demo.definitions.collections.count >= 2)

        for game in demo.games {
            let coverURL = DemoLibrary.coverURL(for: game.coverResource)
            #expect(coverURL != nil, "Expected bundled cover for \(game.title)")
            #expect(game.playNowProfile != nil, "Expected Play now profile for \(game.title)")
        }
    }

    @Test("Hidden and wishlisted games stay isolated from standard scopes")
    func scopeIsolation() throws {
        let demo = try DemoLibrary.load()
        var games = demo.games

        // Mark Hades as hidden; Outer Wilds is already wishlisted in fixtures.
        let hadesIndex = try #require(games.firstIndex { $0.title == "Hades" })
        games[hadesIndex].personal.hidden = true

        let allGames = LibraryQuery.filteredAndSorted(
            games: games,
            definitions: demo.definitions,
            scope: .all,
            filter: LibraryFilter(),
            sort: .title,
            descending: false
        )
        #expect(!allGames.contains { $0.title == "Hades" })
        #expect(!allGames.contains { $0.title == "Outer Wilds" })

        let hiddenCount = LibraryQuery.count(games: games, in: .hidden)
        #expect(hiddenCount == 1)

        let wishlistGames = LibraryQuery.filteredAndSorted(
            games: games,
            definitions: demo.definitions,
            scope: .wishlist,
            filter: LibraryFilter(),
            sort: .title,
            descending: false
        )
        #expect(wishlistGames.map(\.title) == ["Hogwarts Legacy", "Outer Wilds"])
    }

    @Test("Search, status filter, and favorites compose cleanly")
    func composedFilters() throws {
        let demo = try DemoLibrary.load()
        let filter = LibraryFilter(searchText: "roguelike", statusID: "playing", favoritesOnly: true)
        let results = LibraryQuery.filteredAndSorted(
            games: demo.games,
            definitions: demo.definitions,
            scope: .all,
            filter: filter,
            sort: .title,
            descending: false
        )
        #expect(results.map(\.title) == ["Hades"])
    }

    @Test("Grouping by collection includes multi-collection membership and No collection")
    func collectionGrouping() throws {
        let demo = try DemoLibrary.load()
        let owned = LibraryQuery.filteredAndSorted(
            games: demo.games,
            definitions: demo.definitions,
            scope: .all,
            filter: LibraryFilter(),
            sort: .title,
            descending: false
        )
        let sections = LibraryQuery.sections(from: owned, definitions: demo.definitions, groupBy: .collection)
        #expect(sections.contains { $0.title == "Cozy evenings" })
        #expect(sections.contains { $0.title == "Roguelike runs" })
        #expect(sections.last?.title == "No collection")

        // Balatro belongs to both collections.
        let balatroAppearances = sections.filter { section in
            section.games.contains { $0.title == "Balatro" }
        }
        #expect(balatroAppearances.count == 2)
    }

    @Test("Grouping by status preserves definition order and omits empty statuses")
    func statusGrouping() throws {
        let demo = try DemoLibrary.load()
        let owned = LibraryQuery.filteredAndSorted(
            games: demo.games,
            definitions: demo.definitions,
            scope: .all,
            filter: LibraryFilter(),
            sort: .title,
            descending: false
        )
        let sections = LibraryQuery.sections(from: owned, definitions: demo.definitions, groupBy: .status)
        #expect(sections.first?.id == "status:backlog")
        #expect(sections.first?.title == "On shelf")
        #expect(sections.allSatisfy { !$0.games.isEmpty })

        let totalGrouped = sections.reduce(0) { $0 + $1.games.count }
        #expect(totalGrouped == owned.count)
    }

    @Test("Grouping by device uses matched devices and collects unassigned games")
    func deviceGrouping() throws {
        let demo = try DemoLibrary.load()
        var games = demo.games
        let idx = try #require(games.firstIndex { $0.title == "Hades" })
        games[idx].personal.activeDeviceID = "steam-deck"
        games[idx].personal.installedDeviceIDs = ["steam-deck", "switch-2"]

        // A manual game with no device or owned platform falls into "No device assigned".
        let unassignedGame = Game(title: "Unassigned Indie", summary: "Manual entry")
        games.append(unassignedGame)

        let owned = LibraryQuery.filteredAndSorted(
            games: games,
            definitions: demo.definitions,
            scope: .all,
            filter: LibraryFilter(),
            sort: .title,
            descending: false
        )
        let sections = LibraryQuery.sections(from: owned, definitions: demo.definitions, groupBy: .device)
        let deck = try #require(sections.first { $0.id == "device:steam-deck" })
        let switch2 = try #require(sections.first { $0.id == "device:switch-2" })
        let none = try #require(sections.first { $0.id == "device:none" })

        #expect(deck.games.contains { $0.title == "Hades" })
        #expect(switch2.games.contains { $0.title == "Hades" })
        #expect(none.title == "No device assigned")
        #expect(none.games.contains { $0.title == "Unassigned Indie" })
    }

    @Test("Play now excludes hidden, wishlisted, completed, and dropped games")
    func playNowEligibility() throws {
        let demo = try DemoLibrary.load()
        var games = demo.games
        let hadesIndex = try #require(games.firstIndex { $0.title == "Hades" })
        games[hadesIndex].personal.hidden = true

        let picks = PlayNowSelector.pick(
            from: games,
            definitions: demo.definitions,
            request: PlayNowRequest(timeBudget: .unlimited, energy: .medium),
            limit: 12
        )

        #expect(!picks.contains { $0.game.title == "Hades" })
        #expect(!picks.contains { $0.game.title == "Outer Wilds" })
        #expect(!picks.contains { $0.game.personal.statusID == "completed" })
        #expect(!picks.contains { $0.game.personal.statusID == "dropped" })
    }

    @Test("Play now respects Brain dead and activity filters")
    func playNowConstraints() throws {
        let demo = try DemoLibrary.load()
        let picks = PlayNowSelector.pick(
            from: demo.games,
            definitions: demo.definitions,
            request: PlayNowRequest(timeBudget: .minutes30, energy: .medium, activity: .runs, brainDead: true),
            limit: 3
        )
        #expect(!picks.isEmpty)
        for pick in picks {
            let profile = try #require(pick.game.playNowProfile)
            #expect(profile.cognitiveEffort != .high)
            #expect(profile.activities.contains(.runs))
        }
    }

    @Test("Smart groups compute non-empty bands and genres")
    func smartGroups() throws {
        let demo = try DemoLibrary.load()
        let groups = LibraryQuery.smartGroups(from: demo.games, definitions: demo.definitions)
        #expect(groups.count == SmartKind.allCases.count)
        #expect(groups.prefix(3).map(\.kind) == [.ownedOn, .playingOn, .status])
        let statuses = try #require(groups.first { $0.kind == .status })
        #expect(!statuses.items.isEmpty)
        let genres = try #require(groups.first { $0.kind == .genre })
        #expect(!genres.items.isEmpty)
    }

    @Test("Smart Owned on follows store ownership; Playing on counts only devices the user picked")
    func ownedOnVersusPlayingOn() throws {
        let definitions = LibraryDefinitions(
            devices: [
                GamingDevice(id: "steam-deck-oled", name: "Steam Deck OLED", symbolName: "gamecontroller"),
                GamingDevice(id: "ps5", name: "PS5", symbolName: "tv")
            ]
        )

        // Steam sync still adds the Steam Deck as an import hint, without an active device.
        let merged = SteamLibraryMerger.mergeOwnedGames(
            [SteamOwnedGame(appID: 1145360, name: "Hades", playtimeMinutes: 120)],
            into: [],
            defaultStatusID: "backlog",
            definitions: definitions
        )
        let hades = try #require(merged.games.first)
        #expect(hades.personal.installedDeviceIDs == ["steam-deck-oled"])
        #expect(hades.playingDeviceIDs.isEmpty)

        // Owned on Steam and PS5, picked PS5 in "Playing on" (user picks set the active device).
        let cyberpunk = Game(
            title: "Cyberpunk 2077",
            summary: "",
            personal: PersonalData(
                statusID: "paused",
                activeDeviceID: "ps5",
                installedDeviceIDs: ["ps5"],
                platformCopies: [
                    .steam: PlatformCopy(state: .owned, source: .steamSync),
                    .ps5: PlatformCopy(state: .owned, source: .psnImport)
                ]
            ),
            steam: SteamMetadata(appID: 1091500)
        )
        // Wishlisted games stay out of both groups.
        let wishlisted = Game(
            title: "Silksong",
            summary: "",
            personal: PersonalData(statusID: "wishlist"),
            steam: SteamMetadata(appID: 1030300, wishlist: WishlistEntry(priority: 1))
        )

        let groups = LibraryQuery.smartGroups(from: [hades, cyberpunk, wishlisted], definitions: definitions)

        let owned = try #require(groups.first { $0.kind == .ownedOn })
        let ownedCounts = Dictionary(uniqueKeysWithValues: owned.items.compactMap { item -> (StorePlatform, Int)? in
            if case .ownedOn(let platform) = item.rule { return (platform, item.count) }
            return nil
        })
        #expect(ownedCounts == [.steam: 2, .ps5: 1])

        let playing = try #require(groups.first { $0.kind == .playingOn })
        let playingCounts = Dictionary(uniqueKeysWithValues: playing.items.compactMap { item -> (String, Int)? in
            if case .playingOn(let id, _) = item.rule { return (id, item.count) }
            return nil
        })
        #expect(playingCounts == ["ps5": 1])

        // The broad device rule (filters, iOS) still maps owned Steam games to the Deck.
        #expect(SmartRule.device(id: "steam-deck-oled", name: "Steam Deck OLED").matches(hades))
    }
}
