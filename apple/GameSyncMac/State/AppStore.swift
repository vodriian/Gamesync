import Foundation
import GameSyncCore
import Observation
import SwiftUI

struct ToastItem: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case info
        case warning
    }

    let id: UUID
    let kind: Kind
    let title: String
    let detail: String?

    init(id: UUID = UUID(), kind: Kind = .success, title: String, detail: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
    }
}

struct ActivePlaySession: Equatable {
    let gameID: UUID
    let gameTitle: String
    let startedAt: Date
    let targetMinutes: Int?

    func formattedElapsed(at now: Date) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(startedAt)))
        let minutes = elapsed / 60
        let seconds = elapsed % 60
        return "\(minutes):" + (seconds < 10 ? "0\(seconds)" : "\(seconds)")
    }
}

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Central macOS application state. Holds library data, per-section view preferences,
/// filters, Play now state, and transient overlays. Batch 2 replaces the in-memory
/// demo store with GRDB SQLite persistence.
@MainActor
@Observable
final class AppStore {
    var definitions: LibraryDefinitions
    var games: [Game]

    // Navigation & selection
    var destination: SidebarDestination = .scope(.all)
    var selectedGameIDs: Set<UUID> = []
    var openedGameID: UUID?

    // Presentation & filtering
    var filter = LibraryFilter()
    var sort: SortField = .title
    var sortDescending = false
    var groupBy: GroupBy = .none
    var gridOptions = GridDisplayOptions()
    var viewModesByScope: [String: LibraryViewMode] = [:]

    // App preferences
    var appearanceMode: AppAppearanceMode = .system
    var showHiddenInSidebar = false
    var reduceMotionOverride = false

    // Overlays & background status
    var showQuickOpen = false
    var isSyncingSteam = false
    var lastSteamSyncMessage: String?
    var toasts: [ToastItem] = []

    // Play now
    var playNowRequest = PlayNowRequest()
    var activeSession: ActivePlaySession?

    init() {
        do {
            let demo = try DemoLibrary.load()
            self.definitions = demo.definitions
            self.games = demo.games
        } catch {
            self.definitions = LibraryDefinitions()
            self.games = []
            self.toasts = [
                ToastItem(kind: .warning, title: "Demo library failed to load", detail: error.localizedDescription)
            ]
        }
    }

    // MARK: - Derived library queries

    var currentScope: LibraryScope? {
        if case .scope(let scope) = destination {
            return scope
        }
        return nil
    }

    var activeViewMode: LibraryViewMode {
        guard let scope = currentScope else { return .grid }
        let saved = viewModesByScope[scope.persistenceKey] ?? .grid
        if !scope.allowsBoardView && saved == .board {
            return .grid
        }
        return saved
    }

    func setViewMode(_ mode: LibraryViewMode) {
        guard let scope = currentScope else { return }
        if !scope.allowsBoardView && mode == .board { return }
        viewModesByScope[scope.persistenceKey] = mode
    }

    var displayedGames: [Game] {
        guard let scope = currentScope else { return [] }
        return LibraryQuery.filteredAndSorted(
            games: games,
            definitions: definitions,
            scope: scope,
            filter: filter,
            sort: sort,
            descending: sortDescending
        )
    }

    var displayedSections: [GameSection] {
        LibraryQuery.sections(from: displayedGames, definitions: definitions, groupBy: groupBy)
    }

    var smartGroups: [SmartGroup] {
        LibraryQuery.smartGroups(from: games)
    }

    var homeSummary: HomeSummary {
        LibraryQuery.homeSummary(from: games)
    }

    var playNowPicks: [PlayNowPick] {
        PlayNowSelector.pick(from: games, definitions: definitions, request: playNowRequest, limit: 3)
    }

    var openedGame: Game? {
        guard let openedGameID else { return nil }
        return games.first { $0.id == openedGameID }
    }

    func game(id: UUID) -> Game? {
        games.first { $0.id == id }
    }

    func count(for scope: LibraryScope) -> Int {
        LibraryQuery.count(games: games, in: scope)
    }

    func title(for destination: SidebarDestination) -> String {
        switch destination {
        case .home:
            return "Home"
        case .playNow:
            return "Play now"
        case .scope(let scope):
            return title(for: scope)
        }
    }

