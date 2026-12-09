import Foundation

/// A user-configurable status column (e.g. Playing, Backlog, Completed).
/// Status order is owned by `LibraryDefinitions`, never hardcoded in views.
public struct StatusDefinition: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var recommendable: Bool
    public var tintName: String

    public init(id: String, name: String, recommendable: Bool = true, tintName: String = "secondary") {
        self.id = id
        self.name = name
        self.recommendable = recommendable
        self.tintName = tintName
    }

    public static let defaults: [StatusDefinition] = [
        StatusDefinition(id: "playing", name: "Playing", recommendable: true, tintName: "green"),
        StatusDefinition(id: "want-to-play", name: "Want to play", recommendable: true, tintName: "blue"),
        StatusDefinition(id: "backlog", name: "Backlog", recommendable: true, tintName: "secondary"),
        StatusDefinition(id: "paused", name: "Paused", recommendable: true, tintName: "orange"),
        StatusDefinition(id: "completed", name: "Completed", recommendable: false, tintName: "purple"),
        StatusDefinition(id: "dropped", name: "Dropped", recommendable: false, tintName: "red")
    ]
}

/// A named manual collection of games.
public struct GameCollection: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

public struct PlatformPlaytime: Hashable, Codable, Sendable {
    public var windows: Int
    public var mac: Int
    public var linux: Int
    public var deck: Int

    public init(windows: Int = 0, mac: Int = 0, linux: Int = 0, deck: Int = 0) {
        self.windows = windows
        self.mac = mac
        self.linux = linux
        self.deck = deck
    }

    public var totalMinutes: Int {
        windows + mac + linux + deck
    }
}

public struct WishlistEntry: Hashable, Codable, Sendable {
    public var priority: Int
    public var removed: Bool
    public var priceText: String?
    public var discountPercent: Int?

    public init(priority: Int, removed: Bool = false, priceText: String? = nil, discountPercent: Int? = nil) {
        self.priority = priority
        self.removed = removed
        self.priceText = priceText
        self.discountPercent = discountPercent
    }
}

public enum PlayEffort: String, CaseIterable, Hashable, Codable, Sendable {
    case low
    case medium
    case high

    public var label: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }
}

public enum PlayActivity: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case runs
    case explore
    case cards
    case shoot
    case drive
    case fly
    case weird
    case multiplayer

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .runs: "Runs"
        case .explore: "Explore"
        case .cards: "Cards"
        case .shoot: "Shoot"
        case .drive: "Drive"
        case .fly: "Fly"
        case .weird: "Weird"
        case .multiplayer: "Multiplayer"
        }
    }

    public var symbolName: String {
        switch self {
        case .runs: "figure.run"
        case .explore: "safari"
        case .cards: "suit.spade"
        case .shoot: "scope"
        case .drive: "car"
        case .fly: "airplane"
        case .weird: "sparkles"
        case .multiplayer: "person.2"
        }
    }
}

/// Practical session profile used by Play now. Distinct from completion length.
public struct PlayNowProfile: Hashable, Codable, Sendable {
    public var mechanicalEffort: PlayEffort
    public var cognitiveEffort: PlayEffort
    public var narrativeEffort: PlayEffort
    public var onboardingEffort: PlayEffort
    public var minSessionMinutes: Int
    public var idealSessionMinutes: Int
    public var setupMinutes: Int
    public var activities: [PlayActivity]
    public var isRuleEstimate: Bool

    public init(
        mechanicalEffort: PlayEffort,
        cognitiveEffort: PlayEffort,
        narrativeEffort: PlayEffort,
        onboardingEffort: PlayEffort,
        minSessionMinutes: Int,
        idealSessionMinutes: Int,
        setupMinutes: Int,
        activities: [PlayActivity],
        isRuleEstimate: Bool = false
    ) {
        self.mechanicalEffort = mechanicalEffort
        self.cognitiveEffort = cognitiveEffort
        self.narrativeEffort = narrativeEffort
        self.onboardingEffort = onboardingEffort
        self.minSessionMinutes = minSessionMinutes
        self.idealSessionMinutes = idealSessionMinutes
        self.setupMinutes = setupMinutes
        self.activities = activities
        self.isRuleEstimate = isRuleEstimate
    }

    public var isBrainDeadFriendly: Bool {
        cognitiveEffort == .low && narrativeEffort == .low && onboardingEffort == .low
    }
}

public struct SetupFit: Hashable, Codable, Sendable {
    public var score: Int?
    public var reason: String
    public var blocker: String?

    public init(score: Int?, reason: String, blocker: String? = nil) {
        self.score = score
        self.reason = reason
        self.blocker = blocker
    }
}

public struct BestOnAssessment: Hashable, Codable, Sendable {
    public var confidence: Int?
    public var steamDeck: SetupFit
    public var pc: SetupFit

