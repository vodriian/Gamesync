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
    case personal
    case playNow
    case bestOn

    var id: String { rawValue }

    var label: String {
        switch self {
        case .personal: "Personal"
        case .playNow: "Play now"
        case .bestOn: "Best on"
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
    var definitions: LibraryDefinitions
    var games: [Game]

    // Navigation & selection
    var destination: SidebarDestination = .scope(.all)
    var selectedGameIDs: Set<UUID> = []
    var openedGameID: UUID?
    var openedDetailTab: GameDetailTab = .personal

    // Presentation & filtering
    var filter = LibraryFilter()
    var sort: SortField = .title {
        didSet { persistPreferencesIfReady() }
    }
    var sortDescending = false {
        didSet { persistPreferencesIfReady() }
    }
    var groupBy: GroupBy = .none {
        didSet { persistPreferencesIfReady() }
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

    // Overlays & background status
    var showQuickOpen = false
    var showAddGameSheet = false
    var isSyncingSteam = false
    var lastSteamSyncMessage: String?
    var toasts: [ToastItem] = []

    // Play now
    var playNowRequest = PlayNowRequest()
    var activeSession: ActivePlaySession?

    // Undo & persistence
    let undoManager = UndoManager()
    var detectedLegacyLibraryURL: URL?

    @ObservationIgnored private var database: LibraryDatabase?
    @ObservationIgnored private var isHydrating = true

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
        LibraryQuery.smartGroups(from: games, definitions: definitions)
    }

    var homeSummary: HomeSummary {
        LibraryQuery.homeSummary(from: games, definitions: definitions)
    }

    var playNowSelection: PlayNowSelection {
        PlayNowSelector.select(from: games, definitions: definitions, request: playNowRequest, limit: 3)
    }

    var playNowPicks: [PlayNowPick] {
        playNowSelection.picks
    }

    func openGame(_ gameID: UUID, tab: GameDetailTab = .personal) {
        selectedGameIDs = [gameID]
        openedDetailTab = tab
        openedGameID = gameID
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

    func createCollection(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let previous = definitions
        let collection = GameCollection(name: name)
        definitions.collections.append(collection)
        persistDefinitions()
        registerDefinitionsUndo(previous: previous, actionName: "Create Collection")
        destination = .scope(.collection(collection.id))
        pushToast(title: "Collection created", detail: name)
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
        panel.title = "Import GameSync Library"
        panel.message = "Select an existing GameSync.library or Steam.library folder. Source files will not be changed."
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
        panel.nameFieldStringValue = "GameSync-Library.json"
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
        panel.nameFieldStringValue = "GameSync-Library.md"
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
        pushToast(title: "Session finished", detail: session.gameTitle)
    }

    // MARK: - Sync placeholder (wired to real Steam API in Batch 4)

    func triggerSteamSync() {
        guard !isSyncingSteam else { return }
        isSyncingSteam = true
        lastSteamSyncMessage = "Checking Steam library…"

        Task {
            try? await Task.sleep(for: .milliseconds(1200))
            isSyncingSteam = false
            lastSteamSyncMessage = "Library saved locally"
            pushToast(
                kind: .info,
                title: "Steam sync ready in Batch 4",
                detail: "\(games.count) games safely persisted in SQLite"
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
        } catch {
            pushToast(kind: .warning, title: "Could not save edit", detail: error.localizedDescription)
        }
    }

    private func persistDefinitions() {
        do {
            try database?.saveDefinitions(definitions)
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
            reduceMotionOverride: reduceMotionOverride
        )
        do {
            try database?.savePreferences(prefs)
        } catch {
            pushToast(kind: .warning, title: "Could not save preferences", detail: error.localizedDescription)
        }
    }
}
