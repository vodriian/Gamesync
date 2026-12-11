import Foundation

public struct SteamOwnedGame: Hashable, Sendable {
    public let appID: Int
    public let name: String
    public let playtimeMinutes: Int
    public let lastPlayedUnix: Int?
    public let platformPlaytime: PlatformPlaytime

    public init(
        appID: Int,
        name: String,
        playtimeMinutes: Int,
        lastPlayedUnix: Int? = nil,
        platformPlaytime: PlatformPlaytime = PlatformPlaytime()
    ) {
        self.appID = appID
        self.name = name
        self.playtimeMinutes = playtimeMinutes
        self.lastPlayedUnix = lastPlayedUnix
        self.platformPlaytime = platformPlaytime
    }
}

public struct SteamWishlistItem: Hashable, Sendable {
    public let appID: Int
    public let priority: Int
    public let dateAddedUnix: Int

    public init(appID: Int, priority: Int, dateAddedUnix: Int = 0) {
        self.appID = appID
        self.priority = priority
        self.dateAddedUnix = dateAddedUnix
    }
}

public struct SteamStoreDetails: Hashable, Sendable {
    public let appID: Int
    public let title: String
    public let shortDescription: String
    public let genres: [String]
    public let releaseYear: String?
    public let priceText: String?
    public let discountPercent: Int?
    public let categories: [String]
    public let developers: [String]
    public let publishers: [String]
    public let screenshotURLs: [String]
    public let videos: [GameMediaVideo]
    public let criticSummary: CriticReviewSummary?
    public let headerImageURL: String?
    public let libraryCoverURL: String?

    public init(
        appID: Int,
        title: String,
        shortDescription: String,
        genres: [String],
        releaseYear: String? = nil,
        priceText: String? = nil,
        discountPercent: Int? = nil,
        categories: [String] = [],
        developers: [String] = [],
        publishers: [String] = [],
        screenshotURLs: [String] = [],
        videos: [GameMediaVideo] = [],
        criticSummary: CriticReviewSummary? = nil,
        headerImageURL: String? = nil,
        libraryCoverURL: String? = nil
    ) {
        self.appID = appID
        self.title = title
        self.shortDescription = shortDescription
        self.genres = genres
        self.releaseYear = releaseYear
        self.priceText = priceText
        self.discountPercent = discountPercent
        self.categories = categories
        self.developers = developers
        self.publishers = publishers
        self.screenshotURLs = screenshotURLs
        self.videos = videos
        self.criticSummary = criticSummary
        self.headerImageURL = headerImageURL
        self.libraryCoverURL = libraryCoverURL
    }
}

public enum SteamClientError: Error, LocalizedError, Sendable {
    case invalidAccountInput
    case invalidResponse
    case httpStatus(Int)
    case accountNotFound
    case privateOrEmptyLibrary

    public var errorDescription: String? {
        switch self {
        case .invalidAccountInput:
            "Enter a SteamID64, profile URL, or custom profile name."
        case .invalidResponse:
            "Steam returned an unexpected response."
        case .httpStatus(let code):
            "Steam returned HTTP \(code). Check your API key and profile visibility."
        case .accountNotFound:
            "Steam profile was not found."
        case .privateOrEmptyLibrary:
            "Steam returned no owned games. Check that Game details are public in Steam privacy settings."
        }
    }
}

