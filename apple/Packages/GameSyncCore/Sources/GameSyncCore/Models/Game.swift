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
        StatusDefinition(id: "wishlist", name: "Wishlist", recommendable: false, tintName: "blue"),
        StatusDefinition(id: "backlog", name: "On shelf", recommendable: true, tintName: "secondary"),
        StatusDefinition(id: "playing", name: "Playing", recommendable: true, tintName: "green"),
        StatusDefinition(id: "paused", name: "On pause", recommendable: true, tintName: "orange"),
        StatusDefinition(id: "completed", name: "Finished", recommendable: false, tintName: "purple"),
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
        case .steam: "dpad.fill"
        case .nintendoSwitch: "formfitting.gamecontroller.fill"
        case .ps5: "playstation.logo"
        }
    }

    public var defaultDeviceID: String {
        switch self {
        case .steam: "steam-deck"
        case .nintendoSwitch: "switch-2"
        case .ps5: "ps5"
        }
    }

    /// Maps a configured physical device to the storefront platform it naturally runs.
    public static func matched(deviceID: String, deviceName: String = "") -> StorePlatform? {
        let id = deviceID.lowercased()
        let name = deviceName.lowercased()
        if id == "steam-deck" || id.contains("steam-deck") || id.contains("steamdeck") || name.contains("steam deck") {
            return .steam
        }
        if id == "switch-2" || id == "switch" || id.contains("switch") || name.contains("switch") {
            return .nintendoSwitch
        }
        if id == "ps5" || id.contains("ps5") || id.contains("playstation") || name.contains("ps5") || name.contains("playstation") {
            return .ps5
        }
        return nil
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

    /// Simplified 0..2 complexity level (`0` = Chill/Autopilot, `1` = Balanced, `2` = Deep/Intense).
    public var complexityLevel: Int {
        if isBrainDeadFriendly && mechanicalEffort == .low {
            return 0
        }
        if cognitiveEffort == .high || mechanicalEffort == .high || narrativeEffort == .high {
            return 2
        }
        if cognitiveEffort == .low && mechanicalEffort == .low && narrativeEffort == .low {
            return 0
        }
        return 1
    }

    public mutating func applyComplexityLevel(_ level: Int) {
        switch level {
        case ...0:
            mechanicalEffort = .low
            cognitiveEffort = .low
            narrativeEffort = .low
            onboardingEffort = .low
            stopping = .flexible
            setupMinutes = 1
        case 2...:
            mechanicalEffort = .high
            cognitiveEffort = .high
            narrativeEffort = .medium
            onboardingEffort = .medium
            stopping = .longStretch
            setupMinutes = 3
        default:
            mechanicalEffort = .medium
            cognitiveEffort = .medium
            narrativeEffort = .low
            onboardingEffort = .low
            stopping = .checkpoint
            setupMinutes = 2
        }
        isRuleEstimate = false
    }

    /// Maps session minutes into one of the four quick time-slot chips.
    public var preferredTimeSlot: PlayTimeBudget {
        if idealSessionMinutes <= 20 { return .minutes15 }
        if idealSessionMinutes <= 40 { return .minutes30 }
        if idealSessionMinutes <= 75 { return .minutes60 }
        return .minutes90
    }

    public mutating func applyTimeSlot(_ slot: PlayTimeBudget) {
        switch slot {
        case .minutes15:
            minSessionMinutes = 10
            idealSessionMinutes = 15
        case .minutes30:
            minSessionMinutes = 15
            idealSessionMinutes = 30
        case .minutes60:
            minSessionMinutes = 30
            idealSessionMinutes = 60
        case .minutes90, .unlimited:
            minSessionMinutes = 45
            idealSessionMinutes = 90
        }
        isRuleEstimate = false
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
    /// Manual session playtime tracked in GameSync (minutes). Nil or 0 hides playtime when no store time exists.
    public var manualPlaytimeMinutes: Int?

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
        platformCopies: [StorePlatform: PlatformCopy] = [:],
        manualPlaytimeMinutes: Int? = nil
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
        self.manualPlaytimeMinutes = manualPlaytimeMinutes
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
        manualPlaytimeMinutes = try c.decodeIfPresent(Int.self, forKey: .manualPlaytimeMinutes)
    }
}

/// A trailer or gameplay video shown in the About tab.
public struct GameMediaVideo: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var title: String
    public var thumbnailURL: String
    public var videoURL: String

    public init(id: String, title: String, thumbnailURL: String, videoURL: String) {
        self.id = id
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.videoURL = videoURL
    }
}

