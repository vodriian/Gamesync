import Foundation
import GameSyncCore
import Observation
import SwiftUI

enum IOSTab: Hashable {
    case home
    case playNow
    case library
    case settings
}

enum IOSAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct IOSPlaySession: Equatable {
    let gameID: UUID
    let gameTitle: String
    let startedAt: Date
    let targetMinutes: Int?

    func elapsedSeconds(at now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(startedAt)))
    }

    func formattedElapsed(at now: Date) -> String {
        let elapsed = elapsedSeconds(at: now)
        let m = elapsed / 60
        let s = elapsed % 60
        return "\(m):" + (s < 10 ? "0\(s)" : "\(s)")
    }

    func progress(at now: Date) -> Double? {
        guard let targetMinutes, targetMinutes > 0 else { return nil }
        return min(1.0, Double(elapsedSeconds(at: now)) / Double(targetMinutes * 60))
    }
}

struct IOSToast: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let detail: String?
    let isWarning: Bool
}

/// Shared iOS/iPadOS state backed by `GameSyncCore`'s SQLite WAL store, Steam/AI clients, and CloudKit sync.
@MainActor
@Observable
final class IOSAppStore {
    var definitions: LibraryDefinitions
    var games: [Game]

    var selectedTab: IOSTab = .playNow
    var activeScope: LibraryScope = .all
    var filter = LibraryFilter()
    var sort: SortField = .title { didSet { persistPreferencesIfReady() } }
    var sortDescending = false { didSet { persistPreferencesIfReady() } }
    var groupBy: GroupBy = .none { didSet { persistPreferencesIfReady() } }

    var appearanceMode: IOSAppearanceMode = .system { didSet { persistPreferencesIfReady() } }
    var reduceMotionOverride = false { didSet { persistPreferencesIfReady() } }
    var steamAccountInput = "" { didSet { persistPreferencesIfReady() } }
    var steamID64: String? { didSet { persistPreferencesIfReady() } }
    var storeCountry = "US" { didSet { persistPreferencesIfReady() } }
    var aiProviderID = "openai" { didSet { persistPreferencesIfReady() } }
    var aiModel = "gpt-4o-mini" { didSet { persistPreferencesIfReady() } }
    var aiLocalEndpoint = "http://localhost:11434" { didSet { persistPreferencesIfReady() } }
    var iCloudSyncEnabled = true {
        didSet {
            persistPreferencesIfReady()
            if !isHydrating { configureCloudSync() }
        }
    }
    var syncAPIKeysViaICloud = false { didSet { persistPreferencesIfReady() } }
    var readdDeletedSteamGamesOnSync = false { didSet { persistPreferencesIfReady() } }

    // Play now & sessions
    var playNowRequest = PlayNowRequest()
    var activeSession: IOSPlaySession?

    // Modals & status
    var openedGameID: UUID?
    var showAddGameSheet = false
    var showConflictReview = false
    var activeImportSource: IOSImportSource?
    var enrichingGameIDs: Set<UUID> = []
    private var attemptedMetadataGameIDs: Set<UUID> = []
    var isEnrichingLibrary = false
    var libraryEnrichmentProgress: String?
    var libraryEnrichmentFraction: Double = 0
    @ObservationIgnored private var libraryEnrichmentTask: Task<Void, Never>?
    var isSyncingSteam = false
    var lastSteamSyncMessage: String?
    var isAnalyzingAI = false
    var aiProgressMessage: String?
    var isSyncingCloud = false
    var cloudSyncAvailability: CloudSyncAvailability = .unsignedLocalBuild
    var lastCloudSyncAt: Date?
    var conflicts: [SyncConflict] = []
    var currentToast: IOSToast?

    @ObservationIgnored private var database: LibraryDatabase?
    @ObservationIgnored private var cloudCoordinator: CloudKitSyncCoordinator?
    @ObservationIgnored private var isHydrating = true

    init() {
        self.definitions = LibraryDefinitions()
        self.games = []

        do {
            try IOSStoragePaths.ensureDirectoriesExist()
            let db = try LibraryDatabase(path: IOSStoragePaths.databaseURL.path)
            self.database = db
            if let demo = try? DemoLibrary.load() {
                _ = try db.seedIfEmpty(definitions: demo.definitions, games: demo.games)
            }
            let snapshot = try db.loadSnapshot()
            apply(snapshot: snapshot)
            self.conflicts = (try? db.loadConflicts()) ?? []
        } catch {
            if let demo = try? DemoLibrary.load() {
                self.definitions = demo.definitions
                self.games = demo.games
            }
        }

        self.isHydrating = false
        #if DEBUG
        applyDebugLaunchArguments()
        #endif
        configureCloudSync()
    }

    // MARK: - Queries

    var homeSummary: HomeSummary {
        LibraryQuery.homeSummary(from: games, definitions: definitions)
    }

    var duplicateGroups: [DuplicateGroup] {
        LibraryDuplicateEngine.findDuplicates(
            in: games,
            dismissedKeys: definitions.dismissedDuplicateKeys
        )
    }

    func mergeDuplicateGroup(_ group: DuplicateGroup, keeping primaryID: UUID) {
        guard let primary = games.first(where: { $0.id == primaryID }) else { return }
        let duplicateIDs = group.games.map(\.id).filter { $0 != primaryID }
        let duplicateGames = duplicateIDs.compactMap { id in games.first(where: { $0.id == id }) }
        guard !duplicateGames.isEmpty else { return }

        let outcome = LibraryDuplicateEngine.merge(primary: primary, duplicates: duplicateGames)
        if let idx = games.firstIndex(where: { $0.id == primaryID }) {
            games[idx] = outcome.mergedGame
        }
        let removedSet = Set(outcome.removedGameIDs)
        games.removeAll { removedSet.contains($0.id) }

        try? database?.upsertGame(outcome.mergedGame, markPersonalDirty: true)
        for removedID in outcome.removedGameIDs {
            try? database?.deleteGame(id: removedID)
        }
        if !outcome.discardedSteamAppIDs.isEmpty {
            definitions.deletedSteamAppIDs.formUnion(outcome.discardedSteamAppIDs)
            try? database?.saveDefinitions(definitions)
        }
        cloudCoordinator?.schedulePushForDirtyRecords()
        showToast(title: "Merged duplicates", detail: outcome.mergedGame.title)
    }