/// Async Steam Web API and Store client. Errors never expose the user's API key.
public struct SteamClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Parses a Steam Store URL or bare numeric App ID (e.g. `https://store.steampowered.com/app/1145360/Hades/` -> `1145360`).
    public static func parseAppID(from input: String) -> Int? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = Int(trimmed), direct > 0 {
            return direct
        }
        if let range = trimmed.range(of: #"/app/(\d+)"#, options: .regularExpression) {
            let digits = trimmed[range].replacingOccurrences(of: "/app/", with: "")
            if let id = Int(digits), id > 0 {
                return id
            }
        }
        return nil
    }

    public func resolveAccount(apiKey: String, input rawInput: String) async throws -> String {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if Self.isSteamID64(input) {
            return input
        }

        for prefix in ["https://steamcommunity.com/profiles/", "http://steamcommunity.com/profiles/"] {
            if input.hasPrefix(prefix) {
                let candidate = String(input.dropFirst(prefix.count))
                guard Self.isSteamID64(candidate) else { throw SteamClientError.invalidAccountInput }
                return candidate
            }
        }

        var vanity = input
        for prefix in ["https://steamcommunity.com/id/", "http://steamcommunity.com/id/"] {
            if vanity.hasPrefix(prefix) {
                vanity = String(vanity.dropFirst(prefix.count))
            }
        }

        guard !vanity.isEmpty, vanity.count <= 100 else {
            throw SteamClientError.invalidAccountInput
        }

        var components = URLComponents(string: "https://api.steampowered.com/ISteamUser/ResolveVanityURL/v1/")!
        components.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "vanityurl", value: vanity)
        ]

        let data = try await fetchData(from: components.url!)
        let decoded = try JSONDecoder().decode(ResolveVanityResponse.self, from: data)
        guard let steamID = decoded.response.steamid, Self.isSteamID64(steamID) else {
            throw SteamClientError.accountNotFound
        }
        return steamID
    }

    public func fetchOwnedGames(apiKey: String, steamID64: String) async throws -> [SteamOwnedGame] {
        var components = URLComponents(string: "https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/")!
        components.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "steamid", value: steamID64),
            URLQueryItem(name: "include_appinfo", value: "1"),
            URLQueryItem(name: "include_played_free_games", value: "1")
        ]

        let data = try await fetchData(from: components.url!)
        let decoded = try JSONDecoder().decode(OwnedGamesResponse.self, from: data)
        guard let rawGames = decoded.response.games, !rawGames.isEmpty else {
            throw SteamClientError.privateOrEmptyLibrary
        }

        return rawGames.map { g in
            SteamOwnedGame(
                appID: g.appid,
                name: g.name ?? "App \(g.appid)",
                playtimeMinutes: g.playtimeForever ?? 0,
                lastPlayedUnix: (g.rtimeLastPlayed ?? 0) > 0 ? g.rtimeLastPlayed : nil,
                platformPlaytime: PlatformPlaytime(
                    windows: g.playtimeWindowsForever ?? 0,
                    mac: g.playtimeMacForever ?? 0,
                    linux: g.playtimeLinuxForever ?? 0,
                    deck: g.playtimeDeckForever ?? 0
                )
            )
        }
    }

    public func fetchWishlist(steamID64: String) async throws -> [SteamWishlistItem] {
        var components = URLComponents(string: "https://api.steampowered.com/IWishlistService/GetWishlist/v1/")!
        components.queryItems = [URLQueryItem(name: "steamid", value: steamID64)]

        let data = try await fetchData(from: components.url!)
        let decoded = try JSONDecoder().decode(WishlistResponse.self, from: data)
        return (decoded.response.items ?? []).map {
            SteamWishlistItem(appID: $0.appid, priority: $0.priority ?? 0, dateAddedUnix: $0.dateAdded ?? 0)
        }
    }

    public func fetchStoreDetails(appID: Int, country: String = "US") async throws -> SteamStoreDetails? {
        var components = URLComponents(string: "https://store.steampowered.com/api/appdetails")!
        components.queryItems = [
            URLQueryItem(name: "appids", value: String(appID)),
            URLQueryItem(name: "cc", value: country.lowercased()),
            URLQueryItem(name: "l", value: "english")
        ]

        let data = try await fetchData(from: components.url!)
        let wrapper = try JSONDecoder().decode([String: StoreAppWrapper].self, from: data)
        guard let entry = wrapper[String(appID)], entry.success, let details = entry.data else {
            return nil
        }

        let year: String? = details.releaseDate?.date.flatMap { raw in
            if let range = raw.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) {
                return String(raw[range])
            }
            return nil
        }

        let priceText: String?
        let discount: Int?
        if details.isFree == true {
            priceText = "Free"
            discount = nil
        } else if let overview = details.priceOverview {
            priceText = overview.finalFormatted
            discount = (overview.discountPercent ?? 0) > 0 ? overview.discountPercent : nil
        } else {
            priceText = nil
            discount = nil
        }

        let screenshots = (details.screenshots ?? []).prefix(8).compactMap { $0.pathThumbnail ?? $0.pathFull }
        let videos: [GameMediaVideo] = (details.movies ?? []).prefix(4).compactMap { movie in
            guard let thumb = movie.thumbnail, !thumb.isEmpty else { return nil }
            let url = movie.mp4?.max ?? movie.mp4?.q480 ?? movie.webm?.max ?? "https://store.steampowered.com/app/\(appID)/"
            return GameMediaVideo(
                id: String(movie.id),
                title: movie.name ?? "Trailer",
                thumbnailURL: thumb,
                videoURL: url
            )
        }
        let critic: CriticReviewSummary? = details.metacritic.map {
            CriticReviewSummary(sourceName: "Metacritic", score: $0.score, recommendPercent: nil, url: $0.url)
        }

        return SteamStoreDetails(
            appID: appID,
            title: details.name,
            shortDescription: details.shortDescription ?? "",
            genres: (details.genres ?? []).map(\.description),
            releaseYear: year,
            priceText: priceText,
            discountPercent: discount,
            categories: (details.categories ?? []).prefix(6).map(\.description),
            developers: details.developers ?? [],
            publishers: details.publishers ?? [],
            screenshotURLs: screenshots,
            videos: videos,
            criticSummary: critic,
            headerImageURL: details.headerImage
        )
    }

    /// Batch-resolves titles, hashed cover URLs, short descriptions, and regional prices for up to 50 Steam App IDs
    /// per call using Valve's public `IStoreBrowseService/GetItems/v1` endpoint (no API key required).
    public func fetchStoreBrowseItems(appIDs: [Int], country: String = "US") async -> [Int: SteamStoreDetails] {
        let uniqueIDs = Array(Set(appIDs)).sorted()
        guard !uniqueIDs.isEmpty else { return [:] }

        var results: [Int: SteamStoreDetails] = [:]
        let batchSize = 50
        var offset = 0
        while offset < uniqueIDs.count {
            if Task.isCancelled { break }
            let slice = Array(uniqueIDs[offset..<min(offset + batchSize, uniqueIDs.count)])
            offset += batchSize

            let payload: [String: Any] = [
                "ids": slice.map { ["appid": $0] },
                "context": [
                    "language": "english",
                    "country_code": country.uppercased()
                ],
                "data_request": [
                    "include_assets": true,
                    "include_basic_info": true,
                    "include_release": true,
                    "include_screenshots": true
                ]
            ]

            guard let jsonData = try? JSONSerialization.data(withJSONObject: payload),
                  let jsonString = String(data: jsonData, encoding: .utf8) else { continue }

            var components = URLComponents(string: "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/")!
            components.queryItems = [URLQueryItem(name: "input_json", value: jsonString)]
            guard let url = components.url,
                  let data = try? await fetchData(from: url),
                  let parsed = Self.parseStoreBrowseResponse(data) else { continue }

            for (appID, details) in parsed {
                results[appID] = details
            }
        }
        return results
    }

    static func parseStoreBrowseResponse(_ data: Data) -> [Int: SteamStoreDetails]? {
        guard let decoded = try? JSONDecoder().decode(StoreBrowseResponse.self, from: data),
              let items = decoded.response?.storeItems else { return nil }

        var map: [Int: SteamStoreDetails] = [:]
        for item in items {
            guard let appID = item.appid,
                  let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { continue }

            let assetPrefix: String? = item.assets?.assetUrlFormat.map { format in
                let trimmed = format.hasPrefix("http") ? format : "https://shared.fastly.steamstatic.com/store_item_assets/\(format)"
                return trimmed
            }
            func resolveAsset(_ filename: String?) -> String? {
                guard let filename, !filename.isEmpty else { return nil }
                if filename.hasPrefix("http") { return filename }
                if let assetPrefix, assetPrefix.contains("${FILENAME}") {
                    return assetPrefix.replacingOccurrences(of: "${FILENAME}", with: filename)
                }
                return "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/\(filename)"
            }

            let libraryCover = resolveAsset(item.assets?.libraryCapsule2x) ?? resolveAsset(item.assets?.libraryCapsule)
            let headerImage = resolveAsset(item.assets?.header) ?? resolveAsset(item.assets?.mainCapsule)

            let priceText: String?
            let discount: Int?
            if item.isFree == true {
                priceText = "Free"
                discount = nil
            } else if let option = item.bestPurchaseOption {
                priceText = option.formattedFinalPrice
                discount = (option.discountPct ?? 0) > 0 ? option.discountPct : nil
            } else {
                priceText = nil
                discount = nil
            }

            let releaseYear: String? = item.release?.steamReleaseDate.flatMap { ts -> String? in
                guard ts > 0 else { return nil }
                let date = Date(timeIntervalSince1970: TimeInterval(ts))
                let year = Calendar(identifier: .gregorian).component(.year, from: date)
                return (1970...2100).contains(year) ? String(year) : nil
            }

            let screenshots = (item.screenshots?.allAgesScreenshots ?? []).prefix(8).compactMap { shot -> String? in
                guard let filename = shot.filename, !filename.isEmpty else { return nil }
                return filename.hasPrefix("http")
                    ? filename
                    : "https://shared.fastly.steamstatic.com/store_item_assets/\(filename)"
            }

            map[appID] = SteamStoreDetails(
                appID: appID,
                title: name,
                shortDescription: item.basicInfo?.shortDescription ?? "",
                genres: [],
                releaseYear: releaseYear,
                priceText: priceText,
                discountPercent: discount,
                developers: (item.basicInfo?.developers ?? []).compactMap(\.name),
                publishers: (item.basicInfo?.publishers ?? []).compactMap(\.name),
                screenshotURLs: screenshots,
                headerImageURL: headerImage,
                libraryCoverURL: libraryCover
            )
        }
        return map
    }

    /// Downloads the best available Steam vertical cover into `destinationURL`.
    public func downloadCover(appID: Int, to destinationURL: URL, fallbackURLs: [String] = []) async -> Bool {
        var candidates: [String] = []
        for url in fallbackURLs where !url.isEmpty && !candidates.contains(url) {
            candidates.append(url)
        }
        let standard = [
            "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/library_600x900_2x.jpg",
            "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/library_600x900.jpg",
            "https://cdn.akamai.steamstatic.com/steam/apps/\(appID)/library_600x900_2x.jpg",
            "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/header.jpg"
        ]
        for url in standard where !candidates.contains(url) {
            candidates.append(url)
        }

        for rawURL in candidates {
            guard let url = URL(string: rawURL) else { continue }
            if Task.isCancelled { return false }
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      data.count > 1024 else { continue }
                try data.write(to: destinationURL, options: .atomic)
                return true
            } catch {
                continue
            }
        }
        return false
    }

    private func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("GameSync (personal game library)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SteamClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw SteamClientError.httpStatus(http.statusCode)
        }
        return data
    }

    private static func isSteamID64(_ value: String) -> Bool {
        value.count == 17 && value.allSatisfy(\.isASCII) && value.allSatisfy(\.isNumber)
    }
}