/// Editorial verdict band for critic scores (Rotten Tomatoes–inspired original tiers).
public enum CriticVerdict: String, Hashable, Codable, Sendable {
    case certifiedHit
    case freshPick
    case mixed
    case rough

    public var label: String {
        switch self {
        case .certifiedHit: "Certified Hit"
        case .freshPick: "Fresh Pick"
        case .mixed: "Mixed"
        case .rough: "Rough"
        }
    }

    public var subtitle: String {
        switch self {
        case .certifiedHit: "Critics rave about it"
        case .freshPick: "Broadly well reviewed"
        case .mixed: "Split critic reception"
        case .rough: "Tough critic consensus"
        }
    }

    public var symbolName: String {
        switch self {
        case .certifiedHit: "flame.fill"
        case .freshPick: "checkmark.seal.fill"
        case .mixed: "eyes"
        case .rough: "hand.thumbsdown.fill"
        }
    }
}

/// Critic review aggregate shown in the About tab (OpenCritic / Metacritic / IGDB).
public struct CriticReviewSummary: Hashable, Codable, Sendable {
    public var sourceName: String
    public var score: Int
    public var recommendPercent: Int?
    public var url: String?

    public init(sourceName: String = "OpenCritic", score: Int, recommendPercent: Int? = nil, url: String? = nil) {
        self.sourceName = sourceName
        self.score = score
        self.recommendPercent = recommendPercent
        self.url = url
    }

    public var verdict: CriticVerdict {
        switch score {
        case 85...: .certifiedHit
        case 75...84: .freshPick
        case 60...74: .mixed
        default: .rough
        }
    }

    public var tierLabel: String {
        verdict.label
    }

    /// Direct critic page URL, falling back to a real search page on OpenCritic or Metacritic.
    public func resolvedURL(for gameTitle: String) -> URL? {
        if let url, !url.isEmpty, let direct = URL(string: url) {
            return direct
        }
        let encoded = gameTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if sourceName.localizedCaseInsensitiveContains("metacritic") {
            return URL(string: "https://www.metacritic.com/search/\(encoded)/")
        }
        return URL(string: "https://opencritic.com/browse/all?q=\(encoded)")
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
    public var categories: [String]
    public var developers: [String]
    public var publishers: [String]
    public var screenshotURLs: [String]
    public var videos: [GameMediaVideo]
    public var criticSummary: CriticReviewSummary?

    public init(
        appID: Int,
        genres: [String] = [],
        storeTags: [String] = [],
        playtimeMinutes: Int = 0,
        platformPlaytime: PlatformPlaytime = PlatformPlaytime(),
        lastPlayedDaysAgo: Int? = nil,
        wishlist: WishlistEntry? = nil,
        releaseYear: String? = nil,
        protonDBTier: String? = nil,
        categories: [String] = [],
        developers: [String] = [],
        publishers: [String] = [],
        screenshotURLs: [String] = [],
        videos: [GameMediaVideo] = [],
        criticSummary: CriticReviewSummary? = nil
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
        self.categories = categories
        self.developers = developers
        self.publishers = publishers
        self.screenshotURLs = screenshotURLs
        self.videos = videos
        self.criticSummary = criticSummary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appID = try c.decode(Int.self, forKey: .appID)
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        storeTags = try c.decodeIfPresent([String].self, forKey: .storeTags) ?? []
        playtimeMinutes = try c.decodeIfPresent(Int.self, forKey: .playtimeMinutes) ?? 0
        platformPlaytime = try c.decodeIfPresent(PlatformPlaytime.self, forKey: .platformPlaytime) ?? PlatformPlaytime()
        lastPlayedDaysAgo = try c.decodeIfPresent(Int.self, forKey: .lastPlayedDaysAgo)
        wishlist = try c.decodeIfPresent(WishlistEntry.self, forKey: .wishlist)
        releaseYear = try c.decodeIfPresent(String.self, forKey: .releaseYear)
        protonDBTier = try c.decodeIfPresent(String.self, forKey: .protonDBTier)
        categories = try c.decodeIfPresent([String].self, forKey: .categories) ?? []
        developers = try c.decodeIfPresent([String].self, forKey: .developers) ?? []
        publishers = try c.decodeIfPresent([String].self, forKey: .publishers) ?? []
        screenshotURLs = try c.decodeIfPresent([String].self, forKey: .screenshotURLs) ?? []
        videos = try c.decodeIfPresent([GameMediaVideo].self, forKey: .videos) ?? []
        criticSummary = try c.decodeIfPresent(CriticReviewSummary.self, forKey: .criticSummary)
    }
}

/// Unified catalog metadata rendered in the About tab (works for Steam, Switch, PS5, and manual games).
public struct GameAboutMetadata: Hashable, Codable, Sendable {
    public var summary: String?
    public var genres: [String]
    public var categories: [String]
    public var developers: [String]
    public var publishers: [String]
    public var releaseYear: String?
    public var screenshotURLs: [String]
    public var videos: [GameMediaVideo]
    public var criticSummary: CriticReviewSummary?
    public var storeURL: String?
    public var sourceLabel: String?
    public var fetchedAt: Date?

