import Foundation

public struct ImportReport: Hashable, Sendable {
    public let libraryName: String
    public let importedCount: Int
    public let updatedCount: Int
    public let skippedTombstones: Int
    public let copiedCovers: Int
    public let warnings: [String]

    public init(
        libraryName: String,
        importedCount: Int,
        updatedCount: Int,
        skippedTombstones: Int,
        copiedCovers: Int,
        warnings: [String]
    ) {
        self.libraryName = libraryName
        self.importedCount = importedCount
        self.updatedCount = updatedCount
        self.skippedTombstones = skippedTombstones
        self.copiedCovers = copiedCovers
        self.warnings = warnings
    }

    public var totalProcessed: Int {
        importedCount + updatedCount
    }
}

public enum LegacyImportError: Error, LocalizedError, Sendable {
    case invalidLibraryFolder(String)

    public var errorDescription: String? {
        switch self {
        case .invalidLibraryFolder(let message):
            "Selected folder is not a valid GameSync library: \(message)"
        }
    }
}

/// Read-only, idempotent importer for existing `GameSync.library` / `Steam.library` folders.
/// Never modifies or deletes files inside the source folder.
public enum LegacyLibraryImporter {
    /// Checks the standard macOS data directory used by the Rust desktop app.
    public static func defaultLegacyLibraryURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let candidate = appSupport
            .appendingPathComponent("app.GameSync.GameSync", isDirectory: true)
            .appendingPathComponent("Steam.library", isDirectory: true)
        let manifest = candidate.appendingPathComponent("library.json")
        return FileManager.default.fileExists(atPath: manifest.path) ? candidate : nil
    }

    /// Reads a legacy `*.library` folder and imports it into `database`, copying covers into `coversDirectory`.
    /// Repeated runs merge by Steam App ID or Game UUID without creating duplicates.
    public static func importLibrary(
        from sourceFolder: URL,
        into database: LibraryDatabase,
        coversDirectory: URL,
        replaceExistingSample: Bool = false
    ) throws -> ImportReport {
        let fm = FileManager.default
        let manifestURL = sourceFolder.appendingPathComponent("library.json")
        let gamesDirURL = sourceFolder.appendingPathComponent("games", isDirectory: true)

        guard fm.fileExists(atPath: manifestURL.path) else {
            throw LegacyImportError.invalidLibraryFolder("Missing library.json")
        }

        try fm.createDirectory(at: coversDirectory, withIntermediateDirectories: true)

        let decoder = JSONDecoder()
        let manifestData = try Data(contentsOf: manifestURL)
        let manifest = try decoder.decode(LegacyLibraryRevision.self, from: manifestData)

        let existingSnapshot = try database.loadSnapshot()
        let baseGames = replaceExistingSample ? [] : existingSnapshot.games

        // Map existing games for idempotent deduplication by game UUID or Steam App ID.
        var byID: [UUID: Game] = Dictionary(uniqueKeysWithValues: baseGames.map { ($0.id, $0) })
        var idBySteamAppID: [Int: UUID] = [:]
        for game in baseGames {
            if let appID = game.steam?.appID {
                idBySteamAppID[appID] = game.id
            }
        }

        // Merge definitions: preserve source statuses/collections while retaining any extra local ones.
        let importedStatuses: [StatusDefinition] = manifest.definitions.statuses.map { raw in
            StatusDefinition(
                id: raw.key,
                name: raw.label,
                recommendable: raw.recommendationEligible,
                tintName: defaultTint(for: raw.key)
            )
        }
        let importedCollections: [GameCollection] = manifest.definitions.collections
            .filter { !$0.archived }
            .map { GameCollection(id: $0.id, name: $0.name) }

        var mergedCollections = importedCollections
        if !replaceExistingSample {
            let importedIDs = Set(importedCollections.map(\.id))
            for local in existingSnapshot.definitions.collections where !importedIDs.contains(local.id) {
                mergedCollections.append(local)
            }
        }

        let definitions = LibraryDefinitions(
            name: manifest.definitions.name.isEmpty ? "My Library" : manifest.definitions.name,
            defaultStatusID: manifest.definitions.defaultStatus,
            statuses: importedStatuses.isEmpty ? StatusDefinition.defaults : importedStatuses,
            collections: mergedCollections
        )

        var importedCount = 0
        var updatedCount = 0
        var skippedTombstones = 0
        var copiedCovers = 0
        var warnings: [String] = []

        let gameFiles: [URL]
        if fm.fileExists(atPath: gamesDirURL.path) {
            gameFiles = try fm.contentsOfDirectory(at: gamesDirURL, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension.lowercased() == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        } else {
            gameFiles = []
        }

        let now = Date().timeIntervalSince1970

        for (index, fileURL) in gameFiles.enumerated() {
            do {
                let data = try Data(contentsOf: fileURL)
                let rev = try decoder.decode(LegacyGameRevision.self, from: data)
                if rev.deleted {
                    skippedTombstones += 1
                    continue
                }

                let existingMatchID: UUID? = byID[rev.gameID]?.id
                    ?? rev.game.steam.flatMap { idBySteamAppID[Int($0.appID)] }

                let targetID = existingMatchID ?? rev.gameID

                // Copy cover artwork if present (personal override takes precedence over Steam cover).
                let relativeCover = rev.game.personal.cover ?? rev.game.steam?.metadata?.cover
                var resolvedCoverResource: String? = byID[targetID]?.coverResource
                if let relativeCover, !relativeCover.isEmpty {
                    let sourceCoverURL = sourceFolder.appendingPathComponent(relativeCover)
                    if fm.fileExists(atPath: sourceCoverURL.path) {
                        let ext = sourceCoverURL.pathExtension.isEmpty ? "jpg" : sourceCoverURL.pathExtension
                        let targetFilename = "\(targetID.uuidString.lowercased()).\(ext)"
                        let destURL = coversDirectory.appendingPathComponent(targetFilename)
                        if !fm.fileExists(atPath: destURL.path) {
                            try fm.copyItem(at: sourceCoverURL, to: destURL)
                            copiedCovers += 1
                        }
                        resolvedCoverResource = "local:\(targetFilename)"
                    }
                }

                let summaryText = rev.game.personal.description
                    ?? rev.game.steam?.description
                    ?? ""

                let personal = PersonalData(
                    statusID: rev.game.personal.status,
                    rating: rev.game.personal.rating.map(Int.init),
                    favorite: rev.game.personal.favorite,
                    hidden: rev.game.personal.hidden,
                    tags: rev.game.personal.tags,
                    notes: rev.game.personal.notes,
                    collectionIDs: rev.game.personal.collections,
                    boardOrder: index
                )

                let steam: SteamMetadata? = rev.game.steam.map { s in
                    let daysAgo: Int? = s.lastPlayed.flatMap { ts in
                        guard ts > 0 else { return nil }
                        return max(0, Int((now - Double(ts)) / 86_400.0))
                    }
                    let wishlist: WishlistEntry? = s.wishlist.map { w in
                        WishlistEntry(priority: Int(w.priority), removed: w.removed)
                    }
                    return SteamMetadata(
                        appID: Int(s.appID),
                        genres: s.metadata?.genres ?? [],
                        storeTags: s.metadata?.tags ?? [],
                        playtimeMinutes: Int(s.playtimeMinutes),
                        platformPlaytime: PlatformPlaytime(
                            windows: Int(s.platformMinutes.windows),
                            mac: Int(s.platformMinutes.mac),
                            linux: Int(s.platformMinutes.linux),
                            deck: Int(s.platformMinutes.deck)
                        ),
                        lastPlayedDaysAgo: daysAgo,
                        wishlist: wishlist
                    )
                }

                let bestOn: BestOnAssessment? = rev.game.suitability.map { suit in
                    BestOnAssessment(
                        confidence: suit.confidence.map(Int.init),
                        steamDeck: SetupFit(
                            score: suit.steamDeck.score.map(Int.init),
                            reason: suit.steamDeck.reason,
                            blocker: suit.steamDeck.blocker
                        ),
                        pc: SetupFit(
                            score: suit.pc.score.map(Int.init),
                            reason: suit.pc.reason,
                            blocker: suit.pc.blocker
                        )
                    )
                }

                let imported = Game(
                    id: targetID,
                    title: rev.game.title,
                    summary: summaryText,
                    coverResource: resolvedCoverResource,
                    personal: personal,
                    steam: steam,
                    playNowProfile: byID[targetID]?.playNowProfile,
                    bestOn: bestOn ?? byID[targetID]?.bestOn
                )

                if existingMatchID != nil {
                    updatedCount += 1
                } else {
                    importedCount += 1
                }
                byID[targetID] = imported
                if let appID = steam?.appID {
                    idBySteamAppID[appID] = targetID
                }
            } catch {
                warnings.append("\(fileURL.lastPathComponent): \(error.localizedDescription)")
            }
        }

        let finalGames = Array(byID.values)
        if replaceExistingSample {
            try database.replaceLibrary(definitions: definitions, games: finalGames, markPersonalDirty: true)
        } else {
            try database.saveDefinitions(definitions)
            try database.upsertGames(finalGames, markPersonalDirty: true)
        }

        return ImportReport(
            libraryName: definitions.name,
            importedCount: importedCount,
            updatedCount: updatedCount,
            skippedTombstones: skippedTombstones,
            copiedCovers: copiedCovers,
            warnings: warnings
        )
    }

    private static func defaultTint(for key: String) -> String {
        switch key {
        case "playing": "green"
        case "wanted", "want-to-play": "blue"
        case "paused": "orange"
        case "completed": "purple"
        case "dropped": "red"
        default: "secondary"
        }
    }
}

