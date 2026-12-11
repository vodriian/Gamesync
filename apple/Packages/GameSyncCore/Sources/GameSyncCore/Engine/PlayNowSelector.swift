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

public enum PlayNowScope: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case playing
    case unplayed

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: "All eligible"
        case .playing: "Playing"
        case .unplayed: "Unplayed"
        }
    }
}

public enum PlayNowRejection: String, CaseIterable, Comparable, Hashable, Sendable {
    case hidden
    case wishlisted
    case status
    case excluded
    case skipped
    case scope
    case device
    case activity
    case energy
    case time
    case brainDead

    public var label: String {
        switch self {
        case .hidden: "Hidden"
        case .wishlisted: "On wishlist"
        case .status: "Finished, wishlisted, or dropped"
        case .excluded: "Excluded from Play now"
        case .skipped: "Skipped this session"
        case .scope: "Outside selected scope"
        case .device: "Not on selected device"
        case .activity: "Different activity"
        case .energy: "Too demanding for current energy"
        case .time: "Needs more time"
        case .brainDead: "Too demanding for Brain dead"
        }
    }

    private var sortRank: Int {
        switch self {
        case .time: 0
        case .brainDead: 1
        case .energy: 2
        case .activity: 3
        case .device: 4
        case .scope: 5
        case .skipped: 6
        case .excluded: 7
        case .status: 8
        case .wishlisted: 9
        case .hidden: 10
        }
    }

    public static func < (lhs: PlayNowRejection, rhs: PlayNowRejection) -> Bool {
        lhs.sortRank < rhs.sortRank
    }
}

public struct PlayNowRequest: Hashable, Sendable {
    public var timeBudget: PlayTimeBudget
    public var energy: PlayEffort
    public var activity: PlayActivity?
    public var brainDead: Bool
    public var scope: PlayNowScope
    public var favoritesOnly: Bool
    public var deviceID: String?
    public var excludedGameIDs: Set<UUID>

    public init(
        timeBudget: PlayTimeBudget = .minutes30,
        energy: PlayEffort = .medium,
        activity: PlayActivity? = nil,
        brainDead: Bool = false,
        scope: PlayNowScope = .all,
        favoritesOnly: Bool = false,
        deviceID: String? = nil,
        excludedGameIDs: Set<UUID> = []
    ) {
        self.timeBudget = timeBudget
        self.energy = energy
        self.activity = activity
        self.brainDead = brainDead
        self.scope = scope
        self.favoritesOnly = favoritesOnly
        self.deviceID = deviceID
        self.excludedGameIDs = excludedGameIDs
    }
}

public struct PlayNowPick: Identifiable, Hashable, Sendable {
    public var id: UUID { game.id }
    public let game: Game
    public let profile: PlayNowProfile
    public let source: ProfileSource
    public let score: Int
    public let reason: String
    public let sessionLabel: String

    public init(
        game: Game,
        profile: PlayNowProfile,
        source: ProfileSource,
        score: Int,
        reason: String,
        sessionLabel: String
    ) {
        self.game = game
        self.profile = profile
        self.source = source
        self.score = score
        self.reason = reason
        self.sessionLabel = sessionLabel
    }
}

public struct PlayNowSelection: Hashable, Sendable {
    public let picks: [PlayNowPick]
    public let rejections: [PlayNowRejection: Int]
    public let permanentlyExcludedCount: Int

    public init(
        picks: [PlayNowPick],
        rejections: [PlayNowRejection: Int],
        permanentlyExcludedCount: Int
    ) {
        self.picks = picks
        self.rejections = rejections
        self.permanentlyExcludedCount = permanentlyExcludedCount
    }

    /// Top actionable rejection reasons (hiding hidden/wishlist/status noise).
    public var actionableRejections: [(reason: PlayNowRejection, count: Int)] {
        let actionable: Set<PlayNowRejection> = [.time, .brainDead, .energy, .activity, .device, .scope, .skipped]
        return rejections
            .filter { actionable.contains($0.key) && $0.value > 0 }
            .sorted { lhs, rhs in
                lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
            }
            .map { (reason: $0.key, count: $0.value) }
    }
}

/// Deterministic offline Play now selector. Always excludes hidden, wishlisted,
/// and non-recommendable statuses before ranking, and reports exact rejection causes.
public enum PlayNowSelector {
    public static func resolvedProfile(for game: Game) -> (profile: PlayNowProfile, source: ProfileSource) {
        if let manual = game.personal.playNowOverride {
            return (manual, .manual)
        }
        if let stored = game.playNowProfile {
            return (stored, stored.isRuleEstimate ? .ruleEstimate : .manual)
        }
        return (inferredProfile(for: game), .ruleEstimate)
    }