/// Pure, deterministic merger that updates Steam metadata without EVER overwriting PersonalData
/// or inferring personal status from playtime.
public enum SteamLibraryMerger {
    public struct MergeResult: Sendable {
        public let games: [Game]
        public let addedCount: Int
        public let updatedCount: Int
        public let skippedDeletedCount: Int

        public init(games: [Game], addedCount: Int, updatedCount: Int, skippedDeletedCount: Int = 0) {
            self.games = games
            self.addedCount = addedCount
            self.updatedCount = updatedCount
            self.skippedDeletedCount = skippedDeletedCount
        }
    }

    public static func mergeOwnedGames(
        _ owned: [SteamOwnedGame],
        into existing: [Game],
        defaultStatusID: String,
        definitions: LibraryDefinitions = LibraryDefinitions(),
        deletedSteamAppIDs: Set<Int> = [],
        readdDeletedGames: Bool = false,
        now: Date = Date()
    ) -> MergeResult {
        var result = existing
        var indexByAppID: [Int: Int] = [:]
        var indexByTitleKey: [String: Int] = [:]
        let steamDeviceID = definitions.defaultDeviceID(for: .steam)
        for (idx, game) in result.enumerated() {
            if let appID = game.steam?.appID {
                indexByAppID[appID] = idx
            }
            let key = TitleNormalizer.strictKey(for: game.title)
            if !key.isEmpty, indexByTitleKey[key] == nil {
                indexByTitleKey[key] = idx
            }
        }

        var added = 0
        var updated = 0
        var skippedDeleted = 0

        for item in owned {
            let daysAgo: Int? = item.lastPlayedUnix.map { ts in
                max(0, Int((now.timeIntervalSince1970 - Double(ts)) / 86_400.0))
            }
            let steamCopy = PlatformCopy(
                state: .owned,
                format: .digital,
                source: .steamSync,
                externalID: String(item.appID),
                playtimeMinutes: item.playtimeMinutes > 0 ? item.playtimeMinutes : nil
            )
            let titleKey = TitleNormalizer.strictKey(for: item.name)
            let matchedIndex = indexByAppID[item.appID] ?? (!titleKey.isEmpty ? indexByTitleKey[titleKey] : nil)

            if let idx = matchedIndex {
                var game = result[idx]
                let wasOwnedOnSteam = game.platformAccess(for: .steam) == .owned
                var steam = game.steam ?? SteamMetadata(appID: item.appID)
                steam.playtimeMinutes = item.playtimeMinutes
                steam.platformPlaytime = item.platformPlaytime
                steam.lastPlayedDaysAgo = daysAgo
                // Once owned, clear active wishlist state.
                steam.wishlist = nil
                game.steam = steam
                // Record Steam ownership while preserving Switch/PS5 copies and personal edits.
                game.personal.platformCopies[.steam] = steamCopy
                if !wasOwnedOnSteam,
                   let steamDeviceID,
                   !game.personal.installedDeviceIDs.contains(steamDeviceID) {
                    game.personal.installedDeviceIDs.append(steamDeviceID)
                }
                if game.title.isEmpty {
                    game.title = item.name
                }
                indexByAppID[item.appID] = idx
                result[idx] = game
                updated += 1
            } else {
                if !readdDeletedGames && deletedSteamAppIDs.contains(item.appID) {
                    skippedDeleted += 1
                    continue
                }
                let installedDevices = steamDeviceID.map { [$0] } ?? []
                // Never infer personal status from playtime — always use defaultStatusID.
                let newGame = Game(
                    title: item.name,
                    summary: "",
                    coverResource: nil,
                    personal: PersonalData(
                        statusID: defaultStatusID,
                        boardOrder: result.count,
                        installedDeviceIDs: installedDevices,
                        platformCopies: [.steam: steamCopy]
                    ),
                    steam: SteamMetadata(
                        appID: item.appID,
                        playtimeMinutes: item.playtimeMinutes,
                        platformPlaytime: item.platformPlaytime,
                        lastPlayedDaysAgo: daysAgo
                    )
                )
                let newIndex = result.count
                indexByAppID[item.appID] = newIndex
                if !titleKey.isEmpty {
                    indexByTitleKey[titleKey] = newIndex
                }
                result.append(newGame)
                added += 1
            }
        }

        return MergeResult(games: result, addedCount: added, updatedCount: updated, skippedDeletedCount: skippedDeleted)
    }