// MARK: - Legacy JSON wire types (matches desktop/src/library.rs & records.rs)

private struct LegacyLibraryRevision: Decodable {
    let definitions: LegacyLibraryDefinitions
}

private struct LegacyLibraryDefinitions: Decodable {
    let name: String
    let defaultStatus: String
    let statuses: [LegacyStatusDefinition]
    let collections: [LegacyCollectionDefinition]

    enum CodingKeys: String, CodingKey {
        case name, statuses, collections
        case defaultStatus = "default_status"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        defaultStatus = try c.decode(String.self, forKey: .defaultStatus)
        statuses = try c.decodeIfPresent([LegacyStatusDefinition].self, forKey: .statuses) ?? []
        collections = try c.decodeIfPresent([LegacyCollectionDefinition].self, forKey: .collections) ?? []
    }
}

private struct LegacyStatusDefinition: Decodable {
    let key: String
    let label: String
    let recommendationEligible: Bool

    enum CodingKeys: String, CodingKey {
        case key, label
        case recommendationEligible = "recommendation_eligible"
    }
}

private struct LegacyCollectionDefinition: Decodable {
    let id: UUID
    let name: String
    let archived: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, archived
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
    }
}

private struct LegacyGameRevision: Decodable {
    let gameID: UUID
    let deleted: Bool
    let game: LegacyGameData