    public init(
        summary: String? = nil,
        genres: [String] = [],
        categories: [String] = [],
        developers: [String] = [],
        publishers: [String] = [],
        releaseYear: String? = nil,
        screenshotURLs: [String] = [],
        videos: [GameMediaVideo] = [],
        criticSummary: CriticReviewSummary? = nil,
        storeURL: String? = nil,
        sourceLabel: String? = nil,
        fetchedAt: Date? = nil
    ) {
        self.summary = summary
        self.genres = genres
        self.categories = categories
        self.developers = developers
        self.publishers = publishers
        self.releaseYear = releaseYear
        self.screenshotURLs = screenshotURLs
        self.videos = videos
        self.criticSummary = criticSummary
        self.storeURL = storeURL
        self.sourceLabel = sourceLabel
        self.fetchedAt = fetchedAt
    }

    public var hasRichMedia: Bool {
        !screenshotURLs.isEmpty || !videos.isEmpty || criticSummary != nil
    }

    /// True once metadata has been fetched and cached within the last 14 days so reopening About does not re-download.
    public var isCacheFresh: Bool {
        guard let fetchedAt else { return false }
        return Date().timeIntervalSince(fetchedAt) < 14 * 24 * 60 * 60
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
    /// Enriched catalog metadata for the About tab (IGDB, OpenCritic, Steam Store).
    public var about: GameAboutMetadata?

    public init(
        id: UUID = UUID(),
        title: String,
        summary: String,
        coverResource: String? = nil,
        personal: PersonalData = PersonalData(),
        steam: SteamMetadata? = nil,
        playNowProfile: PlayNowProfile? = nil,
        bestOn: BestOnAssessment? = nil,
        about: GameAboutMetadata? = nil
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.coverResource = coverResource
        self.personal = personal
        self.steam = steam
        self.playNowProfile = playNowProfile
        self.bestOn = bestOn
        self.about = about
    }

    /// Wishlisted games that are not owned appear only in the Wishlist scope.
    public var isWishlisted: Bool {
        guard let wishlist = steam?.wishlist else { return false }
        return !wishlist.removed
    }

    /// True when a Steam wishlist item still has its synthetic `"Steam App <id>"` placeholder title.
    public var hasPlaceholderTitle: Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("Steam App ") || trimmed.hasPrefix("App ")
    }

    public var playtimeMinutes: Int {
        let steamMinutes = steam?.playtimeMinutes ?? 0
        let nonSteamMinutes = personal.platformCopies
            .filter { $0.key != .steam }
            .compactMap(\.value.playtimeMinutes)
            .reduce(0, +)
        return steamMinutes + nonSteamMinutes + max(0, personal.manualPlaytimeMinutes ?? 0)
    }

    public var hasPlaytime: Bool {
        playtimeMinutes > 0
    }

    /// Formatted playtime string, or `nil` when empty so UI hides missing playtime cleanly.
    public var formattedPlaytimeOrNil: String? {
        guard playtimeMinutes > 0 else { return nil }
        let hours = Double(playtimeMinutes) / 60.0
        if hours < 1 {
            return "\(playtimeMinutes)m"
        }
        return hours.formatted(.number.precision(.fractionLength(hours < 10 ? 1 : 0))) + "h"
    }

