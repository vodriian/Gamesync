import Foundation

public struct GameSearchSuggestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let releaseYear: String?
    public let coverURL: String?
    public let availablePlatforms: [StorePlatform]
    public let steamAppID: Int?
    public let rawgID: Int?
    public let metacriticScore: Int?
    public let genres: [String]
    public let summary: String?
    public let sourceName: String

    public init(
        id: String,
        title: String,
        releaseYear: String? = nil,
        coverURL: String? = nil,
        availablePlatforms: [StorePlatform] = [],
        steamAppID: Int? = nil,
        rawgID: Int? = nil,
        metacriticScore: Int? = nil,
        genres: [String] = [],
        summary: String? = nil,
        sourceName: String
    ) {
        self.id = id
        self.title = title
        self.releaseYear = releaseYear
        self.coverURL = coverURL
        self.availablePlatforms = availablePlatforms
        self.steamAppID = steamAppID
        self.rawgID = rawgID
        self.metacriticScore = metacriticScore
        self.genres = genres
        self.summary = summary
        self.sourceName = sourceName
    }
}

public enum DuplicateMatchKind: Hashable, Sendable {
    case exact
    case similar
}

public struct LibraryDuplicateMatch: Hashable, Sendable {
    public let game: Game
    public let kind: DuplicateMatchKind

    public init(game: Game, kind: DuplicateMatchKind) {
        self.game = game
        self.kind = kind
    }
}

/// Pure duplicate detector shared across Add Game autocomplete and manual entry validation.
public enum LibraryDuplicateMatcher {
    public static func match(
        title: String,
        steamAppID: Int? = nil,
        in games: [Game]
    ) -> LibraryDuplicateMatch? {
        if let appID = steamAppID,
           let bySteamID = games.first(where: { $0.steam?.appID == appID }) {
            return LibraryDuplicateMatch(game: bySteamID, kind: .exact)
        }

        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let strict = TitleNormalizer.strictKey(for: trimmed)
        if !strict.isEmpty,
           let exact = games.first(where: { TitleNormalizer.strictKey(for: $0.title) == strict }) {
            return LibraryDuplicateMatch(game: exact, kind: .exact)
        }

        let relaxed = TitleNormalizer.relaxedKey(for: trimmed)
        if !relaxed.isEmpty,
           let similar = games.first(where: { TitleNormalizer.relaxedKey(for: $0.title) == relaxed }) {
            return LibraryDuplicateMatch(game: similar, kind: .similar)
        }

        return nil
    }
}

public struct GameMetadataEnrichment: Hashable, Sendable {
    public let about: GameAboutMetadata
    public let availablePlatforms: [StorePlatform]
    public let coverImageURL: String?
    public let discoveredSteamAppID: Int?
    public let resolvedTitle: String?
    public let priceText: String?
    public let discountPercent: Int?

    public init(
        about: GameAboutMetadata,
        availablePlatforms: [StorePlatform] = [],
        coverImageURL: String? = nil,
        discoveredSteamAppID: Int? = nil,
        resolvedTitle: String? = nil,
        priceText: String? = nil,
        discountPercent: Int? = nil
    ) {
        self.about = about
        self.availablePlatforms = availablePlatforms
        self.coverImageURL = coverImageURL
        self.discoveredSteamAppID = discoveredSteamAppID
        self.resolvedTitle = resolvedTitle
        self.priceText = priceText
        self.discountPercent = discountPercent
    }
}

public enum GameMetadataError: Error, LocalizedError, Sendable {
    case noMatchFound
    case invalidCredentials

    public var errorDescription: String? {
        switch self {
        case .noMatchFound:
            "No store or catalog match was found for this title."
        case .invalidCredentials:
            "IGDB rejected the Twitch Client ID or Secret."
        }
    }
}