    func title(for scope: LibraryScope) -> String {
        switch scope {
        case .all:
            return "All games"
        case .favorites:
            return "Favorites"
        case .wishlist:
            return "Wishlist"
        case .hidden:
            return "Hidden"
        case .collection(let id):
            return definitions.collection(for: id)?.name ?? "Collection"
        case .smart(let rule):
            return rule.label
        }
    }

    func statusName(for statusID: String) -> String {
        definitions.status(for: statusID)?.name ?? statusID.capitalized
    }

    func statusColor(for statusID: String) -> Color {
        switch definitions.status(for: statusID)?.tintName {
        case "green": .green
        case "blue": .blue
        case "orange": .orange
        case "purple": .purple
        case "red": .red
        default: .secondary
        }
    }

    // MARK: - Personal edits (in-memory in Batch 1; persisted via GRDB in Batch 2)

    func toggleFavorite(for gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        games[index].personal.favorite.toggle()
        let isFav = games[index].personal.favorite
        pushToast(title: isFav ? "Added to Favorites" : "Removed from Favorites", detail: games[index].title)
    }

    func setStatus(_ statusID: String, for gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        guard games[index].personal.statusID != statusID else { return }
        games[index].personal.statusID = statusID
        pushToast(title: "Moved to \(statusName(for: statusID))", detail: games[index].title)
    }

    func setRating(_ halfStars: Int?, for gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        games[index].personal.rating = halfStars
    }

    func setNotes(_ notes: String, for gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        games[index].personal.notes = notes
    }

    func addTag(_ rawTag: String, to gameID: UUID) {
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        let exists = games[index].personal.tags.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        guard !exists else { return }
        games[index].personal.tags.append(trimmed)
    }

    func removeTag(_ tag: String, from gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        games[index].personal.tags.removeAll { $0 == tag }
    }

    func toggleCollection(_ collectionID: UUID, for gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        if let existing = games[index].personal.collectionIDs.firstIndex(of: collectionID) {
            games[index].personal.collectionIDs.remove(at: existing)
        } else {
            games[index].personal.collectionIDs.append(collectionID)
        }
    }

    func setHidden(_ hidden: Bool, for gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        games[index].personal.hidden = hidden
        if hidden && openedGameID == gameID {
            openedGameID = nil
        }
        pushToast(title: hidden ? "Game hidden" : "Game unhidden", detail: games[index].title)
    }

    func createCollection(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let collection = GameCollection(name: name)
        definitions.collections.append(collection)
        destination = .scope(.collection(collection.id))
        pushToast(title: "Collection created", detail: name)
    }

    // MARK: - Play now actions

    func skipPlayNowGame(_ gameID: UUID) {
        playNowRequest.excludedGameIDs.insert(gameID)
    }

    func resetPlayNowSkips() {
        playNowRequest.excludedGameIDs.removeAll()
    }

    func startSession(for game: Game) {
        activeSession = ActivePlaySession(
            gameID: game.id,
            gameTitle: game.title,
            startedAt: Date(),
            targetMinutes: playNowRequest.timeBudget.minutes
        )
        pushToast(title: "Session started", detail: game.title)
    }

    func stopSession() {
        guard let session = activeSession else { return }
        activeSession = nil
        pushToast(title: "Session finished", detail: session.gameTitle)
    }

    // MARK: - Sync simulation (wired to real Steam API in Batch 4)

    func triggerSteamSync() {
        guard !isSyncingSteam else { return }
        isSyncingSteam = true
        lastSteamSyncMessage = "Checking Steam library…"

        Task {
            try? await Task.sleep(for: .milliseconds(1300))
            isSyncingSteam = false
            lastSteamSyncMessage = "Sample library up to date"
            pushToast(
                kind: .success,
                title: "Steam sync complete",
                detail: "\(games.count) sample games ready (connect Steam in Batch 4)"
            )
        }
    }

    // MARK: - Toasts

    func pushToast(kind: ToastItem.Kind = .success, title: String, detail: String? = nil) {
        let toast = ToastItem(kind: kind, title: title, detail: detail)
        withAnimation(.snappy(duration: 0.22)) {
            toasts.append(toast)
            if toasts.count > 3 {
                toasts.removeFirst(toasts.count - 3)
            }
        }
    }

    func dismissToast(id: UUID) {
        withAnimation(.snappy(duration: 0.2)) {
            toasts.removeAll { $0.id == id }
        }
    }
}
