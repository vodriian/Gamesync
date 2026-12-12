import Foundation
import Testing
@testable import GameSyncCore

@Suite("Integrations: Steam and AI Validation")
struct IntegrationsTests {
    @Test("Steam App ID parser extracts IDs from URLs and raw strings")
    func parseSteamAppID() {
        #expect(SteamClient.parseAppID(from: "1145360") == 1145360)
        #expect(SteamClient.parseAppID(from: "https://store.steampowered.com/app/1145360/Hades/") == 1145360)
        #expect(SteamClient.parseAppID(from: "https://store.steampowered.com/app/2379780?snr=1_5") == 2379780)
        #expect(SteamClient.parseAppID(from: "not-a-game") == nil)
        #expect(SteamClient.parseAppID(from: "0") == nil)
    }

    @Test("Steam merge preserves all personal edits and never infers status from playtime")
    func steamMergePreservesPersonalData() throws {
        let existing = Game(
            title: "Hades",
            summary: "Escape the underworld.",
            personal: PersonalData(
                statusID: "paused",
                rating: 10,
                favorite: true,
                tags: ["Cozy", "Keep"],
                notes: "Personal note must survive",
                activeDeviceID: "steam-deck"
            ),
            steam: SteamMetadata(appID: 1145360, playtimeMinutes: 120)
        )

        let incoming = [
            SteamOwnedGame(appID: 1145360, name: "Hades", playtimeMinutes: 2400),
            SteamOwnedGame(appID: 504230, name: "Celeste", playtimeMinutes: 600)
        ]

        let merged = SteamLibraryMerger.mergeOwnedGames(
            incoming,
            into: [existing],
            defaultStatusID: "backlog"
        )

        #expect(merged.addedCount == 1)
        #expect(merged.updatedCount == 1)

        let hades = try #require(merged.games.first { $0.steam?.appID == 1145360 })
        #expect(hades.playtimeMinutes == 2400)
        #expect(hades.personal.statusID == "paused")
        #expect(hades.personal.rating == 10)
        #expect(hades.personal.favorite == true)
        #expect(hades.personal.notes == "Personal note must survive")
        #expect(hades.personal.activeDeviceID == "steam-deck")

        // New game with 600m playtime still starts in defaultStatusID ("backlog"), never auto-marked Playing/Completed.
        let celeste = try #require(merged.games.first { $0.steam?.appID == 504230 })
        #expect(celeste.personal.statusID == "backlog")
        #expect(celeste.playtimeMinutes == 600)
    }

    @Test("Purchasing a wishlisted game clears wishlist state without duplicating")
    func purchaseClearsWishlist() throws {
        let wishlisted = Game(
            title: "Outer Wilds",
            summary: "",
            steam: SteamMetadata(
                appID: 753640,
                wishlist: WishlistEntry(priority: 1, removed: false, priceText: "$14.99", discountPercent: 40)
            )
        )

        let merged = SteamLibraryMerger.mergeOwnedGames(
            [SteamOwnedGame(appID: 753640, name: "Outer Wilds", playtimeMinutes: 15)],
            into: [wishlisted],
            defaultStatusID: "backlog"
        )

        #expect(merged.games.count == 1)
        #expect(merged.games[0].isWishlisted == false)
        #expect(merged.games[0].playtimeMinutes == 15)
    }