    public static func mergeWishlist(
        _ wishlistItems: [SteamWishlistItem],
        into existing: [Game],
        deletedSteamAppIDs: Set<Int> = [],
        readdDeletedGames: Bool = false
    ) -> MergeResult {
        var result = existing
        var indexByAppID: [Int: Int] = [:]
        for (idx, game) in result.enumerated() {
            if let appID = game.steam?.appID {
                indexByAppID[appID] = idx
            }
        }

        var added = 0
        var updated = 0
        var skippedDeleted = 0

        for item in wishlistItems {
            if let idx = indexByAppID[item.appID] {
                var game = result[idx]
                // Only update wishlist metadata if the game is already wishlisted (never downgrade owned games).
                if game.isWishlisted {
                    game.steam?.wishlist?.priority = item.priority
                    game.steam?.wishlist?.removed = false
                    result[idx] = game
                    updated += 1
                }
            } else {
                if !readdDeletedGames && deletedSteamAppIDs.contains(item.appID) {
                    skippedDeleted += 1
                    continue
                }
                let newGame = Game(
                    title: "Steam App \(item.appID)",
                    summary: "",
                    coverResource: nil,
                    personal: PersonalData(statusID: "wishlist", boardOrder: result.count),
                    steam: SteamMetadata(
                        appID: item.appID,
                        wishlist: WishlistEntry(priority: item.priority, removed: false)
                    )
                )
                indexByAppID[item.appID] = result.count
                result.append(newGame)
                added += 1
            }
        }

        return MergeResult(games: result, addedCount: added, updatedCount: updated, skippedDeletedCount: skippedDeleted)
    }