    public static func select(
        from games: [Game],
        definitions: LibraryDefinitions,
        request: PlayNowRequest,
        limit: Int = 3
    ) -> PlayNowSelection {
        let recommendableStatuses = Set(definitions.statuses.filter(\.recommendable).map(\.id))
        var rejections: [PlayNowRejection: Int] = [:]
        var permanentlyExcludedCount = 0
        var scored: [PlayNowPick] = []

        for game in games {
            if game.personal.hidden {
                rejections[.hidden, default: 0] += 1
                continue
            }
            if game.isWishlisted {
                rejections[.wishlisted, default: 0] += 1
                continue
            }
            if !recommendableStatuses.contains(game.personal.statusID) {
                rejections[.status, default: 0] += 1
                continue
            }
            if game.personal.playNowExcluded {
                permanentlyExcludedCount += 1
                rejections[.excluded, default: 0] += 1
                continue
            }
            if request.excludedGameIDs.contains(game.id) {
                rejections[.skipped, default: 0] += 1
                continue
            }
            if request.favoritesOnly && !game.personal.favorite {
                rejections[.scope, default: 0] += 1
                continue
            }
            if request.scope == .playing && game.personal.statusID != "playing" {
                rejections[.scope, default: 0] += 1
                continue
            }
            if request.scope == .unplayed && game.playtimeMinutes > 0 {
                rejections[.scope, default: 0] += 1
                continue
            }
            if let deviceID = request.deviceID {
                let deviceName = definitions.device(for: deviceID)?.name ?? ""
                if !game.matchesDevice(id: deviceID, name: deviceName) {
                    rejections[.device, default: 0] += 1
                    continue
                }
            }

            let (profile, source) = resolvedProfile(for: game)

            if let requestedActivity = request.activity, !profile.activities.contains(requestedActivity) {
                rejections[.activity, default: 0] += 1
                continue
            }

            if profile.mechanicalEffort > request.energy || profile.cognitiveEffort > request.energy {
                rejections[.energy, default: 0] += 1
                continue
            }

            if let budget = request.timeBudget.minutes {
                let minimumNeeded = profile.minSessionMinutes + profile.setupMinutes
                if minimumNeeded > budget + 5 {
                    rejections[.time, default: 0] += 1
                    continue
                }
            }

            if request.brainDead && !profile.isBrainDeadFriendly {
                rejections[.brainDead, default: 0] += 1
                continue
            }

            var score = 50
            var reasons: [String] = []

            if game.personal.statusID == "playing" {
                score += 18
                reasons.append("already in progress")
            }

            if let deviceID = request.deviceID, game.personal.activeDeviceID == deviceID {
                score += 10
                if let deviceName = definitions.device(for: deviceID)?.name {
                    reasons.append("active on \(deviceName)")
                }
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

            score += effortMatchScore(requested: request.energy, actual: profile.mechanicalEffort)
            score += effortMatchScore(requested: request.energy, actual: profile.cognitiveEffort)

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

            if source == .manual {
                score += 4
            }

            let summaryReason: String
            if reasons.isEmpty {
                summaryReason = "Good match for your \(request.energy.label.lowercased()) energy."
            } else {
                let joined = reasons.prefix(2).joined(separator: " · ")
                summaryReason = joined.prefix(1).uppercased() + joined.dropFirst() + "."
            }

            let sessionLabel = "\(profile.minSessionMinutes)–\(profile.idealSessionMinutes)m"
            scored.append(
                PlayNowPick(
                    game: game,
                    profile: profile,
                    source: source,
                    score: score,
                    reason: summaryReason,
                    sessionLabel: sessionLabel
                )
            )
        }

        let ranked = Array(
            scored
                .sorted { lhs, rhs in
                    if lhs.score != rhs.score { return lhs.score > rhs.score }
                    let titleOrder = lhs.game.title.localizedStandardCompare(rhs.game.title)
                    if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
                    return lhs.game.id.uuidString < rhs.game.id.uuidString
                }
                .prefix(limit)
        )

        return PlayNowSelection(
            picks: ranked,
            rejections: rejections,
            permanentlyExcludedCount: permanentlyExcludedCount
        )
    }

    public static func pick(
        from games: [Game],
        definitions: LibraryDefinitions,
        request: PlayNowRequest,
        limit: Int = 3
    ) -> [PlayNowPick] {
        select(from: games, definitions: definitions, request: request, limit: limit).picks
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
            stopping: isCozy ? .flexible : .checkpoint,
            minSessionMinutes: isRoguelike ? 15 : 20,
            idealSessionMinutes: isRoguelike ? 35 : 45,
            setupMinutes: 2,
            activities: isRoguelike ? [.runs] : [.explore],
            isRuleEstimate: true
        )
    }
}
