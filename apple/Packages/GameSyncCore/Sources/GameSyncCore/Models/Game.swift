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

/// A storefront / console ecosystem where a game can be available or owned.
/// Distinct from `GamingDevice` (physical hardware like Steam Deck, Switch 2, PS5, Mac).
public enum StorePlatform: String, CaseIterable, Identifiable, Hashable, Codable, CodingKeyRepresentable, Sendable {
    case steam
    case nintendoSwitch = "switch"
    case ps5

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .steam: "Steam"
        case .nintendoSwitch: "Switch"
        case .ps5: "PS5"
        }
    }

    public var symbolName: String {
        switch self {
        case .steam: "gamecontroller"
        case .nintendoSwitch: "dpad"
        case .ps5: "tv"
        }
    }

    public var defaultDeviceID: String {
        switch self {
        case .steam: "steam-deck"
        case .nintendoSwitch: "switch-2"
        case .ps5: "ps5"
        }
    }
}

/// Three-state ladder per platform (`nil` = not available, `.available` = exists there, `.owned` = owned copy).
public enum PlatformAccessState: String, CaseIterable, Hashable, Codable, Sendable {
    case available
    case owned

    public var label: String {
        switch self {
        case .available: "Available"
        case .owned: "Owned"
        }
    }
}

public enum CopyFormat: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case digital
    case physical
    case subscription

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .digital: "Digital"
        case .physical: "Physical"
        case .subscription: "Subscription"
        }
    }
}

public enum PlatformCopySource: String, Hashable, Codable, Sendable {
    case manual
    case steamSync
    case switchImport
    case psnImport

    public var label: String {
        switch self {
        case .manual: "Manual"
        case .steamSync: "Steam"
        case .switchImport: "Switch list"
        case .psnImport: "PSN"
        }
    }
}

/// Availability and ownership record for one storefront platform on a game.
public struct PlatformCopy: Hashable, Codable, Sendable {
    public var state: PlatformAccessState
    public var format: CopyFormat?
    public var source: PlatformCopySource
    public var externalID: String?
    public var playtimeMinutes: Int?

    public init(
        state: PlatformAccessState,
        format: CopyFormat? = nil,
        source: PlatformCopySource = .manual,
        externalID: String? = nil,
        playtimeMinutes: Int? = nil
    ) {
        self.state = state
        self.format = format
        self.source = source
        self.externalID = externalID
        self.playtimeMinutes = playtimeMinutes
    }
}