    func dismissDuplicateGroup(_ group: DuplicateGroup) {
        definitions.dismissedDuplicateKeys.insert(group.id)
        try? database?.saveDefinitions(definitions)
        cloudCoordinator?.schedulePushForDirtyRecords()
        showToast(title: "Kept separate", detail: group.games.first?.title)
    }

    func resetDismissedDuplicates() {
        guard !definitions.dismissedDuplicateKeys.isEmpty else { return }
        definitions.dismissedDuplicateKeys.removeAll()
        try? database?.saveDefinitions(definitions)
        cloudCoordinator?.schedulePushForDirtyRecords()
    }

    var playNowSelection: PlayNowSelection {
        PlayNowSelector.select(from: games, definitions: definitions, request: playNowRequest, limit: 3)
    }

    var displayedGames: [Game] {
        LibraryQuery.filteredAndSorted(
            games: games,
            definitions: definitions,
            scope: activeScope,
            filter: filter,
            sort: sort,
            descending: sortDescending
        )
    }

    var groupedSections: [GameSection] {
        // Wishlist items share a single virtual status, so ignore status grouping in Wishlist scope.
        let effectiveGroup: GroupBy = (activeScope == .wishlist && groupBy == .status) ? .none : groupBy
        return LibraryQuery.sections(
            from: displayedGames,
            definitions: definitions,
            groupBy: effectiveGroup
        )
    }

    var openedGame: Game? {
        guard let openedGameID else { return nil }
        return games.first { $0.id == openedGameID }
    }

    var dirtyPersonalCount: Int {
        (try? database?.dirtyPersonalGameIDs().count) ?? 0
    }

    func game(id: UUID) -> Game? {
        games.first { $0.id == id }
    }

    func count(for scope: LibraryScope) -> Int {
        LibraryQuery.count(games: games, in: scope)
    }

    func statusName(for statusID: String) -> String {
        definitions.status(for: statusID)?.name ?? statusID.capitalized
    }

    func statusColor(for statusID: String) -> Color {
        switch definitions.status(for: statusID)?.tintName {
        case "green": .green
        case "blue": .blue
        case "orange": .orange
        case "purple": .purple
        case "red": .red
        default: .secondary
        }
    }

    func scopeTitle(for scope: LibraryScope) -> String {
        switch scope {
        case .all: "All games"
        case .favorites: "Favorites"
        case .wishlist: "Wishlist"
        case .hidden: "Hidden"
        case .collection(let id): definitions.collection(for: id)?.name ?? "Collection"
        case .smart(let rule): rule.label
        }
    }

    // MARK: - Personal edits

