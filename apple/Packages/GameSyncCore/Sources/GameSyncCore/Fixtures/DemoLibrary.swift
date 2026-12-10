import Foundation

public struct LoadedDemoLibrary: Sendable {
    public let definitions: LibraryDefinitions
    public let games: [Game]

    public init(definitions: LibraryDefinitions, games: [Game]) {
        self.definitions = definitions
        self.games = games
    }
}

/// Loads the bundled sample games and cover metadata. Never touches personal user data.
public enum DemoLibrary {
    public static func load() throws -> LoadedDemoLibrary {
        guard let gamesURL = Bundle.module.url(forResource: "games", withExtension: "json", subdirectory: "Fixtures") else {
            throw DemoLibraryError.missingFixture("Fixtures/games.json")
        }

        let data = try Data(contentsOf: gamesURL)
        let rawGames = try JSONDecoder().decode([RawDemoGame].self, from: data)

        let bestOnByID = (try? loadBestOnMap()) ?? [:]
        let profilesByID = demoProfiles

        var collectionByName: [String: GameCollection] = [:]
        var collectionsOrder: [GameCollection] = []

        func collectionID(named name: String) -> UUID {
            if let existing = collectionByName[name] {
                return existing.id
            }
            let created = GameCollection(id: deterministicUUID(namespace: "collection", value: name), name: name)
            collectionByName[name] = created
            collectionsOrder.append(created)
            return created.id
        }

        var games: [Game] = []
        games.reserveCapacity(rawGames.count)

        for (index, raw) in rawGames.enumerated() {
            let statusID = normalizeStatusID(raw.status)
            let collectionIDs = (raw.sampleSteam?.collections ?? []).map { collectionID(named: $0) }

            let wishlist: WishlistEntry? = raw.sampleSteam?.wishlist.map { entry in
                WishlistEntry(
                    priority: entry.priority,
                    removed: entry.removed ?? false,
                    priceText: demoWishlistPrices[raw.id]?.price,
                    discountPercent: demoWishlistPrices[raw.id]?.discount
                )
            }

            let platform = PlatformPlaytime(
                windows: raw.sampleSteam?.platformMinutes?.windows ?? 0,
                mac: raw.sampleSteam?.platformMinutes?.mac ?? 0,
                linux: raw.sampleSteam?.platformMinutes?.linux ?? 0,
                deck: raw.sampleSteam?.platformMinutes?.deck ?? 0
            )

            let aboutDemo = demoAboutByID[raw.id]
            let steam = SteamMetadata(
                appID: raw.id,
                genres: raw.sampleSteam?.genres ?? [],
                storeTags: raw.sampleSteam?.tags ?? [],
                playtimeMinutes: raw.playtimeMinutes,
                platformPlaytime: platform,
                lastPlayedDaysAgo: raw.sampleSteam?.lastPlayedDaysAgo,
                wishlist: wishlist,
                releaseYear: aboutDemo?.releaseYear,
                categories: aboutDemo?.categories ?? ["Single-player"],
                developers: aboutDemo?.developers ?? [],
                publishers: aboutDemo?.publishers ?? [],
                screenshotURLs: aboutDemo?.screenshots ?? [],
                videos: aboutDemo?.videos ?? [],
                criticSummary: aboutDemo?.critic
            )

            let demoDevice = demoDevicesByID[raw.id]
            let demoCopies = demoPlatformCopiesByID[raw.id] ?? [
                .steam: PlatformCopy(
                    state: (wishlist != nil && !(wishlist?.removed ?? false)) ? .available : .owned,
                    format: (wishlist != nil && !(wishlist?.removed ?? false)) ? nil : .digital,
                    source: .steamSync,
                    externalID: String(raw.id),
                    playtimeMinutes: raw.playtimeMinutes > 0 ? raw.playtimeMinutes : nil
                )
            ]
            let personal = PersonalData(
                statusID: statusID,
                rating: raw.rating,
                favorite: raw.favorite,
                hidden: false,
                tags: raw.tags,
                notes: "",
                collectionIDs: collectionIDs,
                boardOrder: index,
                activeDeviceID: demoDevice?.active,
                installedDeviceIDs: demoDevice?.installed ?? [],
                platformCopies: demoCopies
            )

            games.append(
                Game(
                    id: deterministicUUID(namespace: "demo-game", value: String(raw.id)),
                    title: raw.title,
                    summary: raw.description,
                    coverResource: raw.cover,
                    personal: personal,
                    steam: steam,
                    playNowProfile: profilesByID[raw.id],
                    bestOn: bestOnByID[raw.id]
                )
            )
        }

        let definitions = LibraryDefinitions(
            name: "Sample Library",
            defaultStatusID: "backlog",
            statuses: StatusDefinition.defaults,
            collections: collectionsOrder
        )

        return LoadedDemoLibrary(definitions: definitions, games: games)
    }

