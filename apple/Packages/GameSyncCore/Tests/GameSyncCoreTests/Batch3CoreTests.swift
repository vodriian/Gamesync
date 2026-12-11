import Foundation
import Testing
@testable import GameSyncCore

@Suite("Play now, Best on, and Devices")
struct Batch3CoreTests {
    @Test("Best on recommendation follows blockers and 15-point margin rules")
    func bestOnRecommendationRules() {
        let deckWins = BestOnAssessment(
            confidence: 90,
            steamDeck: SetupFit(score: 92, reason: "Great on handheld"),
            pc: SetupFit(score: 75, reason: "Works on PC")
        )
        #expect(deckWins.recommendation == .steamDeck)

        let bothClose = BestOnAssessment(
            confidence: 90,
            steamDeck: SetupFit(score: 85, reason: "Great on Deck"),
            pc: SetupFit(score: 90, reason: "Great on PC")
        )
        #expect(bothClose.recommendation == .both)

        let deckBlocked = BestOnAssessment(
            confidence: 95,
            steamDeck: SetupFit(score: nil, reason: "Unsupported", blocker: "Anti-cheat"),
            pc: SetupFit(score: 88, reason: "Native desktop support")
        )
        #expect(deckBlocked.recommendation == .pc)

        let bothBlocked = BestOnAssessment(
            confidence: 95,
            steamDeck: SetupFit(score: nil, reason: "No", blocker: "Blocker A"),
            pc: SetupFit(score: nil, reason: "No", blocker: "Blocker B")
        )
        #expect(bothBlocked.recommendation == .needsReview)
    }

    @Test("Personal Best on override wins without altering underlying evidence")
    func personalBestOnOverride() throws {
        let demo = try DemoLibrary.load()
        var game = try #require(demo.games.first { $0.bestOn != nil })
        let automatic = game.bestOn?.recommendation
        game.personal.setupPreference = .steamDeck
        #expect(game.effectiveBestOn == .steamDeck)
        #expect(game.bestOn?.recommendation == automatic)
    }

    @Test("Play now reports actionable rejection reasons and honors device + manual overrides")
    func playNowRejectionsAndDeviceFilter() throws {
        let demo = try DemoLibrary.load()

        // Filter to Switch 2: only Switch 2 associated games should be returned.
        let switchSelection = PlayNowSelector.select(
            from: demo.games,
            definitions: demo.definitions,
            request: PlayNowRequest(timeBudget: .unlimited, energy: .high, deviceID: "switch-2"),
            limit: 10
        )
        #expect(!switchSelection.picks.isEmpty)
        for pick in switchSelection.picks {
            #expect(pick.game.matchesDevice(id: "switch-2", name: "Switch 2"))
        }
        #expect((switchSelection.rejections[.device] ?? 0) > 0)

        // Manual override makes a game eligible even when energy is low.
        var games = demo.games
        let idx = try #require(games.firstIndex { $0.title == "Hollow Knight" })
        games[idx].personal.playNowOverride = PlayNowProfile(
            mechanicalEffort: .low,
            cognitiveEffort: .low,
            narrativeEffort: .low,
            onboardingEffort: .low,
            stopping: .flexible,
            minSessionMinutes: 10,
            idealSessionMinutes: 20,
            setupMinutes: 1,
            activities: [.explore]
        )

        let brainDead = PlayNowSelector.select(
            from: games,
            definitions: demo.definitions,
            request: PlayNowRequest(timeBudget: .minutes15, energy: .low, brainDead: true),
            limit: 5
        )
        let hkPick = try #require(brainDead.picks.first { $0.game.title == "Hollow Knight" })
        #expect(hkPick.source == .manual)
    }

    @Test("Home summary groups active games by device")
    func homePlayingByDevice() throws {
        let demo = try DemoLibrary.load()
        let summary = LibraryQuery.homeSummary(from: demo.games, definitions: demo.definitions)
        #expect(summary.playingByDevice.contains { $0.device.id == "steam-deck" })
        #expect(summary.playingByDevice.contains { $0.device.id == "switch-2" })
    }
}
