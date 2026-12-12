import AppKit
import Foundation
import GameSyncCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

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

enum GameDetailTab: String, CaseIterable, Identifiable {
    case about
    case personal
    case playNow

    var id: String { rawValue }

    var label: String {
        switch self {
        case .about: "About"
        case .personal: "Library"
        case .playNow: "Play now"
        }
    }
}

struct ActivePlaySession: Equatable {
    let gameID: UUID
    let gameTitle: String
    let startedAt: Date
    let targetMinutes: Int?

    func elapsedSeconds(at now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(startedAt)))
    }

    func formattedElapsed(at now: Date) -> String {
        let elapsed = elapsedSeconds(at: now)
        let minutes = elapsed / 60
        let seconds = elapsed % 60
        return "\(minutes):" + (seconds < 10 ? "0\(seconds)" : "\(seconds)")
    }

    func progress(at now: Date) -> Double? {
        guard let targetMinutes, targetMinutes > 0 else { return nil }
        return min(1.0, Double(elapsedSeconds(at: now)) / Double(targetMinutes * 60))
    }

    func targetSummary(at now: Date) -> String {
        guard let targetMinutes else {
            return "Open session · \(formattedElapsed(at: now)) elapsed"
        }
        let remaining = max(0, targetMinutes * 60 - elapsedSeconds(at: now))
        let remMinutes = (remaining + 59) / 60
        if remaining == 0 {
            return "\(formattedElapsed(at: now)) elapsed · \(targetMinutes)m goal reached"
        }
        return "\(formattedElapsed(at: now)) elapsed · ~\(remMinutes)m left of \(targetMinutes)m"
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

/// Central macOS application state backed by durable SQLite (`LibraryDatabase`)
/// with native UndoManager support for reversible personal edits.
@MainActor
@Observable
final class AppStore {
    var definitions: LibraryDefinitions {
        didSet { invalidateDefinitionDerivedCaches() }
    }
    var games: [Game] {
        didSet { invalidateGameDerivedCaches() }
    }

    // Navigation & selection
    var destination: SidebarDestination = .scope(.all) {
        didSet {
            if oldValue != destination {
                invalidateDisplayedCaches()
            }
        }
    }
    var selectedGameIDs: Set<UUID> = []
    var openedGameID: UUID?
    var openedDetailTab: GameDetailTab = .about
    var enrichingGameIDs: Set<UUID> = []
    private var attemptedMetadataGameIDs: Set<UUID> = []
    var isEnrichingLibrary = false
    var libraryEnrichmentProgress: String?
    var libraryEnrichmentFraction: Double = 0
    @ObservationIgnored private var libraryEnrichmentTask: Task<Void, Never>?

    // Presentation & filtering
    var filter = LibraryFilter() {
        didSet {
            if oldValue != filter {
                invalidateDisplayedCaches()
            }
        }
    }
    var sort: SortField = .title {
        didSet {
            if oldValue != sort { invalidateDisplayedCaches() }
            persistPreferencesIfReady()
        }
    }
    var sortDescending = false {
        didSet {
            if oldValue != sortDescending { invalidateDisplayedCaches() }
            persistPreferencesIfReady()
        }
    }
    var groupBy: GroupBy = .none {
        didSet {
            if oldValue != groupBy { cachedDisplayedSections = nil }
            persistPreferencesIfReady()
        }
    }
    var gridOptions = GridDisplayOptions() {
        didSet { persistPreferencesIfReady() }
    }
    var viewModesByScope: [String: LibraryViewMode] = [:] {
        didSet { persistPreferencesIfReady() }
    }

    // App preferences
    var appearanceMode: AppAppearanceMode = .system {
        didSet { persistPreferencesIfReady() }
    }
    var showHiddenInSidebar = false {
        didSet { persistPreferencesIfReady() }
    }
    var reduceMotionOverride = false {
        didSet { persistPreferencesIfReady() }
    }

    // Integration settings (non-secret; API keys live exclusively in Keychain)
    var steamAccountInput = "" {
        didSet { persistPreferencesIfReady() }
    }
    var steamID64: String? {
        didSet { persistPreferencesIfReady() }
    }
    var storeCountry = "US" {
        didSet { persistPreferencesIfReady() }
    }
    var aiProviderID = "openai" {
        didSet { persistPreferencesIfReady() }
    }
    var aiModel = "gpt-4o-mini" {
        didSet { persistPreferencesIfReady() }
    }
    var aiLocalEndpoint = "http://localhost:11434" {
        didSet { persistPreferencesIfReady() }
    }
    var iCloudSyncEnabled = true {
        didSet {
            persistPreferencesIfReady()
            if !isHydrating {
                configureCloudSync()
            }
        }
    }
    var syncAPIKeysViaICloud = false {
        didSet { persistPreferencesIfReady() }
    }
    var readdDeletedSteamGamesOnSync = false {
        didSet { persistPreferencesIfReady() }
    }

    // Overlays & background status
    var showQuickOpen = false
    var showAddGameSheet = false
    var showConflictReview = false
    var activeImportSource: MacImportSource?
    var isSyncingSteam = false
    var lastSteamSyncMessage: String?
    var isAnalyzingAI = false
    var aiProgressMessage: String?
    /// Models the current provider reports for the saved key. In memory only;
    /// reloaded by Test Connection or when AI settings open with a key present.
    var aiAvailableModels: [AIModelOption] = []
    var isLoadingAIModels = false
    var isSyncingCloud = false
    var cloudSyncAvailability: CloudSyncAvailability = .unsignedLocalBuild
    var lastCloudSyncAt: Date?
    var cloudSyncError: String?
    var conflicts: [SyncConflict] = []
    var installedSteamAppIDs: Set<Int> = []
    var toasts: [ToastItem] = []

    // Play now
    var playNowRequest = PlayNowRequest()
    var activeSession: ActivePlaySession?

    // Undo & persistence
    let undoManager = UndoManager()
    var detectedLegacyLibraryURL: URL?

    @ObservationIgnored private var database: LibraryDatabase?
    @ObservationIgnored private var cloudCoordinator: CloudKitSyncCoordinator?
    @ObservationIgnored private var isHydrating = true
    @ObservationIgnored private var steamSyncTask: Task<Void, Never>?
    @ObservationIgnored private var aiAnalysisTask: Task<Void, Never>?

    // Derived query caches invalidated via property didSet so SwiftUI body re-evaluations
    // (scrolling, view-mode switches, sidebar selection) never re-scan/re-sort the full library.
    @ObservationIgnored private var cachedDisplayedGames: [Game]?
    @ObservationIgnored private var cachedDisplayedSections: [GameSection]?
    @ObservationIgnored private var cachedSmartGroups: [SmartGroup]?
    @ObservationIgnored private var cachedHomeSummary: HomeSummary?
    @ObservationIgnored private var cachedDuplicateGroups: [DuplicateGroup]?
    @ObservationIgnored private var cachedAllPersonalTags: [String]?
    @ObservationIgnored private var cachedScopeCounts: [LibraryScope: Int] = [:]
    @ObservationIgnored private var cachedGamesByID: [UUID: Game]?
    @ObservationIgnored private var cachedStatusesByID: [String: StatusDefinition]?
    @ObservationIgnored private var cachedDevicesByID: [String: GamingDevice]?
    @ObservationIgnored private var cachedCollectionsByID: [UUID: GameCollection]?

    private func invalidateDisplayedCaches() {
        cachedDisplayedGames = nil
        cachedDisplayedSections = nil
    }

    private func invalidateGameDerivedCaches() {
        cachedDisplayedGames = nil
        cachedDisplayedSections = nil
        cachedSmartGroups = nil
        cachedHomeSummary = nil
        cachedDuplicateGroups = nil
        cachedAllPersonalTags = nil
        cachedScopeCounts.removeAll(keepingCapacity: true)
        cachedGamesByID = nil
    }

    private func invalidateDefinitionDerivedCaches() {
        cachedDisplayedGames = nil
        cachedDisplayedSections = nil
        cachedSmartGroups = nil
        cachedHomeSummary = nil
        cachedDuplicateGroups = nil
        cachedStatusesByID = nil
        cachedDevicesByID = nil
        cachedCollectionsByID = nil
    }

    init() {
        self.definitions = LibraryDefinitions()
        self.games = []
        self.detectedLegacyLibraryURL = LegacyLibraryImporter.defaultLegacyLibraryURL()

        do {
            try AppStoragePaths.ensureDirectoriesExist()
            let db = try LibraryDatabase(path: AppStoragePaths.databaseURL.path)
            self.database = db

            if let demo = try? DemoLibrary.load() {
                _ = try db.seedIfEmpty(definitions: demo.definitions, games: demo.games)
            }

            let snapshot = try db.loadSnapshot()
            apply(snapshot: snapshot)
            self.conflicts = (try? db.loadConflicts()) ?? []
        } catch {
            // Fall back to in-memory demo so the app still opens cleanly and reports the error.
            if let demo = try? DemoLibrary.load() {
                self.definitions = demo.definitions
                self.games = demo.games
            }
            self.toasts = [
                ToastItem(kind: .warning, title: "Storage opened in memory", detail: error.localizedDescription)
            ]
        }

        self.isHydrating = false
        self.installedSteamAppIDs = LocalSteamService.installedAppIDs()
        configureCloudSync()
    }

    var databaseFileURL: URL {
        AppStoragePaths.databaseURL
    }

    var dirtyPersonalCount: Int {
        (try? database?.dirtyPersonalGameIDs().count) ?? 0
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
        // Register @Observable dependencies even on cache hits.
        _ = games.count
        _ = definitions.statuses.count
        _ = filter
        _ = sort
        _ = sortDescending
        if let cached = cachedDisplayedGames {
            return cached
        }
        let computed = LibraryQuery.filteredAndSorted(
            games: games,
            definitions: definitions,
            scope: scope,
            filter: filter,
            sort: sort,
            descending: sortDescending
        )
        cachedDisplayedGames = computed
        return computed
    }

    var displayedSections: [GameSection] {
        _ = groupBy
        let gamesList = displayedGames
        if let cached = cachedDisplayedSections {
            return cached
        }
        let computed = LibraryQuery.sections(from: gamesList, definitions: definitions, groupBy: groupBy)
        cachedDisplayedSections = computed
        return computed
    }

    var smartGroups: [SmartGroup] {
        _ = games.count
        _ = definitions.devices.count
        if let cached = cachedSmartGroups {
            return cached
        }
        let computed = LibraryQuery.smartGroups(from: games, definitions: definitions)
            .filter { $0.kind != .bestOn }
        cachedSmartGroups = computed
        return computed
    }

    var homeSummary: HomeSummary {
        _ = games.count
        _ = definitions.statuses.count
        if let cached = cachedHomeSummary {
            return cached
        }
        let computed = LibraryQuery.homeSummary(from: games, definitions: definitions)
        cachedHomeSummary = computed
        return computed
    }

    var duplicateGroups: [DuplicateGroup] {
        _ = games.count
        _ = definitions.dismissedDuplicateKeys.count
        if let cached = cachedDuplicateGroups {
            return cached
        }
        let computed = LibraryDuplicateEngine.findDuplicates(
            in: games,
            dismissedKeys: definitions.dismissedDuplicateKeys
        )
        cachedDuplicateGroups = computed
        return computed
    }

    func openDuplicatesReview() {
        let groups = duplicateGroups
        guard !groups.isEmpty else {
            pushToast(kind: .info, title: "No duplicates found", detail: "Your library has no duplicate entries.")
            return
        }
        destination = .duplicates
        if let mainWindow = NSApp.windows.first(where: { $0.canBecomeMain && !$0.title.localizedCaseInsensitiveContains("settings") }) {
            mainWindow.makeKeyAndOrderFront(nil)
        }
    }

    func mergeDuplicateGroup(_ group: DuplicateGroup, keeping primaryID: UUID) {
        guard let primary = games.first(where: { $0.id == primaryID }) else { return }
        let duplicateIDs = group.games.map(\.id).filter { $0 != primaryID }
        let duplicateGames = duplicateIDs.compactMap { id in games.first(where: { $0.id == id }) }
        guard !duplicateGames.isEmpty else { return }

        let outcome = LibraryDuplicateEngine.merge(primary: primary, duplicates: duplicateGames)
        if let idx = games.firstIndex(where: { $0.id == primaryID }) {
            games[idx] = outcome.mergedGame
        }
        let removedSet = Set(outcome.removedGameIDs)
        games.removeAll { removedSet.contains($0.id) }

        do {
            try database?.upsertGame(outcome.mergedGame, markPersonalDirty: true)
            for removedID in outcome.removedGameIDs {
                try database?.deleteGame(id: removedID)
            }
        } catch {
            pushToast(kind: .warning, title: "Merge save failed", detail: error.localizedDescription)
        }

        if !outcome.discardedSteamAppIDs.isEmpty {
            definitions.deletedSteamAppIDs.formUnion(outcome.discardedSteamAppIDs)
            persistDefinitions()
        }
        cloudCoordinator?.schedulePushForDirtyRecords()

        if let opened = openedGameID, removedSet.contains(opened) {
            openedGameID = primaryID
        }
        selectedGameIDs.subtract(removedSet)
        if let session = activeSession, removedSet.contains(session.gameID) {
            activeSession = nil
        }

        pushToast(title: "Merged duplicates", detail: outcome.mergedGame.title)
    }

    func mergeAllRecommendedDuplicates() {
        let groups = duplicateGroups
        guard !groups.isEmpty else { return }
        for group in groups {
            mergeDuplicateGroup(group, keeping: group.recommendedPrimaryID)
        }
        pushToast(title: "Merged all duplicates", detail: "\(groups.count) groups combined")
    }

    func dismissDuplicateGroup(_ group: DuplicateGroup) {
        definitions.dismissedDuplicateKeys.insert(group.id)
        persistDefinitions()
        pushToast(kind: .info, title: "Kept separate", detail: group.games.first?.title)
    }

    func resetDismissedDuplicates() {
        guard !definitions.dismissedDuplicateKeys.isEmpty else { return }
        definitions.dismissedDuplicateKeys.removeAll()
        persistDefinitions()
        pushToast(kind: .info, title: "Restored ignored duplicates")
    }

    var playNowSelection: PlayNowSelection {
        PlayNowSelector.select(from: games, definitions: definitions, request: playNowRequest, limit: 3)
    }

    var playNowPicks: [PlayNowPick] {
        playNowSelection.picks
    }

    func openGame(_ gameID: UUID, tab: GameDetailTab = .about) {
        selectedGameIDs = [gameID]
        openedDetailTab = tab
        openedGameID = gameID
    }

    var openedGame: Game? {
        guard let openedGameID else { return nil }
        return game(id: openedGameID)
    }

    func game(id: UUID) -> Game? {
        _ = games.count
        if cachedGamesByID == nil {
            cachedGamesByID = Dictionary(uniqueKeysWithValues: games.map { ($0.id, $0) })
        }
        return cachedGamesByID?[id]
    }

    func count(for scope: LibraryScope) -> Int {
        _ = games.count
        if let cached = cachedScopeCounts[scope] {
            return cached
        }
        let computed = LibraryQuery.count(games: games, in: scope)
        cachedScopeCounts[scope] = computed
        return computed
    }

    func title(for destination: SidebarDestination) -> String {
        switch destination {
        case .home:
            return "Home"
        case .playNow:
            return "Play now"
        case .duplicates:
            return "Duplicates"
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

    private func statusDefinition(for statusID: String) -> StatusDefinition? {
        _ = definitions.statuses.count
        if cachedStatusesByID == nil {
            cachedStatusesByID = Dictionary(uniqueKeysWithValues: definitions.statuses.map { ($0.id, $0) })
        }
        return cachedStatusesByID?[statusID]
    }

    func statusName(for statusID: String) -> String {
        statusDefinition(for: statusID)?.name ?? statusID.capitalized
    }

    func statusColor(for statusID: String) -> Color {
        switch statusDefinition(for: statusID)?.tintName {
        case "green": .green
        case "blue": .blue
        case "orange": .orange
        case "purple": .purple
        case "red": .red
        default: .secondary
        }
    }

    func devices(for game: Game) -> [GamingDevice] {
        _ = definitions.devices.count
        let ids = game.associatedDeviceIDs
        guard !ids.isEmpty else { return [] }
        if cachedDevicesByID == nil {
            cachedDevicesByID = Dictionary(uniqueKeysWithValues: definitions.devices.map { ($0.id, $0) })
        }
        return definitions.devices.filter { ids.contains($0.id) }
    }

    func collections(for game: Game) -> [GameCollection] {
        _ = definitions.collections.count
        let ids = game.personal.collectionIDs
        guard !ids.isEmpty else { return [] }
        if cachedCollectionsByID == nil {
            cachedCollectionsByID = Dictionary(uniqueKeysWithValues: definitions.collections.map { ($0.id, $0) })
        }
        return ids.compactMap { cachedCollectionsByID?[$0] }
    }

    // MARK: - Reversible personal edits (SQLite + UndoManager)

    func toggleFavorite(for gameID: UUID) {
        guard let updated = mutateGame(id: gameID, actionName: "Toggle Favorite", mutation: { $0.personal.favorite.toggle() }) else {
            return
        }
        pushToast(
            title: updated.personal.favorite ? "Added to Favorites" : "Removed from Favorites",
            detail: updated.title
        )
    }

    func setStatus(_ statusID: String, for gameID: UUID) {
        guard let current = game(id: gameID), current.personal.statusID != statusID else { return }
        let targetName = statusName(for: statusID)
        guard let updated = mutateGame(id: gameID, actionName: "Move to \(targetName)", mutation: { $0.personal.statusID = statusID }) else {
            return
        }
        pushToast(title: "Moved to \(targetName)", detail: updated.title)
    }

    func setRating(_ halfStars: Int?, for gameID: UUID) {
        guard let current = game(id: gameID), current.personal.rating != halfStars else { return }
        mutateGame(id: gameID, actionName: "Change Rating") { game in
            game.personal.rating = halfStars
        }
    }

    func setNotes(_ notes: String, for gameID: UUID) {
        guard let index = games.firstIndex(where: { $0.id == gameID }) else { return }
        guard games[index].personal.notes != notes else { return }
        games[index].personal.notes = notes
        persistGame(games[index])
    }

    /// Unique personal tags across the library, sorted alphabetically for stable chip positions.
    var allPersonalTags: [String] {
        _ = games.count
        if let cached = cachedAllPersonalTags {
            return cached
        }
        var seen: [String: String] = [:]
        for game in games {
            for tag in game.personal.tags {
                let key = tag.lowercased()
                if seen[key] == nil {
                    seen[key] = tag
                }
            }
        }
        let sorted = seen.values.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        cachedAllPersonalTags = sorted
        return sorted
    }

    func toggleTag(_ tag: String, for gameID: UUID) {
        guard let current = game(id: gameID) else { return }
        if let existing = current.personal.tags.first(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            removeTag(existing, from: gameID)
        } else {
            addTag(tag, to: gameID)
        }
    }

    func addTag(_ rawTag: String, to gameID: UUID) {
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let current = game(id: gameID) else { return }
        let exists = current.personal.tags.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        guard !exists else { return }
        mutateGame(id: gameID, actionName: "Add Tag") { game in
            game.personal.tags.append(trimmed)
        }
    }

    func removeTag(_ tag: String, from gameID: UUID) {
        guard let current = game(id: gameID), current.personal.tags.contains(tag) else { return }
        mutateGame(id: gameID, actionName: "Remove Tag") { game in
            game.personal.tags.removeAll { $0 == tag }
        }
    }

    func renameTag(from oldTag: String, to rawNewTag: String) {
        let newTag = rawNewTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTag.isEmpty, newTag != oldTag else { return }

        let previousDefs = definitions
        let previousGames = games
        var personalChanged: [Game] = []
        var metadataOnlyChanged: [Game] = []

        for idx in games.indices {
            var didChangePersonal = false
            var didChangeSteam = false

            if games[idx].personal.tags.contains(where: { $0.caseInsensitiveCompare(oldTag) == .orderedSame }) {
                games[idx].personal.tags = Self.replacingTag(in: games[idx].personal.tags, oldTag: oldTag, newTag: newTag)
                didChangePersonal = true
            }

            if let storeTags = games[idx].steam?.storeTags,
               storeTags.contains(where: { $0.caseInsensitiveCompare(oldTag) == .orderedSame }) {
                games[idx].steam?.storeTags = Self.replacingTag(in: storeTags, oldTag: oldTag, newTag: newTag)
                didChangeSteam = true
            }

            if didChangePersonal {
                personalChanged.append(games[idx])
            } else if didChangeSteam {
                metadataOnlyChanged.append(games[idx])
            }
        }

        guard !personalChanged.isEmpty || !metadataOnlyChanged.isEmpty else { return }

        if destination == .scope(.smart(.tag(oldTag))) {
            destination = .scope(.smart(.tag(newTag)))
        }

        do {
            if !personalChanged.isEmpty {
                try database?.upsertGames(personalChanged, markPersonalDirty: true)
                cloudCoordinator?.schedulePushForDirtyRecords()
            }
            if !metadataOnlyChanged.isEmpty {
                try database?.upsertGames(metadataOnlyChanged, markPersonalDirty: false)
            }
        } catch {
            pushToast(kind: .warning, title: "Save failed", detail: error.localizedDescription)
        }

        undoManager.registerUndo(withTarget: self) { target in
            target.restoreCollectionsAndGames(definitions: previousDefs, games: previousGames, actionName: "Rename Tag")
        }
        undoManager.setActionName("Rename Tag")
        pushToast(title: "Renamed tag", detail: "\(oldTag) → \(newTag)")
    }

    func deleteTag(_ tag: String) {
        let previousDefs = definitions
        let previousGames = games
        var personalChanged: [Game] = []
        var metadataOnlyChanged: [Game] = []

        for idx in games.indices {
            var didChangePersonal = false
            var didChangeSteam = false

            if games[idx].personal.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                games[idx].personal.tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
                didChangePersonal = true
            }

            if let storeTags = games[idx].steam?.storeTags,
               storeTags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                games[idx].steam?.storeTags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
                didChangeSteam = true
            }

            if didChangePersonal {
                personalChanged.append(games[idx])
            } else if didChangeSteam {
                metadataOnlyChanged.append(games[idx])
            }
        }

        guard !personalChanged.isEmpty || !metadataOnlyChanged.isEmpty else { return }

        if destination == .scope(.smart(.tag(tag))) {
            destination = .scope(.all)
        }

        do {
            if !personalChanged.isEmpty {
                try database?.upsertGames(personalChanged, markPersonalDirty: true)
                cloudCoordinator?.schedulePushForDirtyRecords()
            }
            if !metadataOnlyChanged.isEmpty {
                try database?.upsertGames(metadataOnlyChanged, markPersonalDirty: false)
            }
        } catch {
            pushToast(kind: .warning, title: "Save failed", detail: error.localizedDescription)
        }

        undoManager.registerUndo(withTarget: self) { target in
            target.restoreCollectionsAndGames(definitions: previousDefs, games: previousGames, actionName: "Delete Tag")
        }
        undoManager.setActionName("Delete Tag")
        pushToast(title: "Tag deleted", detail: tag)
    }

    private static func replacingTag(in tags: [String], oldTag: String, newTag: String) -> [String] {
        var result: [String] = []
        var insertedNew = false
        for existing in tags {
            if existing.caseInsensitiveCompare(oldTag) == .orderedSame || existing.caseInsensitiveCompare(newTag) == .orderedSame {
                if !insertedNew {
                    result.append(newTag)
                    insertedNew = true
                }
            } else {
                result.append(existing)
            }
        }
        return result
    }

    func toggleCollection(_ collectionID: UUID, for gameID: UUID) {
        mutateGame(id: gameID, actionName: "Update Collections") { game in
            if let existing = game.personal.collectionIDs.firstIndex(of: collectionID) {
                game.personal.collectionIDs.remove(at: existing)
            } else {
                game.personal.collectionIDs.append(collectionID)
            }
        }
    }

    func setHidden(_ hidden: Bool, for gameID: UUID) {
        guard let current = game(id: gameID), current.personal.hidden != hidden else { return }
        guard let updated = mutateGame(id: gameID, actionName: hidden ? "Hide Game" : "Unhide Game", mutation: { $0.personal.hidden = hidden }) else {
            return
        }
        if updated.personal.hidden && openedGameID == updated.id {
            openedGameID = nil
        }
        pushToast(title: updated.personal.hidden ? "Game hidden" : "Game unhidden", detail: updated.title)
    }

    func setActiveDevice(_ deviceID: String?, for gameID: UUID) {
        guard let current = game(id: gameID), current.personal.activeDeviceID != deviceID else { return }
        let deviceName = deviceID.flatMap { definitions.device(for: $0)?.name }
        guard let updated = mutateGame(id: gameID, actionName: "Change Active Device", mutation: { game in
            game.personal.activeDeviceID = deviceID
            if let deviceID, !game.personal.installedDeviceIDs.contains(deviceID) {
                game.personal.installedDeviceIDs.append(deviceID)
            }
        }) else { return }

        if let deviceName {
            pushToast(title: "Playing on \(deviceName)", detail: updated.title)
        } else {
            pushToast(title: "Cleared active device", detail: updated.title)
        }
    }

    /// Toggles a device in the game's multi-device "Playing on" list while keeping `activeDeviceID` synced.
    func togglePlayingDevice(_ deviceID: String, for gameID: UUID) {
        let deviceName = definitions.device(for: deviceID)?.name ?? deviceID
        guard let updated = mutateGame(id: gameID, actionName: "Toggle \(deviceName)", mutation: { game in
            // Start from the user's picks only, so import hints (Steam Deck from
            // Steam sync) drop out once the user chooses devices themselves.
            var devices = Array(game.playingDeviceIDs)
            if let idx = devices.firstIndex(of: deviceID) {
                devices.remove(at: idx)
            } else {
                devices.append(deviceID)
            }
            // Preserve definition ordering for predictable pills and headers.
            let ordered = definitions.devices.map(\.id).filter { devices.contains($0) }
            game.personal.installedDeviceIDs = ordered
            if ordered.contains(deviceID) {
                game.personal.activeDeviceID = deviceID
            } else {
                game.personal.activeDeviceID = ordered.first
            }
        }) else { return }

        if updated.playingDeviceIDs.contains(deviceID) {
            pushToast(title: "Added \(deviceName)", detail: updated.title)
        }
    }

    func enrichAboutMetadata(for gameID: UUID, silent: Bool = false) {
        guard !enrichingGameIDs.contains(gameID), let target = game(id: gameID) else { return }
        if silent {
            if target.about?.isCacheFresh == true || attemptedMetadataGameIDs.contains(gameID) {
                return
            }
        }
        attemptedMetadataGameIDs.insert(gameID)
        enrichingGameIDs.insert(gameID)
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let coversDir = AppStoragePaths.coversDirectory

        Task {
            defer { enrichingGameIDs.remove(gameID) }
            do {
                let client = GameMetadataClient()
                let enriched = try await client.enrich(
                    game: target,
                    country: country,
                    rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
                    igdbClientID: igdbID.isEmpty ? nil : igdbID,
                    igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret
                )

                guard let idx = games.firstIndex(where: { $0.id == gameID }) else { return }
                var updated = games[idx]
                updated.about = enriched.about
                if updated.hasPlaceholderTitle, let resolvedTitle = enriched.resolvedTitle, !resolvedTitle.isEmpty {
                    updated.title = resolvedTitle
                }
                if updated.summary.isEmpty, let summary = enriched.about.summary {
                    updated.summary = summary
                }
                if updated.isWishlisted, updated.steam?.wishlist != nil {
                    if let price = enriched.priceText {
                        updated.steam?.wishlist?.priceText = price
                    }
                    if let discount = enriched.discountPercent {
                        updated.steam?.wishlist?.discountPercent = discount
                    }
                }
                var personalChanged = false
                for platform in enriched.availablePlatforms where updated.platformAccess(for: platform) == nil {
                    updated.personal.platformCopies[platform] = PlatformCopy(state: .available, source: .manual)
                    personalChanged = true
                }
                games[idx] = updated
                try? database?.upsertGame(updated, markPersonalDirty: personalChanged)
                if personalChanged {
                    cloudCoordinator?.schedulePushForDirtyRecords()
                }

                if updated.coverResource == nil {
                    await downloadEnrichedCover(
                        gameID: gameID,
                        steamAppID: enriched.discoveredSteamAppID ?? updated.steam?.appID,
                        coverURLString: enriched.coverImageURL,
                        coversDir: coversDir
                    )
                }

                if !silent {
                    pushToast(title: "Updated About info", detail: enriched.about.sourceLabel ?? updated.title)
                }
            } catch {
                if !silent {
                    pushToast(kind: .warning, title: "No metadata found", detail: error.localizedDescription)
                }
            }
        }
    }

    private static func needsMetadataEnrichment(_ game: Game) -> Bool {
        guard !game.personal.hidden else { return false }
        if game.hasPlaceholderTitle { return true }
        if game.coverResource == nil || !game.effectiveAbout.hasRichMedia { return true }
        if game.isWishlisted, game.steam != nil, game.steam?.wishlist?.priceText == nil { return true }
        return false
    }

    var gamesNeedingMetadataCount: Int {
        games.filter(Self.needsMetadataEnrichment).count
    }

    func enrichMissingLibraryMetadata(onlyGameIDs: Set<UUID>? = nil, silentStart: Bool = false) {
        guard !isEnrichingLibrary else { return }
        let targets = games
            .filter { game in
                if let onlyGameIDs, !onlyGameIDs.contains(game.id) { return false }
                return Self.needsMetadataEnrichment(game)
            }
            .sorted { lhs, rhs in
                // Resolve placeholder Steam wishlist titles first so names appear immediately.
                if lhs.hasPlaceholderTitle != rhs.hasPlaceholderTitle {
                    return lhs.hasPlaceholderTitle
                }
                if (lhs.coverResource == nil) != (rhs.coverResource == nil) {
                    return lhs.coverResource == nil
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        guard !targets.isEmpty else {
            if !silentStart {
                pushToast(kind: .info, title: "Everything looks complete", detail: "All games already have covers and details.")
            }
            return
        }

        isEnrichingLibrary = true
        libraryEnrichmentFraction = 0
        libraryEnrichmentProgress = "0 / \(targets.count)"
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let coversDir = AppStoragePaths.coversDirectory

        libraryEnrichmentTask = Task {
            defer {
                isEnrichingLibrary = false
                libraryEnrichmentProgress = nil
                libraryEnrichmentFraction = 0
                libraryEnrichmentTask = nil
            }

            let steamClient = SteamClient()
            let client = GameMetadataClient()
            var completed = 0
            var enrichedCount = 0
            let total = targets.count

            // Fast batch resolution for Steam items (fixes all "Steam App <id>" wishlist titles & prices in 1 call).
            let steamTargetIDs = targets.compactMap { $0.steam?.appID }
            let browseMap = steamTargetIDs.isEmpty
                ? [:]
                : await steamClient.fetchStoreBrowseItems(appIDs: steamTargetIDs, country: country)
            if !browseMap.isEmpty {
                var batchUpdated: [Game] = []
                for target in targets {
                    guard let appID = target.steam?.appID,
                          let details = browseMap[appID],
                          let idx = games.firstIndex(where: { $0.id == target.id }) else { continue }
                    var updated = games[idx]
                    SteamLibraryMerger.applyStoreDetails(details, to: &updated)
                    games[idx] = updated
                    batchUpdated.append(updated)
                }
                if !batchUpdated.isEmpty {
                    try? database?.upsertGames(batchUpdated, markPersonalDirty: false)
                }
            }

            // Refresh target snapshots after batch title resolution so IGDB/RAWG/OpenCritic search real titles.
            let refreshedTargets = targets.compactMap { target in
                games.first(where: { $0.id == target.id })
            }

            // Polite bounded concurrency (3 at a time) so covers pop in smoothly without hitting store rate limits.
            let chunkSize = 3
            var cursor = 0
            while cursor < refreshedTargets.count {
                if Task.isCancelled { break }
                let end = min(cursor + chunkSize, refreshedTargets.count)
                let batch = Array(refreshedTargets[cursor..<end])
                cursor = end

                await withTaskGroup(of: (UUID, GameMetadataEnrichment?).self) { group in
                    for item in batch {
                        group.addTask {
                            let result = try? await client.enrich(
                                game: item,
                                country: country,
                                rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
                                igdbClientID: igdbID.isEmpty ? nil : igdbID,
                                igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret
                            )
                            return (item.id, result)
                        }
                    }

                    for await (gameID, enriched) in group {
                        if Task.isCancelled { break }
                        completed += 1
                        libraryEnrichmentFraction = Double(completed) / Double(total)

                        if let idx = games.firstIndex(where: { $0.id == gameID }) {
                            var updated = games[idx]
                            let browseDetails = updated.steam.flatMap { browseMap[$0.appID] }

                            if let enriched {
                                if updated.hasPlaceholderTitle, let resolvedTitle = enriched.resolvedTitle, !resolvedTitle.isEmpty {
                                    updated.title = resolvedTitle
                                }
                                libraryEnrichmentProgress = "\(completed) / \(total) · \(updated.title)"
                                updated.about = enriched.about
                                if updated.summary.isEmpty, let summary = enriched.about.summary {
                                    updated.summary = summary
                                }
                                if updated.steam == nil,
                                   updated.platformAccess(for: .steam) == .owned,
                                   let appID = enriched.discoveredSteamAppID,
                                   !games.contains(where: { $0.id != gameID && $0.steam?.appID == appID }) {
                                    updated.steam = SteamMetadata(
                                        appID: appID,
                                        genres: enriched.about.genres,
                                        releaseYear: enriched.about.releaseYear
                                    )
                                }
                                if updated.isWishlisted, updated.steam?.wishlist != nil {
                                    if let price = enriched.priceText {
                                        updated.steam?.wishlist?.priceText = price
                                    }
                                    if let discount = enriched.discountPercent {
                                        updated.steam?.wishlist?.discountPercent = discount
                                    }
                                }
                                var personalChanged = false
                                for platform in enriched.availablePlatforms where updated.platformAccess(for: platform) == nil {
                                    updated.personal.platformCopies[platform] = PlatformCopy(state: .available, source: .manual)
                                    personalChanged = true
                                }
                                games[idx] = updated
                                try? database?.upsertGame(updated, markPersonalDirty: personalChanged)
                                if personalChanged {
                                    cloudCoordinator?.schedulePushForDirtyRecords()
                                }
                                if updated.coverResource == nil {
                                    let coverFallback = enriched.coverImageURL
                                        ?? browseDetails?.libraryCoverURL
                                        ?? browseDetails?.headerImageURL
                                    await downloadEnrichedCover(
                                        gameID: gameID,
                                        steamAppID: enriched.discoveredSteamAppID ?? updated.steam?.appID,
                                        coverURLString: coverFallback,
                                        coversDir: coversDir
                                    )
                                }
                                enrichedCount += 1
                            } else if let browseDetails {
                                libraryEnrichmentProgress = "\(completed) / \(total) · \(updated.title)"
                                if updated.coverResource == nil {
                                    await downloadEnrichedCover(
                                        gameID: gameID,
                                        steamAppID: updated.steam?.appID,
                                        coverURLString: browseDetails.libraryCoverURL ?? browseDetails.headerImageURL,
                                        coversDir: coversDir
                                    )
                                }
                                enrichedCount += 1
                            } else {
                                libraryEnrichmentProgress = "\(completed) / \(total)"
                            }
                        } else {
                            libraryEnrichmentProgress = "\(completed) / \(total)"
                        }
                    }
                }
            }

            if !Task.isCancelled && enrichedCount > 0 {
                pushToast(title: "Updated covers & details", detail: "\(enrichedCount) of \(total) games enriched")
            }
        }
    }

    func cancelLibraryEnrichment() {
        libraryEnrichmentTask?.cancel()
        libraryEnrichmentTask = nil
        isEnrichingLibrary = false
        libraryEnrichmentProgress = nil
        libraryEnrichmentFraction = 0
    }

    private func downloadEnrichedCover(
        gameID: UUID,
        steamAppID: Int?,
        coverURLString: String?,
        coversDir: URL
    ) async {
        // Prefer crisp 2:3 vertical Steam cover art when a Steam AppID was matched,
        // falling back to hashed store cover URLs for newer Steam apps.
        if let steamAppID {
            let safeName = "steam_\(steamAppID).jpg"
            let dest = coversDir.appendingPathComponent(safeName)
            let steamClient = SteamClient()
            let fallbacks = coverURLString.map { [$0] } ?? []
            if await steamClient.downloadCover(appID: steamAppID, to: dest, fallbackURLs: fallbacks),
               let refreshIdx = games.firstIndex(where: { $0.id == gameID }) {
                games[refreshIdx].coverResource = "local:\(safeName)"
                try? database?.upsertGame(games[refreshIdx], markPersonalDirty: false)
                return
            }
        }

        if let coverURLString, let url = URL(string: coverURLString),
           let (data, resp) = try? await URLSession.shared.data(from: url),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty {
            let safeName = "meta_\(gameID.uuidString.lowercased()).jpg"
            let dest = coversDir.appendingPathComponent(safeName)
            if (try? data.write(to: dest, options: .atomic)) != nil,
               let refreshIdx = games.firstIndex(where: { $0.id == gameID }) {
                games[refreshIdx].coverResource = "local:\(safeName)"
                try? database?.upsertGame(games[refreshIdx], markPersonalDirty: false)
            }
        }
    }

    func moveStatusColumn(id sourceID: String, to targetID: String) {
        guard sourceID != targetID,
              let fromIndex = definitions.statuses.firstIndex(where: { $0.id == sourceID }),
              let toIndex = definitions.statuses.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        let item = definitions.statuses.remove(at: fromIndex)
        definitions.statuses.insert(item, at: toIndex)
        persistDefinitions()
    }

    func moveStatusColumn(id sourceID: String, offset: Int) {
        guard let fromIndex = definitions.statuses.firstIndex(where: { $0.id == sourceID }) else { return }
        let targetIndex = max(0, min(definitions.statuses.count - 1, fromIndex + offset))
        guard targetIndex != fromIndex else { return }
        let item = definitions.statuses.remove(at: fromIndex)
        definitions.statuses.insert(item, at: targetIndex)
        persistDefinitions()
    }

    func logManualPlaytime(minutes: Int, for gameID: UUID) {
        guard minutes > 0 else { return }
        mutateGame(id: gameID, actionName: "Log Playtime") { game in
            game.personal.manualPlaytimeMinutes = (game.personal.manualPlaytimeMinutes ?? 0) + minutes
        }
        pushToast(title: "Logged \(minutes)m session")
    }

    func clearManualPlaytime(for gameID: UUID) {
        mutateGame(id: gameID, actionName: "Clear Manual Playtime") { game in
            game.personal.manualPlaytimeMinutes = nil
        }
    }

    func setPlatformAccess(_ state: PlatformAccessState?, for platform: StorePlatform, gameID: UUID) {
        guard let current = game(id: gameID), current.platformAccess(for: platform) != state else { return }
        let actionLabel = state.map { "\(platform.label): \($0.label)" } ?? "Clear \(platform.label)"
        guard let updated = mutateGame(id: gameID, actionName: actionLabel, mutation: { game in
            if let state {
                let existing = game.platformCopy(for: platform)
                game.personal.platformCopies[platform] = PlatformCopy(
                    state: state,
                    format: state == .owned ? existing?.format : nil,
                    source: existing?.source ?? .manual,
                    externalID: existing?.externalID,
                    playtimeMinutes: existing?.playtimeMinutes
                )
                if state == .owned {
                    if let deviceID = definitions.defaultDeviceID(for: platform),
                       !game.personal.installedDeviceIDs.contains(deviceID) {
                        game.personal.installedDeviceIDs.append(deviceID)
                    }
                    if game.isWishlisted {
                        game.steam?.wishlist = nil
                    }
                }
            } else {
                game.personal.platformCopies.removeValue(forKey: platform)
            }
        }) else { return }

        if let state {
            pushToast(title: "\(platform.label): \(state.label)", detail: updated.title)
        }
    }

    func setPlatformFormat(_ format: CopyFormat?, for platform: StorePlatform, gameID: UUID) {
        _ = mutateGame(id: gameID, actionName: "Change Copy Format") { game in
            var copy = game.platformCopy(for: platform) ?? PlatformCopy(state: .owned, source: .manual)
            copy.format = format
            game.personal.platformCopies[platform] = copy
        }
    }

    @discardableResult
    func applyMultiSourceImport(
        plan: ImportPlan,
        decisions: [UUID: ImportDecision]
    ) -> MultiSourceImportSummary {
        let existingIDs = Set(games.map(\.id))
        var updated = games
        let summary = MultiSourceImportEngine.apply(
            plan: plan,
            decisions: decisions,
            into: &updated,
            definitions: definitions
        )
        games = updated
        if let db = database {
            for game in updated {
                try? db.upsertGame(game, markPersonalDirty: true)
            }
        }
        cloudCoordinator?.schedulePushForDirtyRecords()

        let newlyAddedIDs = Set(updated.map(\.id)).subtracting(existingIDs)
        if !newlyAddedIDs.isEmpty {
            enrichMissingLibraryMetadata(onlyGameIDs: newlyAddedIDs, silentStart: true)
        }
        return summary
    }

    func downloadImportedCovers(from candidates: [ImportCandidate]) {
        let coversDir = AppStoragePaths.coversDirectory
        Task {
            for candidate in candidates {
                guard let urlString = candidate.coverURLString,
                      let url = URL(string: urlString),
                      let idx = games.firstIndex(where: {
                          TitleNormalizer.strictKey(for: $0.title) == TitleNormalizer.strictKey(for: candidate.title)
                      }),
                      games[idx].coverResource == nil else { continue }

                if let (data, response) = try? await URLSession.shared.data(from: url),
                   let http = response as? HTTPURLResponse,
                   (200...299).contains(http.statusCode),
                   !data.isEmpty {
                    let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased()
                    let safeName = "psn_\(games[idx].id.uuidString.lowercased()).\(ext)"
                    let dest = coversDir.appendingPathComponent(safeName)
                    if (try? data.write(to: dest, options: .atomic)) != nil {
                        games[idx].coverResource = "local:\(safeName)"
                        try? database?.upsertGame(games[idx], markPersonalDirty: false)
                    }
                }
            }
        }
    }

    func toggleInstalledDevice(_ deviceID: String, for gameID: UUID) {
        mutateGame(id: gameID, actionName: "Update Ready Devices") { game in
            if let idx = game.personal.installedDeviceIDs.firstIndex(of: deviceID) {
                game.personal.installedDeviceIDs.remove(at: idx)
                if game.personal.activeDeviceID == deviceID {
                    game.personal.activeDeviceID = nil
                }
            } else {
                game.personal.installedDeviceIDs.append(deviceID)
            }
        }
    }

    func setSetupPreference(_ preference: SetupPreference?, for gameID: UUID) {
        guard let current = game(id: gameID), current.personal.setupPreference != preference else { return }
        mutateGame(id: gameID, actionName: "Change Best On Preference") { game in
            game.personal.setupPreference = preference
        }
    }

    func setPlayNowOverride(_ profile: PlayNowProfile?, for gameID: UUID) {
        mutateGame(id: gameID, actionName: profile == nil ? "Reset Play Now Profile" : "Edit Play Now Profile") { game in
            game.personal.playNowOverride = profile
        }
    }

    func setPlayNowExcluded(_ excluded: Bool, for gameID: UUID) {
        guard let current = game(id: gameID), current.personal.playNowExcluded != excluded else { return }
        guard let updated = mutateGame(id: gameID, actionName: excluded ? "Exclude from Play Now" : "Include in Play Now", mutation: { game in
            game.personal.playNowExcluded = excluded
        }) else { return }
        pushToast(
            title: excluded ? "Hidden from Play now" : "Restored to Play now",
            detail: updated.title
        )
    }

    func addDevice(named rawName: String, symbolName: String = "gamecontroller") {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let slug = name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let id = slug.isEmpty ? UUID().uuidString.lowercased() : slug
        guard !definitions.devices.contains(where: { $0.id == id }) else { return }

        let previous = definitions
        definitions.devices.append(GamingDevice(id: id, name: name, symbolName: symbolName))
        persistDefinitions()
        registerDefinitionsUndo(previous: previous, actionName: "Add Device")
        pushToast(title: "Device added", detail: name)
    }

    func removeDevice(id: String) {
        guard let idx = definitions.devices.firstIndex(where: { $0.id == id }) else { return }
        let removed = definitions.devices[idx]
        let previous = definitions
        definitions.devices.remove(at: idx)
        if playNowRequest.deviceID == id {
            playNowRequest.deviceID = nil
        }
        if filter.deviceID == id {
            filter.deviceID = nil
        }
        persistDefinitions()
        registerDefinitionsUndo(previous: previous, actionName: "Remove Device")
        pushToast(title: "Device removed", detail: removed.name)
    }

    func deviceName(for id: String?) -> String? {
        guard let id else { return nil }
        return definitions.device(for: id)?.name
    }

    func stepSelection(by delta: Int) {
        let visible = displayedGames
        guard !visible.isEmpty else { return }
        if let currentID = selectedGameIDs.first,
           let idx = visible.firstIndex(where: { $0.id == currentID }) {
            let next = max(0, min(visible.count - 1, idx + delta))
            selectedGameIDs = [visible[next].id]
        } else {
            selectedGameIDs = [visible[0].id]
        }
    }

    func openSelectedGame() {
        guard let id = selectedGameIDs.first else { return }
        openGame(id)
    }

    var activeSearchProviderLabel: String {
        var providers: [String] = []
        if !readSecret(.igdbClientID).isEmpty && !readSecret(.igdbClientSecret).isEmpty {
            providers.append("IGDB")
        }
        if !readSecret(.rawgAPIKey).isEmpty {
            providers.append("RAWG")
        }
        providers.append("Steam")
        return providers.joined(separator: " · ")
    }

    func searchCatalog(query: String) async -> [GameSearchSuggestion] {
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let client = GameMetadataClient()
        return await client.searchCatalog(
            query: query,
            country: country,
            rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
            igdbClientID: igdbID.isEmpty ? nil : igdbID,
            igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret,
            limit: 8
        )
    }

    func suggestMatches(for title: String) async -> [GameSearchSuggestion] {
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let client = GameMetadataClient()
        return await client.suggestMatches(
            for: title,
            country: country,
            rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
            igdbClientID: igdbID.isEmpty ? nil : igdbID,
            igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret,
            limit: 8
        )
    }

    func applyMatchedSuggestion(_ suggestion: GameSearchSuggestion, to gameID: UUID, replaceCover: Bool = true) {
        guard !enrichingGameIDs.contains(gameID) else { return }
        enrichingGameIDs.insert(gameID)
        let country = storeCountry
        let rawgKey = readSecret(.rawgAPIKey)
        let igdbID = readSecret(.igdbClientID)
        let igdbSecret = readSecret(.igdbClientSecret)
        let coversDir = AppStoragePaths.coversDirectory

        Task {
            defer { enrichingGameIDs.remove(gameID) }
            let client = GameMetadataClient()
            let enriched = try? await client.enrich(
                from: suggestion,
                country: country,
                rawgAPIKey: rawgKey.isEmpty ? nil : rawgKey,
                igdbClientID: igdbID.isEmpty ? nil : igdbID,
                igdbClientSecret: igdbSecret.isEmpty ? nil : igdbSecret
            )

            guard let idx = games.firstIndex(where: { $0.id == gameID }) else { return }
            var updated = games[idx]
            let fallbackAbout = GameAboutMetadata(
                summary: suggestion.summary,
                genres: suggestion.genres,
                releaseYear: suggestion.releaseYear,
                criticSummary: suggestion.metacriticScore.map {
                    CriticReviewSummary(sourceName: "Metacritic", score: $0)
                },
                storeURL: suggestion.steamAppID.map { "https://store.steampowered.com/app/\($0)/" },
                sourceLabel: suggestion.sourceName,
                fetchedAt: Date()
            )
            let resolvedAbout = enriched?.about ?? fallbackAbout
            updated.about = resolvedAbout
            if let summary = resolvedAbout.summary, !summary.isEmpty {
                updated.summary = summary
            }
            if updated.steam == nil,
               updated.platformAccess(for: .steam) == .owned,
               let appID = enriched?.discoveredSteamAppID ?? suggestion.steamAppID,
               !games.contains(where: { $0.id != gameID && $0.steam?.appID == appID }) {
                updated.steam = SteamMetadata(
                    appID: appID,
                    genres: resolvedAbout.genres,
                    releaseYear: resolvedAbout.releaseYear
                )
            }
            var personalChanged = false
            for platform in (enriched?.availablePlatforms ?? suggestion.availablePlatforms)
                where updated.platformAccess(for: platform) == nil {
                updated.personal.platformCopies[platform] = PlatformCopy(state: .available, source: .manual)
                personalChanged = true
            }
            games[idx] = updated
            try? database?.upsertGame(updated, markPersonalDirty: personalChanged)
            if personalChanged {
                cloudCoordinator?.schedulePushForDirtyRecords()
            }

            if replaceCover || updated.coverResource == nil {
                CoverImageCache.shared.clear()
                await downloadEnrichedCover(
                    gameID: gameID,
                    steamAppID: enriched?.discoveredSteamAppID ?? suggestion.steamAppID,
                    coverURLString: enriched?.coverImageURL ?? suggestion.coverURL,
                    coversDir: coversDir
                )
            }

            pushToast(title: "Matched info", detail: suggestion.title)
        }
    }

    func duplicateMatch(for title: String, steamAppID: Int? = nil) -> LibraryDuplicateMatch? {
        LibraryDuplicateMatcher.match(title: title, steamAppID: steamAppID, in: games)
    }

    func deleteGame(id gameID: UUID) {
        guard let idx = games.firstIndex(where: { $0.id == gameID }) else { return }
        let removed = games.remove(at: idx)
        if let appID = removed.steam?.appID ?? removed.personal.platformCopies[.steam]?.externalID.flatMap(Int.init) {
            definitions.deletedSteamAppIDs.insert(appID)
            persistDefinitions()
        }
        try? database?.deleteGame(id: gameID)
        selectedGameIDs.remove(gameID)
        if openedGameID == gameID {
            openedGameID = nil
        }
        if activeSession?.gameID == gameID {
            activeSession = nil
        }
        playNowRequest.excludedGameIDs.remove(gameID)
        pushToast(title: "Deleted game", detail: removed.title)
    }

    func clearDeletedSteamGamesList() {
        guard !definitions.deletedSteamAppIDs.isEmpty else { return }
        definitions.deletedSteamAppIDs.removeAll()
        persistDefinitions()
        pushToast(title: "Cleared skipped Steam games")
    }

    func addGameFromSuggestion(
        _ suggestion: GameSearchSuggestion?,
        title rawTitle: String,
        summary rawSummary: String,
        statusID: String,
        ownedPlatforms: Set<StorePlatform>,
        playingDeviceIDs: Set<String>,
        rating: Int?,
        tags: [String],
        collectionIDs: [UUID],
        notes: String
    ) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }

        let gameID = UUID()
        var copies: [StorePlatform: PlatformCopy] = [:]
        if let available = suggestion?.availablePlatforms {
            for platform in available {
                copies[platform] = PlatformCopy(state: .available, source: .manual)
            }
        }
        for platform in ownedPlatforms {
            copies[platform] = PlatformCopy(
                state: .owned,
                format: .digital,
                source: .manual,
                externalID: platform == .steam ? suggestion?.steamAppID.map(String.init) : nil
            )
        }

        let orderedDevices = definitions.devices.map(\.id).filter { playingDeviceIDs.contains($0) }
        let steamMeta: SteamMetadata? = suggestion?.steamAppID.map { appID in
            SteamMetadata(
                appID: appID,
                genres: suggestion?.genres ?? [],
                releaseYear: suggestion?.releaseYear
            )
        }
        let initialAbout: GameAboutMetadata? = suggestion.map { item in
            GameAboutMetadata(
                summary: item.summary,
                genres: item.genres,
                releaseYear: item.releaseYear,
                criticSummary: item.metacriticScore.map {
                    CriticReviewSummary(sourceName: "Metacritic", score: $0)
                },
                storeURL: item.steamAppID.map { "https://store.steampowered.com/app/\($0)/" },
                sourceLabel: item.sourceName
            )
        }

        let newGame = Game(
            id: gameID,
            title: title,
            summary: rawSummary.trimmingCharacters(in: .whitespacesAndNewlines),
            coverResource: nil,
            personal: PersonalData(
                statusID: statusID,
                rating: rating,
                favorite: false,
                hidden: false,
                tags: tags,
                notes: notes,
                collectionIDs: collectionIDs,
                boardOrder: games.count,
                activeDeviceID: orderedDevices.first,
                installedDeviceIDs: orderedDevices,
                platformCopies: copies
            ),
            steam: steamMeta,
            about: initialAbout
        )

        games.append(newGame)
        if let appID = suggestion?.steamAppID, definitions.deletedSteamAppIDs.remove(appID) != nil {
            persistDefinitions()
        }
        persistGame(newGame)
        pushToast(title: "Added game", detail: newGame.title)

        // Download cover immediately if suggestion provided a Steam AppID or artwork URL, then enrich About metadata.
        let coversDir = AppStoragePaths.coversDirectory
        let steamAppID = suggestion?.steamAppID
        let coverURLString = suggestion?.coverURL
        Task {
            if let steamAppID {
                let dest = coversDir.appendingPathComponent("steam_\(steamAppID).jpg")
                let client = SteamClient()
                if await client.downloadCover(appID: steamAppID, to: dest),
                   let idx = games.firstIndex(where: { $0.id == gameID }) {
                    games[idx].coverResource = "local:steam_\(steamAppID).jpg"
                    try? database?.upsertGame(games[idx], markPersonalDirty: false)
                }
            } else if let coverURLString, let url = URL(string: coverURLString) {
                if let (data, resp) = try? await URLSession.shared.data(from: url),
                   let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty {
                    let safeName = "meta_\(gameID.uuidString.lowercased()).jpg"
                    let dest = coversDir.appendingPathComponent(safeName)
                    if (try? data.write(to: dest, options: .atomic)) != nil,
                       let idx = games.firstIndex(where: { $0.id == gameID }) {
                        games[idx].coverResource = "local:\(safeName)"
                        try? database?.upsertGame(games[idx], markPersonalDirty: false)
                    }
                }
            }
            enrichAboutMetadata(for: gameID, silent: true)
        }
    }

    func addManualGame(
        title rawTitle: String,
        summary rawSummary: String,
        statusID: String,
        rating: Int?,
        tags: [String],
        collectionIDs: [UUID],
        notes: String
    ) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }

        let newGame = Game(
            title: title,
            summary: rawSummary.trimmingCharacters(in: .whitespacesAndNewlines),
            coverResource: nil,
            personal: PersonalData(
                statusID: statusID,
                rating: rating,
                favorite: false,
                hidden: false,
                tags: tags,
                notes: notes,
                collectionIDs: collectionIDs,
                boardOrder: games.count
            )
        )

        insertGameWithUndo(newGame, actionName: "Add \(title)")
        openedGameID = newGame.id
        pushToast(title: "Game added", detail: title)
    }

    // MARK: - Collection management (SQLite + UndoManager)

    @discardableResult
    func createCollection(
        named rawName: String,
        addingTo gameID: UUID? = nil,
        navigate: Bool = true
    ) -> GameCollection? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let existing = definitions.collections.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            if let gameID, let current = game(id: gameID), !current.personal.collectionIDs.contains(existing.id) {
                toggleCollection(existing.id, for: gameID)
            }
            if navigate {
                destination = .scope(.collection(existing.id))
            }
            return existing
        }
        let previous = definitions
        let collection = GameCollection(name: name)
        definitions.collections.append(collection)
        persistDefinitions()
        registerDefinitionsUndo(previous: previous, actionName: "Create Collection")
        if let gameID {
            toggleCollection(collection.id, for: gameID)
        }
        if navigate {
            destination = .scope(.collection(collection.id))
        }
        pushToast(title: "Collection created", detail: name)
        return collection
    }

    func renameCollection(id: UUID, to rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = definitions.collections.firstIndex(where: { $0.id == id }),
              definitions.collections[index].name != name else { return }
        let previous = definitions
        definitions.collections[index].name = name
        persistDefinitions()
        registerDefinitionsUndo(previous: previous, actionName: "Rename Collection")
        pushToast(title: "Collection renamed", detail: name)
    }

    func deleteCollection(id: UUID) {
        guard let index = definitions.collections.firstIndex(where: { $0.id == id }) else { return }
        let removed = definitions.collections[index]
        let previousDefs = definitions
        let previousGames = games

        definitions.collections.remove(at: index)
        var changedGames: [Game] = []
        for idx in games.indices where games[idx].personal.collectionIDs.contains(id) {
            games[idx].personal.collectionIDs.removeAll { $0 == id }
            changedGames.append(games[idx])
        }

        if destination == .scope(.collection(id)) {
            destination = .scope(.all)
        }

        persistDefinitions()
        if !changedGames.isEmpty {
            do {
                try database?.upsertGames(changedGames, markPersonalDirty: true)
            } catch {
                pushToast(kind: .warning, title: "Save failed", detail: error.localizedDescription)
            }
        }

        undoManager.registerUndo(withTarget: self) { target in
            target.restoreCollectionsAndGames(definitions: previousDefs, games: previousGames, actionName: "Delete Collection")
        }
        undoManager.setActionName("Delete Collection")
        pushToast(title: "Collection deleted", detail: removed.name)
    }

    // MARK: - Import, Export, and Reset

    func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.title = "Import Library"
        panel.message = "Select an existing legacy library folder. Source files will not be changed."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            importLegacyLibrary(from: url)
        }
    }

    func importLegacyLibrary(from folderURL: URL, replaceSample: Bool? = nil) {
        guard let database else {
            pushToast(kind: .warning, title: "Import unavailable", detail: "Local database is not open.")
            return
        }

        let shouldReplaceSample = replaceSample ?? (definitions.name == "Sample Library")

        do {
            let report = try LegacyLibraryImporter.importLibrary(
                from: folderURL,
                into: database,
                coversDirectory: AppStoragePaths.coversDirectory,
                replaceExistingSample: shouldReplaceSample
            )
            CoverImageCache.shared.clear()
            let snapshot = try database.loadSnapshot()
            isHydrating = true
            apply(snapshot: snapshot)
            isHydrating = false
            undoManager.removeAllActions()
            destination = .scope(.all)

            let detail = "\(report.importedCount) imported, \(report.updatedCount) updated, \(report.copiedCovers) covers"
            pushToast(
                kind: report.warnings.isEmpty ? .success : .warning,
                title: "Imported \(report.libraryName)",
                detail: detail
            )
        } catch {
            pushToast(kind: .warning, title: "Import failed", detail: error.localizedDescription)
        }
    }

    func presentExportJSONPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Library as JSON"
        panel.nameFieldStringValue = "Picked-Library.json"
        panel.allowedContentTypes = [.json]

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try LibraryExporter.exportJSON(definitions: definitions, games: games)
                try data.write(to: url, options: .atomic)
                pushToast(title: "Exported JSON", detail: url.lastPathComponent)
            } catch {
                pushToast(kind: .warning, title: "Export failed", detail: error.localizedDescription)
            }
        }
    }

    func presentExportMarkdownPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Library as Markdown"
        panel.nameFieldStringValue = "Picked-Library.md"
        panel.allowedContentTypes = [.plainText]

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let markdown = LibraryExporter.exportMarkdown(definitions: definitions, games: games)
                try markdown.write(to: url, atomically: true, encoding: .utf8)
                pushToast(title: "Exported Markdown", detail: url.lastPathComponent)
            } catch {
                pushToast(kind: .warning, title: "Export failed", detail: error.localizedDescription)
            }
        }
    }

    func clearLibrary() {
        guard let database else { return }
        do {
            let cleanDefinitions = LibraryDefinitions(
                name: "My Library",
                defaultStatusID: definitions.defaultStatusID,
                statuses: definitions.statuses.isEmpty ? StatusDefinition.defaults : definitions.statuses,
                collections: [],
                devices: definitions.devices.isEmpty ? GamingDevice.defaults : definitions.devices
            )
            try database.replaceLibrary(definitions: cleanDefinitions, games: [], markPersonalDirty: false)
            try? FileManager.default.removeItem(at: AppStoragePaths.coversDirectory)
            try? AppStoragePaths.ensureDirectoriesExist()
            CoverImageCache.shared.clear()

            let snapshot = try database.loadSnapshot()
            isHydrating = true
            apply(snapshot: snapshot)
            isHydrating = false
            undoManager.removeAllActions()
            conflicts = []
            activeSession = nil
            openedGameID = nil
            selectedGameIDs = []
            filter = LibraryFilter()
            playNowRequest.excludedGameIDs.removeAll()
            destination = .scope(.all)
            pushToast(title: "Library cleared", detail: "Ready for your real games")
        } catch {
            pushToast(kind: .warning, title: "Could not clear library", detail: error.localizedDescription)
        }
    }

    func resetToSampleLibrary() {
        guard let database else { return }
        do {
            let demo = try DemoLibrary.load()
            try database.replaceLibrary(definitions: demo.definitions, games: demo.games, markPersonalDirty: false)
            CoverImageCache.shared.clear()
            let snapshot = try database.loadSnapshot()
            isHydrating = true
            apply(snapshot: snapshot)
            isHydrating = false
            undoManager.removeAllActions()
            openedGameID = nil
            destination = .scope(.all)
            pushToast(title: "Sample library restored", detail: "\(games.count) games")
        } catch {
            pushToast(kind: .warning, title: "Reset failed", detail: error.localizedDescription)
        }
    }

    func revealDatabaseInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([AppStoragePaths.databaseURL])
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
        let elapsedMinutes = Int(Date().timeIntervalSince(session.startedAt) / 60)
        if elapsedMinutes >= 1 {
            mutateGame(id: session.gameID, actionName: "Log Session") { game in
                game.personal.manualPlaytimeMinutes = (game.personal.manualPlaytimeMinutes ?? 0) + elapsedMinutes
            }
            pushToast(title: "Session finished", detail: "\(session.gameTitle) · +\(elapsedMinutes)m logged")
        } else {
            pushToast(title: "Session finished", detail: session.gameTitle)
        }
    }

    // MARK: - Steam sync, ProtonDB, Local Steam, and AI integrations

    func isInstalledLocally(_ game: Game) -> Bool {
        guard let appID = game.steam?.appID else { return false }
        return installedSteamAppIDs.contains(appID)
    }

    func refreshInstalledSteamGames() {
        installedSteamAppIDs = LocalSteamService.installedAppIDs()
    }

    func launchInSteam(_ game: Game) {
        guard let appID = game.steam?.appID else { return }
        if LocalSteamService.launch(appID: appID) {
            pushToast(kind: .info, title: "Launching in Steam", detail: game.title)
        } else {
            pushToast(kind: .warning, title: "Could not open Steam", detail: game.title)
        }
    }

    func readSecret(_ key: SecretKey) -> String {
        let syncKeys = syncAPIKeysViaICloud && cloudSyncAvailability.isLive
        return (try? KeychainStore.read(key, synchronizable: syncKeys)) ?? ""
    }

    func saveSecret(_ value: String, for key: SecretKey) {
        let syncKeys = syncAPIKeysViaICloud && cloudSyncAvailability.isLive
        do {
            try KeychainStore.save(value, for: key, synchronizable: syncKeys)
        } catch {
            pushToast(kind: .warning, title: "Keychain save failed", detail: error.localizedDescription)
        }
    }

    // MARK: - iCloud Sync & Conflict Resolution

    func configureCloudSync() {
        let dbPath = AppStoragePaths.databaseURL.path
        if cloudCoordinator == nil {
            cloudCoordinator = CloudKitSyncCoordinator(databasePath: dbPath) { [weak self] update in
                Task { @MainActor in
                    self?.handleCloudSyncUpdate(update)
                }
            }
        }
        cloudCoordinator?.start(enabled: iCloudSyncEnabled)
        cloudSyncAvailability = cloudCoordinator?.availability ?? .unsignedLocalBuild
    }

    func syncICloudNow() {
        guard let coordinator = cloudCoordinator, cloudSyncAvailability.isLive else {
            pushToast(
                kind: .info,
                title: "iCloud requires Apple Developer signing",
                detail: "Select your team in Xcode Signing & Capabilities to enable live CloudKit sync."
            )
            return
        }
        guard !isSyncingCloud else { return }
        isSyncingCloud = true
        cloudSyncError = nil

        Task {
            await coordinator.syncNow()
            isSyncingCloud = false
        }
    }

    func resolveConflict(_ conflict: SyncConflict, choice: ConflictResolutionChoice) {
        if let idx = games.firstIndex(where: { $0.id == conflict.gameID }) {
            let resolved = SyncConflictEngine.resolve(
                conflict: conflict,
                choice: choice,
                applyingTo: games[idx].personal
            )
            // Advance baseline to the reviewed remote version so the same remote state is not re-flagged as a conflict.
            try? database?.saveSyncBaseline(conflict.remotePersonal, gameID: conflict.gameID)
            games[idx].personal = resolved
            persistGame(games[idx])
        }
        do {
            try database?.deleteConflict(id: conflict.id)
        } catch {
            pushToast(kind: .warning, title: "Could not clear conflict", detail: error.localizedDescription)
        }
        conflicts.removeAll { $0.id == conflict.id }
        if conflicts.isEmpty {
            pushToast(title: "All sync conflicts resolved")
        }
    }

    func resolveAllConflicts(choice: ConflictResolutionChoice) {
        let pending = conflicts
        for conflict in pending {
            if let idx = games.firstIndex(where: { $0.id == conflict.gameID }) {
                try? database?.saveSyncBaseline(conflict.remotePersonal, gameID: conflict.gameID)
                games[idx].personal = SyncConflictEngine.resolve(
                    conflict: conflict,
                    choice: choice,
                    applyingTo: games[idx].personal
                )
                persistGame(games[idx])
            }
        }
        try? database?.deleteAllConflicts()
        conflicts.removeAll()
        pushToast(
            title: choice == .keepLocal ? "Kept all local values" : "Applied all iCloud values",
            detail: "\(pending.count) conflicts resolved"
        )
    }

    /// Creates two sample concurrent conflicts on the first owned game so the user can test
    /// the Conflict Review workflow even on an unsigned local build.
    func simulateSampleConflict() {
        guard let target = games.first(where: { !$0.personal.hidden && !$0.isWishlisted }) else { return }
        var remote = target.personal
        remote.statusID = (target.personal.statusID == "completed") ? "playing" : "completed"
        remote.notes = target.personal.notes.isEmpty
            ? "Finished boss fight on iPhone couch session."
            : target.personal.notes + " (edited on iPhone)"

        let fakeBase = PersonalData(
            statusID: "backlog",
            rating: target.personal.rating,
            favorite: target.personal.favorite,
            hidden: target.personal.hidden,
            tags: target.personal.tags,
            notes: "Earlier synced note",
            collectionIDs: target.personal.collectionIDs,
            boardOrder: target.personal.boardOrder,
            activeDeviceID: target.personal.activeDeviceID,
            installedDeviceIDs: target.personal.installedDeviceIDs,
            setupPreference: target.personal.setupPreference,
            playNowOverride: target.personal.playNowOverride,
            playNowExcluded: target.personal.playNowExcluded
        )

        let merge = SyncConflictEngine.merge(
            gameID: target.id,
            gameTitle: target.title,
            local: target.personal,
            remote: remote,
            baseline: fakeBase,
            definitions: definitions
        )
        guard !merge.conflicts.isEmpty else { return }
        try? database?.upsertConflicts(merge.conflicts)
        conflicts = (try? database?.loadConflicts()) ?? merge.conflicts
        showConflictReview = true
    }

    private func handleCloudSyncUpdate(_ update: CloudSyncUpdate) {
        lastCloudSyncAt = update.syncedAt
        cloudSyncError = update.errorMessage
        if let error = update.errorMessage {
            pushToast(kind: .warning, title: "iCloud sync issue", detail: error)
            return
        }
        if update.appliedRemoteGames > 0 || update.newConflicts > 0,
           let db = database,
           let snapshot = try? db.loadSnapshot() {
            isHydrating = true
            apply(snapshot: snapshot)
            isHydrating = false
            conflicts = (try? db.loadConflicts()) ?? []
            if update.newConflicts > 0 {
                pushToast(kind: .warning, title: "\(conflicts.count) sync conflicts to review")
            } else {
                pushToast(kind: .info, title: "Updated from iCloud", detail: "\(update.appliedRemoteGames) games")
            }
        }
    }

    func cancelSteamSync() {
        steamSyncTask?.cancel()
        steamSyncTask = nil
        isSyncingSteam = false
        lastSteamSyncMessage = "Sync cancelled"
        pushToast(kind: .info, title: "Steam sync cancelled")
    }

    func triggerSteamSync() {
        guard !isSyncingSteam else { return }

        let apiKey = readSecret(.steamAPIKey).trimmingCharacters(in: .whitespacesAndNewlines)
        let accountInput = steamAccountInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty, !accountInput.isEmpty else {
            pushToast(
                kind: .info,
                title: "Connect Steam in Settings",
                detail: "Add your SteamID64 and Steam Web API key in Settings → Platforms."
            )
            return
        }

        isSyncingSteam = true
        lastSteamSyncMessage = "Resolving Steam account…"

        let country = storeCountry
        let client = SteamClient()
        let coversDir = AppStoragePaths.coversDirectory

        steamSyncTask = Task {
            defer {
                isSyncingSteam = false
                steamSyncTask = nil
            }

            do {
                let resolvedID = try await client.resolveAccount(apiKey: apiKey, input: accountInput)
                try Task.checkCancellation()
                steamID64 = resolvedID

                lastSteamSyncMessage = "Fetching owned Steam games…"
                let owned = try await client.fetchOwnedGames(apiKey: apiKey, steamID64: resolvedID)
                try Task.checkCancellation()

                // Stage 1: merge owned games (preserves all personal fields; never infers status).
                let readdDeleted = readdDeletedSteamGamesOnSync
                let deletedIDs = definitions.deletedSteamAppIDs
                let ownedMerge = SteamLibraryMerger.mergeOwnedGames(
                    owned,
                    into: games,
                    defaultStatusID: definitions.defaultStatusID,
                    definitions: definitions,
                    deletedSteamAppIDs: deletedIDs,
                    readdDeletedGames: readdDeleted
                )
                games = ownedMerge.games
                try database?.upsertGames(games, markPersonalDirty: false)

                // Stage 1b: wishlist (best effort; private wishlists do not fail owned sync).
                lastSteamSyncMessage = "Checking Steam wishlist…"
                if let wishlistItems = try? await client.fetchWishlist(steamID64: resolvedID), !wishlistItems.isEmpty {
                    let wishMerge = SteamLibraryMerger.mergeWishlist(
                        wishlistItems,
                        into: games,
                        deletedSteamAppIDs: deletedIDs,
                        readdDeletedGames: readdDeleted
                    )
                    games = wishMerge.games
                    try database?.upsertGames(games, markPersonalDirty: false)
                }

                if readdDeleted && !definitions.deletedSteamAppIDs.isEmpty {
                    let liveAppIDs = Set(games.compactMap { $0.steam?.appID })
                    let remaining = definitions.deletedSteamAppIDs.subtracting(liveAppIDs)
                    if remaining != definitions.deletedSteamAppIDs {
                        definitions.deletedSteamAppIDs = remaining
                        persistDefinitions()
                    }
                }

                // Stage 1c: batch-resolve all Steam wishlist & placeholder titles/prices in one fast Store Browse request.
                let steamNeedsTitleOrPrice = games.filter { game in
                    guard game.steam != nil else { return false }
                    return game.hasPlaceholderTitle
                        || (game.isWishlisted && game.steam?.wishlist?.priceText == nil)
                        || game.summary.isEmpty
                        || game.coverResource == nil
                }
                let browseDetailsByAppID = steamNeedsTitleOrPrice.isEmpty
                    ? [:]
                    : await client.fetchStoreBrowseItems(
                        appIDs: steamNeedsTitleOrPrice.compactMap { $0.steam?.appID },
                        country: country
                    )
                if !browseDetailsByAppID.isEmpty {
                    var updatedBatch: [Game] = []
                    for idx in games.indices {
                        guard let appID = games[idx].steam?.appID,
                              let details = browseDetailsByAppID[appID] else { continue }
                        SteamLibraryMerger.applyStoreDetails(details, to: &games[idx])
                        updatedBatch.append(games[idx])
                    }
                    if !updatedBatch.isEmpty {
                        try? database?.upsertGames(updatedBatch, markPersonalDirty: false)
                    }
                }

                // Stage 2: bounded store details & cover fetch, prioritizing placeholder titles & wishlist items first.
                let needsMetadata = games
                    .filter { game in
                        guard let steam = game.steam else { return false }
                        let missingDetails = game.hasPlaceholderTitle || game.summary.isEmpty || (game.isWishlisted && steam.wishlist?.priceText == nil)
                        let missingCover = game.coverResource == nil
                        return missingDetails || missingCover
                    }
                    .sorted { lhs, rhs in
                        if lhs.hasPlaceholderTitle != rhs.hasPlaceholderTitle {
                            return lhs.hasPlaceholderTitle
                        }
                        if lhs.isWishlisted != rhs.isWishlisted {
                            return lhs.isWishlisted
                        }
                        return (lhs.coverResource == nil) && (rhs.coverResource != nil)
                    }
                let batch = Array(needsMetadata.prefix(36))
                for (offset, target) in batch.enumerated() {
                    try Task.checkCancellation()
                    guard let appID = target.steam?.appID else { continue }
                    lastSteamSyncMessage = "Fetching details (\(offset + 1)/\(batch.count))…"

                    var updated = games.first { $0.id == target.id } ?? target
                    var changed = false

                    if updated.hasPlaceholderTitle || updated.summary.isEmpty || (updated.isWishlisted && updated.steam?.wishlist?.priceText == nil) {
                        if let details = try? await client.fetchStoreDetails(appID: appID, country: country) {
                            SteamLibraryMerger.applyStoreDetails(details, to: &updated)
                            changed = true
                        }
                    }

                    if updated.coverResource == nil {
                        let browse = browseDetailsByAppID[appID]
                        let fallbacks = [browse?.libraryCoverURL, browse?.headerImageURL].compactMap { $0 }
                        let filename = "\(updated.id.uuidString.lowercased()).jpg"
                        let destURL = coversDir.appendingPathComponent(filename)
                        if await client.downloadCover(appID: appID, to: destURL, fallbackURLs: fallbacks) {
                            updated.coverResource = "local:\(filename)"
                            changed = true
                        }
                    }

                    if changed, let idx = games.firstIndex(where: { $0.id == updated.id }) {
                        games[idx] = updated
                        try? database?.upsertGame(updated, markPersonalDirty: false)
                    }
                }

                refreshInstalledSteamGames()
                lastSteamSyncMessage = "Synced \(owned.count) Steam games"
                pushToast(
                    kind: .success,
                    title: "Steam sync complete",
                    detail: "\(ownedMerge.addedCount) added, \(ownedMerge.updatedCount) updated"
                )
            } catch is CancellationError {
                lastSteamSyncMessage = "Sync cancelled"
            } catch {
                lastSteamSyncMessage = error.localizedDescription
                pushToast(kind: .warning, title: "Steam sync failed", detail: error.localizedDescription)
            }
        }
    }

    func fetchSteamDetailsForAdd(input: String) async throws -> (details: SteamStoreDetails, protonTier: String?) {
        guard let appID = SteamClient.parseAppID(from: input) else {
            throw SteamClientError.invalidAccountInput
        }
        let client = SteamClient()
        let proton = ProtonDBClient()
        async let detailsTask = client.fetchStoreDetails(appID: appID, country: storeCountry)
        async let protonTask = proton.fetchTier(appID: appID)

        guard let details = try await detailsTask else {
            throw SteamClientError.invalidResponse
        }
        let tier = await protonTask
        return (details, tier)
    }

    func addSteamGame(
        details: SteamStoreDetails,
        protonTier: String?,
        statusID: String,
        rating: Int?,
        tags: [String],
        collectionIDs: [UUID],
        notes: String
    ) {
        let gameID = UUID()
        let newGame = Game(
            id: gameID,
            title: details.title,
            summary: details.shortDescription,
            coverResource: nil,
            personal: PersonalData(
                statusID: statusID,
                rating: rating,
                favorite: false,
                hidden: false,
                tags: tags,
                notes: notes,
                collectionIDs: collectionIDs,
                boardOrder: games.count
            ),
            steam: SteamMetadata(
                appID: details.appID,
                genres: details.genres,
                releaseYear: details.releaseYear,
                protonDBTier: protonTier
            )
        )

        insertGameWithUndo(newGame, actionName: "Add \(details.title)")
        openedGameID = gameID
        pushToast(title: "Added from Steam", detail: details.title)

        // Download cover asynchronously without blocking the UI.
        let appID = details.appID
        let coversDir = AppStoragePaths.coversDirectory
        Task {
            let filename = "\(gameID.uuidString.lowercased()).jpg"
            let dest = coversDir.appendingPathComponent(filename)
            if await SteamClient().downloadCover(appID: appID, to: dest),
               let idx = games.firstIndex(where: { $0.id == gameID }) {
                games[idx].coverResource = "local:\(filename)"
                try? database?.upsertGame(games[idx], markPersonalDirty: false)
            }
        }
    }

    func fetchProtonDBTier(for gameID: UUID) {
        guard let game = game(id: gameID), let appID = game.steam?.appID else { return }
        Task {
            guard let tier = await ProtonDBClient().fetchTier(appID: appID),
                  let idx = games.firstIndex(where: { $0.id == gameID }) else {
                pushToast(kind: .info, title: "No ProtonDB summary found", detail: game.title)
                return
            }
            games[idx].steam?.protonDBTier = tier
            try? database?.upsertGame(games[idx], markPersonalDirty: false)
            pushToast(title: "ProtonDB updated", detail: "\(game.title): \(tier.capitalized)")
        }
    }

    private func currentAIConfig() -> AIConnectionConfig? {
        guard let provider = AIProviderDescriptor.provider(id: aiProviderID) else { return nil }
        let key = provider.isLocal ? nil : readSecret(.aiProviderKey(provider.id))
        let model = aiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return AIConnectionConfig(
            provider: provider,
            model: model.isEmpty ? provider.defaultModel : model,
            apiKey: key,
            localEndpoint: aiLocalEndpoint
        )
    }

    /// Key check first (lists models), then a one-line health check of the chosen
    /// model. If the saved model is not offered for this key, the provider default
    /// (or the newest listed model) is selected before the health check.
    func testAIConnection() {
        guard var config = currentAIConfig() else { return }
        isAnalyzingAI = true
        isLoadingAIModels = true
        aiProgressMessage = "Checking \(config.provider.name) key…"

        aiAnalysisTask = Task {
            defer {
                isAnalyzingAI = false
                isLoadingAIModels = false
                aiAnalysisTask = nil
            }
            do {
                let client = AIClient()
                let models = try await client.listModels(config: config)
                aiAvailableModels = models
                if let replacement = Self.preferredModel(current: config.model, provider: config.provider, models: models),
                   replacement != config.model {
                    aiModel = replacement
                    guard let refreshed = currentAIConfig() else { return }
                    config = refreshed
                }

                aiProgressMessage = "Testing \(config.model)…"
                _ = try await client.testConnection(config: config)
                aiProgressMessage = "Connected · \(config.model) · \(models.count) \(models.count == 1 ? "model" : "models") available"
                pushToast(kind: .success, title: "\(config.provider.name) connected", detail: config.model)
            } catch is CancellationError {
                aiProgressMessage = "Test cancelled"
            } catch {
                aiProgressMessage = error.localizedDescription
                pushToast(kind: .warning, title: "AI connection failed", detail: error.localizedDescription)
            }
        }
    }

    /// Quietly loads the model list (no health check, no toast) so the Model picker
    /// is filled when AI settings open with a key already saved.
    func loadAIModelsIfNeeded() {
        guard aiAvailableModels.isEmpty, !isLoadingAIModels, !isAnalyzingAI,
              let config = currentAIConfig(),
              config.provider.isLocal || !(config.apiKey ?? "").isEmpty else { return }
        isLoadingAIModels = true
        Task {
            defer { isLoadingAIModels = false }
            if let models = try? await AIClient().listModels(config: config),
               aiProviderID == config.provider.id {
                aiAvailableModels = models
            }
        }
    }

    /// Drops the loaded list when the provider or key changes; it belonged to the old one.
    func resetAIModels() {
        aiAvailableModels = []
        aiProgressMessage = nil
    }

    private static func preferredModel(current: String, provider: AIProviderDescriptor, models: [AIModelOption]) -> String? {
        guard !models.isEmpty, !models.contains(where: { $0.id == current }) else { return nil }
        if models.contains(where: { $0.id == provider.defaultModel }) {
            return provider.defaultModel
        }
        return models.first?.id
    }

    func cancelAIAnalysis() {
        aiAnalysisTask?.cancel()
        aiAnalysisTask = nil
        isAnalyzingAI = false
        aiProgressMessage = "Analysis cancelled"
    }

    func analyzeGamesWithAI(_ targets: [Game]) {
        guard !isAnalyzingAI, !targets.isEmpty else { return }
        guard let config = currentAIConfig() else { return }

        isAnalyzingAI = true
        aiProgressMessage = "Analyzing \(targets.count) \(targets.count == 1 ? "game" : "games") with \(config.provider.name)…"

        aiAnalysisTask = Task {
            defer {
                isAnalyzingAI = false
                aiAnalysisTask = nil
            }
            do {
                let client = AIClient()
                var savedCount = 0
                let chunkSize = 5

                for start in stride(from: 0, to: targets.count, by: chunkSize) {
                    try Task.checkCancellation()
                    let end = min(start + chunkSize, targets.count)
                    let chunk = Array(targets[start..<end])
                    aiProgressMessage = "Analyzing \(start + 1)–\(end) of \(targets.count)…"

                    let output = try await client.analyzePlayNowProfiles(for: chunk, config: config)
                    for (gameID, profile) in output.profilesByGameID {
                        guard let idx = games.firstIndex(where: { $0.id == gameID }) else { continue }
                        // Never overwrite personal.playNowOverride; AI writes only to playNowProfile.
                        games[idx].playNowProfile = profile
                        try? database?.upsertGame(games[idx], markPersonalDirty: true)
                        savedCount += 1
                    }
                }

                aiProgressMessage = "Saved \(savedCount) AI \(savedCount == 1 ? "profile" : "profiles")"
                pushToast(kind: .success, title: "AI analysis complete", detail: "\(savedCount) profiles updated")
            } catch is CancellationError {
                aiProgressMessage = "Analysis cancelled"
            } catch {
                aiProgressMessage = error.localizedDescription
                pushToast(kind: .warning, title: "AI analysis failed", detail: error.localizedDescription)
            }
        }
    }

    func analyzeMissingProfilesWithAI() {
        let missing = games.filter { !$0.personal.hidden && !$0.isWishlisted && $0.playNowProfile == nil }
        if missing.isEmpty {
            pushToast(kind: .info, title: "All owned games have profiles", detail: "Select a game to re-analyze individually.")
            return
        }
        analyzeGamesWithAI(missing)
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

    // MARK: - Private persistence & undo helpers

    private func apply(snapshot: LibrarySnapshot) {
        self.definitions = snapshot.definitions
        self.games = snapshot.games
        self.sort = snapshot.preferences.sort
        self.sortDescending = snapshot.preferences.sortDescending
        self.groupBy = snapshot.preferences.groupBy
        self.gridOptions = snapshot.preferences.gridOptions
        self.viewModesByScope = snapshot.preferences.viewModesByScope
        self.appearanceMode = AppAppearanceMode(rawValue: snapshot.preferences.appearanceMode) ?? .system
        self.showHiddenInSidebar = snapshot.preferences.showHiddenInSidebar
        self.reduceMotionOverride = snapshot.preferences.reduceMotionOverride
        self.steamAccountInput = snapshot.preferences.steamAccountInput
        self.steamID64 = snapshot.preferences.steamID64
        self.storeCountry = snapshot.preferences.storeCountry
        self.aiProviderID = snapshot.preferences.aiProviderID
        self.aiModel = snapshot.preferences.aiModel
        self.aiLocalEndpoint = snapshot.preferences.aiLocalEndpoint
        self.iCloudSyncEnabled = snapshot.preferences.iCloudSyncEnabled
        self.syncAPIKeysViaICloud = snapshot.preferences.syncAPIKeysViaICloud
        self.readdDeletedSteamGamesOnSync = snapshot.preferences.readdDeletedSteamGamesOnSync
    }

    @discardableResult
    private func mutateGame(
        id: UUID,
        actionName: String,
        mutation: (inout Game) -> Void
    ) -> Game? {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return nil }
        let before = games[index]
        var after = before
        mutation(&after)
        guard after != before else { return nil }

        games[index] = after
        persistGame(after)

        undoManager.registerUndo(withTarget: self) { target in
            target.restoreGame(before, actionName: actionName)
        }
        undoManager.setActionName(actionName)
        return after
    }

    private func restoreGame(_ snapshot: Game, actionName: String) {
        guard let index = games.firstIndex(where: { $0.id == snapshot.id }) else { return }
        let current = games[index]
        games[index] = snapshot
        persistGame(snapshot)

        undoManager.registerUndo(withTarget: self) { target in
            target.restoreGame(current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    private func insertGameWithUndo(_ game: Game, actionName: String) {
        games.append(game)
        persistGame(game)

        undoManager.registerUndo(withTarget: self) { target in
            target.removeGameWithUndo(id: game.id, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    private func removeGameWithUndo(id: UUID, actionName: String) {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return }
        let removed = games.remove(at: index)
        if openedGameID == id {
            openedGameID = nil
        }
        do {
            try database?.deleteGame(id: id)
        } catch {
            pushToast(kind: .warning, title: "Delete failed", detail: error.localizedDescription)
        }

        undoManager.registerUndo(withTarget: self) { target in
            target.insertGameWithUndo(removed, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    private func registerDefinitionsUndo(previous: LibraryDefinitions, actionName: String) {
        undoManager.registerUndo(withTarget: self) { target in
            let current = target.definitions
            target.definitions = previous
            target.persistDefinitions()
            target.registerDefinitionsUndo(previous: current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    private func restoreCollectionsAndGames(definitions: LibraryDefinitions, games: [Game], actionName: String) {
        let currentDefs = self.definitions
        let currentGames = self.games
        self.definitions = definitions
        self.games = games
        persistDefinitions()
        do {
            try database?.upsertGames(games, markPersonalDirty: true)
        } catch {
            pushToast(kind: .warning, title: "Undo save failed", detail: error.localizedDescription)
        }
        undoManager.registerUndo(withTarget: self) { target in
            target.restoreCollectionsAndGames(definitions: currentDefs, games: currentGames, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    private func persistGame(_ game: Game) {
        do {
            try database?.upsertGame(game, markPersonalDirty: true)
            cloudCoordinator?.schedulePushForDirtyRecords()
        } catch {
            pushToast(kind: .warning, title: "Could not save edit", detail: error.localizedDescription)
        }
    }

    private func persistDefinitions() {
        do {
            try database?.saveDefinitions(definitions)
            cloudCoordinator?.schedulePushForDirtyRecords()
        } catch {
            pushToast(kind: .warning, title: "Could not save definitions", detail: error.localizedDescription)
        }
    }

    private func persistPreferencesIfReady() {
        guard !isHydrating else { return }
        let prefs = DevicePreferences(
            sort: sort,
            sortDescending: sortDescending,
            groupBy: groupBy,
            gridOptions: gridOptions,
            viewModesByScope: viewModesByScope,
            appearanceMode: appearanceMode.rawValue,
            showHiddenInSidebar: showHiddenInSidebar,
            reduceMotionOverride: reduceMotionOverride,
            steamAccountInput: steamAccountInput,
            steamID64: steamID64,
            storeCountry: storeCountry,
            aiProviderID: aiProviderID,
            aiModel: aiModel,
            aiLocalEndpoint: aiLocalEndpoint,
            iCloudSyncEnabled: iCloudSyncEnabled,
            syncAPIKeysViaICloud: syncAPIKeysViaICloud,
            readdDeletedSteamGamesOnSync: readdDeletedSteamGamesOnSync
        )
        do {
            try database?.savePreferences(prefs)
        } catch {
            pushToast(kind: .warning, title: "Could not save preferences", detail: error.localizedDescription)
        }
    }
}