    public static func applyStoreDetails(_ details: SteamStoreDetails, to game: inout Game) {
        if game.title.isEmpty || game.title.hasPrefix("Steam App ") || game.title.hasPrefix("App ") {
            game.title = details.title
        }
        if game.summary.isEmpty && !details.shortDescription.isEmpty {
            game.summary = details.shortDescription
        }
        var steam = game.steam ?? SteamMetadata(appID: details.appID)
        if !details.genres.isEmpty {
            steam.genres = details.genres
        }
        if let year = details.releaseYear {
            steam.releaseYear = year
        }
        if !details.categories.isEmpty {
            steam.categories = details.categories
        }
        if !details.developers.isEmpty {
            steam.developers = details.developers
        }
        if !details.publishers.isEmpty {
            steam.publishers = details.publishers
        }
        if !details.screenshotURLs.isEmpty {
            steam.screenshotURLs = details.screenshotURLs
        }
        if !details.videos.isEmpty {
            steam.videos = details.videos
        }
        if let critic = details.criticSummary {
            steam.criticSummary = critic
        }
        if steam.wishlist != nil {
            steam.wishlist?.priceText = details.priceText
            steam.wishlist?.discountPercent = details.discountPercent
        }
        game.steam = steam
    }
}

// MARK: - Steam wire payloads