/// Multi-source metadata enricher for the About game tab:
/// 1. Optional IGDB v4 (Twitch free credentials) — full Switch/PS5/PC exclusives, YouTube trailers, screenshots, critic scores, and cross-platform availability.
/// 2. Zero-key Steam Store Search + AppDetails — HD screenshots, trailers, genres, developers, and Metacritic score.
/// 3. Best-effort OpenCritic lookup — Top Critics Average and Critics Recommend %.
public struct GameMetadataClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Generates progressive search queries for a title:
    /// 1. Original title ("Diablo III: Eternal Collection")
    /// 2. Edition-stripped title ("Diablo III")
    /// 3. Base title before ":" or " - " when meaningful ("Diablo III")
    public static func fallbackQueries(for rawTitle: String) -> [String] {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var queries: [String] = [trimmed]
        var seen: Set<String> = [trimmed.lowercased()]

        func appendIfNew(_ candidate: String) {
            let cleaned = candidate
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":-–—|")))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleaned.count >= 3 else { return }
            let key = cleaned.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                queries.append(cleaned)
            }
        }

        // Strip common edition / bundle / console suffixes.
        let editionSuffixes = [
            "eternal collection", "definitive edition", "complete edition", "anniversary edition",
            "game of the year edition", "goty edition", "goty", "deluxe edition", "ultimate edition",
            "collector's edition", "collectors edition", "special edition", "gold edition",
            "royal edition", "director's cut", "directors cut", "remastered", "hd remaster",
            "switch edition", "nintendo switch edition", "ps5 edition", "ps4 edition", "bundle"
        ]
        var stripped = trimmed
        for suffix in editionSuffixes {
            let pattern = #"(?i)(?:\s*[:\-–—]\s*|\s+)"# + NSRegularExpression.escapedPattern(for: suffix) + #"\s*$"#
            if let range = stripped.range(of: pattern, options: .regularExpression) {
                stripped.removeSubrange(range)
                appendIfNew(stripped)
            }
        }

        // Strip trailing subtitle after ":" or " - " (e.g. "Diablo III: Eternal Collection" -> "Diablo III").
        for sep in [":", " - ", " – ", " — "] {
            if let idx = trimmed.range(of: sep)?.lowerBound {
                let head = String(trimmed[..<idx])
                appendIfNew(head)
            }
        }

        return queries
    }

    public func enrich(
        game: Game,
        country: String = "US",
        rawgAPIKey: String? = nil,
        igdbClientID: String? = nil,
        igdbClientSecret: String? = nil
    ) async throws -> GameMetadataEnrichment {
        try await enrichTitle(
            game.title,
            existingAbout: game.effectiveAbout,
            existingSteamAppID: game.steam?.appID,
            explicitRAWGID: nil,
            country: country,
            rawgAPIKey: rawgAPIKey,
            igdbClientID: igdbClientID,
            igdbClientSecret: igdbClientSecret
        )
    }

    /// Enriches directly from a user-selected catalog suggestion (exact RAWG ID / Steam App ID / matched title).
    public func enrich(
        from suggestion: GameSearchSuggestion,
        existingAbout: GameAboutMetadata = GameAboutMetadata(),
        country: String = "US",
        rawgAPIKey: String? = nil,
        igdbClientID: String? = nil,
        igdbClientSecret: String? = nil
    ) async throws -> GameMetadataEnrichment {
        var result = try await enrichTitle(
            suggestion.title,
            existingAbout: existingAbout,
            existingSteamAppID: suggestion.steamAppID,
            explicitRAWGID: suggestion.rawgID,
            country: country,
            rawgAPIKey: rawgAPIKey,
            igdbClientID: igdbClientID,
            igdbClientSecret: igdbClientSecret
        )
        // Ensure suggestion's known platforms & cover are preserved even if detail fetch was partial.
        let unionPlatforms = StorePlatform.allCases.filter {
            result.availablePlatforms.contains($0) || suggestion.availablePlatforms.contains($0)
        }
        let finalCover = result.coverImageURL ?? suggestion.coverURL
        result = GameMetadataEnrichment(
            about: result.about,
            availablePlatforms: unionPlatforms,
            coverImageURL: finalCover,
            discoveredSteamAppID: result.discoveredSteamAppID ?? suggestion.steamAppID,
            resolvedTitle: result.resolvedTitle ?? suggestion.title,
            priceText: result.priceText,
            discountPercent: result.discountPercent
        )
        return result
    }

    /// Searches for candidate catalog matches for a game, automatically falling back to edition/subtitle-stripped queries.
    public func suggestMatches(
        for title: String,
        country: String = "US",
        rawgAPIKey: String? = nil,
        igdbClientID: String? = nil,
        igdbClientSecret: String? = nil,
        limit: Int = 8
    ) async -> [GameSearchSuggestion] {
        let queries = Self.fallbackQueries(for: title)
        var collected: [GameSearchSuggestion] = []
        for q in queries {
            let hits = await searchCatalog(
                query: q,
                country: country,
                rawgAPIKey: rawgAPIKey,
                igdbClientID: igdbClientID,
                igdbClientSecret: igdbClientSecret,
                limit: limit
            )
            collected = Self.mergeSearchSuggestions(primary: collected, secondary: hits, limit: limit)
            if collected.count >= 4 {
                break
            }
        }
        return collected
    }

    private func enrichTitle(
        _ title: String,
        existingAbout: GameAboutMetadata,
        existingSteamAppID: Int?,
        explicitRAWGID: Int?,
        country: String,
        rawgAPIKey: String?,
        igdbClientID: String?,
        igdbClientSecret: String?
    ) async throws -> GameMetadataEnrichment {
        var about = existingAbout
        var platforms: Set<StorePlatform> = []
        var coverURL: String?
        var discoveredAppID = existingSteamAppID
        var resolvedTitle: String?
        var priceText: String?
        var discountPercent: Int?
        var sources: [String] = []

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPlaceholderTitle = trimmedTitle.isEmpty || trimmedTitle.hasPrefix("Steam App ") || trimmedTitle.hasPrefix("App ")
        let steamClient = SteamClient(session: session)

        // When a Steam wishlist entry still has a placeholder title ("Steam App 388880"), resolve the real
        // Steam title FIRST so IGDB, RAWG, and OpenCritic search by real game title instead of "Steam App ...".
        var preloadedSteamDetails: SteamStoreDetails?
        if let existingAppID = discoveredAppID, isPlaceholderTitle {
            if let details = try? await steamClient.fetchStoreDetails(appID: existingAppID, country: country) {
                preloadedSteamDetails = details
            } else {
                let browse = await steamClient.fetchStoreBrowseItems(appIDs: [existingAppID], country: country)
                preloadedSteamDetails = browse[existingAppID]
            }
            if let resolved = preloadedSteamDetails?.title, !resolved.isEmpty {
                resolvedTitle = resolved
            }
        }

        let searchTitle = resolvedTitle ?? trimmedTitle
        let queries = Self.fallbackQueries(for: searchTitle)

        // 1. Optional IGDB v4 (unlocks Switch/PS5 exclusives, YouTube trailers, and platform availability).
        if let clientID = igdbClientID?.trimmingCharacters(in: .whitespacesAndNewlines),
           let clientSecret = igdbClientSecret?.trimmingCharacters(in: .whitespacesAndNewlines),
           !clientID.isEmpty, !clientSecret.isEmpty {
            for candidateQuery in queries {
                if let igdb = try? await fetchFromIGDB(title: candidateQuery, clientID: clientID, clientSecret: clientSecret) {
                    about = mergeAbout(primary: igdb.about, fallback: about)
                    platforms.formUnion(igdb.availablePlatforms)
                    coverURL = coverURL ?? igdb.coverImageURL
                    sources.append("IGDB")
                    break
                }
            }
        }

        // 1b. Optional RAWG API (single free key — Switch/PS5/PC metadata, screenshots, Metacritic URL).
        if let rawgKey = rawgAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines), !rawgKey.isEmpty {
            let rawgResult: GameMetadataEnrichment?
            if let explicitRAWGID {
                rawgResult = try? await fetchFromRAWG(rawgID: explicitRAWGID, apiKey: rawgKey)
            } else {
                var found: GameMetadataEnrichment?
                for candidateQuery in queries {
                    if let hit = try? await fetchFromRAWG(title: candidateQuery, apiKey: rawgKey) {
                        found = hit
                        break
                    }
                }
                rawgResult = found
            }
            if let rawg = rawgResult {
                about = mergeAbout(primary: about, fallback: rawg.about)
                platforms.formUnion(rawg.availablePlatforms)
                coverURL = coverURL ?? rawg.coverImageURL
                sources.append("RAWG")
            }
        }

        // 2. Zero-key Steam Store Search + AppDetails (works for all PC/multi-platform games).
        let appID: Int?
        if let existing = discoveredAppID {
            appID = existing
        } else {
            var foundAppID: Int?
            for candidateQuery in queries {
                if let hit = try? await searchSteamAppID(title: candidateQuery, country: country) {
                    foundAppID = hit
                    break
                }
            }
            appID = foundAppID
            discoveredAppID = foundAppID
        }

        var steamDetails = preloadedSteamDetails
        if steamDetails == nil, let appID {
            if let details = try? await steamClient.fetchStoreDetails(appID: appID, country: country) {
                steamDetails = details
            } else {
                let browse = await steamClient.fetchStoreBrowseItems(appIDs: [appID], country: country)
                steamDetails = browse[appID]
            }
        }

        if let appID, let details = steamDetails {
            if resolvedTitle == nil && !details.title.isEmpty {
                resolvedTitle = details.title
            }
            priceText = details.priceText
            discountPercent = details.discountPercent
            let steamAbout = GameAboutMetadata(
                summary: details.shortDescription.isEmpty ? nil : details.shortDescription,
                genres: details.genres,
                categories: details.categories,
                developers: details.developers,
                publishers: details.publishers,
                releaseYear: details.releaseYear,
                screenshotURLs: details.screenshotURLs,
                videos: details.videos,
                criticSummary: details.criticSummary,
                storeURL: "https://store.steampowered.com/app/\(appID)/",
                sourceLabel: "Steam"
            )
            about = mergeAbout(primary: about, fallback: steamAbout)
            platforms.insert(.steam)
            if coverURL == nil {
                coverURL = details.libraryCoverURL
                    ?? details.headerImageURL
                    ?? "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/library_600x900_2x.jpg"
            }
            sources.append("Steam")
        }

        // 3. Best-effort OpenCritic lookup (enriches Top Critics Average + Critics Recommend %).
        for candidateQuery in queries {
            if let oc = try? await fetchOpenCriticSummary(title: candidateQuery) {
                about.criticSummary = oc
                if !sources.contains("OpenCritic") {
                    sources.append("OpenCritic")
                }
                break
            }
        }

        guard !sources.isEmpty else {
            throw GameMetadataError.noMatchFound
        }

        about.sourceLabel = sources.joined(separator: " · ")
        about.fetchedAt = Date()
        return GameMetadataEnrichment(
            about: about,
            availablePlatforms: StorePlatform.allCases.filter { platforms.contains($0) },
            coverImageURL: coverURL,
            discoveredSteamAppID: discoveredAppID,
            resolvedTitle: resolvedTitle,
            priceText: priceText,
            discountPercent: discountPercent
        )
    }

    // MARK: - Live Catalog Autocomplete (RAWG + IGDB + Zero-Key Steam Store Search)

    /// Live game autocomplete across Steam (zero-key), RAWG (optional single key), and IGDB (optional Twitch key).
    /// Also auto-detects pasted Steam Store URLs or numeric App IDs.
    public func searchCatalog(
        query: String,
        country: String = "US",
        rawgAPIKey: String? = nil,
        igdbClientID: String? = nil,
        igdbClientSecret: String? = nil,
        limit: Int = 8
    ) async -> [GameSearchSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        // Direct Steam URL or numeric App ID paste resolves immediately to that exact title.
        if trimmed.contains("steampowered.com") || trimmed.allSatisfy(\.isNumber),
           let appID = SteamClient.parseAppID(from: trimmed) {
            let steamClient = SteamClient(session: session)
            if let details = try? await steamClient.fetchStoreDetails(appID: appID, country: country) {
                return [
                    GameSearchSuggestion(
                        id: "steam:\(appID)",
                        title: details.title,
                        releaseYear: details.releaseYear,
                        coverURL: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/library_600x900_2x.jpg",
                        availablePlatforms: [.steam],
                        steamAppID: appID,
                        metacriticScore: details.criticSummary?.score,
                        genres: details.genres,
                        summary: details.shortDescription.isEmpty ? nil : details.shortDescription,
                        sourceName: "Steam"
                    )
                ]
            }
        }

        let cleanRAWG = rawgAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasRAWG = cleanRAWG?.isEmpty == false
        let cleanIGDBID = igdbClientID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanIGDBSecret = igdbClientSecret?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasIGDB = cleanIGDBID?.isEmpty == false && cleanIGDBSecret?.isEmpty == false

        async let rawgTask: [GameSearchSuggestion] = hasRAWG
            ? ((try? await searchRAWG(query: trimmed, apiKey: cleanRAWG!, limit: limit)) ?? [])
            : []
        async let igdbTask: [GameSearchSuggestion] = hasIGDB
            ? ((try? await searchIGDB(query: trimmed, clientID: cleanIGDBID!, clientSecret: cleanIGDBSecret!, limit: limit)) ?? [])
            : []
        async let steamTask: [GameSearchSuggestion] = (try? await searchSteamSuggestions(query: trimmed, country: country, limit: limit)) ?? []

        let (rawgResults, igdbResults, steamResults) = await (rawgTask, igdbTask, steamTask)

        // Merge in priority order (IGDB -> RAWG -> Steam) and enrich overlapping titles with Steam AppIDs & unioned platforms.
        return Self.mergeSearchSuggestions(
            primary: igdbResults + rawgResults,
            secondary: steamResults,
            limit: limit
        )
    }

    public static func mergeSearchSuggestions(
        primary: [GameSearchSuggestion],
        secondary: [GameSearchSuggestion],
        limit: Int = 8
    ) -> [GameSearchSuggestion] {
        var orderedKeys: [String] = []
        var byKey: [String: GameSearchSuggestion] = [:]

        func ingest(_ item: GameSearchSuggestion) {
            let key = TitleNormalizer.strictKey(for: item.title)
            guard !key.isEmpty else { return }
            if let existing = byKey[key] {
                let mergedPlatforms = StorePlatform.allCases.filter {
                    existing.availablePlatforms.contains($0) || item.availablePlatforms.contains($0)
                }
                let merged = GameSearchSuggestion(
                    id: existing.id,
                    title: existing.title,
                    releaseYear: existing.releaseYear ?? item.releaseYear,
                    coverURL: existing.coverURL ?? item.coverURL,
                    availablePlatforms: mergedPlatforms,
                    steamAppID: existing.steamAppID ?? item.steamAppID,
                    rawgID: existing.rawgID ?? item.rawgID,
                    metacriticScore: existing.metacriticScore ?? item.metacriticScore,
                    genres: !existing.genres.isEmpty ? existing.genres : item.genres,
                    summary: existing.summary ?? item.summary,
                    sourceName: existing.sourceName
                )
                byKey[key] = merged
            } else {
                orderedKeys.append(key)
                byKey[key] = item
            }
        }

        for item in primary { ingest(item) }
        for item in secondary { ingest(item) }

        return orderedKeys.prefix(limit).compactMap { byKey[$0] }
    }

    public func searchSteamSuggestions(query: String, country: String = "US", limit: Int = 8) async throws -> [GameSearchSuggestion] {
        var components = URLComponents(string: "https://store.steampowered.com/api/storesearch/")!
        components.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "l", value: "english"),
            URLQueryItem(name: "cc", value: country.lowercased())
        ]
        let (data, response) = try await session.data(from: components.url!)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }
        return Array(Self.parseSteamSearchSuggestions(data: data).prefix(limit))
    }

    public static func parseSteamSearchSuggestions(data: Data) -> [GameSearchSuggestion] {
        guard let decoded = try? JSONDecoder().decode(RawSteamSearchResponse.self, from: data) else {
            return []
        }
        return decoded.items.map { item in
            let meta = item.metascore.flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
            let cover = "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(item.id)/library_600x900.jpg"
            return GameSearchSuggestion(
                id: "steam:\(item.id)",
                title: item.name,
                releaseYear: nil,
                coverURL: item.tinyImage ?? cover,
                availablePlatforms: [.steam],
                steamAppID: item.id,
                metacriticScore: meta,
                sourceName: "Steam"
            )
        }
    }

    // MARK: - RAWG Search & Enrichment (Optional Single Free API Key)

    public func searchRAWG(query: String, apiKey: String, limit: Int = 8) async throws -> [GameSearchSuggestion] {
        var components = URLComponents(string: "https://api.rawg.io/api/games")!
        components.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "page_size", value: String(max(1, min(limit, 12))))
        ]
        let (data, response) = try await session.data(from: components.url!)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }
        return Self.parseRAWGSearchResults(data: data)
    }

    public static func parseRAWGSearchResults(data: Data) -> [GameSearchSuggestion] {
        guard let decoded = try? JSONDecoder().decode(RawRAWGSearchResponse.self, from: data) else {
            return []
        }
        return decoded.results.map { item in
            let platforms = Self.mapRAWGPlatforms(item.platforms ?? [])
            let year = item.released.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
            return GameSearchSuggestion(
                id: "rawg:\(item.id)",
                title: item.name,
                releaseYear: year,
                coverURL: item.backgroundImage,
                availablePlatforms: platforms,
                rawgID: item.id,
                metacriticScore: item.metacritic,
                genres: (item.genres ?? []).map(\.name),
                sourceName: "RAWG"
            )
        }
    }

    public func fetchFromRAWG(title: String, apiKey: String) async throws -> GameMetadataEnrichment? {
        let matches = try await searchRAWG(query: title, apiKey: apiKey, limit: 5)
        let strict = TitleNormalizer.strictKey(for: title)
        let relaxed = TitleNormalizer.relaxedKey(for: title)
        guard let best = matches.first(where: { TitleNormalizer.strictKey(for: $0.title) == strict })
            ?? matches.first(where: { TitleNormalizer.relaxedKey(for: $0.title) == relaxed })
            ?? matches.first,
              let rawgID = best.rawgID else {
            return nil
        }
        return try await fetchFromRAWG(rawgID: rawgID, apiKey: apiKey)
    }

    public func fetchFromRAWG(rawgID: Int, apiKey: String) async throws -> GameMetadataEnrichment? {
        var detailURL = URLComponents(string: "https://api.rawg.io/api/games/\(rawgID)")!
        detailURL.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        var screensURL = URLComponents(string: "https://api.rawg.io/api/games/\(rawgID)/screenshots")!
        screensURL.queryItems = [URLQueryItem(name: "key", value: apiKey)]

        async let detailReq = session.data(from: detailURL.url!)
        async let screensReq = session.data(from: screensURL.url!)

        let (detailData, detailResp) = try await detailReq
        guard let detailHTTP = detailResp as? HTTPURLResponse, (200...299).contains(detailHTTP.statusCode) else {
            return nil
        }
        let screensData = (try? await screensReq)?.0
        return Self.parseRAWGGameDetail(data: detailData, screenshotsData: screensData)
    }

    public static func parseRAWGGameDetail(data: Data, screenshotsData: Data? = nil) -> GameMetadataEnrichment? {
        guard let detail = try? JSONDecoder().decode(RawRAWGGameDetail.self, from: data) else {
            return nil
        }
        let screenshots: [String]
        if let screenshotsData,
           let parsedScreens = try? JSONDecoder().decode(RawRAWGScreenshotsResponse.self, from: screenshotsData) {
            screenshots = parsedScreens.results.prefix(8).map(\.image)
        } else {
            screenshots = []
        }

        let platforms = Self.mapRAWGPlatforms(detail.platforms ?? [])
        let year = detail.released.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let critic: CriticReviewSummary? = detail.metacritic.flatMap { score in
            guard score > 0 else { return nil }
            return CriticReviewSummary(
                sourceName: "Metacritic",
                score: score,
                recommendPercent: nil,
                url: detail.metacriticURL?.isEmpty == false ? detail.metacriticURL : nil
            )
        }
        let cleanedSummary = detail.descriptionRaw?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n\n")
            .first

        let about = GameAboutMetadata(
            summary: cleanedSummary?.isEmpty == false ? cleanedSummary : nil,
            genres: (detail.genres ?? []).map(\.name),
            categories: (detail.tags ?? []).prefix(4).map(\.name),
            developers: (detail.developers ?? []).map(\.name),
            publishers: (detail.publishers ?? []).map(\.name),
            releaseYear: year,
            screenshotURLs: screenshots,
            videos: [],
            criticSummary: critic,
            storeURL: detail.website?.isEmpty == false ? detail.website : nil,
            sourceLabel: "RAWG",
            fetchedAt: Date()
        )
        return GameMetadataEnrichment(
            about: about,
            availablePlatforms: platforms,
            coverImageURL: detail.backgroundImage
        )
    }

    private static func mapRAWGPlatforms(_ wrappers: [RawRAWGPlatformWrapper]) -> [StorePlatform] {
        let slugs = Set(wrappers.map { $0.platform.slug.lowercased() })
        var result: [StorePlatform] = []
        if slugs.contains("pc") || slugs.contains("macos") || slugs.contains("linux") {
            result.append(.steam)
        }
        if slugs.contains("nintendo-switch") || slugs.contains("nintendo-switch-2") {
            result.append(.nintendoSwitch)
        }
        if slugs.contains("playstation5") || slugs.contains("playstation4") {
            result.append(.ps5)
        }
        return result
    }

    public func searchIGDB(
        query: String,
        clientID: String,
        clientSecret: String,
        limit: Int = 8
    ) async throws -> [GameSearchSuggestion] {
        let token = try await fetchTwitchToken(clientID: clientID, clientSecret: clientSecret)
        let escaped = query.replacingOccurrences(of: "\"", with: "")
        let body = """
        search "\(escaped)";
        fields name,first_release_date,aggregated_rating,platforms,genres.name,cover.image_id;
        limit \(max(1, min(limit, 12)));
        """
        var req = URLRequest(url: URL(string: "https://api.igdb.com/v4/games")!)
        req.httpMethod = "POST"
        req.setValue(clientID, forHTTPHeaderField: "Client-ID")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(body.utf8)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let items = try? JSONDecoder().decode([RawIGDBGame].self, from: data) else {
            return []
        }
        return items.map { item in
            let rawPlatforms = Set(item.platforms ?? [])
            var platforms: [StorePlatform] = []
            if rawPlatforms.contains(6) { platforms.append(.steam) }
            if rawPlatforms.contains(130) || rawPlatforms.contains(508) { platforms.append(.nintendoSwitch) }
            if rawPlatforms.contains(167) || rawPlatforms.contains(48) { platforms.append(.ps5) }
            let year: String? = item.firstReleaseDate.map { ts in
                let date = Date(timeIntervalSince1970: TimeInterval(ts))
                return String(Calendar(identifier: .gregorian).component(.year, from: date))
            }
            let cover = item.cover.map { "https://images.igdb.com/igdb/image/upload/t_cover_big/\($0.imageId).jpg" }
            let score = item.aggregatedRating.flatMap { $0 > 0 ? Int($0.rounded()) : nil }
            return GameSearchSuggestion(
                id: "igdb:\(TitleNormalizer.strictKey(for: item.name)):\(year ?? "")",
                title: item.name,
                releaseYear: year,
                coverURL: cover,
                availablePlatforms: platforms,
                metacriticScore: score,
                genres: (item.genres ?? []).map(\.name),
                sourceName: "IGDB"
            )
        }
    }

    // MARK: - Steam Store Search (No Key Required)

    public func searchSteamAppID(title: String, country: String = "US") async throws -> Int? {
        var components = URLComponents(string: "https://store.steampowered.com/api/storesearch/")!
        components.queryItems = [
            URLQueryItem(name: "term", value: title),
            URLQueryItem(name: "l", value: "english"),
            URLQueryItem(name: "cc", value: country.lowercased())
        ]
        let (data, response) = try await session.data(from: components.url!)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        return Self.parseSteamSearchBestAppID(data: data, forTitle: title)
    }

    public static func parseSteamSearchBestAppID(data: Data, forTitle title: String) -> Int? {
        guard let decoded = try? JSONDecoder().decode(RawSteamSearchResponse.self, from: data) else {
            return nil
        }
        let strictTarget = TitleNormalizer.strictKey(for: title)
        let relaxedTarget = TitleNormalizer.relaxedKey(for: title)
        if let exact = decoded.items.first(where: { TitleNormalizer.strictKey(for: $0.name) == strictTarget }) {
            return exact.id
        }
        if let loose = decoded.items.first(where: { TitleNormalizer.relaxedKey(for: $0.name) == relaxedTarget }) {
            return loose.id
        }
        return nil
    }

    // MARK: - Best-Effort OpenCritic

    public func fetchOpenCriticSummary(title: String) async throws -> CriticReviewSummary? {
        var searchComponents = URLComponents(string: "https://api.opencritic.com/api/game/search")!
        searchComponents.queryItems = [URLQueryItem(name: "criteria", value: title)]
        var searchReq = URLRequest(url: searchComponents.url!)
        searchReq.setValue("GameSync/1.0", forHTTPHeaderField: "User-Agent")

        let (searchData, searchResp) = try await session.data(for: searchReq)
        guard let http = searchResp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let ocID = Self.parseOpenCriticBestMatchID(data: searchData, forTitle: title) else {
            return nil
        }

        var detailReq = URLRequest(url: URL(string: "https://api.opencritic.com/api/game/\(ocID)")!)
        detailReq.setValue("GameSync/1.0", forHTTPHeaderField: "User-Agent")
        let (detailData, detailResp) = try await session.data(for: detailReq)
        guard let detailHTTP = detailResp as? HTTPURLResponse, (200...299).contains(detailHTTP.statusCode) else {
            return nil
        }
        return Self.parseOpenCriticDetail(data: detailData, id: ocID)
    }

    public static func parseOpenCriticBestMatchID(data: Data, forTitle title: String) -> Int? {
        guard let items = try? JSONDecoder().decode([RawOpenCriticSearchItem].self, from: data) else {
            return nil
        }
        let target = TitleNormalizer.strictKey(for: title)
        if let exact = items.first(where: { TitleNormalizer.strictKey(for: $0.name) == target }) {
            return exact.id
        }
        return items.first(where: { ($0.dist ?? 1.0) <= 0.18 })?.id
    }

    public static func parseOpenCriticDetail(data: Data, id: Int) -> CriticReviewSummary? {
        guard let decoded = try? JSONDecoder().decode(RawOpenCriticDetail.self, from: data),
              let rawScore = decoded.topCriticScore, rawScore > 0 else {
            return nil
        }
        let rec: Int? = decoded.percentRecommended.flatMap { $0 > 0 ? Int($0.rounded()) : nil }
        let slug = decoded.name
            .map { raw in
                raw.lowercased()
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                    .joined(separator: "-")
            }
            .flatMap { $0.isEmpty ? nil : $0 }
        let pageURL = slug.map { "https://opencritic.com/game/\(id)/\($0)" } ?? "https://opencritic.com/game/\(id)/"
        return CriticReviewSummary(
            sourceName: "OpenCritic",
            score: Int(rawScore.rounded()),
            recommendPercent: rec,
            url: pageURL
        )
    }

    // MARK: - Optional IGDB v4 (Twitch OAuth)

    public func fetchFromIGDB(
        title: String,
        clientID: String,
        clientSecret: String
    ) async throws -> GameMetadataEnrichment? {
        let token = try await fetchTwitchToken(clientID: clientID, clientSecret: clientSecret)

        let escaped = title.replacingOccurrences(of: "\"", with: "")
        let query = """
        search "\(escaped)";
        fields name,summary,first_release_date,aggregated_rating,aggregated_rating_count,platforms,genres.name,game_modes.name,involved_companies.developer,involved_companies.publisher,involved_companies.company.name,cover.image_id,screenshots.image_id,videos.name,videos.video_id;
        limit 6;
        """

        var req = URLRequest(url: URL(string: "https://api.igdb.com/v4/games")!)
        req.httpMethod = "POST"
        req.setValue(clientID, forHTTPHeaderField: "Client-ID")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(query.utf8)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        return Self.parseIGDBGames(data: data, forTitle: title)
    }

    public static func parseIGDBGames(data: Data, forTitle title: String) -> GameMetadataEnrichment? {
        guard let items = try? JSONDecoder().decode([RawIGDBGame].self, from: data), !items.isEmpty else {
            return nil
        }
        let strict = TitleNormalizer.strictKey(for: title)
        let relaxed = TitleNormalizer.relaxedKey(for: title)
        let best = items.first(where: { TitleNormalizer.strictKey(for: $0.name) == strict })
            ?? items.first(where: { TitleNormalizer.relaxedKey(for: $0.name) == relaxed })
            ?? items.first!

        var platforms: [StorePlatform] = []
        let rawPlatforms = Set(best.platforms ?? [])
        if rawPlatforms.contains(6) { platforms.append(.steam) } // PC (Windows)
        if rawPlatforms.contains(130) || rawPlatforms.contains(508) { platforms.append(.nintendoSwitch) } // Switch / Switch 2
        if rawPlatforms.contains(167) || rawPlatforms.contains(48) { platforms.append(.ps5) } // PS5 / PS4

        let releaseYear: String? = best.firstReleaseDate.map { ts in
            let date = Date(timeIntervalSince1970: TimeInterval(ts))
            let year = Calendar(identifier: .gregorian).component(.year, from: date)
            return String(year)
        }

        let screenshots = (best.screenshots ?? []).prefix(8).map {
            "https://images.igdb.com/igdb/image/upload/t_screenshot_big/\($0.imageId).jpg"
        }

        let videos: [GameMediaVideo] = (best.videos ?? []).prefix(4).map { v in
            GameMediaVideo(
                id: v.videoId,
                title: v.name ?? "Trailer",
                thumbnailURL: "https://i.ytimg.com/vi/\(v.videoId)/hqdefault.jpg",
                videoURL: "https://www.youtube.com/watch?v=\(v.videoId)"
            )
        }

        let developers = (best.involvedCompanies ?? [])
            .filter { $0.developer == true }
            .compactMap { $0.company?.name }
        let publishers = (best.involvedCompanies ?? [])
            .filter { $0.publisher == true }
            .compactMap { $0.company?.name }

        let critic: CriticReviewSummary? = best.aggregatedRating.flatMap { score in
            score > 0 ? CriticReviewSummary(sourceName: "Critics", score: Int(score.rounded()), recommendPercent: nil, url: nil) : nil
        }

        let coverURL = best.cover.map { "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/\($0.imageId).jpg" }

        let about = GameAboutMetadata(
            summary: best.summary,
            genres: (best.genres ?? []).map(\.name),
            categories: (best.gameModes ?? []).map(\.name),
            developers: developers,
            publishers: publishers,
            releaseYear: releaseYear,
            screenshotURLs: screenshots,
            videos: videos,
            criticSummary: critic,
            storeURL: nil,
            sourceLabel: "IGDB"
        )

        return GameMetadataEnrichment(
            about: about,
            availablePlatforms: platforms,
            coverImageURL: coverURL,
            discoveredSteamAppID: nil
        )
    }

    private func fetchTwitchToken(clientID: String, clientSecret: String) async throws -> String {
        var components = URLComponents(string: "https://id.twitch.tv/oauth2/token")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "client_secret", value: clientSecret),
            URLQueryItem(name: "grant_type", value: "client_credentials")
        ]
        var req = URLRequest(url: components.url!)
        req.httpMethod = "POST"
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(RawTwitchToken.self, from: data) else {
            throw GameMetadataError.invalidCredentials
        }
        return decoded.accessToken
    }

    private func mergeAbout(primary: GameAboutMetadata, fallback: GameAboutMetadata) -> GameAboutMetadata {
        GameAboutMetadata(
            summary: (primary.summary?.isEmpty == false ? primary.summary : nil) ?? fallback.summary,
            genres: !primary.genres.isEmpty ? primary.genres : fallback.genres,
            categories: !primary.categories.isEmpty ? primary.categories : fallback.categories,
            developers: !primary.developers.isEmpty ? primary.developers : fallback.developers,
            publishers: !primary.publishers.isEmpty ? primary.publishers : fallback.publishers,
            releaseYear: primary.releaseYear ?? fallback.releaseYear,
            screenshotURLs: !primary.screenshotURLs.isEmpty ? primary.screenshotURLs : fallback.screenshotURLs,
            videos: !primary.videos.isEmpty ? primary.videos : fallback.videos,
            criticSummary: primary.criticSummary ?? fallback.criticSummary,
            storeURL: primary.storeURL ?? fallback.storeURL,
            sourceLabel: primary.sourceLabel ?? fallback.sourceLabel,
            fetchedAt: primary.fetchedAt ?? fallback.fetchedAt
        )
    }
}

