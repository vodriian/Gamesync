import Foundation

public struct PSNAuthTokens: Hashable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresIn: Int

    public init(accessToken: String, refreshToken: String? = nil, expiresIn: Int = 3600) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresIn = expiresIn
    }
}

public struct PSNPlayedTitle: Hashable, Sendable {
    public let titleID: String
    public let name: String
    public let category: String
    public let playtimeMinutes: Int
    public let playCount: Int
    public let imageURL: String?

    public init(
        titleID: String,
        name: String,
        category: String,
        playtimeMinutes: Int,
        playCount: Int = 0,
        imageURL: String? = nil
    ) {
        self.titleID = titleID
        self.name = name
        self.category = category
        self.playtimeMinutes = playtimeMinutes
        self.playCount = playCount
        self.imageURL = imageURL
    }
}

public enum PlayStationClientError: Error, LocalizedError, Sendable {
    case invalidNpsso
    case expiredOrRejectedToken
    case unexpectedResponse
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidNpsso:
            "Paste the 64-character npsso value (or the full JSON) from ca.account.sony.com/api/v1/ssocookie."
        case .expiredOrRejectedToken:
            "Sony rejected this npsso token. Sign in again at playstation.com and copy a fresh token."
        case .unexpectedResponse:
            "PlayStation Network returned an unexpected response."
        case .httpStatus(let code):
            "PlayStation Network returned HTTP \(code). Check your token and try again."
        }
    }
}

/// Opt-in PlayStation Network client using Sony's unofficial `npsso` mobile token exchange.
/// Tokens are never logged or stored in SQLite; errors never include credential strings.
public struct PlayStationClient: Sendable {
    private static let clientID = "09515159-7237-4370-9b40-3806e67c0891"
    private static let redirectURI = "com.scee.psxandroid.scecompcall://redirect"
    private static let basicAuth = "Basic MDk1MTUxNTktNzIzNy00MzcwLTliNDAtMzgwNmU2N2MwODkxOnVjUGprYTV0bnRCMktxc1A="
    private static let scope = "psn:mobile.v2.core psn:clientapp"

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Accepts either a raw 64-character `npsso` token or the full `{"npsso":"..."}` JSON copied from Sony's page.
    public static func extractNpsso(from rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let value = json["npsso"] as? String {
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.count >= 32 ? cleaned : nil
        }

        let unquoted = trimmed
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard unquoted.count >= 32, !unquoted.contains(where: \.isWhitespace) else {
            return nil
        }
        return unquoted
    }

    /// Parses Sony's ISO-8601 duration strings (e.g. `"PT42H15M30S"`, `"PT50M"`, `"PT2H"`) into whole minutes.
    public static func parseDurationMinutes(_ isoDuration: String?) -> Int {
        guard let iso = isoDuration?.uppercased(), iso.hasPrefix("PT") else { return 0 }
        let body = String(iso.dropFirst(2))
        var numberBuffer = ""
        var totalSeconds = 0

        for char in body {
            if char.isNumber {
                numberBuffer.append(char)
            } else if let value = Int(numberBuffer) {
                switch char {
                case "H": totalSeconds += value * 3600
                case "M": totalSeconds += value * 60
                case "S": totalSeconds += value
                default: break
                }
                numberBuffer = ""
            } else {
                numberBuffer = ""
            }
        }
        return totalSeconds / 60
    }

