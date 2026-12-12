import Foundation

public enum AIWireFormat: String, Sendable {
    case openAI
    case anthropic
}

public struct AIProviderDescriptor: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let wire: AIWireFormat
    public let baseURL: String?
    public let defaultModel: String
    public let isLocal: Bool

    public static let all: [AIProviderDescriptor] = [
        AIProviderDescriptor(id: "openai", name: "OpenAI", wire: .openAI, baseURL: "https://api.openai.com/v1", defaultModel: "gpt-4o-mini", isLocal: false),
        AIProviderDescriptor(id: "claude", name: "Claude (Anthropic)", wire: .anthropic, baseURL: "https://api.anthropic.com/v1", defaultModel: "claude-3-5-haiku-latest", isLocal: false),
        AIProviderDescriptor(id: "gemini", name: "Gemini", wire: .openAI, baseURL: "https://generativelanguage.googleapis.com/v1beta/openai", defaultModel: "gemini-2.5-flash", isLocal: false),
        AIProviderDescriptor(id: "grok", name: "Grok (xAI)", wire: .openAI, baseURL: "https://api.x.ai/v1", defaultModel: "grok-3-mini", isLocal: false),
        AIProviderDescriptor(id: "ollama", name: "Ollama (Local)", wire: .openAI, baseURL: nil, defaultModel: "llama3.2", isLocal: true)
    ]

    public static func provider(id: String) -> AIProviderDescriptor? {
        all.first { $0.id == id }
    }
}

public struct AIConnectionConfig: Sendable {
    public let provider: AIProviderDescriptor
    public let model: String
    public let apiKey: String?
    public let localEndpoint: String

    public init(provider: AIProviderDescriptor, model: String, apiKey: String?, localEndpoint: String = "http://localhost:11434") {
        self.provider = provider
        self.model = model
        self.apiKey = apiKey
        self.localEndpoint = localEndpoint
    }

    public func resolvedBaseURL() throws -> URL {
        if let fixed = provider.baseURL {
            guard let url = URL(string: fixed) else { throw AIClientError.invalidEndpoint }
            return url
        }
        let cleaned = localEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let withV1 = cleaned.hasSuffix("/v1") ? cleaned : "\(cleaned)/v1"
        guard let url = URL(string: withV1),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw AIClientError.invalidEndpoint
        }
        return url
    }
}

/// A model the provider reports for this API key, as returned by its `/models` endpoint.
public struct AIModelOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String

    public init(id: String, displayName: String? = nil) {
        self.id = id
        self.displayName = displayName ?? id
    }
}

public enum AIClientError: Error, LocalizedError, Sendable {
    case missingAPIKey(String)
    case invalidEndpoint
    case httpStatus(Int, String)
    case invalidResponse
    case noValidProfilesReturned

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            "Add an API key for \(provider) in Settings → Steam & AI."
        case .invalidEndpoint:
            "Enter a valid local server URL (for example http://localhost:11434)."
        case .httpStatus(let code, let detail):
            "AI request failed (HTTP \(code)): \(detail)"
        case .invalidResponse:
            "AI provider returned an unexpected response."
        case .noValidProfilesReturned:
            "AI returned no valid game profiles matching the requested IDs."
        }
    }
}

public struct AIAnalysisOutput: Sendable {
    public let profilesByGameID: [UUID: PlayNowProfile]
    public let rejectedCount: Int

    public init(profilesByGameID: [UUID: PlayNowProfile], rejectedCount: Int) {
        self.profilesByGameID = profilesByGameID
        self.rejectedCount = rejectedCount
    }
}