    enum CodingKeys: String, CodingKey {
        case deleted, game
        case gameID = "game_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gameID = try c.decode(UUID.self, forKey: .gameID)
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        game = try c.decode(LegacyGameData.self, forKey: .game)
    }
}

private struct LegacyGameData: Decodable {
    let title: String
    let steam: LegacySteamData?
    let personal: LegacyPersonalData
    let suitability: LegacySuitability?
}

private struct LegacySteamData: Decodable {
    let appID: UInt32
    let description: String?
    let playtimeMinutes: UInt32
    let lastPlayed: Int64?
    let platformMinutes: LegacyPlatformMinutes
    let wishlist: LegacyWishlistEntry?
    let metadata: LegacySteamMetadata?

    enum CodingKeys: String, CodingKey {
        case description, wishlist, metadata
        case appID = "app_id"
        case playtimeMinutes = "playtime_minutes"
        case lastPlayed = "last_played"
        case platformMinutes = "platform_minutes"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appID = try c.decode(UInt32.self, forKey: .appID)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        playtimeMinutes = try c.decodeIfPresent(UInt32.self, forKey: .playtimeMinutes) ?? 0
        lastPlayed = try c.decodeIfPresent(Int64.self, forKey: .lastPlayed)
        platformMinutes = try c.decodeIfPresent(LegacyPlatformMinutes.self, forKey: .platformMinutes) ?? LegacyPlatformMinutes()
        wishlist = try c.decodeIfPresent(LegacyWishlistEntry.self, forKey: .wishlist)
        metadata = try c.decodeIfPresent(LegacySteamMetadata.self, forKey: .metadata)
    }
}

private struct LegacyPlatformMinutes: Decodable {
    let windows: UInt32
    let mac: UInt32
    let linux: UInt32
    let deck: UInt32

    init(windows: UInt32 = 0, mac: UInt32 = 0, linux: UInt32 = 0, deck: UInt32 = 0) {
        self.windows = windows
        self.mac = mac
        self.linux = linux
        self.deck = deck
    }

    enum CodingKeys: String, CodingKey {
        case windows, mac, linux, deck
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        windows = try c.decodeIfPresent(UInt32.self, forKey: .windows) ?? 0
        mac = try c.decodeIfPresent(UInt32.self, forKey: .mac) ?? 0
        linux = try c.decodeIfPresent(UInt32.self, forKey: .linux) ?? 0
        deck = try c.decodeIfPresent(UInt32.self, forKey: .deck) ?? 0
    }
}

private struct LegacyWishlistEntry: Decodable {
    let priority: UInt32
    let removed: Bool

    enum CodingKeys: String, CodingKey {
        case priority, removed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        priority = try c.decodeIfPresent(UInt32.self, forKey: .priority) ?? 0
        removed = try c.decodeIfPresent(Bool.self, forKey: .removed) ?? false
    }
}

private struct LegacySteamMetadata: Decodable {
    let genres: [String]
    let tags: [String]
    let cover: String?

    enum CodingKeys: String, CodingKey {
        case genres, tags, cover
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
    }
}

private struct LegacyPersonalData: Decodable {
    let status: String
    let rating: UInt8?
    let favorite: Bool
    let hidden: Bool
    let collections: [UUID]
    let tags: [String]
    let notes: String
    let description: String?
    let cover: String?

    enum CodingKeys: String, CodingKey {
        case status, rating, favorite, hidden, collections, tags, notes, description, cover
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "backlog"
        rating = try c.decodeIfPresent(UInt8.self, forKey: .rating)
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        collections = try c.decodeIfPresent([UUID].self, forKey: .collections) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description)
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
    }
}

private struct LegacySuitability: Decodable {
    let confidence: UInt8?
    let steamDeck: LegacySetupFit
    let pc: LegacySetupFit

    enum CodingKeys: String, CodingKey {
        case confidence, pc
        case steamDeck = "steam_deck"
    }
}

private struct LegacySetupFit: Decodable {
    let score: UInt8?
    let reason: String
    let blocker: String?
}