private struct ResolveVanityResponse: Decodable {
    let response: Inner
    struct Inner: Decodable {
        let steamid: String?
    }
}

private struct OwnedGamesResponse: Decodable {
    let response: Inner
    struct Inner: Decodable {
        let games: [RawOwnedGame]?
    }
}

private struct RawOwnedGame: Decodable {
    let appid: Int
    let name: String?
    let playtimeForever: Int?
    let rtimeLastPlayed: Int?
    let playtimeWindowsForever: Int?
    let playtimeMacForever: Int?
    let playtimeLinuxForever: Int?
    let playtimeDeckForever: Int?

    enum CodingKeys: String, CodingKey {
        case appid, name
        case playtimeForever = "playtime_forever"
        case rtimeLastPlayed = "rtime_last_played"
        case playtimeWindowsForever = "playtime_windows_forever"
        case playtimeMacForever = "playtime_mac_forever"
        case playtimeLinuxForever = "playtime_linux_forever"
        case playtimeDeckForever = "playtime_deck_forever"
    }
}

private struct WishlistResponse: Decodable {
    let response: Inner
    struct Inner: Decodable {
        let items: [RawWishlistItem]?
    }
}

private struct RawWishlistItem: Decodable {
    let appid: Int
    let priority: Int?
    let dateAdded: Int?

    enum CodingKeys: String, CodingKey {
        case appid, priority
        case dateAdded = "date_added"
    }
}

private struct StoreAppWrapper: Decodable {
    let success: Bool
    let data: StoreAppData?
}

private struct StoreAppData: Decodable {
    let name: String
    let shortDescription: String?
    let headerImage: String?
    let isFree: Bool?
    let genres: [StoreGenre]?
    let categories: [StoreGenre]?
    let developers: [String]?
    let publishers: [String]?
    let releaseDate: StoreReleaseDate?
    let priceOverview: StorePriceOverview?
    let screenshots: [StoreScreenshot]?
    let movies: [StoreMovie]?
    let metacritic: StoreMetacritic?