/// Validates AI JSON responses strictly before anything touches a game record.
/// Rejects unknown game IDs, invalid enums, and out-of-range durations.
public enum AIProfileValidator {
    public static func parseAndValidate(
        rawText: String,
        allowedGameIDs: Set<UUID>
    ) -> AIAnalysisOutput {
        let jsonText = extractJSONObjectOrArray(from: rawText)
        guard let data = jsonText.data(using: .utf8) else {
            return AIAnalysisOutput(profilesByGameID: [:], rejectedCount: 1)
        }

        let entries: [RawAIProfileEntry]
        if let wrapped = try? JSONDecoder().decode(RawAIProfileEnvelope.self, from: data) {
            entries = wrapped.games
        } else if let direct = try? JSONDecoder().decode([RawAIProfileEntry].self, from: data) {
            entries = direct
        } else {
            return AIAnalysisOutput(profilesByGameID: [:], rejectedCount: 1)
        }

        var valid: [UUID: PlayNowProfile] = [:]
        var rejected = 0

        for entry in entries {
            guard let uuid = UUID(uuidString: entry.gameID),
                  allowedGameIDs.contains(uuid),
                  let mechanical = PlayEffort(rawValue: entry.mechanicalEffort.lowercased()),
                  let cognitive = PlayEffort(rawValue: entry.cognitiveEffort.lowercased()),
                  let narrative = PlayEffort(rawValue: entry.narrativeEffort.lowercased()),
                  let onboarding = PlayEffort(rawValue: entry.onboardingEffort.lowercased()),
                  let stopping = parseStopping(entry.stopping),
                  (5...240).contains(entry.minSessionMinutes),
                  (5...300).contains(entry.idealSessionMinutes),
                  entry.idealSessionMinutes >= entry.minSessionMinutes,
                  (0...30).contains(entry.setupMinutes) else {
                rejected += 1
                continue
            }

            let activities = entry.activities.compactMap { PlayActivity(rawValue: $0.lowercased()) }
            valid[uuid] = PlayNowProfile(
                mechanicalEffort: mechanical,
                cognitiveEffort: cognitive,
                narrativeEffort: narrative,
                onboardingEffort: onboarding,
                stopping: stopping,
                minSessionMinutes: entry.minSessionMinutes,
                idealSessionMinutes: entry.idealSessionMinutes,
                setupMinutes: entry.setupMinutes,
                activities: Array(Set(activities)).sorted { $0.rawValue < $1.rawValue },
                isRuleEstimate: false
            )
        }

        return AIAnalysisOutput(profilesByGameID: valid, rejectedCount: rejected)
    }

    private static func parseStopping(_ raw: String) -> PlayStopping? {
        switch raw.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "") {
        case "flexible", "stopanytime": .flexible
        case "checkpoint", "checkpoints": .checkpoint
        case "longstretch", "committed", "committedruns": .longStretch
        default: nil
        }
    }

    private static func extractJSONObjectOrArray(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("```") {
            let lines = trimmed.components(separatedBy: .newlines)
            let stripped = lines.dropFirst().dropLast().joined(separator: "\n")
            return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let start = trimmed.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = trimmed.lastIndex(where: { $0 == "}" || $0 == "]" }),
           start <= end {
            return String(trimmed[start...end])
        }
        return trimmed
    }
}

