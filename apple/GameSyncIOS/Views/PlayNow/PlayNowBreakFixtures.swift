import Foundation
import GameSyncCore

#if DEBUG
/// Dev-only data boundary switch for `/break-ui` stress testing.
/// Changes data at the source — never mutates component markup to fake breaks.
enum PlayNowDataMode: String, CaseIterable, Identifiable {
    case demo
    case worstCase
    case one
    case empty

    var id: String { rawValue }

    var label: String {
        switch self {
        case .demo: "Demo"
        case .worstCase: "Worst"
        case .one: "One"
        case .empty: "Empty"
        }
    }
}

enum PlayNowBreakFixtures {
    static let worstDevices: [GamingDevice] = [
        GamingDevice(id: "switch-dock", name: "Nintendo Switch 2 (Living Room Dock + Pro Controller)", symbolName: "dpad"),
        GamingDevice(id: "deck-oled", name: "Steam Deck OLED 1TB Limited Edition", symbolName: "gamecontroller"),
        GamingDevice(id: "ps5-pro", name: "PlayStation 5 Pro (Bedroom 4K TV)", symbolName: "tv"),
        GamingDevice(id: "pc", name: "PC", symbolName: "desktopcomputer"),
        GamingDevice(id: "ally", name: "ASUS ROG Ally X", symbolName: "gamecontroller"),
        GamingDevice(id: "pocket", name: "Analogue Pocket", symbolName: "rectangle.portrait"),
        GamingDevice(id: "cloud", name: "☁️ GeForce NOW Ultimate", symbolName: "cloud"),
        GamingDevice(id: "mbp", name: "MacBook Pro 16-inch", symbolName: "laptopcomputer")
    ]

    static let worstDefinitions = LibraryDefinitions(
        name: "Stress Test Library",
        defaultStatusID: "long-playing",
        statuses: [
            StatusDefinition(id: "long-playing", name: "Currently Playing (Second Playthrough)", recommendable: true, tintName: "green"),
            StatusDefinition(id: "on", name: "On", recommendable: true, tintName: "blue"),
            StatusDefinition(id: "backlog", name: "On shelf", recommendable: true, tintName: "secondary")
        ],
        collections: [],
        devices: worstDevices
    )

    static let worstGames: [Game] = [
        Game(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "NieR:Automata™ Become as Gods Edition — Game of the YoRHa [Director's Cut]",
            summary: "A realistic maximum-length storefront title with missing cover artwork and a long device name.",
            coverResource: nil,
            personal: PersonalData(
                statusID: "long-playing",
                rating: 9,
                favorite: true,
                tags: ["JRPG", "Action", "Story"],
                activeDeviceID: "switch-dock",
                installedDeviceIDs: ["switch-dock", "deck-oled", "ps5-pro"]
            ),
            steam: SteamMetadata(appID: 524220, playtimeMinutes: 77_040), // 1,284 hours
            playNowProfile: PlayNowProfile(
                mechanicalEffort: .low,
                cognitiveEffort: .low,
                narrativeEffort: .low,
                onboardingEffort: .low,
                stopping: .flexible,
                minSessionMinutes: 15,
                idealSessionMinutes: 30,
                setupMinutes: 1,
                activities: PlayActivity.allCases
            )
        ),
        Game(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Đặng Thị Ngọc Hân's Super Ultra Hyper Turbo Championship Edition EX + α",
            summary: "Stacked Vietnamese diacritics and symbols with a short 2-letter device name.",
            coverResource: "covers/1145360.jpg",
            personal: PersonalData(
                statusID: "long-playing",
                rating: 10,
                favorite: true,
                activeDeviceID: "pc",
                installedDeviceIDs: ["pc", "switch-dock"]
            ),
            steam: SteamMetadata(appID: 1145360, playtimeMinutes: 1830),
            playNowProfile: PlayNowProfile(
                mechanicalEffort: .low,
                cognitiveEffort: .low,
                narrativeEffort: .low,
                onboardingEffort: .low,
                stopping: .flexible,
                minSessionMinutes: 10,
                idealSessionMinutes: 25,
                setupMinutes: 1,
                activities: PlayActivity.allCases
            )
        ),
        Game(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            title: "Q",
            summary: "Single-letter title, unrated, no active device.",
            coverResource: "covers/2379780.jpg",
            personal: PersonalData(
                statusID: "on",
                rating: nil,
                favorite: false,
                activeDeviceID: nil,
                installedDeviceIDs: ["switch-dock"]
            ),
            steam: SteamMetadata(appID: 2379780, playtimeMinutes: 0),
            playNowProfile: PlayNowProfile(
                mechanicalEffort: .low,
                cognitiveEffort: .low,
                narrativeEffort: .low,
                onboardingEffort: .low,
                stopping: .flexible,
                minSessionMinutes: 5,
                idealSessionMinutes: 15,
                setupMinutes: 0,
                activities: PlayActivity.allCases,
                isRuleEstimate: true
            )
        )
    ]

    static func resolve(
        mode: PlayNowDataMode,
        store: IOSAppStore
    ) -> (definitions: LibraryDefinitions, selection: PlayNowSelection) {
        switch mode {
        case .demo:
            return (store.definitions, store.playNowSelection)

        case .worstCase:
            let selection = PlayNowSelector.select(
                from: worstGames,
                definitions: worstDefinitions,
                request: store.playNowRequest,
                limit: 3
            )
            return (worstDefinitions, selection)

        case .one:
            let single = Array(store.games.filter { !$0.isWishlisted && !$0.personal.hidden }.prefix(1))
            var relaxed = store.playNowRequest
            relaxed.timeBudget = .unlimited
            relaxed.energy = .high
            relaxed.brainDead = false
            relaxed.activity = nil
            relaxed.deviceID = nil
            let selection = PlayNowSelector.select(
                from: single,
                definitions: store.definitions,
                request: relaxed,
                limit: 3
            )
            return (store.definitions, selection)

        case .empty:
            let selection = PlayNowSelection(
                picks: [],
                rejections: [.time: 7, .brainDead: 3, .device: 2],
                permanentlyExcludedCount: 1
            )
            return (store.definitions, selection)
        }
    }
}
#endif