// MARK: - Wire Payloads

private struct RawSteamSearchResponse: Decodable {
    let items: [RawSteamSearchItem]
}

private struct RawSteamSearchItem: Decodable {
    let id: Int
    let name: String
    let tinyImage: String?
    let metascore: String?

    enum CodingKeys: String, CodingKey {
        case id, name, metascore
        case tinyImage = "tiny_image"
    }
}

private struct RawRAWGSearchResponse: Decodable {
    let results: [RawRAWGSearchItem]
}

private struct RawRAWGSearchItem: Decodable {
    let id: Int
    let name: String
    let released: String?
    let backgroundImage: String?
    let metacritic: Int?
    let platforms: [RawRAWGPlatformWrapper]?
    let genres: [RawRAWGNamed]?

    enum CodingKeys: String, CodingKey {
        case id, name, released, metacritic, platforms, genres
        case backgroundImage = "background_image"
    }
}

private struct RawRAWGGameDetail: Decodable {
    let id: Int
    let name: String
    let descriptionRaw: String?
    let released: String?
    let backgroundImage: String?
    let metacritic: Int?
    let metacriticURL: String?
    let website: String?
    let platforms: [RawRAWGPlatformWrapper]?
    let genres: [RawRAWGNamed]?
    let tags: [RawRAWGNamed]?
    let developers: [RawRAWGNamed]?
    let publishers: [RawRAWGNamed]?