    enum CodingKeys: String, CodingKey {
        case name, genres, categories, developers, publishers, screenshots, movies, metacritic
        case shortDescription = "short_description"
        case headerImage = "header_image"
        case isFree = "is_free"
        case releaseDate = "release_date"
        case priceOverview = "price_overview"
    }
}

private struct StoreBrowseResponse: Decodable {
    let response: Inner?
    struct Inner: Decodable {
        let storeItems: [StoreBrowseItem]?
        enum CodingKeys: String, CodingKey {
            case storeItems = "store_items"
        }
    }
}

private struct StoreBrowseItem: Decodable {
    let appid: Int?
    let name: String?
    let isFree: Bool?
    let assets: StoreBrowseAssets?
    let basicInfo: StoreBrowseBasicInfo?
    let release: StoreBrowseRelease?
    let bestPurchaseOption: StoreBrowsePurchaseOption?
    let screenshots: StoreBrowseScreenshots?

    enum CodingKeys: String, CodingKey {
        case appid, name, assets, release, screenshots
        case isFree = "is_free"
        case basicInfo = "basic_info"
        case bestPurchaseOption = "best_purchase_option"
    }
}

private struct StoreBrowseAssets: Decodable {
    let assetUrlFormat: String?
    let mainCapsule: String?
    let header: String?
    let libraryCapsule: String?
    let libraryCapsule2x: String?

    enum CodingKeys: String, CodingKey {
        case header
        case assetUrlFormat = "asset_url_format"
        case mainCapsule = "main_capsule"
        case libraryCapsule = "library_capsule"
        case libraryCapsule2x = "library_capsule_2x"
    }
}

private struct StoreBrowseBasicInfo: Decodable {
    let shortDescription: String?
    let developers: [StoreBrowseCreator]?
    let publishers: [StoreBrowseCreator]?

    enum CodingKeys: String, CodingKey {
        case developers, publishers
        case shortDescription = "short_description"
    }
}

private struct StoreBrowseCreator: Decodable {
    let name: String?
}

private struct StoreBrowseRelease: Decodable {
    let steamReleaseDate: Int?
    enum CodingKeys: String, CodingKey {
        case steamReleaseDate = "steam_release_date"
    }
}

private struct StoreBrowsePurchaseOption: Decodable {
    let formattedFinalPrice: String?
    let discountPct: Int?
    enum CodingKeys: String, CodingKey {
        case formattedFinalPrice = "formatted_final_price"
        case discountPct = "discount_pct"
    }
}

private struct StoreBrowseScreenshots: Decodable {
    let allAgesScreenshots: [StoreBrowseShot]?
    enum CodingKeys: String, CodingKey {
        case allAgesScreenshots = "all_ages_screenshots"
    }
}

private struct StoreBrowseShot: Decodable {
    let filename: String?
}

private struct StoreScreenshot: Decodable {
    let pathThumbnail: String?
    let pathFull: String?

    enum CodingKeys: String, CodingKey {
        case pathThumbnail = "path_thumbnail"
        case pathFull = "path_full"
    }
}

private struct StoreMovie: Decodable {
    let id: Int
    let name: String?
    let thumbnail: String?
    let mp4: StoreVideoFormats?
    let webm: StoreVideoFormats?
}

private struct StoreVideoFormats: Decodable {
    let q480: String?
    let max: String?

    enum CodingKeys: String, CodingKey {
        case q480 = "480"
        case max
    }
}

private struct StoreMetacritic: Decodable {
    let score: Int
    let url: String?
}

private struct StoreGenre: Decodable {
    let description: String
}

private struct StoreReleaseDate: Decodable {
    let date: String?
}

private struct StorePriceOverview: Decodable {
    let discountPercent: Int?
    let finalFormatted: String?

    enum CodingKeys: String, CodingKey {
        case discountPercent = "discount_percent"
        case finalFormatted = "final_formatted"
    }
}
