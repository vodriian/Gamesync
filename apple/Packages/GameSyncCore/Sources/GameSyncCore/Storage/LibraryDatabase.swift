import Foundation
import SQLite3

/// Device-local display, shell, and non-secret integration preferences.
/// API keys are never stored here; they live exclusively in Keychain.
public struct DevicePreferences: Hashable, Codable, Sendable {
    public var sort: SortField
    public var sortDescending: Bool
    public var groupBy: GroupBy
    public var gridOptions: GridDisplayOptions
    public var viewModesByScope: [String: LibraryViewMode]
    public var appearanceMode: String
    public var showHiddenInSidebar: Bool
    public var reduceMotionOverride: Bool
    public var steamAccountInput: String
    public var steamID64: String?
    public var storeCountry: String
    public var aiProviderID: String
    public var aiModel: String
    public var aiLocalEndpoint: String
    public var iCloudSyncEnabled: Bool
    public var syncAPIKeysViaICloud: Bool
    public var readdDeletedSteamGamesOnSync: Bool

    public init(
        sort: SortField = .title,
        sortDescending: Bool = false,
        groupBy: GroupBy = .none,
        gridOptions: GridDisplayOptions = GridDisplayOptions(),
        viewModesByScope: [String: LibraryViewMode] = [:],
        appearanceMode: String = "system",
        showHiddenInSidebar: Bool = false,
        reduceMotionOverride: Bool = false,
        steamAccountInput: String = "",
        steamID64: String? = nil,
        storeCountry: String = "US",
        aiProviderID: String = "openai",
        aiModel: String = "gpt-4o-mini",
        aiLocalEndpoint: String = "http://localhost:11434",
        iCloudSyncEnabled: Bool = true,
        syncAPIKeysViaICloud: Bool = false,
        readdDeletedSteamGamesOnSync: Bool = false
    ) {
        self.sort = sort
        self.sortDescending = sortDescending
        self.groupBy = groupBy
        self.gridOptions = gridOptions
        self.viewModesByScope = viewModesByScope
        self.appearanceMode = appearanceMode
        self.showHiddenInSidebar = showHiddenInSidebar
        self.reduceMotionOverride = reduceMotionOverride
        self.steamAccountInput = steamAccountInput
        self.steamID64 = steamID64
        self.storeCountry = storeCountry
        self.aiProviderID = aiProviderID
        self.aiModel = aiModel
        self.aiLocalEndpoint = aiLocalEndpoint
        self.iCloudSyncEnabled = iCloudSyncEnabled
        self.syncAPIKeysViaICloud = syncAPIKeysViaICloud
        self.readdDeletedSteamGamesOnSync = readdDeletedSteamGamesOnSync
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sort = try c.decodeIfPresent(SortField.self, forKey: .sort) ?? .title
        sortDescending = try c.decodeIfPresent(Bool.self, forKey: .sortDescending) ?? false
        groupBy = try c.decodeIfPresent(GroupBy.self, forKey: .groupBy) ?? .none
        gridOptions = try c.decodeIfPresent(GridDisplayOptions.self, forKey: .gridOptions) ?? GridDisplayOptions()
        viewModesByScope = try c.decodeIfPresent([String: LibraryViewMode].self, forKey: .viewModesByScope) ?? [:]
        appearanceMode = try c.decodeIfPresent(String.self, forKey: .appearanceMode) ?? "system"
        showHiddenInSidebar = try c.decodeIfPresent(Bool.self, forKey: .showHiddenInSidebar) ?? false
        reduceMotionOverride = try c.decodeIfPresent(Bool.self, forKey: .reduceMotionOverride) ?? false
        steamAccountInput = try c.decodeIfPresent(String.self, forKey: .steamAccountInput) ?? ""
        steamID64 = try c.decodeIfPresent(String.self, forKey: .steamID64)
        storeCountry = try c.decodeIfPresent(String.self, forKey: .storeCountry) ?? "US"
        aiProviderID = try c.decodeIfPresent(String.self, forKey: .aiProviderID) ?? "openai"
        aiModel = try c.decodeIfPresent(String.self, forKey: .aiModel) ?? "gpt-4o-mini"
        aiLocalEndpoint = try c.decodeIfPresent(String.self, forKey: .aiLocalEndpoint) ?? "http://localhost:11434"
        iCloudSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .iCloudSyncEnabled) ?? true
        syncAPIKeysViaICloud = try c.decodeIfPresent(Bool.self, forKey: .syncAPIKeysViaICloud) ?? false
        readdDeletedSteamGamesOnSync = try c.decodeIfPresent(Bool.self, forKey: .readdDeletedSteamGamesOnSync) ?? false
    }
}