    @Test("Deleted Steam games stay skipped on sync unless readdDeletedGames is enabled")
    func deletedSteamTombstones() throws {
        let incoming = [
            SteamOwnedGame(appID: 1145360, name: "Hades", playtimeMinutes: 300),
            SteamOwnedGame(appID: 504230, name: "Celeste", playtimeMinutes: 120)
        ]

        let skipped = SteamLibraryMerger.mergeOwnedGames(
            incoming,
            into: [],
            defaultStatusID: "backlog",
            deletedSteamAppIDs: [1145360],
            readdDeletedGames: false
        )
        #expect(skipped.games.count == 1)
        #expect(skipped.games[0].title == "Celeste")
        #expect(skipped.skippedDeletedCount == 1)

        let wishSkipped = SteamLibraryMerger.mergeWishlist(
            [SteamWishlistItem(appID: 1145360, priority: 1)],
            into: [],
            deletedSteamAppIDs: [1145360],
            readdDeletedGames: false
        )
        #expect(wishSkipped.games.isEmpty)
        #expect(wishSkipped.skippedDeletedCount == 1)

        let readded = SteamLibraryMerger.mergeOwnedGames(
            incoming,
            into: [],
            defaultStatusID: "backlog",
            deletedSteamAppIDs: [1145360],
            readdDeletedGames: true
        )
        #expect(readded.games.count == 2)
        #expect(readded.skippedDeletedCount == 0)
    }

    @Test("AI profile validator accepts valid profiles and rejects unknown IDs or invalid ranges")
    func aiProfileValidation() throws {
        let validID = UUID()
        let unknownID = UUID()
        let badRangeID = UUID()

        let rawResponse = """
        ```json
        {
          "games": [
            {
              "game_id": "\(validID.uuidString)",
              "mechanical_effort": "low",
              "cognitive_effort": "low",
              "narrative_effort": "low",
              "onboarding_effort": "low",
              "stopping": "flexible",
              "min_session_minutes": 10,
              "ideal_session_minutes": 25,
              "setup_minutes": 1,
              "activities": ["explore", "invalid_activity"]
            },
            {
              "game_id": "\(unknownID.uuidString)",
              "mechanical_effort": "low",
              "cognitive_effort": "low",
              "narrative_effort": "low",
              "onboarding_effort": "low",
              "stopping": "flexible",
              "min_session_minutes": 10,
              "ideal_session_minutes": 25,
              "setup_minutes": 1,
              "activities": ["runs"]
            },
            {
              "game_id": "\(badRangeID.uuidString)",
              "mechanical_effort": "low",
              "cognitive_effort": "low",
              "narrative_effort": "low",
              "onboarding_effort": "low",
              "stopping": "flexible",
              "min_session_minutes": 60,
              "ideal_session_minutes": 20,
              "setup_minutes": 2,
              "activities": ["runs"]
            }
          ]
        }
        ```
        """

        let result = AIProfileValidator.parseAndValidate(
            rawText: rawResponse,
            allowedGameIDs: [validID, badRangeID]
        )

        #expect(result.profilesByGameID.count == 1)
        #expect(result.rejectedCount == 2)
        let profile = try #require(result.profilesByGameID[validID])
        #expect(profile.minSessionMinutes == 10)
        #expect(profile.idealSessionMinutes == 25)
        #expect(profile.activities == [.explore])
        #expect(profile.isBrainDeadFriendly == true)
    }

