import Foundation

public enum PlayTimeBudget: Hashable, CaseIterable, Identifiable, Sendable {
    case minutes15
    case minutes30
    case minutes60
    case minutes90
    case unlimited

    public var id: String { label }

    public var label: String {
        switch self {
        case .minutes15: "15m"
        case .minutes30: "30m"
        case .minutes60: "1h"
        case .minutes90: "90m+"
        case .unlimited: "No limit"
        }
    }

    public var minutes: Int? {
        switch self {
        case .minutes15: 15
        case .minutes30: 30
        case .minutes60: 60
        case .minutes90: 90
        case .unlimited: nil
        }
    }
}

public struct PlayNowRequest: Hashable, Sendable {
    public var timeBudget: PlayTimeBudget
    public var energy: PlayEffort
    public var activity: PlayActivity?
    public var brainDead: Bool
    public var excludedGameIDs: Set<UUID>

    public init(
        timeBudget: PlayTimeBudget = .minutes30,
        energy: PlayEffort = .medium,
        activity: PlayActivity? = nil,
        brainDead: Bool = false,
        excludedGameIDs: Set<UUID> = []
    ) {
        self.timeBudget = timeBudget
        self.energy = energy
        self.activity = activity
        self.brainDead = brainDead
        self.excludedGameIDs = excludedGameIDs
    }
}

public struct PlayNowPick: Identifiable, Hashable, Sendable {
    public var id: UUID { game.id }
    public let game: Game
    public let score: Int
    public let reason: String
    public let sessionLabel: String

    public init(game: Game, score: Int, reason: String, sessionLabel: String) {
        self.game = game
        self.score = score
        self.reason = reason
        self.sessionLabel = sessionLabel
    }
}

/// Deterministic offline Play now selector. Always excludes hidden, wishlisted,
/// and non-recommendable statuses before ranking.
public enum PlayNowSelector {
    public static func pick(
        from games: [Game],
        definitions: LibraryDefinitions,
        request: PlayNowRequest,
        limit: Int = 3
    ) -> [PlayNowPick] {
        let recommendableStatuses = Set(definitions.statuses.filter(\.recommendable).map(\.id))

        let eligible = games.filter { game in
            guard !game.personal.hidden, !game.isWishlisted else { return false }
            guard recommendableStatuses.contains(game.personal.statusID) else { return false }
            guard !request.excludedGameIDs.contains(game.id) else { return false }
            return true
        }

        let scored: [PlayNowPick] = eligible.compactMap { game in
            let profile = game.playNowProfile ?? inferredProfile(for: game)

            if let budget = request.timeBudget.minutes {
                let minimumNeeded = profile.minSessionMinutes + profile.setupMinutes
                if minimumNeeded > budget + 5 {
                    return nil
                }
            }

            if request.brainDead && profile.cognitiveEffort == .high {
                return nil
            }

            if let requestedActivity = request.activity, !profile.activities.contains(requestedActivity) {
                return nil
            }

            var score = 50
            var reasons: [String] = []

            if game.personal.statusID == "playing" {
                score += 18
                reasons.append("already in progress")
            }

            if let budget = request.timeBudget.minutes {
                let delta = abs(profile.idealSessionMinutes - budget)
                score += max(0, 20 - delta / 2)
                if profile.idealSessionMinutes <= budget {
                    reasons.append("fits in \(profile.idealSessionMinutes)m")
                }
            } else if profile.idealSessionMinutes >= 45 {
                score += 10
                reasons.append("great for a longer stretch")
            }

            let energyMatch = effortMatchScore(requested: request.energy, actual: profile.mechanicalEffort)
                + effortMatchScore(requested: request.energy, actual: profile.cognitiveEffort)
            score += energyMatch

            if request.brainDead && profile.isBrainDeadFriendly {
                score += 22
                reasons.append("easy to play on autopilot")
            } else if request.energy == .low && profile.cognitiveEffort == .low {
                reasons.append("low mental load")
            }

            if let requestedActivity = request.activity, profile.activities.contains(requestedActivity) {
                score += 14
                reasons.append(requestedActivity.label.lowercased())
            }

            if game.personal.favorite {
                score += 6
            }

            let summaryReason: String
            if reasons.isEmpty {
                summaryReason = "Good match for your \(request.energy.label.lowercased()) energy."
            } else {
                let joined = reasons.prefix(2).joined(separator: " · ")
                summaryReason = joined.prefix(1).uppercased() + joined.dropFirst() + "."
            }

            let sessionLabel = "\(profile.minSessionMinutes)–\(profile.idealSessionMinutes)m"
            return PlayNowPick(game: game, score: score, reason: summaryReason, sessionLabel: sessionLabel)
        }

        return Array(
            scored
                .sorted { lhs, rhs in
                    if lhs.score != rhs.score { return lhs.score > rhs.score }
                    return lhs.game.title.localizedStandardCompare(rhs.game.title) == .orderedAscending
                }
                .prefix(limit)
        )
    }

    private static func effortMatchScore(requested: PlayEffort, actual: PlayEffort) -> Int {
        switch (requested, actual) {
        case (.low, .low), (.medium, .medium), (.high, .high): 12
        case (.low, .high): -14
        case (.high, .low): 2
        default: 5
        }
    }

    private static func inferredProfile(for game: Game) -> PlayNowProfile {
        let lowerTags = Set((game.personal.tags + (game.steam?.storeTags ?? [])).map { $0.lowercased() })
        let isCozy = lowerTags.contains("cozy") || lowerTags.contains("relaxing")
        let isRoguelike = lowerTags.contains("roguelike") || lowerTags.contains("card game")

        return PlayNowProfile(
            mechanicalEffort: isCozy ? .low : .medium,
            cognitiveEffort: isCozy ? .low : .medium,
            narrativeEffort: lowerTags.contains("rpg") ? .high : .low,
            onboardingEffort: .low,
            minSessionMinutes: isRoguelike ? 15 : 20,
            idealSessionMinutes: isRoguelike ? 35 : 45,
            setupMinutes: 2,
            activities: isRoguelike ? [.runs] : [.explore],
            isRuleEstimate: true
        )
    }
}
