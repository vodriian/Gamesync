import Foundation

/// Top-level sidebar navigation destinations.
public enum SidebarDestination: Hashable, Sendable {
    case home
    case playNow
    case scope(LibraryScope)
}

/// Library scopes that render in Grid, Cards, Table, or Board.
public enum LibraryScope: Hashable, Sendable {
    case all
    case favorites
    case wishlist
    case hidden
    case collection(UUID)
    case smart(SmartRule)

    public var allowsBoardView: Bool {
        self != .wishlist
    }

    public var persistenceKey: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case .wishlist: "wishlist"
        case .hidden: "hidden"
        case .collection(let id): "collection:\(id.uuidString)"
        case .smart(let rule): "smart:\(rule.persistenceKey)"
        }
    }
}

/// The four library presentations. Grid is the default.
public enum LibraryViewMode: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case grid
    case cards
    case table
    case board

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .grid: "Grid"
        case .cards: "Cards"
        case .table: "Table"
        case .board: "Board"
        }
    }

    public var symbolName: String {
        switch self {
        case .grid: "square.grid.2x2"
        case .cards: "rectangle.stack"
        case .table: "tablecells"
        case .board: "rectangle.split.3x1"
        }
    }
}

public enum SortField: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case title
    case status
    case playtime
    case rating
    case collection

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .title: "Name"
        case .status: "Status"
        case .playtime: "Hours"
        case .rating: "Rating"
        case .collection: "Collection"
        }
    }
}

public enum GroupBy: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case none
    case status
    case collection

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .none: "None"
        case .status: "Status"
        case .collection: "Collection"
        }
    }
}

public struct GridDisplayOptions: Hashable, Codable, Sendable {
    public var showTitle: Bool
    public var showDetails: Bool

    public init(showTitle: Bool = true, showDetails: Bool = true) {
        self.showTitle = showTitle
        self.showDetails = showDetails
    }
}

/// Active toolbar filters. These compose with search and the selected scope.
public struct LibraryFilter: Hashable, Sendable {
    public var searchText: String
    public var statusID: String?
    public var collectionID: UUID?
    public var favoritesOnly: Bool

    public init(
        searchText: String = "",
        statusID: String? = nil,
        collectionID: UUID? = nil,
        favoritesOnly: Bool = false
    ) {
        self.searchText = searchText
        self.statusID = statusID
        self.collectionID = collectionID
        self.favoritesOnly = favoritesOnly
    }

    public var hasActiveFacets: Bool {
        statusID != nil || collectionID != nil || favoritesOnly
    }

    public var isEmpty: Bool {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasActiveFacets
    }
}

public enum SmartKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case rating
    case playtime
    case genre
    case tag

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .rating: "Rating"
        case .playtime: "Playtime"
        case .genre: "Genres"
        case .tag: "Tags"
        }
    }

    public var symbolName: String {
        switch self {
        case .rating: "star"
        case .playtime: "clock"
        case .genre: "sparkles"
        case .tag: "tag"
        }
    }
}

public enum RatingBand: String, CaseIterable, Hashable, Sendable {
    case fiveStars
    case fourStars
    case threeOrLess
    case unrated

    public var label: String {
        switch self {
        case .fiveStars: "5 stars"
        case .fourStars: "4–4.5 stars"
        case .threeOrLess: "3.5 stars or less"
        case .unrated: "Unrated"
        }
    }

    public func matches(rating: Int?) -> Bool {
        switch self {
        case .fiveStars: (rating ?? 0) == 10
        case .fourStars: (rating ?? 0) >= 8 && (rating ?? 0) < 10
        case .threeOrLess:
            if let rating { rating <= 7 } else { false }
        case .unrated: rating == nil
        }
    }
}

public enum PlaytimeBand: String, CaseIterable, Hashable, Sendable {
    case unplayed
    case underTwoHours
    case twoToTenHours
    case tenToFiftyHours
    case overFiftyHours

    public var label: String {
        switch self {
        case .unplayed: "Unplayed"
        case .underTwoHours: "Under 2 hours"
        case .twoToTenHours: "2–10 hours"
        case .tenToFiftyHours: "10–50 hours"
        case .overFiftyHours: "50+ hours"
        }
    }

    public func matches(minutes: Int) -> Bool {
        switch self {
        case .unplayed: minutes == 0
        case .underTwoHours: minutes > 0 && minutes < 120
        case .twoToTenHours: minutes >= 120 && minutes < 600
        case .tenToFiftyHours: minutes >= 600 && minutes < 3000
        case .overFiftyHours: minutes >= 3000
        }
    }
}

public enum SmartRule: Hashable, Sendable {
    case rating(RatingBand)
    case playtime(PlaytimeBand)
    case genre(String)
    case tag(String)

    public var label: String {
        switch self {
        case .rating(let band): band.label
        case .playtime(let band): band.label
        case .genre(let name): name
        case .tag(let name): name
        }
    }

    public var persistenceKey: String {
        switch self {
        case .rating(let band): "rating:\(band.rawValue)"
        case .playtime(let band): "playtime:\(band.rawValue)"
        case .genre(let name): "genre:\(name)"
        case .tag(let name): "tag:\(name)"
        }
    }

    public func matches(_ game: Game) -> Bool {
        switch self {
        case .rating(let band):
            band.matches(rating: game.personal.rating)
        case .playtime(let band):
            band.matches(minutes: game.playtimeMinutes)
        case .genre(let name):
            game.steam?.genres.contains { $0.caseInsensitiveCompare(name) == .orderedSame } ?? false
        case .tag(let name):
            game.personal.tags.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
                || (game.steam?.storeTags.contains { $0.caseInsensitiveCompare(name) == .orderedSame } ?? false)
        }
    }
}

public struct SmartGroupItem: Identifiable, Hashable, Sendable {
    public var id: String { rule.persistenceKey }
    public let rule: SmartRule
    public let count: Int

    public init(rule: SmartRule, count: Int) {
        self.rule = rule
        self.count = count
    }
}

public struct SmartGroup: Identifiable, Hashable, Sendable {
    public var id: SmartKind { kind }
    public let kind: SmartKind
    public let items: [SmartGroupItem]

    public init(kind: SmartKind, items: [SmartGroupItem]) {
        self.kind = kind
        self.items = items
    }
}

public struct GameSection: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let games: [Game]

    public init(id: String, title: String, games: [Game]) {
        self.id = id
        self.title = title
        self.games = games
    }
}

public struct HomeSummary: Hashable, Sendable {
    public let totalOwned: Int
    public let playingCount: Int
    public let completedCount: Int
    public let wishlistCount: Int
    public let totalHours: Int
    public let continuePlaying: [Game]
    public let favorites: [Game]

    public init(
        totalOwned: Int,
        playingCount: Int,
        completedCount: Int,
        wishlistCount: Int,
        totalHours: Int,
        continuePlaying: [Game],
        favorites: [Game]
    ) {
        self.totalOwned = totalOwned
        self.playingCount = playingCount
        self.completedCount = completedCount
        self.wishlistCount = wishlistCount
        self.totalHours = totalHours
        self.continuePlaying = continuePlaying
        self.favorites = favorites
    }
}