    public static func coverURL(for resource: String?) -> URL? {
        guard let resource else { return nil }
        let fileName = (resource as NSString).lastPathComponent
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        guard !base.isEmpty else { return nil }
        return Bundle.module.url(
            forResource: base,
            withExtension: ext.isEmpty ? nil : ext,
            subdirectory: "Fixtures/covers"
        )
    }

    private static func loadBestOnMap() throws -> [Int: BestOnAssessment] {
        guard let url = Bundle.module.url(forResource: "best-on", withExtension: "json", subdirectory: "Fixtures") else {
            return [:]
        }
        let data = try Data(contentsOf: url)
        let entries = try JSONDecoder().decode([RawBestOnEntry].self, from: data)
        return Dictionary(uniqueKeysWithValues: entries.map { entry in
            (
                entry.id,
                BestOnAssessment(
                    confidence: entry.confidence,
                    steamDeck: SetupFit(
                        score: entry.steamDeck.score,
                        reason: entry.steamDeck.reason,
                        blocker: entry.steamDeck.blocker
                    ),
                    pc: SetupFit(
                        score: entry.pc.score,
                        reason: entry.pc.reason,
                        blocker: entry.pc.blocker
                    )
                )
            )
        })
    }

    private static func normalizeStatusID(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
    }

    /// Stable UUID generation for bundled demo records so selections persist across reloads.
    private static func deterministicUUID(namespace: String, value: String) -> UUID {
        let input = "\(namespace):\(value)"
        var h1: UInt64 = 0xcbf29ce484222325
        var h2: UInt64 = 0x84222325cbf29ce4
        for byte in input.utf8 {
            h1 ^= UInt64(byte)
            h1 &*= 0x100000001b3
            h2 &*= 0x100000001b3
            h2 ^= UInt64(byte)
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        withUnsafeBytes(of: h1.bigEndian) { bytes.replaceSubrange(0..<8, with: $0) }
        withUnsafeBytes(of: h2.bigEndian) { bytes.replaceSubrange(8..<16, with: $0) }
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private static let demoPlatformCopiesByID: [Int: [StorePlatform: PlatformCopy]] = [
        // Hades: owned on Steam + Switch, available on PS5
        1145360: [
            .steam: PlatformCopy(state: .owned, format: .digital, source: .steamSync, externalID: "1145360", playtimeMinutes: 1830),
            .nintendoSwitch: PlatformCopy(state: .owned, format: .digital, source: .switchImport),
            .ps5: PlatformCopy(state: .available, source: .manual)
        ],
        // Stardew Valley: owned on Steam + Switch
        413150: [
            .steam: PlatformCopy(state: .owned, format: .digital, source: .steamSync, externalID: "413150", playtimeMinutes: 4200),
            .nintendoSwitch: PlatformCopy(state: .owned, format: .digital, source: .switchImport),
            .ps5: PlatformCopy(state: .available, source: .manual)
        ],
        // Balatro: owned on Steam + Switch, available on PS5
        2379780: [
            .steam: PlatformCopy(state: .owned, format: .digital, source: .steamSync, externalID: "2379780", playtimeMinutes: 980),
            .nintendoSwitch: PlatformCopy(state: .owned, format: .digital, source: .switchImport),
            .ps5: PlatformCopy(state: .available, source: .manual)
        ],
        // Hollow Knight: owned on Steam, available on Switch + PS5
        367520: [
            .steam: PlatformCopy(state: .owned, format: .digital, source: .steamSync, externalID: "367520", playtimeMinutes: 1240),
            .nintendoSwitch: PlatformCopy(state: .available, source: .manual),
            .ps5: PlatformCopy(state: .available, source: .manual)
        ],
        // Elden Ring: owned on PS5, available on Steam
        1245620: [
            .steam: PlatformCopy(state: .available, source: .manual),
            .ps5: PlatformCopy(state: .owned, format: .physical, source: .psnImport, playtimeMinutes: 360)
        ],
        // Cyberpunk 2077: owned on Steam, available on PS5
        1091500: [
            .steam: PlatformCopy(state: .owned, format: .digital, source: .steamSync, externalID: "1091500"),
            .ps5: PlatformCopy(state: .available, source: .manual)
        ],
        // Outer Wilds (Wishlist): available everywhere
        753640: [
            .steam: PlatformCopy(state: .available, source: .steamSync, externalID: "753640"),
            .nintendoSwitch: PlatformCopy(state: .available, source: .manual),
            .ps5: PlatformCopy(state: .available, source: .manual)
        ],
        // Hogwarts Legacy (Wishlist): available everywhere
        990080: [
            .steam: PlatformCopy(state: .available, source: .steamSync, externalID: "990080"),
            .nintendoSwitch: PlatformCopy(state: .available, source: .manual),
            .ps5: PlatformCopy(state: .available, source: .manual)
        ]
    ]

    private struct DemoAboutInfo {
        let releaseYear: String
        let developers: [String]
        let publishers: [String]
        let categories: [String]
        let critic: CriticReviewSummary
        let screenshots: [String]
        let videos: [GameMediaVideo]
    }

    private static let demoAboutByID: [Int: DemoAboutInfo] = [
        1145360: DemoAboutInfo(
            releaseYear: "2020",
            developers: ["Supergiant Games"],
            publishers: ["Supergiant Games"],
            categories: ["Single-player", "Controller"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 94, recommendPercent: 98, url: "https://opencritic.com/game/10181/hades"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1145360/ss_8a9f0953e8a014bd3df2789c2835cb787cd3764d.600x338.jpg",
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1145360/ss_c0fed447426b69981cf1721756e753698015afab.600x338.jpg",
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1145360/ss_217b70678a2eea71a974fba1a4cd8baa660581bb.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "hades-launch",
                    title: "Hades v1.0 Launch Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1145360/header.jpg",
                    videoURL: "https://store.steampowered.com/app/1145360/Hades/"
                )
            ]
        ),
        413150: DemoAboutInfo(
            releaseYear: "2016",
            developers: ["ConcernedApe"],
            publishers: ["ConcernedApe"],
            categories: ["Single-player", "Co-op"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 89, recommendPercent: 96, url: "https://opencritic.com/game/2402/stardew-valley"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/413150/ss_b887651a93b0525739049eb4194f633de2df75be.600x338.jpg",
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/413150/ss_4fa0866709ede3753fdf2745349b528d5e8c4054.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "stardew-trailer",
                    title: "Stardew Valley Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/413150/header.jpg",
                    videoURL: "https://store.steampowered.com/app/413150/Stardew_Valley/"
                )
            ]
        ),
        2379780: DemoAboutInfo(
            releaseYear: "2024",
            developers: ["LocalThunk"],
            publishers: ["Playstack"],
            categories: ["Single-player", "Controller"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 92, recommendPercent: 98, url: "https://opencritic.com/game/16341/balatro"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/2379780/ss_4a48b2d5a4f788922638b6b6476d92f2950e7366.600x338.jpg",
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/2379780/ss_8042a37d2b57005f0f98817d57b249e8cf25343f.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "balatro-launch",
                    title: "Balatro Launch Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/2379780/header.jpg",
                    videoURL: "https://store.steampowered.com/app/2379780/Balatro/"
                )
            ]
        ),
        367520: DemoAboutInfo(
            releaseYear: "2017",
            developers: ["Team Cherry"],
            publishers: ["Team Cherry"],
            categories: ["Single-player", "Controller"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 90, recommendPercent: 97, url: "https://opencritic.com/game/4002/hollow-knight"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/367520/ss_5384f9f8b96a0b9934b2bc35a4058376211636d2.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "hk-trailer",
                    title: "Hollow Knight Release Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/367520/header.jpg",
                    videoURL: "https://store.steampowered.com/app/367520/Hollow_Knight/"
                )
            ]
        ),
        1055540: DemoAboutInfo(
            releaseYear: "2019",
            developers: ["adamgryu"],
            publishers: ["adamgryu"],
            categories: ["Single-player", "Controller"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 85, recommendPercent: 96, url: "https://opencritic.com/game/8025/a-short-hike"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1055540/ss_d9503d5e9414925107b799a1e307d5bc75d72840.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "shorthike-trailer",
                    title: "A Short Hike Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1055540/header.jpg",
                    videoURL: "https://store.steampowered.com/app/1055540/A_Short_Hike/"
                )
            ]
        ),
        646570: DemoAboutInfo(
            releaseYear: "2019",
            developers: ["Mega Crit"],
            publishers: ["Mega Crit"],
            categories: ["Single-player"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 89, recommendPercent: 95, url: "https://opencritic.com/game/7207/slay-the-spire"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/646570/ss_8900060a6d482068b7a531598878222176359858.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "sts-trailer",
                    title: "Slay the Spire Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/646570/header.jpg",
                    videoURL: "https://store.steampowered.com/app/646570/Slay_the_Spire/"
                )
            ]
        ),
        1245620: DemoAboutInfo(
            releaseYear: "2022",
            developers: ["FromSoftware"],
            publishers: ["Bandai Namco"],
            categories: ["Single-player", "Online Co-op"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 95, recommendPercent: 98, url: "https://opencritic.com/game/12090/elden-ring"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1245620/ss_e80a907c2c43337e53316c71555c3c3035a1343e.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "er-trailer",
                    title: "ELDEN RING Launch Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/1245620/header.jpg",
                    videoURL: "https://store.steampowered.com/app/1245620/ELDEN_RING/"
                )
            ]
        ),
        753640: DemoAboutInfo(
            releaseYear: "2020",
            developers: ["Mobius Digital"],
            publishers: ["Annapurna Interactive"],
            categories: ["Single-player", "Controller"],
            critic: CriticReviewSummary(sourceName: "OpenCritic", score: 86, recommendPercent: 94, url: "https://opencritic.com/game/7815/outer-wilds"),
            screenshots: [
                "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/753640/ss_e7b1154865319f89e40504427858b29b8e110644.600x338.jpg"
            ],
            videos: [
                GameMediaVideo(
                    id: "ow-trailer",
                    title: "Outer Wilds Trailer",
                    thumbnailURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/753640/header.jpg",
                    videoURL: "https://store.steampowered.com/app/753640/Outer_Wilds/"
                )
            ]
        )
    ]

    private static let demoWishlistPrices: [Int: (price: String, discount: Int?)] = [
        753640: ("$14.99", 40),
        990080: ("$29.99", 50)
    ]

    private static let demoDevicesByID: [Int: (active: String?, installed: [String])] = [
        1145360: ("steam-deck", ["steam-deck", "mac"]),
        413150: ("switch-2", ["switch-2", "steam-deck"]),
        2379780: ("steam-deck", ["steam-deck", "switch-2"]),
        1091500: ("ps5", ["ps5"]),
        367520: (nil, ["steam-deck", "switch-2"]),
        646570: (nil, ["steam-deck", "mac"]),
        1055540: (nil, ["switch-2"]),
        1245620: (nil, ["ps5"])
    ]

    private static let demoProfiles: [Int: PlayNowProfile] = [
        1145360: PlayNowProfile(mechanicalEffort: .medium, cognitiveEffort: .low, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 20, idealSessionMinutes: 35, setupMinutes: 2, activities: [.runs]),
        413150: PlayNowProfile(mechanicalEffort: .low, cognitiveEffort: .medium, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 15, idealSessionMinutes: 30, setupMinutes: 2, activities: [.explore]),
        367520: PlayNowProfile(mechanicalEffort: .high, cognitiveEffort: .medium, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 25, idealSessionMinutes: 60, setupMinutes: 2, activities: [.explore, .weird]),
        620: PlayNowProfile(mechanicalEffort: .medium, cognitiveEffort: .high, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 15, idealSessionMinutes: 30, setupMinutes: 2, activities: [.weird, .multiplayer]),
        1091500: PlayNowProfile(mechanicalEffort: .medium, cognitiveEffort: .high, narrativeEffort: .high, onboardingEffort: .low, minSessionMinutes: 45, idealSessionMinutes: 90, setupMinutes: 4, activities: [.shoot, .drive, .explore]),
        990080: PlayNowProfile(mechanicalEffort: .medium, cognitiveEffort: .medium, narrativeEffort: .medium, onboardingEffort: .high, minSessionMinutes: 30, idealSessionMinutes: 60, setupMinutes: 4, activities: [.fly, .explore]),
        646570: PlayNowProfile(mechanicalEffort: .low, cognitiveEffort: .high, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 10, idealSessionMinutes: 45, setupMinutes: 1, activities: [.cards, .runs]),
        753640: PlayNowProfile(mechanicalEffort: .medium, cognitiveEffort: .high, narrativeEffort: .high, onboardingEffort: .medium, minSessionMinutes: 22, idealSessionMinutes: 50, setupMinutes: 3, activities: [.fly, .explore, .weird]),
        2379780: PlayNowProfile(mechanicalEffort: .low, cognitiveEffort: .medium, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 10, idealSessionMinutes: 30, setupMinutes: 1, activities: [.cards, .runs, .weird]),
        1055540: PlayNowProfile(mechanicalEffort: .low, cognitiveEffort: .low, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 10, idealSessionMinutes: 25, setupMinutes: 1, activities: [.explore]),
        632360: PlayNowProfile(mechanicalEffort: .high, cognitiveEffort: .medium, narrativeEffort: .low, onboardingEffort: .low, minSessionMinutes: 35, idealSessionMinutes: 60, setupMinutes: 2, activities: [.runs, .shoot, .multiplayer]),
        1245620: PlayNowProfile(mechanicalEffort: .high, cognitiveEffort: .high, narrativeEffort: .medium, onboardingEffort: .high, minSessionMinutes: 40, idealSessionMinutes: 90, setupMinutes: 3, activities: [.explore, .weird])
    ]
}