    @Test("Ollama local endpoint appends /v1 and rejects non-HTTP schemes")
    func ollamaEndpointResolution() throws {
        let ollama = try #require(AIProviderDescriptor.provider(id: "ollama"))
        let config = AIConnectionConfig(provider: ollama, model: "llama3.2", apiKey: nil, localEndpoint: "http://localhost:11434/")
        #expect(try config.resolvedBaseURL().absoluteString == "http://localhost:11434/v1")

        let badConfig = AIConnectionConfig(provider: ollama, model: "llama3.2", apiKey: nil, localEndpoint: "file:///etc/passwd")
        #expect(throws: AIClientError.self) {
            _ = try badConfig.resolvedBaseURL()
        }
    }

    @Test("Steam Store Browse batch parser resolves wishlist placeholder titles, prices, and hashed cover URLs")
    func steamStoreBrowseResolvesWishlistPlaceholders() throws {
        let merged = SteamLibraryMerger.mergeWishlist(
            [SteamWishlistItem(appID: 388880, priority: 1)],
            into: []
        )
        var wishGame = try #require(merged.games.first)
        #expect(wishGame.hasPlaceholderTitle)
        #expect(wishGame.personal.statusID == "wishlist")

        let browseJSON = """
        {
          "response": {
            "store_items": [
              {
                "appid": 388880,
                "name": "Oxenfree",
                "assets": {
                  "asset_url_format": "steam/apps/388880/abc123/${FILENAME}",
                  "library_capsule_2x": "library_600x900_2x.jpg",
                  "header": "header.jpg"
                },
                "basic_info": {
                  "short_description": "A supernatural thriller about a group of friends who open a ghostly rift.",
                  "developers": [{"name": "Night School Studio"}]
                },
                "release": {
                  "steam_release_date": 1452816000
                },
                "best_purchase_option": {
                  "formatted_final_price": "₴225",
                  "discount_pct": 50
                }
              }
            ]
          }
        }
        """

        let parsed = try #require(SteamClient.parseStoreBrowseResponse(Data(browseJSON.utf8)))
        let details = try #require(parsed[388880])
        #expect(details.title == "Oxenfree")
        #expect(details.priceText == "₴225")
        #expect(details.discountPercent == 50)
        #expect(details.libraryCoverURL == "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/388880/abc123/library_600x900_2x.jpg")

        SteamLibraryMerger.applyStoreDetails(details, to: &wishGame)
        #expect(wishGame.title == "Oxenfree")
        #expect(!wishGame.hasPlaceholderTitle)
        #expect(wishGame.steam?.wishlist?.priceText == "₴225")
        #expect(wishGame.steam?.wishlist?.discountPercent == 50)
    }

    @Test("AI model list parser filters non-chat OpenAI models, strips Gemini prefixes, and sorts newest first")
    func aiModelListParsing() throws {
        let openAI = Data(#"{"data":[{"id":"gpt-old","created":100},{"id":"text-embedding-3-small","created":300},{"id":"gpt-new","created":200},{"id":"whisper-1","created":400}]}"#.utf8)
        #expect(AIClient.parseModelList(data: openAI, providerID: "openai").map(\.id) == ["gpt-new", "gpt-old"])

        let anthropic = Data(#"{"data":[{"id":"claude-a","display_name":"Claude A","created_at":"2025-01-01T00:00:00Z"},{"id":"claude-b","display_name":"Claude B","created_at":"2026-01-01T00:00:00Z"}]}"#.utf8)
        let claude = AIClient.parseModelList(data: anthropic, providerID: "claude")
        #expect(claude.map(\.id) == ["claude-b", "claude-a"])
        #expect(claude.first?.displayName == "Claude B")

        let gemini = Data(#"{"object":"list","data":[{"id":"models/gemini-2.5-flash"},{"id":"models/text-embedding-004"}]}"#.utf8)
        #expect(AIClient.parseModelList(data: gemini, providerID: "gemini").map(\.id) == ["gemini-2.5-flash"])

        #expect(AIClient.parseModelList(data: Data("not json".utf8), providerID: "openai").isEmpty)
    }

    @Test("AI error parser returns the provider's message instead of raw JSON")
    func aiErrorMessageParsing() {
        let openAI = Data(#"{"error":{"message":"Unsupported value: 'temperature'.","type":"invalid_request_error"}}"#.utf8)
        #expect(AIClient.errorMessage(from: openAI) == "Unsupported value: 'temperature'.")

        let gemini = Data(#"[{"error":{"code":400,"message":"API key not valid."}}]"#.utf8)
        #expect(AIClient.errorMessage(from: gemini) == "API key not valid.")

        let ollama = Data(#"{"error":"model 'x' not found"}"#.utf8)
        #expect(AIClient.errorMessage(from: ollama) == "model 'x' not found")

        #expect(AIClient.errorMessage(from: Data("Bad Gateway".utf8)) == "Bad Gateway")
        #expect(AIClient.errorMessage(from: Data()) == "Request rejected")
    }
}