public struct LibrarySnapshot: Sendable {
    public let definitions: LibraryDefinitions
    public let games: [Game]
    public let preferences: DevicePreferences
    public let isEmpty: Bool

    public init(
        definitions: LibraryDefinitions,
        games: [Game],
        preferences: DevicePreferences,
        isEmpty: Bool
    ) {
        self.definitions = definitions
        self.games = games
        self.preferences = preferences
        self.isEmpty = isEmpty
    }
}

public enum LibraryDatabaseError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case decodeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message): "Could not open library database: \(message)"
        case .prepareFailed(let message): "Database query error: \(message)"
        case .stepFailed(let message): "Database write error: \(message)"
        case .decodeFailed(let message): "Could not read saved data: \(message)"
        }
    }
}

/// Durable local SQLite store using Apple's built-in libsqlite3 (WAL mode).
/// Keeps personal edits strictly separate from Steam metadata and tracks
/// `personal_dirty` so Batch 5's CKSyncEngine can push incremental changes.
public final class LibraryDatabase {
    private static let transientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private static let currentSchemaVersion: Int32 = 5

    private var db: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let message = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
            sqlite3_close(handle)
            throw LibraryDatabaseError.openFailed(message)
        }
        self.db = handle

        try execute("PRAGMA foreign_keys = ON;")
        if path != ":memory:" {
            try execute("PRAGMA journal_mode = WAL;")
            try execute("PRAGMA synchronous = NORMAL;")
        }
        try migrate()
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    // MARK: - Schema migration

    private func migrate() throws {
        let version = try queryUserVersion()
        guard version < Self.currentSchemaVersion else { return }

        try inTransaction {
            if version < 1 {
                try execute("""
                    CREATE TABLE IF NOT EXISTS library_meta (
                        key TEXT PRIMARY KEY,
                        value TEXT NOT NULL
                    );
                    """)

                try execute("""
                    CREATE TABLE IF NOT EXISTS statuses (
                        id TEXT PRIMARY KEY,
                        name TEXT NOT NULL,
                        recommendable INTEGER NOT NULL,
                        tint_name TEXT NOT NULL,
                        position INTEGER NOT NULL
                    );
                    """)

                try execute("""
                    CREATE TABLE IF NOT EXISTS collections (
                        id TEXT PRIMARY KEY,
                        name TEXT NOT NULL,
                        position INTEGER NOT NULL,
                        archived INTEGER NOT NULL DEFAULT 0
                    );
                    """)

                try execute("""
                    CREATE TABLE IF NOT EXISTS games (
                        id TEXT PRIMARY KEY,
                        title TEXT NOT NULL,
                        summary TEXT NOT NULL,
                        cover_resource TEXT,
                        steam_app_id INTEGER,
                        personal_json TEXT NOT NULL,
                        steam_json TEXT,
                        play_now_json TEXT,
                        best_on_json TEXT,
                        updated_at REAL NOT NULL,
                        personal_dirty INTEGER NOT NULL DEFAULT 0
                    );
                    """)

                try execute("""
                    CREATE INDEX IF NOT EXISTS idx_games_steam_app_id
                    ON games (steam_app_id)
                    WHERE steam_app_id IS NOT NULL;
                    """)
            }

            if version < 2 {
                try execute("""
                    CREATE TABLE IF NOT EXISTS devices (
                        id TEXT PRIMARY KEY,
                        name TEXT NOT NULL,
                        symbol_name TEXT NOT NULL,
                        position INTEGER NOT NULL
                    );
                    """)
            }

            if version < 3 {
                try execute("ALTER TABLE games ADD COLUMN sync_baseline_json TEXT;")

                try execute("""
                    CREATE TABLE IF NOT EXISTS sync_conflicts (
                        id TEXT PRIMARY KEY,
                        game_id TEXT NOT NULL,
                        field TEXT NOT NULL,
                        payload_json TEXT NOT NULL,
                        detected_at REAL NOT NULL
                    );
                    """)

                try execute("""
                    CREATE TABLE IF NOT EXISTS sync_engine_state (
                        key TEXT PRIMARY KEY,
                        data BLOB NOT NULL
                    );
                    """)
            }

            if version < 4 {
                try execute("ALTER TABLE games ADD COLUMN about_json TEXT;")
            }

            if version >= 1 && version < 5 {
                // Migrate legacy default status names and replace want-to-play with wishlist.
                try execute("UPDATE statuses SET name = 'On shelf' WHERE id = 'backlog' AND name = 'Backlog';")
                try execute("UPDATE statuses SET name = 'On pause' WHERE id = 'paused' AND name = 'Paused';")
                try execute("UPDATE statuses SET name = 'Finished' WHERE id = 'completed' AND name = 'Completed';")
                try execute("""
                    UPDATE statuses
                    SET id = 'wishlist', name = 'Wishlist', recommendable = 0, tint_name = 'blue'
                    WHERE id = 'want-to-play'
                      AND NOT EXISTS (SELECT 1 FROM statuses WHERE id = 'wishlist');
                    """)
                try execute("""
                    UPDATE games
                    SET personal_json = REPLACE(personal_json, '"statusID":"want-to-play"', '"statusID":"wishlist"')
                    WHERE personal_json LIKE '%"want-to-play"%';
                    """)
            }

            try execute("PRAGMA user_version = \(Self.currentSchemaVersion);")
        }
    }

    // MARK: - Reads

    public func loadSnapshot() throws -> LibrarySnapshot {
        let statuses = try loadStatuses()
        let collections = try loadCollections()
        let devices = try loadDevices()
        let libraryName = try metaValue(forKey: "library_name") ?? "My Library"
        let defaultStatusID = try metaValue(forKey: "default_status_id") ?? (statuses.first?.id ?? "backlog")
        let games = try loadGames()
        let preferences = try loadPreferences()
        let initialized = (try metaValue(forKey: "initialized")) == "1"
        let deletedSteamAppIDs: Set<Int> = {
            guard let raw = try? metaValue(forKey: "deleted_steam_app_ids_json"),
                  let ids = try? decodeJSON([Int].self, from: raw) else {
                return []
            }
            return Set(ids)
        }()

        let definitions = LibraryDefinitions(
            name: libraryName,
            defaultStatusID: defaultStatusID,
            statuses: statuses.isEmpty ? StatusDefinition.defaults : statuses,
            collections: collections,
            devices: devices.isEmpty ? GamingDevice.defaults : devices,
            deletedSteamAppIDs: deletedSteamAppIDs
        )

        return LibrarySnapshot(
            definitions: definitions,
            games: games,
            preferences: preferences,
            isEmpty: !initialized && games.isEmpty
        )
    }

    /// Returns IDs of games whose personal data changed since the last iCloud push.
    public func dirtyPersonalGameIDs() throws -> [UUID] {
        let stmt = try prepare("SELECT id FROM games WHERE personal_dirty = 1;")
        defer { sqlite3_finalize(stmt) }
        var ids: [UUID] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let text = columnText(stmt, 0), let uuid = UUID(uuidString: text) {
                ids.append(uuid)
            }
        }
        return ids
    }

    public func dirtyPersonalGames() throws -> [Game] {
        let dirtyIDs = Set(try dirtyPersonalGameIDs())
        guard !dirtyIDs.isEmpty else { return [] }
        return try loadGames().filter { dirtyIDs.contains($0.id) }
    }

    public func loadSyncBaseline(gameID: UUID) throws -> PersonalData? {
        let stmt = try prepare("SELECT sync_baseline_json FROM games WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, gameID.uuidString)
        if sqlite3_step(stmt) == SQLITE_ROW, let text = columnText(stmt, 0) {
            return try decodeJSON(PersonalData.self, from: text)
        }
        return nil
    }

    /// Marks the given games synced and records their current `PersonalData` as the new 3-way baseline.
    public func markGamesSynced(_ games: [Game]) throws {
        guard !games.isEmpty else { return }
        try inTransaction {
            let stmt = try prepare("UPDATE games SET personal_dirty = 0, sync_baseline_json = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            for game in games {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bindText(stmt, 1, try encodeJSON(game.personal))
                bindText(stmt, 2, game.id.uuidString)
                try stepDone(stmt)
            }
        }
    }

    public func loadConflicts() throws -> [SyncConflict] {
        let stmt = try prepare("SELECT payload_json FROM sync_conflicts ORDER BY detected_at ASC;")
        defer { sqlite3_finalize(stmt) }
        var result: [SyncConflict] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let text = columnText(stmt, 0) {
                result.append(try decodeJSON(SyncConflict.self, from: text))
            }
        }
        return result
    }

    public func upsertConflicts(_ conflicts: [SyncConflict]) throws {
        guard !conflicts.isEmpty else { return }
        try inTransaction {
            let deleteExisting = try prepare("DELETE FROM sync_conflicts WHERE game_id = ? AND field = ?;")
            let insertStmt = try prepare("""
                INSERT INTO sync_conflicts (id, game_id, field, payload_json, detected_at)
                VALUES (?, ?, ?, ?, ?);
                """)
            defer {
                sqlite3_finalize(deleteExisting)
                sqlite3_finalize(insertStmt)
            }
            for conflict in conflicts {
                sqlite3_reset(deleteExisting)
                sqlite3_clear_bindings(deleteExisting)
                bindText(deleteExisting, 1, conflict.gameID.uuidString)
                bindText(deleteExisting, 2, conflict.field.rawValue)
                try stepDone(deleteExisting)

                sqlite3_reset(insertStmt)
                sqlite3_clear_bindings(insertStmt)
                bindText(insertStmt, 1, conflict.id.uuidString)
                bindText(insertStmt, 2, conflict.gameID.uuidString)
                bindText(insertStmt, 3, conflict.field.rawValue)
                bindText(insertStmt, 4, try encodeJSON(conflict))
                sqlite3_bind_double(insertStmt, 5, conflict.detectedAt.timeIntervalSince1970)
                try stepDone(insertStmt)
            }
        }
    }

    public func deleteConflict(id: UUID) throws {
        let stmt = try prepare("DELETE FROM sync_conflicts WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id.uuidString)
        try stepDone(stmt)
    }

    public func deleteAllConflicts() throws {
        try execute("DELETE FROM sync_conflicts;")
    }

    public func loadSyncEngineStateData() throws -> Data? {
        let stmt = try prepare("SELECT data FROM sync_engine_state WHERE key = 'ck_state';")
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW,
           let bytes = sqlite3_column_blob(stmt, 0) {
            let count = Int(sqlite3_column_bytes(stmt, 0))
            return Data(bytes: bytes, count: count)
        }
        return nil
    }

    public func saveSyncEngineStateData(_ data: Data) throws {
        try inTransaction {
            let stmt = try prepare("""
                INSERT INTO sync_engine_state (key, data) VALUES ('ck_state', ?)
                ON CONFLICT(key) DO UPDATE SET data = excluded.data;
                """)
            defer { sqlite3_finalize(stmt) }
            _ = data.withUnsafeBytes { rawBuffer in
                sqlite3_bind_blob(stmt, 1, rawBuffer.baseAddress, Int32(rawBuffer.count), Self.transientDestructor)
            }
            try stepDone(stmt)
        }
    }

    public func clearSyncEngineState() throws {
        try execute("DELETE FROM sync_engine_state;")
    }

    public func loadCloudRecordSystemFields(recordName: String) throws -> Data? {
        let stmt = try prepare("SELECT data FROM sync_engine_state WHERE key = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, "ck_sys:\(recordName)")
        if sqlite3_step(stmt) == SQLITE_ROW,
           let bytes = sqlite3_column_blob(stmt, 0) {
            let count = Int(sqlite3_column_bytes(stmt, 0))
            return Data(bytes: bytes, count: count)
        }
        return nil
    }

    public func saveCloudRecordSystemFields(_ data: Data, recordName: String) throws {
        try inTransaction {
            let stmt = try prepare("""
                INSERT INTO sync_engine_state (key, data) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET data = excluded.data;
                """)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, "ck_sys:\(recordName)")
            _ = data.withUnsafeBytes { rawBuffer in
                sqlite3_bind_blob(stmt, 2, rawBuffer.baseAddress, Int32(rawBuffer.count), Self.transientDestructor)
            }
            try stepDone(stmt)
        }
    }

    public func deleteCloudRecordSystemFields(recordName: String) throws {
        let stmt = try prepare("DELETE FROM sync_engine_state WHERE key = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, "ck_sys:\(recordName)")
        try stepDone(stmt)
    }

    /// Advances the stored 3-way merge baseline for a game (e.g. after resolving a sync conflict against remote state).
    public func saveSyncBaseline(_ personal: PersonalData, gameID: UUID) throws {
        try inTransaction {
            let stmt = try prepare("UPDATE games SET sync_baseline_json = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, try encodeJSON(personal))
            bindText(stmt, 2, gameID.uuidString)
            try stepDone(stmt)
        }
    }

    // MARK: - Writes

    @discardableResult
    public func seedIfEmpty(definitions: LibraryDefinitions, games: [Game]) throws -> Bool {
        let snapshot = try loadSnapshot()
        guard snapshot.isEmpty else { return false }
        try replaceLibrary(definitions: definitions, games: games, markPersonalDirty: false)
        return true
    }

    public func replaceLibrary(
        definitions: LibraryDefinitions,
        games: [Game],
        markPersonalDirty: Bool = false
    ) throws {
        try inTransaction {
            try execute("DELETE FROM games;")
            try execute("DELETE FROM sync_conflicts;")
            try writeDefinitionsInternal(definitions)
            for game in games {
                try upsertGameInternal(game, markPersonalDirty: markPersonalDirty)
            }
            try setMetaInternal(key: "initialized", value: "1")
        }
    }

    public func saveDefinitions(_ definitions: LibraryDefinitions) throws {
        try inTransaction {
            try writeDefinitionsInternal(definitions)
            try setMetaInternal(key: "initialized", value: "1")
        }
    }

    public func upsertGame(_ game: Game, markPersonalDirty: Bool = true) throws {
        try inTransaction {
            try upsertGameInternal(game, markPersonalDirty: markPersonalDirty)
            try setMetaInternal(key: "initialized", value: "1")
        }
    }

    public func upsertGames(_ games: [Game], markPersonalDirty: Bool = true) throws {
        guard !games.isEmpty else { return }
        try inTransaction {
            for game in games {
                try upsertGameInternal(game, markPersonalDirty: markPersonalDirty)
            }
            try setMetaInternal(key: "initialized", value: "1")
        }
    }

    public func deleteGame(id: UUID) throws {
        let stmt = try prepare("DELETE FROM games WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id.uuidString)
        try stepDone(stmt)
    }

    public func savePreferences(_ preferences: DevicePreferences) throws {
        let json = try encodeJSON(preferences)
        try inTransaction {
            try setMetaInternal(key: "device_preferences", value: json)
        }
    }

    // MARK: - Internal helpers

    private func writeDefinitionsInternal(_ definitions: LibraryDefinitions) throws {
        try setMetaInternal(key: "library_name", value: definitions.name)
        try setMetaInternal(key: "default_status_id", value: definitions.defaultStatusID)

        try execute("DELETE FROM statuses;")
        let statusStmt = try prepare("""
            INSERT INTO statuses (id, name, recommendable, tint_name, position)
            VALUES (?, ?, ?, ?, ?);
            """)
        defer { sqlite3_finalize(statusStmt) }

        for (index, status) in definitions.statuses.enumerated() {
            sqlite3_reset(statusStmt)
            sqlite3_clear_bindings(statusStmt)
            bindText(statusStmt, 1, status.id)
            bindText(statusStmt, 2, status.name)
            sqlite3_bind_int(statusStmt, 3, status.recommendable ? 1 : 0)
            bindText(statusStmt, 4, status.tintName)
            sqlite3_bind_int(statusStmt, 5, Int32(index))
            try stepDone(statusStmt)
        }

        try execute("DELETE FROM collections;")
        let colStmt = try prepare("""
            INSERT INTO collections (id, name, position, archived)
            VALUES (?, ?, ?, 0);
            """)
        defer { sqlite3_finalize(colStmt) }

        for (index, collection) in definitions.collections.enumerated() {
            sqlite3_reset(colStmt)
            sqlite3_clear_bindings(colStmt)
            bindText(colStmt, 1, collection.id.uuidString)
            bindText(colStmt, 2, collection.name)
            sqlite3_bind_int(colStmt, 3, Int32(index))
            try stepDone(colStmt)
        }

        try execute("DELETE FROM devices;")
        let devStmt = try prepare("""
            INSERT INTO devices (id, name, symbol_name, position)
            VALUES (?, ?, ?, ?);
            """)
        defer { sqlite3_finalize(devStmt) }

        for (index, device) in definitions.devices.enumerated() {
            sqlite3_reset(devStmt)
            sqlite3_clear_bindings(devStmt)
            bindText(devStmt, 1, device.id)
            bindText(devStmt, 2, device.name)
            bindText(devStmt, 3, device.symbolName)
            sqlite3_bind_int(devStmt, 4, Int32(index))
            try stepDone(devStmt)
        }

        let deletedJSON = try encodeJSON(Array(definitions.deletedSteamAppIDs).sorted())
        try setMetaInternal(key: "deleted_steam_app_ids_json", value: deletedJSON)
    }

    private func upsertGameInternal(_ game: Game, markPersonalDirty: Bool) throws {
        let stmt = try prepare("""
            INSERT INTO games (
                id, title, summary, cover_resource, steam_app_id,
                personal_json, steam_json, play_now_json, best_on_json, about_json,
                updated_at, personal_dirty
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                summary = excluded.summary,
                cover_resource = excluded.cover_resource,
                steam_app_id = excluded.steam_app_id,
                personal_json = excluded.personal_json,
                steam_json = excluded.steam_json,
                play_now_json = excluded.play_now_json,
                best_on_json = excluded.best_on_json,
                about_json = excluded.about_json,
                updated_at = excluded.updated_at,
                personal_dirty = CASE
                    WHEN excluded.personal_dirty = 1 THEN 1
                    ELSE games.personal_dirty
                END;
            """)
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, 1, game.id.uuidString)
        bindText(stmt, 2, game.title)
        bindText(stmt, 3, game.summary)
        bindOptionalText(stmt, 4, game.coverResource)
        if let appID = game.steam?.appID {
            sqlite3_bind_int64(stmt, 5, Int64(appID))
        } else {
            sqlite3_bind_null(stmt, 5)
        }
        bindText(stmt, 6, try encodeJSON(game.personal))
        bindOptionalText(stmt, 7, try game.steam.map { try encodeJSON($0) })
        bindOptionalText(stmt, 8, try game.playNowProfile.map { try encodeJSON($0) })
        bindOptionalText(stmt, 9, try game.bestOn.map { try encodeJSON($0) })
        bindOptionalText(stmt, 10, try game.about.map { try encodeJSON($0) })
        sqlite3_bind_double(stmt, 11, Date().timeIntervalSince1970)
        sqlite3_bind_int(stmt, 12, markPersonalDirty ? 1 : 0)

        try stepDone(stmt)
    }

    private func loadStatuses() throws -> [StatusDefinition] {
        let stmt = try prepare("SELECT id, name, recommendable, tint_name FROM statuses ORDER BY position ASC;")
        defer { sqlite3_finalize(stmt) }
        var result: [StatusDefinition] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let id = columnText(stmt, 0),
                  let name = columnText(stmt, 1),
                  let tint = columnText(stmt, 3) else { continue }
            result.append(
                StatusDefinition(
                    id: id,
                    name: name,
                    recommendable: sqlite3_column_int(stmt, 2) != 0,
                    tintName: tint
                )
            )
        }
        return result
    }

    private func loadCollections() throws -> [GameCollection] {
        let stmt = try prepare("SELECT id, name FROM collections WHERE archived = 0 ORDER BY position ASC;")
        defer { sqlite3_finalize(stmt) }
        var result: [GameCollection] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let rawID = columnText(stmt, 0),
                  let uuid = UUID(uuidString: rawID),
                  let name = columnText(stmt, 1) else { continue }
            result.append(GameCollection(id: uuid, name: name))
        }
        return result
    }

    private func loadDevices() throws -> [GamingDevice] {
        let stmt = try prepare("SELECT id, name, symbol_name FROM devices ORDER BY position ASC;")
        defer { sqlite3_finalize(stmt) }
        var result: [GamingDevice] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let id = columnText(stmt, 0),
                  let name = columnText(stmt, 1),
                  let symbol = columnText(stmt, 2) else { continue }
            result.append(GamingDevice(id: id, name: name, symbolName: symbol))
        }
        return result
    }

    private func loadGames() throws -> [Game] {
        let stmt = try prepare("""
            SELECT id, title, summary, cover_resource, personal_json, steam_json, play_now_json, best_on_json, about_json
            FROM games
            ORDER BY title COLLATE NOCASE ASC;
            """)
        defer { sqlite3_finalize(stmt) }
        var result: [Game] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let rawID = columnText(stmt, 0),
                  let uuid = UUID(uuidString: rawID),
                  let title = columnText(stmt, 1),
                  let summary = columnText(stmt, 2),
                  let personalJSON = columnText(stmt, 4) else { continue }

            let cover = columnText(stmt, 3)
            let personal = try decodeJSON(PersonalData.self, from: personalJSON)
            let steam = try columnText(stmt, 5).map { try decodeJSON(SteamMetadata.self, from: $0) }
            let playNow = try columnText(stmt, 6).map { try decodeJSON(PlayNowProfile.self, from: $0) }
            let bestOn = try columnText(stmt, 7).map { try decodeJSON(BestOnAssessment.self, from: $0) }
            let about = try columnText(stmt, 8).map { try decodeJSON(GameAboutMetadata.self, from: $0) }

            result.append(
                Game(
                    id: uuid,
                    title: title,
                    summary: summary,
                    coverResource: cover,
                    personal: personal,
                    steam: steam,
                    playNowProfile: playNow,
                    bestOn: bestOn,
                    about: about
                )
            )
        }
        return result
    }

    private func loadPreferences() throws -> DevicePreferences {
        guard let raw = try metaValue(forKey: "device_preferences") else {
            return DevicePreferences()
        }
        return (try? decodeJSON(DevicePreferences.self, from: raw)) ?? DevicePreferences()
    }

    private func metaValue(forKey key: String) throws -> String? {
        let stmt = try prepare("SELECT value FROM library_meta WHERE key = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, key)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return columnText(stmt, 0)
        }
        return nil
    }

    private func setMetaInternal(key: String, value: String) throws {
        let stmt = try prepare("""
            INSERT INTO library_meta (key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value;
            """)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, key)
        bindText(stmt, 2, value)
        try stepDone(stmt)
    }

    private func queryUserVersion() throws -> Int32 {
        let stmt = try prepare("PRAGMA user_version;")
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return sqlite3_column_int(stmt, 0)
        }
        return 0
    }

    // MARK: - Low-level SQLite helpers

    private func inTransaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE;")
        do {
            try body()
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    private func execute(_ sql: String) throws {
        var errorPtr: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errorPtr) != SQLITE_OK {
            let message = errorPtr.map { String(cString: $0) } ?? currentErrorMessage()
            sqlite3_free(errorPtr)
            throw LibraryDatabaseError.stepFailed(message)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            throw LibraryDatabaseError.prepareFailed(currentErrorMessage())
        }
        return stmt
    }

    private func stepDone(_ stmt: OpaquePointer?) throws {
        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE {
            throw LibraryDatabaseError.stepFailed(currentErrorMessage())
        }
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, Self.transientDestructor)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value {
            bindText(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }

    private func currentErrorMessage() -> String {
        db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        guard let string = String(data: data, encoding: .utf8) else {
            throw LibraryDatabaseError.stepFailed("Could not encode UTF-8 JSON")
        }
        return string
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        guard let data = text.data(using: .utf8) else {
            throw LibraryDatabaseError.decodeFailed("Invalid UTF-8 text")
        }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw LibraryDatabaseError.decodeFailed(error.localizedDescription)
        }
    }
}