    public var formattedPlaytime: String {
        formattedPlaytimeOrNil ?? ""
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

    /// Devices the user picked in "Playing on". Importers fill `installedDeviceIDs`
    /// as a hint (Steam sync adds Steam Deck) but never set `activeDeviceID`, while
    /// every user pick does. So a game with no active device has no playing devices.
    public var playingDeviceIDs: Set<String> {
        personal.activeDeviceID == nil ? [] : associatedDeviceIDs
    }

    /// True when the game is explicitly assigned to the device OR owned on the storefront
    /// platform that naturally runs on it (e.g. owned Steam games on Steam Deck).
    public func matchesDevice(id: String, name: String = "") -> Bool {
        if associatedDeviceIDs.contains(id) {
            return true
        }
        if let platform = StorePlatform.matched(deviceID: id, deviceName: name),
           platformAccess(for: platform) == .owned {
            return true
        }
        let lowerID = id.lowercased()
        let lowerName = name.lowercased()
        if (lowerID == "mac" || lowerName == "mac"),
           platformAccess(for: .steam) == .owned,
           (steam?.platformPlaytime.mac ?? 0) > 0 {
            return true
        }
        return false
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

    /// Merged catalog info shown in the About tab, combining enriched `about` with `steam` metadata.
    public var effectiveAbout: GameAboutMetadata {
        let a = about
        let s = steam
        let mergedSummary = (a?.summary?.isEmpty == false ? a?.summary : nil)
            ?? (summary.isEmpty ? nil : summary)
        let genres = (a?.genres.isEmpty == false ? a?.genres : nil) ?? s?.genres ?? []
        let categories = (a?.categories.isEmpty == false ? a?.categories : nil) ?? s?.categories ?? []
        let developers = (a?.developers.isEmpty == false ? a?.developers : nil) ?? s?.developers ?? []
        let publishers = (a?.publishers.isEmpty == false ? a?.publishers : nil) ?? s?.publishers ?? []
        let releaseYear = a?.releaseYear ?? s?.releaseYear
        let screenshots = (a?.screenshotURLs.isEmpty == false ? a?.screenshotURLs : nil) ?? s?.screenshotURLs ?? []
        let videos = (a?.videos.isEmpty == false ? a?.videos : nil) ?? s?.videos ?? []
        let critic = a?.criticSummary ?? s?.criticSummary
        let storeURL = a?.storeURL ?? s.map { "https://store.steampowered.com/app/\($0.appID)/" }
        return GameAboutMetadata(
            summary: mergedSummary,
            genres: genres,
            categories: categories,
            developers: developers,
            publishers: publishers,
            releaseYear: releaseYear,
            screenshotURLs: screenshots,
            videos: videos,
            criticSummary: critic,
            storeURL: storeURL,
            sourceLabel: a?.sourceLabel,
            fetchedAt: a?.fetchedAt
        )
    }
}

/// Library-level definitions synced across devices.
public struct LibraryDefinitions: Hashable, Codable, Sendable {
    public var name: String
    public var defaultStatusID: String
    public var statuses: [StatusDefinition]
    public var collections: [GameCollection]
    public var devices: [GamingDevice]
    /// Steam App IDs explicitly deleted by the user so Steam sync skips them unless re-adding is enabled.
    public var deletedSteamAppIDs: Set<Int>
    /// Duplicate group keys explicitly marked "Keep Separate" by the user.
    public var dismissedDuplicateKeys: Set<String>

    public init(
        name: String = "My Library",
        defaultStatusID: String = "backlog",
        statuses: [StatusDefinition] = StatusDefinition.defaults,
        collections: [GameCollection] = [],
        devices: [GamingDevice] = GamingDevice.defaults,
        deletedSteamAppIDs: Set<Int> = [],
        dismissedDuplicateKeys: Set<String> = []
    ) {
        self.name = name
        self.defaultStatusID = defaultStatusID
        self.statuses = statuses
        self.collections = collections
        self.devices = devices
        self.deletedSteamAppIDs = deletedSteamAppIDs
        self.dismissedDuplicateKeys = dismissedDuplicateKeys
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "My Library"
        defaultStatusID = try c.decodeIfPresent(String.self, forKey: .defaultStatusID) ?? "backlog"
        statuses = try c.decodeIfPresent([StatusDefinition].self, forKey: .statuses) ?? StatusDefinition.defaults
        collections = try c.decodeIfPresent([GameCollection].self, forKey: .collections) ?? []
        devices = try c.decodeIfPresent([GamingDevice].self, forKey: .devices) ?? GamingDevice.defaults
        deletedSteamAppIDs = try c.decodeIfPresent(Set<Int>.self, forKey: .deletedSteamAppIDs) ?? []
        dismissedDuplicateKeys = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedDuplicateKeys) ?? []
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

    /// Resolves the configured device ID for a storefront platform (preferring the canonical ID,
    /// then falling back to any matching device like "Steam Deck OLED" or "Switch").
    public func defaultDeviceID(for platform: StorePlatform) -> String? {
        if device(for: platform.defaultDeviceID) != nil {
            return platform.defaultDeviceID
        }
        return devices.first {
            StorePlatform.matched(deviceID: $0.id, deviceName: $0.name) == platform
        }?.id
    }
}