public enum DemoLibraryError: Error, LocalizedError, Sendable {
    case missingFixture(String)

    public var errorDescription: String? {
        switch self {
        case .missingFixture(let path):
            "Missing bundled demo fixture: \(path)"
        }
    }
}

private struct RawDemoGame: Decodable {
    let id: Int
    let title: String
    let description: String
    let status: String
    let rating: Int?
    let tags: [String]
    let playtimeMinutes: Int
    let favorite: Bool
    let cover: String
    let sampleSteam: RawSampleSteam?

    enum CodingKeys: String, CodingKey {
        case id, title, description, status, rating, tags, favorite, cover
        case playtimeMinutes = "playtime_minutes"
        case sampleSteam = "sample_steam"
    }
}

private struct RawSampleSteam: Decodable {
    let genres: [String]?
    let tags: [String]?
    let platformMinutes: RawPlatformMinutes?
    let lastPlayedDaysAgo: Int?
    let collections: [String]?
    let wishlist: RawWishlist?

    enum CodingKeys: String, CodingKey {
        case genres, tags, collections, wishlist
        case platformMinutes = "platform_minutes"
        case lastPlayedDaysAgo = "last_played_days_ago"
    }
}

private struct RawPlatformMinutes: Decodable {
    let windows: Int?
    let mac: Int?
    let linux: Int?
    let deck: Int?
}

private struct RawWishlist: Decodable {
    let priority: Int
    let removed: Bool?
}

private struct RawBestOnEntry: Decodable {
    let id: Int
    let confidence: Int?
    let steamDeck: RawSetupFit
    let pc: RawSetupFit

    enum CodingKeys: String, CodingKey {
        case id, confidence, pc
        case steamDeck = "steam_deck"
    }
}

private struct RawSetupFit: Decodable {
    let score: Int?
    let reason: String
    let blocker: String?
}