    public init(confidence: Int?, steamDeck: SetupFit, pc: SetupFit) {
        self.confidence = confidence
        self.steamDeck = steamDeck
        self.pc = pc
    }
}

/// Personal edits are kept separate from Steam metadata so sync never overwrites user values.
public struct PersonalData: Hashable, Codable, Sendable {
    public var statusID: String
    /// Half-star units from 1 to 10 (e.g. 9 == 4.5 stars). Nil means unrated.
    public var rating: Int?
    public var favorite: Bool
    public var hidden: Bool
    public var tags: [String]
    public var notes: String
    public var collectionIDs: [UUID]
    public var boardOrder: Int

    public init(
        statusID: String = "backlog",
        rating: Int? = nil,
        favorite: Bool = false,
        hidden: Bool = false,
        tags: [String] = [],
        notes: String = "",
        collectionIDs: [UUID] = [],
        boardOrder: Int = 0
    ) {
        self.statusID = statusID
        self.rating = rating
        self.favorite = favorite
        self.hidden = hidden
        self.tags = tags
        self.notes = notes
        self.collectionIDs = collectionIDs
        self.boardOrder = boardOrder
    }
}

/// Provider-supplied Steam metadata. Device-local and never synced through personal iCloud records.
public struct SteamMetadata: Hashable, Codable, Sendable {
    public var appID: Int
    public var genres: [String]
    public var storeTags: [String]
    public var playtimeMinutes: Int
    public var platformPlaytime: PlatformPlaytime
    public var lastPlayedDaysAgo: Int?
    public var wishlist: WishlistEntry?

    public init(
        appID: Int,
        genres: [String] = [],
        storeTags: [String] = [],
        playtimeMinutes: Int = 0,
        platformPlaytime: PlatformPlaytime = PlatformPlaytime(),
        lastPlayedDaysAgo: Int? = nil,
        wishlist: WishlistEntry? = nil
    ) {
        self.appID = appID
        self.genres = genres
        self.storeTags = storeTags
        self.playtimeMinutes = playtimeMinutes
        self.platformPlaytime = platformPlaytime
        self.lastPlayedDaysAgo = lastPlayedDaysAgo
        self.wishlist = wishlist
    }
}

/// Core game model used across macOS and iOS.
public struct Game: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var summary: String
    /// Relative cover resource path (e.g. "covers/1145360.jpg") or local cached filename.
    public var coverResource: String?
    public var personal: PersonalData
    public var steam: SteamMetadata?
    public var playNowProfile: PlayNowProfile?
    public var bestOn: BestOnAssessment?

    public init(
        id: UUID = UUID(),
        title: String,
        summary: String,
        coverResource: String? = nil,
        personal: PersonalData = PersonalData(),
        steam: SteamMetadata? = nil,
        playNowProfile: PlayNowProfile? = nil,
        bestOn: BestOnAssessment? = nil
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.coverResource = coverResource
        self.personal = personal
        self.steam = steam
        self.playNowProfile = playNowProfile
        self.bestOn = bestOn
    }

    /// Wishlisted games that are not owned appear only in the Wishlist scope.
    public var isWishlisted: Bool {
        guard let wishlist = steam?.wishlist else { return false }
        return !wishlist.removed
    }

    public var playtimeMinutes: Int {
        steam?.playtimeMinutes ?? 0
    }

    public var formattedPlaytime: String {
        if playtimeMinutes <= 0 { return "Unplayed" }
        let hours = Double(playtimeMinutes) / 60.0
        if hours < 1 {
            return "\(playtimeMinutes)m"
        }
        return hours.formatted(.number.precision(.fractionLength(hours < 10 ? 1 : 0))) + "h"
    }

    /// Whole-star count (0–5) rounded from stored half-star rating.
    public var wholeStars: Int {
        guard let rating = personal.rating else { return 0 }
        return max(0, min(5, (rating + 1) / 2))
    }

    public var ratingLabel: String {
        guard let rating = personal.rating else { return "Unrated" }
        let stars = Double(rating) / 2.0
        return stars.formatted(.number.precision(.fractionLength(rating.isMultiple(of: 2) ? 0 : 1))) + " / 5"
    }
}

/// Library-level definitions synced across devices.
public struct LibraryDefinitions: Hashable, Codable, Sendable {
    public var name: String
    public var defaultStatusID: String
    public var statuses: [StatusDefinition]
    public var collections: [GameCollection]

    public init(
        name: String = "My Library",
        defaultStatusID: String = "backlog",
        statuses: [StatusDefinition] = StatusDefinition.defaults,
        collections: [GameCollection] = []
    ) {
        self.name = name
        self.defaultStatusID = defaultStatusID
        self.statuses = statuses
        self.collections = collections
    }

    public func status(for id: String) -> StatusDefinition? {
        statuses.first { $0.id == id }
    }

    public func collection(for id: UUID) -> GameCollection? {
        collections.first { $0.id == id }
    }
}