/// Async AI client supporting OpenAI-compatible endpoints (OpenAI, Gemini, Grok, local Ollama)
/// and Anthropic Messages API. Never silently falls back from local to cloud.
public struct AIClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Lists models available to this key. OpenAI-compatible providers use
    /// `GET /models`; Anthropic uses `GET /v1/models` with its own headers.
    public func listModels(config: AIConnectionConfig) async throws -> [AIModelOption] {
        if !config.provider.isLocal {
            guard let key = config.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
                throw AIClientError.missingAPIKey(config.provider.name)
            }
        }
        let url = try config.resolvedBaseURL().appendingPathComponent("models")
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "GET"
        applyAuth(to: &request, config: config)

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)
        return Self.parseModelList(data: data, providerID: config.provider.id)
    }

    /// Parses `{"data":[{"id":…}]}` (OpenAI, xAI, Ollama, Anthropic) and
    /// `{"models":[{"name":"models/…"}]}` (Gemini native). Newest first when the
    /// provider sends a timestamp; non-text models are dropped for OpenAI.
    static func parseModelList(data: Data, providerID: String) -> [AIModelOption] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let rows = (root["data"] as? [[String: Any]]) ?? (root["models"] as? [[String: Any]]) ?? []

        var items: [(option: AIModelOption, created: Double)] = []
        for row in rows {
            let rawID = (row["id"] as? String) ?? (row["name"] as? String) ?? ""
            let id = rawID.hasPrefix("models/") ? String(rawID.dropFirst("models/".count)) : rawID
            guard !id.isEmpty, isTextModel(id: id, providerID: providerID) else { continue }
            let name = (row["display_name"] as? String) ?? (row["displayName"] as? String)
            let created = (row["created"] as? Double) ?? Self.epoch(row["created_at"] as? String)
            items.append((AIModelOption(id: id, displayName: name), created))
        }
        let hasDates = items.contains { $0.created > 0 }
        let sorted = hasDates
            ? items.sorted { $0.created > $1.created }
            : items.sorted { $0.option.id.localizedStandardCompare($1.option.id) == .orderedAscending }
        var seen = Set<String>()
        return sorted.map(\.option).filter { seen.insert($0.id).inserted }
    }

    /// OpenAI's list also holds embeddings, speech, image, and moderation models
    /// that cannot answer a chat request.
    private static func isTextModel(id: String, providerID: String) -> Bool {
        guard providerID == "openai" else { return !id.lowercased().contains("embed") }
        let lower = id.lowercased()
        let blocked = ["embedding", "whisper", "tts", "dall-e", "image", "audio", "realtime",
                       "transcribe", "moderation", "davinci", "babbage", "search", "computer-use", "sora"]
        return !blocked.contains { lower.contains($0) }
    }

    private static func epoch(_ iso: String?) -> Double {
        guard let iso else { return 0 }
        return ISO8601DateFormatter().date(from: iso)?.timeIntervalSince1970 ?? 0
    }

    private func applyAuth(to request: inout URLRequest, config: AIConnectionConfig) {
        guard let key = config.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return }
        switch config.provider.wire {
        case .openAI:
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .anthropic:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
    }

    public func testConnection(config: AIConnectionConfig) async throws -> String {
        let reply = try await complete(
            config: config,
            systemPrompt: "Reply with exactly: OK",
            userPrompt: "Health check."
        )
        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func analyzePlayNowProfiles(
        for games: [Game],
        config: AIConnectionConfig
    ) async throws -> AIAnalysisOutput {
        guard !games.isEmpty else {
            return AIAnalysisOutput(profilesByGameID: [:], rejectedCount: 0)
        }

        let payload = games.map { game in
            [
                "game_id": game.id.uuidString,
                "title": game.title,
                "description": String(game.summary.prefix(360)),
                "genres": (game.steam?.genres ?? []).joined(separator: ", "),
                "tags": (game.steam?.storeTags ?? []).prefix(8).joined(separator: ", ")
            ]
        }

        let inputJSON = (try? String(data: JSONSerialization.data(withJSONObject: payload), encoding: .utf8)) ?? "[]"

        let systemPrompt = """
        You analyze video games for practical play-session recommendations.
        Return ONLY valid JSON with the shape:
        {"games":[{"game_id":"UUID","mechanical_effort":"low|medium|high","cognitive_effort":"low|medium|high","narrative_effort":"low|medium|high","onboarding_effort":"low|medium|high","stopping":"flexible|checkpoint|long_stretch","min_session_minutes":15,"ideal_session_minutes":35,"setup_minutes":2,"activities":["runs","explore"]}]}
        Allowed activities: runs, explore, cards, shoot, drive, fly, weird, multiplayer.
        Preserve exact game_id UUIDs. Do not invent extra keys or markdown fences.
        """

        let rawText = try await complete(
            config: config,
            systemPrompt: systemPrompt,
            userPrompt: "Analyze these games:\n\(inputJSON)"
        )

        let output = AIProfileValidator.parseAndValidate(
            rawText: rawText,
            allowedGameIDs: Set(games.map(\.id))
        )
        if output.profilesByGameID.isEmpty {
            throw AIClientError.noValidProfilesReturned
        }
        return output
    }

    private func complete(
        config: AIConnectionConfig,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> String {
        if !config.provider.isLocal {
            guard let key = config.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
                throw AIClientError.missingAPIKey(config.provider.name)
            }
        }

        let base = try config.resolvedBaseURL()

        switch config.provider.wire {
        case .openAI:
            let url = base.appendingPathComponent("chat/completions")
            var request = URLRequest(url: url, timeoutInterval: 45)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            applyAuth(to: &request, config: config)

            var body: [String: Any] = [
                "model": config.model,
                "messages": [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userPrompt]
                ]
            ]
            // Current OpenAI models accept only the default temperature and return
            // HTTP 400 for any other value; other providers still get a low one.
            if config.provider.id != "openai" {
                body["temperature"] = 0.2
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await session.data(for: request)
            try validateHTTP(response: response, data: data)
            let decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
            guard let text = decoded.choices.first?.message.content else {
                throw AIClientError.invalidResponse
            }
            return text

        case .anthropic:
            let url = base.appendingPathComponent("messages")
            var request = URLRequest(url: url, timeoutInterval: 45)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            applyAuth(to: &request, config: config)

            let body: [String: Any] = [
                "model": config.model,
                "max_tokens": 1400,
                "system": systemPrompt,
                "messages": [
                    ["role": "user", "content": userPrompt]
                ]
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await session.data(for: request)
            try validateHTTP(response: response, data: data)
            let decoded = try JSONDecoder().decode(AnthropicResponse.self, from: data)
            guard let text = decoded.content.first(where: { $0.type == "text" })?.text else {
                throw AIClientError.invalidResponse
            }
            return text
        }
    }

    private func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AIClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw AIClientError.httpStatus(http.statusCode, Self.errorMessage(from: data))
        }
    }

    /// Pulls the human message out of provider error bodies:
    /// `{"error":{"message":…}}` (OpenAI, Anthropic, xAI), `[{"error":{…}}]` (Gemini),
    /// `{"error":"…"}` (Ollama). Falls back to a short raw preview.
    static func errorMessage(from data: Data) -> String {
        let json = try? JSONSerialization.jsonObject(with: data)
        let object = (json as? [String: Any]) ?? (json as? [[String: Any]])?.first
        if let error = object?["error"] as? [String: Any], let message = error["message"] as? String, !message.isEmpty {
            return message
        }
        if let message = object?["error"] as? String, !message.isEmpty {
            return message
        }
        if let message = object?["message"] as? String, !message.isEmpty {
            return message
        }
        let raw = String(data: data.prefix(300), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "Request rejected" : raw
    }
}

private struct RawAIProfileEnvelope: Decodable {
    let games: [RawAIProfileEntry]
}

private struct RawAIProfileEntry: Decodable {
    let gameID: String
    let mechanicalEffort: String
    let cognitiveEffort: String
    let narrativeEffort: String
    let onboardingEffort: String
    let stopping: String
    let minSessionMinutes: Int
    let idealSessionMinutes: Int
    let setupMinutes: Int
    let activities: [String]

    enum CodingKeys: String, CodingKey {
        case stopping, activities
        case gameID = "game_id"
        case mechanicalEffort = "mechanical_effort"
        case cognitiveEffort = "cognitive_effort"
        case narrativeEffort = "narrative_effort"
        case onboardingEffort = "onboarding_effort"
        case minSessionMinutes = "min_session_minutes"
        case idealSessionMinutes = "ideal_session_minutes"
        case setupMinutes = "setup_minutes"
    }
}

private struct OpenAIChatResponse: Decodable {
    let choices: [Choice]
    struct Choice: Decodable {
        let message: Message
    }
    struct Message: Decodable {
        let content: String?
    }
}

private struct AnthropicResponse: Decodable {
    let content: [Block]
    struct Block: Decodable {
        let type: String
        let text: String?
    }
}