    /// Pure JSON parser for `m.np.playstation.com/api/gamelist/v2/users/me/titles`.
    public static func parsePlayedTitlesResponse(_ data: Data) throws -> (titles: [PSNPlayedTitle], nextOffset: Int?) {
        let decoded = try JSONDecoder().decode(RawTitlesResponse.self, from: data)
        let titles = decoded.titles.compactMap { item -> PSNPlayedTitle? in
            let name = (item.localizedName ?? item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return PSNPlayedTitle(
                titleID: item.titleId,
                name: name,
                category: item.category ?? "",
                playtimeMinutes: parseDurationMinutes(item.playDuration),
                playCount: item.playCount ?? 0,
                imageURL: item.localizedImageUrl ?? item.imageUrl
            )
        }
        return (titles, decoded.nextOffset)
    }

    /// Converts played PS5/PS4 titles into deduplicated import candidates (merging PS4 + PS5 versions of the same game).
    public static func makeImportCandidates(from titles: [PSNPlayedTitle]) -> [ImportCandidate] {
        var order: [String] = []
        var grouped: [String: ImportCandidate] = [:]

        for title in titles {
            let key = TitleNormalizer.strictKey(for: title.name)
            guard !key.isEmpty else { continue }

            if var existing = grouped[key] {
                existing.playtimeMinutes = (existing.playtimeMinutes ?? 0) + title.playtimeMinutes
                // Prefer native PS5 metadata/cover over PS4 if both appear.
                if title.category == "ps5_native_game" {
                    existing.externalID = title.titleID
                    if let img = title.imageURL {
                        existing.coverURLString = img
                    }
                }
                grouped[key] = existing
            } else {
                order.append(key)
                grouped[key] = ImportCandidate(
                    title: cleanPSNDisplayTitle(title.name),
                    platform: .ps5,
                    state: .owned,
                    format: .digital,
                    source: .psnImport,
                    externalID: title.titleID,
                    playtimeMinutes: title.playtimeMinutes > 0 ? title.playtimeMinutes : nil,
                    coverURLString: title.imageURL
                )
            }
        }

        return order.compactMap { grouped[$0] }
    }

    public func exchangeNpssoForAccessToken(_ rawNpsso: String) async throws -> PSNAuthTokens {
        guard let npsso = Self.extractNpsso(from: rawNpsso) else {
            throw PlayStationClientError.invalidNpsso
        }

        // Step 1: Exchange npsso cookie for an OAuth authorization code via redirect Location header.
        var authComponents = URLComponents(string: "https://ca.account.sony.com/api/authz/v3/oauth/authorize")!
        authComponents.queryItems = [
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scope)
        ]
        var authRequest = URLRequest(url: authComponents.url!)
        authRequest.httpMethod = "GET"
        authRequest.setValue("npsso=\(npsso)", forHTTPHeaderField: "Cookie")

        let noRedirectDelegate = NoRedirectSessionDelegate()
        let authSession = URLSession(configuration: .ephemeral, delegate: noRedirectDelegate, delegateQueue: nil)
        defer { authSession.invalidateAndCancel() }

        let (_, authResponse) = try await authSession.data(for: authRequest)
        guard let httpAuth = authResponse as? HTTPURLResponse else {
            throw PlayStationClientError.unexpectedResponse
        }
        guard let location = httpAuth.value(forHTTPHeaderField: "Location"),
              let locationURL = URL(string: location),
              let components = URLComponents(url: locationURL, resolvingAgainstBaseURL: false),
              let code = components.queryItems?.first(where: { $0.name == "code" })?.value,
              !code.isEmpty else {
            throw PlayStationClientError.expiredOrRejectedToken
        }

        // Step 2: Trade authorization code for bearer access token.
        var tokenRequest = URLRequest(url: URL(string: "https://ca.account.sony.com/api/authz/v3/oauth/token")!)
        tokenRequest.httpMethod = "POST"
        tokenRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        tokenRequest.setValue(Self.basicAuth, forHTTPHeaderField: "Authorization")

        var bodyItems = URLComponents()
        bodyItems.queryItems = [
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "token_format", value: "jwt")
        ]
        tokenRequest.httpBody = bodyItems.percentEncodedQuery?.data(using: .utf8)

        let (tokenData, tokenResponse) = try await session.data(for: tokenRequest)
        guard let httpToken = tokenResponse as? HTTPURLResponse else {
            throw PlayStationClientError.unexpectedResponse
        }
        guard (200...299).contains(httpToken.statusCode) else {
            if httpToken.statusCode == 400 || httpToken.statusCode == 401 {
                throw PlayStationClientError.expiredOrRejectedToken
            }
            throw PlayStationClientError.httpStatus(httpToken.statusCode)
        }

        let decoded = try JSONDecoder().decode(RawTokenResponse.self, from: tokenData)
        return PSNAuthTokens(
            accessToken: decoded.accessToken,
            refreshToken: decoded.refreshToken,
            expiresIn: decoded.expiresIn ?? 3600
        )
    }

    /// Fetches all played PS5 and PS4 titles for the authenticated account and returns import candidates.
    public func fetchPlayedGames(npsso: String) async throws -> [ImportCandidate] {
        let tokens = try await exchangeNpssoForAccessToken(npsso)
        var allTitles: [PSNPlayedTitle] = []
        var offset: Int? = 0
        var pages = 0

        while let currentOffset = offset, pages < 20 {
            pages += 1
            var components = URLComponents(string: "https://m.np.playstation.com/api/gamelist/v2/users/me/titles")!
            components.queryItems = [
                URLQueryItem(name: "categories", value: "ps4_game,ps5_native_game"),
                URLQueryItem(name: "limit", value: "200"),
                URLQueryItem(name: "offset", value: String(currentOffset))
            ]
            var request = URLRequest(url: components.url!)
            request.httpMethod = "GET"
            request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("en-US", forHTTPHeaderField: "Accept-Language")

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw PlayStationClientError.unexpectedResponse
            }
            guard (200...299).contains(http.statusCode) else {
                if http.statusCode == 401 || http.statusCode == 403 {
                    throw PlayStationClientError.expiredOrRejectedToken
                }
                throw PlayStationClientError.httpStatus(http.statusCode)
            }

            let page = try Self.parsePlayedTitlesResponse(data)
            allTitles.append(contentsOf: page.titles)
            offset = page.nextOffset
        }

        return Self.makeImportCandidates(from: allTitles)
    }

    private static func cleanPSNDisplayTitle(_ raw: String) -> String {
        var s = raw
        for symbol in ["™", "®"] {
            s = s.replacingOccurrences(of: symbol, with: "")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private struct RawTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

private struct RawTitlesResponse: Decodable {
    let titles: [RawTitleItem]
    let nextOffset: Int?
}

private struct RawTitleItem: Decodable {
    let titleId: String
    let name: String?
    let localizedName: String?
    let category: String?
    let imageUrl: String?
    let localizedImageUrl: String?
    let playDuration: String?
    let playCount: Int?
}