    func toggleFavorite(for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.favorite.toggle() }
    }

    func setStatus(_ statusID: String, for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.statusID = statusID }
    }

    func setRating(_ halfStars: Int?, for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.rating = halfStars }
    }

    func setNotes(_ notes: String, for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.notes = notes }
    }

    func setActiveDevice(_ deviceID: String?, for gameID: UUID) {
        mutateGame(id: gameID) { game in
            game.personal.activeDeviceID = deviceID
            if let deviceID, !game.personal.installedDeviceIDs.contains(deviceID) {
                game.personal.installedDeviceIDs.append(deviceID)
            }
        }
    }

    /// Toggles a device in the game's multi-device "Playing on" list while keeping `activeDeviceID` synced.
    func togglePlayingDevice(_ deviceID: String, for gameID: UUID) {
        mutateGame(id: gameID) { game in
            // Start from the user's picks only, so import hints (Steam Deck from
            // Steam sync) drop out once the user chooses devices themselves.
            var devices = Array(game.playingDeviceIDs)
            if let idx = devices.firstIndex(of: deviceID) {
                devices.remove(at: idx)
            } else {
                devices.append(deviceID)
            }
            let ordered = definitions.devices.map(\.id).filter { devices.contains($0) }
            game.personal.installedDeviceIDs = ordered
            if ordered.contains(deviceID) {
                game.personal.activeDeviceID = deviceID
            } else {
                game.personal.activeDeviceID = ordered.first
            }
        }
    }

    func enrichAboutMetadata(for gameID: UUID, silent: Bool = false) {
        guard !enrichingGameIDs.contains(gameID), let target = game(id: gameID) else { return }
        if silent {
            if target.about?.isCacheFresh == true || attemptedMetadataGameIDs.contains(gameID) {
                return
            }
        }
        attemptedMetadataGameIDs.insert(gameID)
        enrichingGameIDs.insert(gameID)
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let coversDir = IOSStoragePaths.coversDirectory

        Task {
            defer { enrichingGameIDs.remove(gameID) }
            do {
                let client = GameMetadataClient()
                let enriched = try await client.enrich(
                    game: target,
                    country: country,
                    rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
                    igdbClientID: igdbID.isEmpty ? nil : igdbID,
                    igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret
                )

                guard let idx = games.firstIndex(where: { $0.id == gameID }) else { return }
                var updated = games[idx]
                updated.about = enriched.about
                if updated.hasPlaceholderTitle, let resolvedTitle = enriched.resolvedTitle, !resolvedTitle.isEmpty {
                    updated.title = resolvedTitle
                }
                if updated.summary.isEmpty, let summary = enriched.about.summary {
                    updated.summary = summary
                }
                if updated.isWishlisted, updated.steam?.wishlist != nil {
                    if let price = enriched.priceText {
                        updated.steam?.wishlist?.priceText = price
                    }
                    if let discount = enriched.discountPercent {
                        updated.steam?.wishlist?.discountPercent = discount
                    }
                }
                var personalChanged = false
                for platform in enriched.availablePlatforms where updated.platformAccess(for: platform) == nil {
                    updated.personal.platformCopies[platform] = PlatformCopy(state: .available, source: .manual)
                    personalChanged = true
                }
                games[idx] = updated
                try? database?.upsertGame(updated, markPersonalDirty: personalChanged)
                if personalChanged {
                    cloudCoordinator?.schedulePushForDirtyRecords()
                }

                if updated.coverResource == nil {
                    await downloadEnrichedCover(
                        gameID: gameID,
                        steamAppID: enriched.discoveredSteamAppID ?? updated.steam?.appID,
                        coverURLString: enriched.coverImageURL,
                        coversDir: coversDir
                    )
                }

                if !silent {
                    showToast(title: "Updated About info", detail: enriched.about.sourceLabel ?? updated.title)
                }
            } catch {
                if !silent {
                    showToast(title: "No metadata found", detail: error.localizedDescription, isWarning: true)
                }
            }
        }
    }

    var activeSearchProviderLabel: String {
        var providers: [String] = []
        if !readSecret(.igdbClientID).isEmpty && !readSecret(.igdbClientSecret).isEmpty {
            providers.append("IGDB")
        }
        if !readSecret(.rawgAPIKey).isEmpty {
            providers.append("RAWG")
        }
        providers.append("Steam")
        return providers.joined(separator: " · ")
    }

    func searchCatalog(query: String) async -> [GameSearchSuggestion] {
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let client = GameMetadataClient()
        return await client.searchCatalog(
            query: query,
            country: country,
            rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
            igdbClientID: igdbID.isEmpty ? nil : igdbID,
            igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret,
            limit: 8
        )
    }

    func suggestMatches(for title: String) async -> [GameSearchSuggestion] {
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let client = GameMetadataClient()
        return await client.suggestMatches(
            for: title,
            country: country,
            rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
            igdbClientID: igdbID.isEmpty ? nil : igdbID,
            igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret,
            limit: 8
        )
    }

    func applyMatchedSuggestion(_ suggestion: GameSearchSuggestion, to gameID: UUID, replaceCover: Bool = true) {
        guard !enrichingGameIDs.contains(gameID) else { return }
        enrichingGameIDs.insert(gameID)
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let coversDir = IOSStoragePaths.coversDirectory

        Task {
            defer { enrichingGameIDs.remove(gameID) }
            let client = GameMetadataClient()
            let enriched = try? await client.enrich(
                from: suggestion,
                country: country,
                rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
                igdbClientID: igdbID.isEmpty ? nil : igdbID,
                igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret
            )

            guard let idx = games.firstIndex(where: { $0.id == gameID }) else { return }
            var updated = games[idx]
            let fallbackAbout = GameAboutMetadata(
                summary: suggestion.summary,
                genres: suggestion.genres,
                releaseYear: suggestion.releaseYear,
                criticSummary: suggestion.metacriticScore.map {
                    CriticReviewSummary(sourceName: "Metacritic", score: $0)
                },
                storeURL: suggestion.steamAppID.map { "https://store.steampowered.com/app/\($0)/" },
                sourceLabel: suggestion.sourceName,
                fetchedAt: Date()
            )
            let resolvedAbout = enriched?.about ?? fallbackAbout
            updated.about = resolvedAbout
            if let summary = resolvedAbout.summary, !summary.isEmpty {
                updated.summary = summary
            }
            if updated.steam == nil,
               updated.platformAccess(for: .steam) == .owned,
               let appID = enriched?.discoveredSteamAppID ?? suggestion.steamAppID,
               !games.contains(where: { $0.id != gameID && $0.steam?.appID == appID }) {
                updated.steam = SteamMetadata(
                    appID: appID,
                    genres: resolvedAbout.genres,
                    releaseYear: resolvedAbout.releaseYear
                )
            }
            var personalChanged = false
            for platform in (enriched?.availablePlatforms ?? suggestion.availablePlatforms)
                where updated.platformAccess(for: platform) == nil {
                updated.personal.platformCopies[platform] = PlatformCopy(state: .available, source: .manual)
                personalChanged = true
            }
            games[idx] = updated
            try? database?.upsertGame(updated, markPersonalDirty: personalChanged)
            if personalChanged {
                cloudCoordinator?.schedulePushForDirtyRecords()
            }

            if replaceCover || updated.coverResource == nil {
                IOSCoverCache.shared.clear()
                await downloadEnrichedCover(
                    gameID: gameID,
                    steamAppID: enriched?.discoveredSteamAppID ?? suggestion.steamAppID,
                    coverURLString: enriched?.coverImageURL ?? suggestion.coverURL,
                    coversDir: coversDir
                )
            }

            showToast(title: "Matched info", detail: suggestion.title)
        }
    }

    private static func needsMetadataEnrichment(_ game: Game) -> Bool {
        guard !game.personal.hidden else { return false }
        if game.hasPlaceholderTitle { return true }
        if game.coverResource == nil || !game.effectiveAbout.hasRichMedia { return true }
        if game.isWishlisted, game.steam != nil, game.steam?.wishlist?.priceText == nil { return true }
        return false
    }

    var gamesNeedingMetadataCount: Int {
        games.filter(Self.needsMetadataEnrichment).count
    }

    func enrichMissingLibraryMetadata(onlyGameIDs: Set<UUID>? = nil, silentStart: Bool = false) {
        guard !isEnrichingLibrary else { return }
        let targets = games
            .filter { game in
                if let onlyGameIDs, !onlyGameIDs.contains(game.id) { return false }
                return Self.needsMetadataEnrichment(game)
            }
            .sorted { lhs, rhs in
                if lhs.hasPlaceholderTitle != rhs.hasPlaceholderTitle {
                    return lhs.hasPlaceholderTitle
                }
                if (lhs.coverResource == nil) != (rhs.coverResource == nil) {
                    return lhs.coverResource == nil
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        guard !targets.isEmpty else {
            if !silentStart {
                showToast(title: "Everything looks complete", detail: "All games have covers and details.")
            }
            return
        }

        isEnrichingLibrary = true
        libraryEnrichmentFraction = 0
        libraryEnrichmentProgress = "0 / \(targets.count)"
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let coversDir = IOSStoragePaths.coversDirectory

        libraryEnrichmentTask = Task {
            defer {
                isEnrichingLibrary = false
                libraryEnrichmentProgress = nil
                libraryEnrichmentFraction = 0
                libraryEnrichmentTask = nil
            }

            let steamClient = SteamClient()
            let client = GameMetadataClient()
            var completed = 0
            var enrichedCount = 0
            let total = targets.count

            let steamTargetIDs = targets.compactMap { $0.steam?.appID }
            let browseMap = steamTargetIDs.isEmpty
                ? [:]
                : await steamClient.fetchStoreBrowseItems(appIDs: steamTargetIDs, country: country)
            if !browseMap.isEmpty {
                var batchUpdated: [Game] = []
                for target in targets {
                    guard let appID = target.steam?.appID,
                          let details = browseMap[appID],
                          let idx = games.firstIndex(where: { $0.id == target.id }) else { continue }
                    var updated = games[idx]
                    SteamLibraryMerger.applyStoreDetails(details, to: &updated)
                    games[idx] = updated
                    batchUpdated.append(updated)
                }
                if !batchUpdated.isEmpty {
                    try? database?.upsertGames(batchUpdated, markPersonalDirty: false)
                }
            }

            let refreshedTargets = targets.compactMap { target in
                games.first(where: { $0.id == target.id })
            }

            let chunkSize = 3
            var cursor = 0
            while cursor < refreshedTargets.count {
                if Task.isCancelled { break }
                let end = min(cursor + chunkSize, refreshedTargets.count)
                let batch = Array(refreshedTargets[cursor..<end])
                cursor = end

                await withTaskGroup(of: (UUID, GameMetadataEnrichment?).self) { group in
                    for item in batch {
                        group.addTask {
                            let result = try? await client.enrich(
                                game: item,
                                country: country,
                                rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
                                igdbClientID: igdbID.isEmpty ? nil : igdbID,
                                igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret
                            )
                            return (item.id, result)
                        }
                    }

                    for await (gameID, enriched) in group {
                        if Task.isCancelled { break }
                        completed += 1
                        libraryEnrichmentFraction = Double(completed) / Double(total)

                        if let idx = games.firstIndex(where: { $0.id == gameID }) {
                            var updated = games[idx]
                            let browseDetails = updated.steam.flatMap { browseMap[$0.appID] }

                            if let enriched {
                                if updated.hasPlaceholderTitle, let resolvedTitle = enriched.resolvedTitle, !resolvedTitle.isEmpty {
                                    updated.title = resolvedTitle
                                }
                                libraryEnrichmentProgress = "\(completed) / \(total) · \(updated.title)"
                                updated.about = enriched.about
                                if updated.summary.isEmpty, let summary = enriched.about.summary {
                                    updated.summary = summary
                                }
                                if updated.steam == nil,
                                   updated.platformAccess(for: .steam) == .owned,
                                   let appID = enriched.discoveredSteamAppID,
                                   !games.contains(where: { $0.id != gameID && $0.steam?.appID == appID }) {
                                    updated.steam = SteamMetadata(
                                        appID: appID,
                                        genres: enriched.about.genres,
                                        releaseYear: enriched.about.releaseYear
                                    )
                                }
                                if updated.isWishlisted, updated.steam?.wishlist != nil {
                                    if let price = enriched.priceText {
                                        updated.steam?.wishlist?.priceText = price
                                    }
                                    if let discount = enriched.discountPercent {
                                        updated.steam?.wishlist?.discountPercent = discount
                                    }
                                }
                                var personalChanged = false
                                for platform in enriched.availablePlatforms where updated.platformAccess(for: platform) == nil {
                                    updated.personal.platformCopies[platform] = PlatformCopy(state: .available, source: .manual)
                                    personalChanged = true
                                }
                                games[idx] = updated
                                try? database?.upsertGame(updated, markPersonalDirty: personalChanged)
                                if personalChanged {
                                    cloudCoordinator?.schedulePushForDirtyRecords()
                                }
                                if updated.coverResource == nil {
                                    let coverFallback = enriched.coverImageURL
                                        ?? browseDetails?.libraryCoverURL
                                        ?? browseDetails?.headerImageURL
                                    await downloadEnrichedCover(
                                        gameID: gameID,
                                        steamAppID: enriched.discoveredSteamAppID ?? updated.steam?.appID,
                                        coverURLString: coverFallback,
                                        coversDir: coversDir
                                    )
                                }
                                enrichedCount += 1
                            } else if let browseDetails {
                                libraryEnrichmentProgress = "\(completed) / \(total) · \(updated.title)"
                                if updated.coverResource == nil {
                                    await downloadEnrichedCover(
                                        gameID: gameID,
                                        steamAppID: updated.steam?.appID,
                                        coverURLString: browseDetails.libraryCoverURL ?? browseDetails.headerImageURL,
                                        coversDir: coversDir
                                    )
                                }
                                enrichedCount += 1
                            } else {
                                libraryEnrichmentProgress = "\(completed) / \(total)"
                            }
                        } else {
                            libraryEnrichmentProgress = "\(completed) / \(total)"
                        }
                    }
                }
            }

            if !Task.isCancelled && enrichedCount > 0 {
                showToast(title: "Updated covers & details", detail: "\(enrichedCount) of \(total) games enriched")
            }
        }
    }

    func cancelLibraryEnrichment() {
        libraryEnrichmentTask?.cancel()
        libraryEnrichmentTask = nil
        isEnrichingLibrary = false
        libraryEnrichmentProgress = nil
        libraryEnrichmentFraction = 0
    }

    private func downloadEnrichedCover(
        gameID: UUID,
        steamAppID: Int?,
        coverURLString: String?,
        coversDir: URL
    ) async {
        if let steamAppID {
            let safeName = "steam_\(steamAppID).jpg"
            let dest = coversDir.appendingPathComponent(safeName)
            let steamClient = SteamClient()
            let fallbacks = coverURLString.map { [$0] } ?? []
            if await steamClient.downloadCover(appID: steamAppID, to: dest, fallbackURLs: fallbacks),
               let refreshIdx = games.firstIndex(where: { $0.id == gameID }) {
                games[refreshIdx].coverResource = "local:\(safeName)"
                try? database?.upsertGame(games[refreshIdx], markPersonalDirty: false)
                return
            }
        }

        if let coverURLString, let url = URL(string: coverURLString),
           let (data, resp) = try? await URLSession.shared.data(from: url),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty {
            let safeName = "meta_\(gameID.uuidString.lowercased()).jpg"
            let dest = coversDir.appendingPathComponent(safeName)
            if (try? data.write(to: dest, options: .atomic)) != nil,
               let refreshIdx = games.firstIndex(where: { $0.id == gameID }) {
                games[refreshIdx].coverResource = "local:\(safeName)"
                try? database?.upsertGame(games[refreshIdx], markPersonalDirty: false)
            }
        }
    }

    func setPlatformAccess(_ state: PlatformAccessState?, for platform: StorePlatform, gameID: UUID) {
        mutateGame(id: gameID) { game in
            if let state {
                let existing = game.platformCopy(for: platform)
                game.personal.platformCopies[platform] = PlatformCopy(
                    state: state,
                    format: state == .owned ? existing?.format : nil,
                    source: existing?.source ?? .manual,
                    externalID: existing?.externalID,
                    playtimeMinutes: existing?.playtimeMinutes
                )
                if state == .owned {
                    if let deviceID = definitions.defaultDeviceID(for: platform),
                       !game.personal.installedDeviceIDs.contains(deviceID) {
                        game.personal.installedDeviceIDs.append(deviceID)
                    }
                    if game.isWishlisted {
                        game.steam?.wishlist = nil
                    }
                }
            } else {
                game.personal.platformCopies.removeValue(forKey: platform)
            }
        }
    }

    func setPlatformFormat(_ format: CopyFormat?, for platform: StorePlatform, gameID: UUID) {
        mutateGame(id: gameID) { game in
            var copy = game.platformCopy(for: platform) ?? PlatformCopy(state: .owned, source: .manual)
            copy.format = format
            game.personal.platformCopies[platform] = copy
        }
    }

    @discardableResult
    func applyMultiSourceImport(
        plan: ImportPlan,
        decisions: [UUID: ImportDecision]
    ) -> MultiSourceImportSummary {
        let existingIDs = Set(games.map(\.id))
        var updated = games
        let summary = MultiSourceImportEngine.apply(
            plan: plan,
            decisions: decisions,
            into: &updated,
            definitions: definitions
        )
        games = updated
        if let db = database {
            for game in updated {
                try? db.upsertGame(game, markPersonalDirty: true)
            }
        }
        cloudCoordinator?.schedulePushForDirtyRecords()

        let newlyAddedIDs = Set(updated.map(\.id)).subtracting(existingIDs)
        if !newlyAddedIDs.isEmpty {
            enrichMissingLibraryMetadata(onlyGameIDs: newlyAddedIDs, silentStart: true)
        }
        return summary
    }

    func downloadImportedCovers(from candidates: [ImportCandidate]) {
        let coversDir = IOSStoragePaths.coversDirectory
        Task {
            for candidate in candidates {
                guard let urlString = candidate.coverURLString,
                      let url = URL(string: urlString),
                      let idx = games.firstIndex(where: {
                          TitleNormalizer.strictKey(for: $0.title) == TitleNormalizer.strictKey(for: candidate.title)
                      }),
                      games[idx].coverResource == nil else { continue }

                if let (data, response) = try? await URLSession.shared.data(from: url),
                   let http = response as? HTTPURLResponse,
                   (200...299).contains(http.statusCode),
                   !data.isEmpty {
                    let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased()
                    let safeName = "psn_\(games[idx].id.uuidString.lowercased()).\(ext)"
                    let dest = coversDir.appendingPathComponent(safeName)
                    if (try? data.write(to: dest, options: .atomic)) != nil {
                        games[idx].coverResource = "local:\(safeName)"
                        try? database?.upsertGame(games[idx], markPersonalDirty: false)
                    }
                }
            }
        }
    }

    func toggleInstalledDevice(_ deviceID: String, for gameID: UUID) {
        mutateGame(id: gameID) { game in
            if let idx = game.personal.installedDeviceIDs.firstIndex(of: deviceID) {
                game.personal.installedDeviceIDs.remove(at: idx)
                if game.personal.activeDeviceID == deviceID {
                    game.personal.activeDeviceID = nil
                }
            } else {
                game.personal.installedDeviceIDs.append(deviceID)
            }
        }
    }

    func toggleCollection(_ collectionID: UUID, for gameID: UUID) {
        mutateGame(id: gameID) { game in
            if let idx = game.personal.collectionIDs.firstIndex(of: collectionID) {
                game.personal.collectionIDs.remove(at: idx)
            } else {
                game.personal.collectionIDs.append(collectionID)
            }
        }
    }

    func setHidden(_ hidden: Bool, for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.hidden = hidden }
        if hidden && openedGameID == gameID {
            openedGameID = nil
        }
    }

    func setSetupPreference(_ pref: SetupPreference?, for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.setupPreference = pref }
    }

    func setPlayNowOverride(_ profile: PlayNowProfile?, for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.playNowOverride = profile }
    }

    func setPlayNowExcluded(_ excluded: Bool, for gameID: UUID) {
        mutateGame(id: gameID) { $0.personal.playNowExcluded = excluded }
    }

    func addDevice(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let slug = name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let id = slug.isEmpty ? UUID().uuidString.lowercased() : slug
        guard !definitions.devices.contains(where: { $0.id == id }) else { return }
        definitions.devices.append(GamingDevice(id: id, name: name, symbolName: "gamecontroller"))
        try? database?.saveDefinitions(definitions)
        cloudCoordinator?.schedulePushForDirtyRecords()
    }

    func removeDevice(id: String) {
        definitions.devices.removeAll { $0.id == id }
        if playNowRequest.deviceID == id { playNowRequest.deviceID = nil }
        try? database?.saveDefinitions(definitions)
        cloudCoordinator?.schedulePushForDirtyRecords()
    }

    func addManualGame(title rawTitle: String, summary: String, statusID: String, deviceID: String?) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let game = Game(
            title: title,
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            personal: PersonalData(
                statusID: statusID,
                boardOrder: games.count,
                activeDeviceID: deviceID,
                installedDeviceIDs: deviceID.map { [$0] } ?? []
            )
        )
        games.append(game)
        persistGame(game)
        showToast(title: "Added \(title)")
    }

    func addFromSteam(input: String, statusID: String, deviceID: String?) async throws {
        guard let appID = SteamClient.parseAppID(from: input) else {
            throw SteamClientError.invalidAccountInput
        }
        let client = SteamClient()
        guard let details = try await client.fetchStoreDetails(appID: appID, country: storeCountry) else {
            throw SteamClientError.invalidResponse
        }
        let protonTier = await ProtonDBClient().fetchTier(appID: appID)

        let gameID = UUID()
        var game = Game(
            id: gameID,
            title: details.title,
            summary: details.shortDescription,
            personal: PersonalData(
                statusID: statusID,
                boardOrder: games.count,
                activeDeviceID: deviceID,
                installedDeviceIDs: deviceID.map { [$0] } ?? []
            ),
            steam: SteamMetadata(
                appID: details.appID,
                genres: details.genres,
                releaseYear: details.releaseYear,
                protonDBTier: protonTier
            )
        )
        let filename = "\(gameID.uuidString.lowercased()).jpg"
        let dest = IOSStoragePaths.coversDirectory.appendingPathComponent(filename)
        if await client.downloadCover(appID: appID, to: dest) {
            game.coverResource = "local:\(filename)"
        }
        games.append(game)
        persistGame(game)
        showToast(title: "Added from Steam", detail: details.title)
    }

    // MARK: - Sessions & Play now

    func startSession(for game: Game) {
        activeSession = IOSPlaySession(
            gameID: game.id,
            gameTitle: game.title,
            startedAt: Date(),
            targetMinutes: playNowRequest.timeBudget.minutes
        )
        showToast(title: "Session started", detail: game.title)
    }

    func stopSession() {
        guard let session = activeSession else { return }
        activeSession = nil
        let elapsedMinutes = Int(Date().timeIntervalSince(session.startedAt) / 60)
        if elapsedMinutes >= 1 {
            mutateGame(id: session.gameID) { game in
                game.personal.manualPlaytimeMinutes = (game.personal.manualPlaytimeMinutes ?? 0) + elapsedMinutes
            }
            showToast(title: "Session finished", detail: "\(session.gameTitle) · +\(elapsedMinutes)m logged")
        } else {
            showToast(title: "Session finished", detail: session.gameTitle)
        }
    }

    func logManualPlaytime(minutes: Int, for gameID: UUID) {
        guard minutes > 0 else { return }
        mutateGame(id: gameID) { game in
            game.personal.manualPlaytimeMinutes = (game.personal.manualPlaytimeMinutes ?? 0) + minutes
        }
        showToast(title: "Logged \(minutes)m session")
    }

    func clearManualPlaytime(for gameID: UUID) {
        mutateGame(id: gameID) { game in
            game.personal.manualPlaytimeMinutes = nil
        }
    }

    func skipPlayNowGame(_ id: UUID) {
        playNowRequest.excludedGameIDs.insert(id)
    }

    func resetPlayNowSkips() {
        playNowRequest.excludedGameIDs.removeAll()
    }

    // MARK: - Steam & AI & iCloud

    func readSecret(_ key: SecretKey) -> String {
        let syncKeys = syncAPIKeysViaICloud && cloudSyncAvailability.isLive
        return (try? KeychainStore.read(key, synchronizable: syncKeys)) ?? ""
    }

    func saveSecret(_ value: String, for key: SecretKey) {
        let syncKeys = syncAPIKeysViaICloud && cloudSyncAvailability.isLive
        try? KeychainStore.save(value, for: key, synchronizable: syncKeys)
    }

    func syncSteamNow() {
        guard !isSyncingSteam else { return }
        let apiKey = readSecret(.steamAPIKey).trimmingCharacters(in: .whitespacesAndNewlines)
        let account = steamAccountInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty, !account.isEmpty else {
            showToast(title: "Enter SteamID64 and API key first", isWarning: true)
            return
        }

        isSyncingSteam = true
        lastSteamSyncMessage = "Connecting to Steam…"
        let client = SteamClient()
        let country = storeCountry
        let coversDir = IOSStoragePaths.coversDirectory

        Task {
            defer { isSyncingSteam = false }
            do {
                let id64 = try await client.resolveAccount(apiKey: apiKey, input: account)
                steamID64 = id64
                let owned = try await client.fetchOwnedGames(apiKey: apiKey, steamID64: id64)
                let readdDeleted = readdDeletedSteamGamesOnSync
                let merged = SteamLibraryMerger.mergeOwnedGames(
                    owned,
                    into: games,
                    defaultStatusID: definitions.defaultStatusID,
                    definitions: definitions,
                    deletedSteamAppIDs: definitions.deletedSteamAppIDs,
                    readdDeletedGames: readdDeleted
                )
                games = merged.games
                try database?.upsertGames(games, markPersonalDirty: false)

                if readdDeleted && !definitions.deletedSteamAppIDs.isEmpty {
                    let liveAppIDs = Set(games.compactMap { $0.steam?.appID })
                    let remaining = definitions.deletedSteamAppIDs.subtracting(liveAppIDs)
                    if remaining != definitions.deletedSteamAppIDs {
                        definitions.deletedSteamAppIDs = remaining
                        try? database?.saveDefinitions(definitions)
                        cloudCoordinator?.schedulePushForDirtyRecords()
                    }
                }

                if let wishlistItems = try? await client.fetchWishlist(steamID64: id64), !wishlistItems.isEmpty {
                    let wishMerge = SteamLibraryMerger.mergeWishlist(
                        wishlistItems,
                        into: games,
                        deletedSteamAppIDs: definitions.deletedSteamAppIDs,
                        readdDeletedGames: readdDeleted
                    )
                    games = wishMerge.games
                    try database?.upsertGames(games, markPersonalDirty: false)
                }

                let steamNeedsBrowse = games.filter {
                    $0.steam != nil && ($0.hasPlaceholderTitle || $0.coverResource == nil || ($0.isWishlisted && $0.steam?.wishlist?.priceText == nil))
                }
                let browseMap = steamNeedsBrowse.isEmpty
                    ? [:]
                    : await client.fetchStoreBrowseItems(appIDs: steamNeedsBrowse.compactMap { $0.steam?.appID }, country: country)
                if !browseMap.isEmpty {
                    var updatedBatch: [Game] = []
                    for idx in games.indices {
                        guard let appID = games[idx].steam?.appID,
                              let details = browseMap[appID] else { continue }
                        SteamLibraryMerger.applyStoreDetails(details, to: &games[idx])
                        updatedBatch.append(games[idx])
                    }
                    if !updatedBatch.isEmpty {
                        try? database?.upsertGames(updatedBatch, markPersonalDirty: false)
                    }
                }

                let missingCovers = games
                    .filter { $0.steam != nil && ($0.hasPlaceholderTitle || $0.coverResource == nil) }
                    .sorted { $0.hasPlaceholderTitle && !$1.hasPlaceholderTitle }
                    .prefix(24)
                for target in missingCovers {
                    guard let appID = target.steam?.appID else { continue }
                    var updated = games.first { $0.id == target.id } ?? target
                    if updated.hasPlaceholderTitle || updated.summary.isEmpty,
                       let details = try? await client.fetchStoreDetails(appID: appID, country: country) {
                        SteamLibraryMerger.applyStoreDetails(details, to: &updated)
                    }
                    if updated.coverResource == nil {
                        let browse = browseMap[appID]
                        let fallbacks = [browse?.libraryCoverURL, browse?.headerImageURL].compactMap { $0 }
                        let filename = "\(updated.id.uuidString.lowercased()).jpg"
                        let dest = coversDir.appendingPathComponent(filename)
                        if await client.downloadCover(appID: appID, to: dest, fallbackURLs: fallbacks) {
                            updated.coverResource = "local:\(filename)"
                        }
                    }
                    if let idx = games.firstIndex(where: { $0.id == updated.id }) {
                        games[idx] = updated
                        try? database?.upsertGame(updated, markPersonalDirty: false)
                    }
                }
                lastSteamSyncMessage = "Synced \(owned.count) Steam games"
                showToast(title: "Steam sync complete", detail: "\(merged.addedCount) added, \(merged.updatedCount) updated")
            } catch {
                lastSteamSyncMessage = error.localizedDescription
                showToast(title: "Steam sync failed", detail: error.localizedDescription, isWarning: true)
            }
        }
    }

    func fetchProtonDBTier(for gameID: UUID) {
        guard let game = game(id: gameID), let appID = game.steam?.appID else { return }
        Task {
            guard let tier = await ProtonDBClient().fetchTier(appID: appID),
                  let idx = games.firstIndex(where: { $0.id == gameID }) else { return }
            games[idx].steam?.protonDBTier = tier
            try? database?.upsertGame(games[idx], markPersonalDirty: false)
            showToast(title: "ProtonDB: \(tier.capitalized)", detail: game.title)
        }
    }

    func configureCloudSync() {
        let dbPath = IOSStoragePaths.databaseURL.path
        if cloudCoordinator == nil {
            cloudCoordinator = CloudKitSyncCoordinator(databasePath: dbPath) { [weak self] update in
                Task { @MainActor in
                    self?.lastCloudSyncAt = update.syncedAt
                    if update.appliedRemoteGames > 0 || update.newConflicts > 0,
                       let db = self?.database,
                       let snap = try? db.loadSnapshot() {
                        self?.isHydrating = true
                        self?.apply(snapshot: snap)
                        self?.isHydrating = false
                        self?.conflicts = (try? db.loadConflicts()) ?? []
                    }
                }
            }
        }
        cloudCoordinator?.start(enabled: iCloudSyncEnabled)
        cloudSyncAvailability = cloudCoordinator?.availability ?? .unsignedLocalBuild
    }

    func syncICloudNow() {
        guard let coordinator = cloudCoordinator, cloudSyncAvailability.isLive else {
            showToast(title: "iCloud requires Apple Developer signing", isWarning: true)
            return
        }
        guard !isSyncingCloud else { return }
        isSyncingCloud = true
        Task {
            await coordinator.syncNow()
            isSyncingCloud = false
        }
    }

    func resolveConflict(_ conflict: SyncConflict, choice: ConflictResolutionChoice) {
        if let idx = games.firstIndex(where: { $0.id == conflict.gameID }) {
            try? database?.saveSyncBaseline(conflict.remotePersonal, gameID: conflict.gameID)
            games[idx].personal = SyncConflictEngine.resolve(
                conflict: conflict,
                choice: choice,
                applyingTo: games[idx].personal
            )
            persistGame(games[idx])
        }
        try? database?.deleteConflict(id: conflict.id)
        conflicts.removeAll { $0.id == conflict.id }
    }

    func simulateSampleConflict() {
        guard let target = games.first(where: { !$0.personal.hidden && !$0.isWishlisted }) else { return }
        var remote = target.personal
        remote.statusID = (target.personal.statusID == "completed") ? "playing" : "completed"
        remote.notes = "Finished run on MacBook."

        let fakeBase = PersonalData(statusID: "backlog", notes: "Initial note")
        let merge = SyncConflictEngine.merge(
            gameID: target.id,
            gameTitle: target.title,
            local: target.personal,
            remote: remote,
            baseline: fakeBase,
            definitions: definitions
        )
        try? database?.upsertConflicts(merge.conflicts)
        conflicts = (try? database?.loadConflicts()) ?? merge.conflicts
        showConflictReview = true
    }

    func deleteGame(id gameID: UUID) {
        guard let idx = games.firstIndex(where: { $0.id == gameID }) else { return }
        let removed = games.remove(at: idx)
        if let appID = removed.steam?.appID ?? removed.personal.platformCopies[.steam]?.externalID.flatMap(Int.init) {
            definitions.deletedSteamAppIDs.insert(appID)
            try? database?.saveDefinitions(definitions)
            cloudCoordinator?.schedulePushForDirtyRecords()
        }
        try? database?.deleteGame(id: gameID)
        if openedGameID == gameID {
            openedGameID = nil
        }
        if activeSession?.gameID == gameID {
            activeSession = nil
        }
        playNowRequest.excludedGameIDs.remove(gameID)
        showToast(title: "Deleted game", detail: removed.title)
    }

    func clearDeletedSteamGamesList() {
        guard !definitions.deletedSteamAppIDs.isEmpty else { return }
        definitions.deletedSteamAppIDs.removeAll()
        try? database?.saveDefinitions(definitions)
        cloudCoordinator?.schedulePushForDirtyRecords()
        showToast(title: "Cleared skipped Steam games")
    }

    func clearLibrary() {
        guard let database else { return }
        let cleanDefinitions = LibraryDefinitions(
            name: "My Library",
            defaultStatusID: definitions.defaultStatusID,
            statuses: definitions.statuses.isEmpty ? StatusDefinition.defaults : definitions.statuses,
            collections: [],
            devices: definitions.devices.isEmpty ? GamingDevice.defaults : definitions.devices
        )
        try? database.replaceLibrary(definitions: cleanDefinitions, games: [], markPersonalDirty: false)
        try? FileManager.default.removeItem(at: IOSStoragePaths.coversDirectory)
        try? IOSStoragePaths.ensureDirectoriesExist()
        IOSCoverCache.shared.clear()
        if let snap = try? database.loadSnapshot() {
            isHydrating = true
            apply(snapshot: snap)
            isHydrating = false
        }
        conflicts = []
        activeSession = nil
        openedGameID = nil
        playNowRequest.excludedGameIDs.removeAll()
        showToast(title: "Library cleared", detail: "Ready for your real games")
    }

    func resetToSampleLibrary() {
        guard let database, let demo = try? DemoLibrary.load() else { return }
        try? database.replaceLibrary(definitions: demo.definitions, games: demo.games, markPersonalDirty: false)
        IOSCoverCache.shared.clear()
        if let snap = try? database.loadSnapshot() {
            isHydrating = true
            apply(snapshot: snap)
            isHydrating = false
        }
        showToast(title: "Sample library restored")
    }

    func showToast(title: String, detail: String? = nil, isWarning: Bool = false) {
        let toast = IOSToast(title: title, detail: detail, isWarning: isWarning)
        withAnimation(.snappy(duration: 0.22)) {
            currentToast = toast
        }
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if currentToast?.id == toast.id {
                withAnimation(.snappy(duration: 0.2)) {
                    currentToast = nil
                }
            }
        }
    }

    // MARK: - Private helpers

    private func mutateGame(id: UUID, _ mutation: (inout Game) -> Void) {
        guard let idx = games.firstIndex(where: { $0.id == id }) else { return }
        mutation(&games[idx])
        persistGame(games[idx])
    }

    private func persistGame(_ game: Game) {
        try? database?.upsertGame(game, markPersonalDirty: true)
        cloudCoordinator?.schedulePushForDirtyRecords()
    }

    private func apply(snapshot: LibrarySnapshot) {
        definitions = snapshot.definitions
        games = snapshot.games
        sort = snapshot.preferences.sort
        sortDescending = snapshot.preferences.sortDescending
        groupBy = snapshot.preferences.groupBy
        appearanceMode = IOSAppearanceMode(rawValue: snapshot.preferences.appearanceMode) ?? .system
        reduceMotionOverride = snapshot.preferences.reduceMotionOverride
        steamAccountInput = snapshot.preferences.steamAccountInput
        steamID64 = snapshot.preferences.steamID64
        storeCountry = snapshot.preferences.storeCountry
        aiProviderID = snapshot.preferences.aiProviderID
        aiModel = snapshot.preferences.aiModel
        aiLocalEndpoint = snapshot.preferences.aiLocalEndpoint
        iCloudSyncEnabled = snapshot.preferences.iCloudSyncEnabled
        syncAPIKeysViaICloud = snapshot.preferences.syncAPIKeysViaICloud
        readdDeletedSteamGamesOnSync = snapshot.preferences.readdDeletedSteamGamesOnSync
    }

    private func persistPreferencesIfReady() {
        guard !isHydrating else { return }
        let prefs = DevicePreferences(
            sort: sort,
            sortDescending: sortDescending,
            groupBy: groupBy,
            appearanceMode: appearanceMode.rawValue,
            reduceMotionOverride: reduceMotionOverride,
            steamAccountInput: steamAccountInput,
            steamID64: steamID64,
            storeCountry: storeCountry,
            aiProviderID: aiProviderID,
            aiModel: aiModel,
            aiLocalEndpoint: aiLocalEndpoint,
            iCloudSyncEnabled: iCloudSyncEnabled,
            syncAPIKeysViaICloud: syncAPIKeysViaICloud,
            readdDeletedSteamGamesOnSync: readdDeletedSteamGamesOnSync
        )
        try? database?.savePreferences(prefs)
    }

    #if DEBUG
    private func applyDebugLaunchArguments() {
        let args = ProcessInfo.processInfo.arguments
        if let tabArg = args.first(where: { $0.hasPrefix("--tab=") }) {
            switch String(tabArg.dropFirst("--tab=".count)) {
            case "home": selectedTab = .home
            case "playNow": selectedTab = .playNow
            case "library": selectedTab = .library
            case "settings": selectedTab = .settings
            default: break
            }
        }
        if let groupArg = args.first(where: { $0.hasPrefix("--library-group=") }) {
            let value = String(groupArg.dropFirst("--library-group=".count))
            if let parsed = GroupBy(rawValue: value) {
                isHydrating = true
                groupBy = parsed
                isHydrating = false
            }
        }
        if let openArg = args.first(where: { $0.hasPrefix("--open-game=") }) {
            let title = String(openArg.dropFirst("--open-game=".count))
            if let match = games.first(where: { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }) {
                openedGameID = match.id
            }
        }
        if let importArg = args.first(where: { $0.hasPrefix("--open-import=") }) {
            switch String(importArg.dropFirst("--open-import=".count)) {
            case "switch": activeImportSource = .switchList
            case "ps5": activeImportSource = .playStation
            default: break
            }
        }
    }
    #endif
}