    enum CodingKeys: String, CodingKey {
        case id, name, released, metacritic, website, platforms, genres, tags, developers, publishers
        case descriptionRaw = "description_raw"
        case backgroundImage = "background_image"
        case metacriticURL = "metacritic_url"
    }
}

private struct RawRAWGScreenshotsResponse: Decodable {
    let results: [RawRAWGScreenshot]
}

private struct RawRAWGScreenshot: Decodable {
    let image: String
}

private struct RawRAWGPlatformWrapper: Decodable {
    let platform: RawRAWGPlatform
}

private struct RawRAWGPlatform: Decodable {
    let slug: String
}

private struct RawRAWGNamed: Decodable {
    let name: String
}

private struct RawOpenCriticSearchItem: Decodable {
    let id: Int
    let name: String
    let dist: Double?
}

private struct RawOpenCriticDetail: Decodable {
    let name: String?
    let topCriticScore: Double?
    let percentRecommended: Double?
}

private struct RawTwitchToken: Decodable {
    let accessToken: String
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

private struct RawIGDBGame: Decodable {
    let name: String
    let summary: String?
    let firstReleaseDate: Int?
    let aggregatedRating: Double?
    let platforms: [Int]?
    let genres: [RawIGDBNamed]?
    let gameModes: [RawIGDBNamed]?
    let involvedCompanies: [RawIGDBCompanyRole]?
    let cover: RawIGDBImage?
    let screenshots: [RawIGDBImage]?
    let videos: [RawIGDBVideo]?

    enum CodingKeys: String, CodingKey {
        case name, summary, platforms, genres, cover, screenshots, videos
        case firstReleaseDate = "first_release_date"
        case aggregatedRating = "aggregated_rating"
        case gameModes = "game_modes"
        case involvedCompanies = "involved_companies"
    }
}

private struct RawIGDBNamed: Decodable {
    let name: String
}

private struct RawIGDBCompanyRole: Decodable {
    let developer: Bool?
    let publisher: Bool?
    let company: RawIGDBNamed?
}

private struct RawIGDBImage: Decodable {
    let imageId: String
    enum CodingKeys: String, CodingKey {
        case imageId = "image_id"
    }
}

private struct RawIGDBVideo: Decodable {
    let name: String?
    let videoId: String
    enum CodingKeys: String, CodingKey {
        case name
        case videoId = "video_id"
    }
}