/// A physical device where the user plays games (kept separate from store services).
public struct GamingDevice: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var symbolName: String

    public init(id: String, name: String, symbolName: String) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
    }

    public static let defaults: [GamingDevice] = [
        GamingDevice(id: "steam-deck", name: "Steam Deck", symbolName: "gamecontroller"),
        GamingDevice(id: "switch-2", name: "Switch 2", symbolName: "dpad"),
        GamingDevice(id: "ps5", name: "PS5", symbolName: "tv"),
        GamingDevice(id: "mac", name: "Mac", symbolName: "desktopcomputer")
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

public enum PlayEffort: String, CaseIterable, Comparable, Hashable, Codable, Sendable {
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

    private var rank: Int {
        switch self {
        case .low: 0
        case .medium: 1
        case .high: 2
        }
    }

    public static func < (lhs: PlayEffort, rhs: PlayEffort) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum PlayStopping: String, CaseIterable, Hashable, Codable, Sendable {
    case flexible
    case checkpoint
    case longStretch

    public var label: String {
        switch self {
        case .flexible: "Stop anytime"
        case .checkpoint: "Checkpoints"
        case .longStretch: "Committed runs"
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

public enum ProfileSource: String, Hashable, Codable, Sendable {
    case manual
    case ruleEstimate
    case ai

    public var label: String {
        switch self {
        case .manual: "Manual"
        case .ruleEstimate: "Estimated"
        case .ai: "AI"
        }
    }
}

/// Practical session profile used by Play now. Distinct from completion length.
public struct PlayNowProfile: Hashable, Codable, Sendable {
    public var mechanicalEffort: PlayEffort
    public var cognitiveEffort: PlayEffort
    public var narrativeEffort: PlayEffort
    public var onboardingEffort: PlayEffort
    public var stopping: PlayStopping
    public var minSessionMinutes: Int
    public var idealSessionMinutes: Int
    public var setupMinutes: Int
    public var activities: [PlayActivity]
    public var isRuleEstimate: Bool

    public init(
        mechanicalEffort: PlayEffort = .medium,
        cognitiveEffort: PlayEffort = .medium,
        narrativeEffort: PlayEffort = .low,
        onboardingEffort: PlayEffort = .low,
        stopping: PlayStopping = .flexible,
        minSessionMinutes: Int = 20,
        idealSessionMinutes: Int = 40,
        setupMinutes: Int = 2,
        activities: [PlayActivity] = [],
        isRuleEstimate: Bool = false
    ) {
        self.mechanicalEffort = mechanicalEffort
        self.cognitiveEffort = cognitiveEffort
        self.narrativeEffort = narrativeEffort
        self.onboardingEffort = onboardingEffort
        self.stopping = stopping
        self.minSessionMinutes = minSessionMinutes
        self.idealSessionMinutes = idealSessionMinutes
        self.setupMinutes = setupMinutes
        self.activities = activities
        self.isRuleEstimate = isRuleEstimate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mechanicalEffort = try c.decodeIfPresent(PlayEffort.self, forKey: .mechanicalEffort) ?? .medium
        cognitiveEffort = try c.decodeIfPresent(PlayEffort.self, forKey: .cognitiveEffort) ?? .medium
        narrativeEffort = try c.decodeIfPresent(PlayEffort.self, forKey: .narrativeEffort) ?? .low
        onboardingEffort = try c.decodeIfPresent(PlayEffort.self, forKey: .onboardingEffort) ?? .low
        stopping = try c.decodeIfPresent(PlayStopping.self, forKey: .stopping) ?? .flexible
        minSessionMinutes = try c.decodeIfPresent(Int.self, forKey: .minSessionMinutes) ?? 20
        idealSessionMinutes = try c.decodeIfPresent(Int.self, forKey: .idealSessionMinutes) ?? 40
        setupMinutes = try c.decodeIfPresent(Int.self, forKey: .setupMinutes) ?? 2
        activities = try c.decodeIfPresent([PlayActivity].self, forKey: .activities) ?? []
        isRuleEstimate = try c.decodeIfPresent(Bool.self, forKey: .isRuleEstimate) ?? false
    }

    public var isBrainDeadFriendly: Bool {
        cognitiveEffort == .low
            && narrativeEffort == .low
            && onboardingEffort == .low
            && stopping == .flexible
            && setupMinutes <= 3
    }
}

public enum BestOnTarget: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case steamDeck
    case pc
    case both
    case needsReview

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .steamDeck: "Steam Deck"
        case .pc: "PC"
        case .both: "Both"
        case .needsReview: "Needs review"
        }
    }

    public var symbolName: String {
        switch self {
        case .steamDeck: "gamecontroller"
        case .pc: "desktopcomputer"
        case .both: "checkmark.seal"
        case .needsReview: "exclamationmark.triangle"
        }
    }
}

/// Personal setup preference kept distinct from compatibility evidence.
public enum SetupPreference: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case steamDeck
    case pc
    case both

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .steamDeck: "Steam Deck"
        case .pc: "PC"
        case .both: "Both"
        }
    }

    public var bestOnTarget: BestOnTarget {
        switch self {
        case .steamDeck: .steamDeck
        case .pc: .pc
        case .both: .both
        }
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

    public var isSuitable: Bool {
        guard blocker == nil, let score else { return false }
        return (50...100).contains(score)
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

    /// Resolves automatic recommendation from Steam Deck and PC evidence.
    /// Blockers override scores; a 15-point lead chooses one setup over Both.
    public var recommendation: BestOnTarget {
        switch (steamDeck.blocker != nil, pc.blocker != nil) {
        case (true, true):
            return .needsReview
        case (true, false):
            return pc.isSuitable ? .pc : .needsReview
        case (false, true):
            return steamDeck.isSuitable ? .steamDeck : .needsReview
        case (false, false):
            break
        }

        guard let deckScore = steamDeck.score, let pcScore = pc.score,
              (0...100).contains(deckScore), (0...100).contains(pcScore) else {
            return .needsReview
        }

        switch (steamDeck.isSuitable, pc.isSuitable) {
        case (false, false):
            return .needsReview
        case (true, false):
            return .steamDeck
        case (false, true):
            return .pc
        case (true, true):
            if deckScore - pcScore >= 15 { return .steamDeck }
            if pcScore - deckScore >= 15 { return .pc }
            return .both
        }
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
    /// Device where the user is currently playing this game (e.g. "steam-deck", "switch-2", "ps5").
    public var activeDeviceID: String?
    /// Devices where this game is installed/ready to play.
    public var installedDeviceIDs: [String]
    /// Personal Best on override; nil uses automatic evidence.
    public var setupPreference: SetupPreference?
    /// Personal Play now overrides; never replaced by rule estimates or AI analysis.
    public var playNowOverride: PlayNowProfile?
    /// Explicitly excluded from Play now suggestions (recoverable).
    public var playNowExcluded: Bool
    /// Cross-platform availability and ownership (Steam, Switch, PS5). Kept separate from status.
    public var platformCopies: [StorePlatform: PlatformCopy]

    public init(
        statusID: String = "backlog",
        rating: Int? = nil,
        favorite: Bool = false,
        hidden: Bool = false,
        tags: [String] = [],
        notes: String = "",
        collectionIDs: [UUID] = [],
        boardOrder: Int = 0,
        activeDeviceID: String? = nil,
        installedDeviceIDs: [String] = [],
        setupPreference: SetupPreference? = nil,
        playNowOverride: PlayNowProfile? = nil,
        playNowExcluded: Bool = false,
        platformCopies: [StorePlatform: PlatformCopy] = [:]
    ) {
        self.statusID = statusID
        self.rating = rating
        self.favorite = favorite
        self.hidden = hidden
        self.tags = tags
        self.notes = notes
        self.collectionIDs = collectionIDs
        self.boardOrder = boardOrder
        self.activeDeviceID = activeDeviceID
        self.installedDeviceIDs = installedDeviceIDs
        self.setupPreference = setupPreference
        self.playNowOverride = playNowOverride
        self.playNowExcluded = playNowExcluded
        self.platformCopies = platformCopies
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        statusID = try c.decodeIfPresent(String.self, forKey: .statusID) ?? "backlog"
        rating = try c.decodeIfPresent(Int.self, forKey: .rating)
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        collectionIDs = try c.decodeIfPresent([UUID].self, forKey: .collectionIDs) ?? []
        boardOrder = try c.decodeIfPresent(Int.self, forKey: .boardOrder) ?? 0
        activeDeviceID = try c.decodeIfPresent(String.self, forKey: .activeDeviceID)
        installedDeviceIDs = try c.decodeIfPresent([String].self, forKey: .installedDeviceIDs) ?? []
        setupPreference = try c.decodeIfPresent(SetupPreference.self, forKey: .setupPreference)
        playNowOverride = try c.decodeIfPresent(PlayNowProfile.self, forKey: .playNowOverride)
        playNowExcluded = try c.decodeIfPresent(Bool.self, forKey: .playNowExcluded) ?? false
        platformCopies = try c.decodeIfPresent([StorePlatform: PlatformCopy].self, forKey: .platformCopies) ?? [:]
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
    public var releaseYear: String?
    /// Separate from Valve's Steam Deck assessment; never relabeled as Deck Verified.
    public var protonDBTier: String?

    public init(
        appID: Int,
        genres: [String] = [],
        storeTags: [String] = [],
        playtimeMinutes: Int = 0,
        platformPlaytime: PlatformPlaytime = PlatformPlaytime(),
        lastPlayedDaysAgo: Int? = nil,
        wishlist: WishlistEntry? = nil,
        releaseYear: String? = nil,
        protonDBTier: String? = nil
    ) {
        self.appID = appID
        self.genres = genres
        self.storeTags = storeTags
        self.playtimeMinutes = playtimeMinutes
        self.platformPlaytime = platformPlaytime
        self.lastPlayedDaysAgo = lastPlayedDaysAgo
        self.wishlist = wishlist
        self.releaseYear = releaseYear
        self.protonDBTier = protonDBTier
    }
}

/// Core game model used across macOS and iOS.
public struct Game: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var summary: String
    /// Relative cover resource path (e.g. "covers/1145360.jpg") or local cached filename ("local:<name>").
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
        let steamMinutes = steam?.playtimeMinutes ?? 0
        let nonSteamMinutes = personal.platformCopies
            .filter { $0.key != .steam }
            .compactMap(\.value.playtimeMinutes)
            .reduce(0, +)
        return steamMinutes + nonSteamMinutes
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

    /// Personal override takes precedence over automatic evidence.
    public var effectiveBestOn: BestOnTarget? {
        if let preference = personal.setupPreference {
            return preference.bestOnTarget
        }
        return bestOn?.recommendation
    }

    /// Devices associated with this game (active device plus any installed devices).
    public var associatedDeviceIDs: Set<String> {
        var set = Set(personal.installedDeviceIDs)
        if let active = personal.activeDeviceID {
            set.insert(active)
        }
        return set
    }

    /// Effective platform state (`.owned`, `.available`, or `nil`).
    /// Falls back to Steam metadata for legacy records that predate `platformCopies`.
    public func platformAccess(for platform: StorePlatform) -> PlatformAccessState? {
        if let copy = personal.platformCopies[platform] {
            return copy.state
        }
        if platform == .steam, steam != nil {
            return isWishlisted ? .available : .owned
        }
        return nil
    }

    public func platformCopy(for platform: StorePlatform) -> PlatformCopy? {
        if let copy = personal.platformCopies[platform] {
            return copy
        }
        if platform == .steam, let steam {
            return PlatformCopy(
                state: isWishlisted ? .available : .owned,
                format: isWishlisted ? nil : .digital,
                source: .steamSync,
                externalID: String(steam.appID),
                playtimeMinutes: steam.playtimeMinutes > 0 ? steam.playtimeMinutes : nil
            )
        }
        return nil
    }

    /// Platforms where the user owns a copy, in canonical order.
    public var ownedPlatforms: [StorePlatform] {
        StorePlatform.allCases.filter { platformAccess(for: $0) == .owned }
    }

    /// Platforms where the game is available (including owned platforms).
    public var availablePlatforms: [StorePlatform] {
        StorePlatform.allCases.filter { platformAccess(for: $0) != nil }
    }

    /// Platforms where the game is available to buy/play, but not yet owned.
    public var availableNotOwnedPlatforms: [StorePlatform] {
        StorePlatform.allCases.filter { platformAccess(for: $0) == .available }
    }
}

/// Library-level definitions synced across devices.
public struct LibraryDefinitions: Hashable, Codable, Sendable {
    public var name: String
    public var defaultStatusID: String
    public var statuses: [StatusDefinition]
    public var collections: [GameCollection]
    public var devices: [GamingDevice]

    public init(
        name: String = "My Library",
        defaultStatusID: String = "backlog",
        statuses: [StatusDefinition] = StatusDefinition.defaults,
        collections: [GameCollection] = [],
        devices: [GamingDevice] = GamingDevice.defaults
    ) {
        self.name = name
        self.defaultStatusID = defaultStatusID
        self.statuses = statuses
        self.collections = collections
        self.devices = devices
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "My Library"
        defaultStatusID = try c.decodeIfPresent(String.self, forKey: .defaultStatusID) ?? "backlog"
        statuses = try c.decodeIfPresent([StatusDefinition].self, forKey: .statuses) ?? StatusDefinition.defaults
        collections = try c.decodeIfPresent([GameCollection].self, forKey: .collections) ?? []
        devices = try c.decodeIfPresent([GamingDevice].self, forKey: .devices) ?? GamingDevice.defaults
    }

    public func status(for id: String) -> StatusDefinition? {
        statuses.first { $0.id == id }
    }

    public func collection(for id: UUID) -> GameCollection? {
        collections.first { $0.id == id }
    }

    public func device(for id: String) -> GamingDevice? {
        devices.first { $0.id == id }
    }
}
