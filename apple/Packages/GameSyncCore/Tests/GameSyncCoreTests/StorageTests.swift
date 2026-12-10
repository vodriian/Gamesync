import Foundation
import Testing
@testable import GameSyncCore

@Suite("Storage, Import, and Export")
struct StorageTests {
    @Test("SQLite persists games, definitions, preferences, and dirty flags across reopen")
    func sqliteRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gamesync-sqlite-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("library.sqlite").path
        let demo = try DemoLibrary.load()

        do {
            let db = try LibraryDatabase(path: dbPath)
            let seeded = try db.seedIfEmpty(definitions: demo.definitions, games: demo.games)
            #expect(seeded)
            #expect(try db.dirtyPersonalGameIDs().isEmpty)

            // Mutate one game and save preferences.
            var edited = try #require(demo.games.first { $0.title == "Hades" })
            edited.personal.notes = "Finished heat 16 with shield"
            edited.personal.rating = 10
            try db.upsertGame(edited, markPersonalDirty: true)

            let prefs = DevicePreferences(
                sort: .playtime,
                sortDescending: true,
                groupBy: .status,
                gridOptions: GridDisplayOptions(showTitle: true, showDetails: false),
                viewModesByScope: ["all": .cards],
                appearanceMode: "dark",
                showHiddenInSidebar: true,
                reduceMotionOverride: true
            )
            try db.savePreferences(prefs)
        }

        // Reopen fresh handle to verify restart persistence.
        let reopened = try LibraryDatabase(path: dbPath)
        let snapshot = try reopened.loadSnapshot()
        #expect(!snapshot.isEmpty)
        #expect(snapshot.games.count == demo.games.count)

        let hades = try #require(snapshot.games.first { $0.title == "Hades" })
        #expect(hades.personal.notes == "Finished heat 16 with shield")
        #expect(try reopened.dirtyPersonalGameIDs() == [hades.id])

        #expect(snapshot.preferences.sort == .playtime)
        #expect(snapshot.preferences.sortDescending == true)
        #expect(snapshot.preferences.groupBy == .status)
        #expect(snapshot.preferences.viewModesByScope["all"] == .cards)
        #expect(snapshot.preferences.appearanceMode == "dark")
        #expect(snapshot.preferences.showHiddenInSidebar == true)
    }

    @Test("Legacy library importer reads GameSync.library, copies covers, skips tombstones, and is idempotent")
    func legacyImportIdempotency() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("gamesync-import-\(UUID().uuidString)", isDirectory: true)
        let sourceLib = tempRoot.appendingPathComponent("Steam.library", isDirectory: true)
        let gamesDir = sourceLib.appendingPathComponent("games", isDirectory: true)
        let mediaDir = sourceLib.appendingPathComponent("media", isDirectory: true)
        let coversDest = tempRoot.appendingPathComponent("Covers", isDirectory: true)
        try FileManager.default.createDirectory(at: gamesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let colID = UUID()
        let gameID = UUID()
        let deletedID = UUID()

        // Write library.json
        let manifestJSON = """
        {
          "schema_version": 1,
          "library_id": "\(UUID().uuidString)",
          "revision_id": "\(UUID().uuidString)",
          "parents": [],
          "definitions": {
            "name": "Vova's Steam Library",
            "default_status": "backlog",
            "statuses": [
              {"key": "playing", "label": "Playing", "recommendation_eligible": true},
              {"key": "backlog", "label": "Backlog", "recommendation_eligible": true}
            ],
            "collections": [
              {"id": "\(colID.uuidString)", "name": "Deck Gems", "archived": false},
              {"id": "\(UUID().uuidString)", "name": "Old Archive", "archived": true}
            ]
          }
        }
        """
        try manifestJSON.write(to: sourceLib.appendingPathComponent("library.json"), atomically: true, encoding: .utf8)

        // Write cover bytes
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: mediaDir.appendingPathComponent("cover1.jpg"))

        // Write live game record
        let liveGameJSON = """
        {
          "schema_version": 1,
          "game_id": "\(gameID.uuidString)",
          "revision_id": "\(UUID().uuidString)",
          "parents": [],
          "deleted": false,
          "game": {
            "title": "Celeste",
            "steam": {
              "app_id": 504230,
              "description": "Climb Celeste Mountain.",
              "playtime_minutes": 480,
              "owned": true,
              "platform_minutes": {"deck": 480},
              "metadata": {
                "genres": ["Action", "Indie"],
                "tags": ["Precision Platformer"],
                "cover": "media/cover1.jpg"
              }
            },
            "personal": {
              "status": "playing",
              "rating": 10,
              "favorite": true,
              "hidden": false,
              "collections": ["\(colID.uuidString)"],
              "tags": ["Favorite"],
              "notes": "Chapter 7 B-Side next"
            }
          }
        }
        """
        try liveGameJSON.write(to: gamesDir.appendingPathComponent("\(gameID.uuidString).json"), atomically: true, encoding: .utf8)

        // Write tombstone record
        let deletedGameJSON = """
        {
          "schema_version": 1,
          "game_id": "\(deletedID.uuidString)",
          "revision_id": "\(UUID().uuidString)",
          "parents": [],
          "deleted": true,
          "game": {
            "title": "Removed Game",
            "steam": null,
            "personal": {"status": "backlog", "rating": null, "favorite": false, "tags": [], "notes": ""}
          }
        }
        """
        try deletedGameJSON.write(to: gamesDir.appendingPathComponent("\(deletedID.uuidString).json"), atomically: true, encoding: .utf8)

        let db = try LibraryDatabase(path: ":memory:")

        // First import
        let first = try LegacyLibraryImporter.importLibrary(
            from: sourceLib,
            into: db,
            coversDirectory: coversDest,
            replaceExistingSample: true
        )
        #expect(first.libraryName == "Vova's Steam Library")
        #expect(first.importedCount == 1)
        #expect(first.updatedCount == 0)
        #expect(first.skippedTombstones == 1)
        #expect(first.copiedCovers == 1)
        #expect(first.warnings.isEmpty)

        let snap = try db.loadSnapshot()
        #expect(snap.definitions.collections.map(\.name) == ["Deck Gems"])
        let celeste = try #require(snap.games.first)
        #expect(celeste.title == "Celeste")
        #expect(celeste.personal.notes == "Chapter 7 B-Side next")
        #expect(celeste.coverResource == "local:\(gameID.uuidString.lowercased()).jpg")

        // Second import must update, never duplicate
        let second = try LegacyLibraryImporter.importLibrary(
            from: sourceLib,
            into: db,
            coversDirectory: coversDest,
            replaceExistingSample: false
        )
        #expect(second.importedCount == 0)
        #expect(second.updatedCount == 1)
        #expect(second.copiedCovers == 0)
        #expect(try db.loadSnapshot().games.count == 1)
    }

    @Test("Exporter produces valid JSON and readable Markdown")
    func exportFormats() throws {
        let demo = try DemoLibrary.load()
        let jsonData = try LibraryExporter.exportJSON(definitions: demo.definitions, games: demo.games)
        let decoded = try JSONDecoder.iso8601.decode(LibraryExporter.JSONExportPayload.self, from: jsonData)
        #expect(decoded.games.count == demo.games.count)

        let md = LibraryExporter.exportMarkdown(definitions: demo.definitions, games: demo.games)
        #expect(md.contains("# Sample Library"))
        #expect(md.contains("**Hades**"))
        #expect(md.contains("## Wishlist"))
    }

    @Test("Clearing sample library stays empty and initialized across reopen")
    func clearLibraryStaysInitialized() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gs-clear-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("library.sqlite")
        let demo = try DemoLibrary.load()
        do {
            let db = try LibraryDatabase(path: dbURL.path)
            try db.replaceLibrary(definitions: demo.definitions, games: demo.games, markPersonalDirty: false)
            let clean = LibraryDefinitions(name: "My Library", statuses: StatusDefinition.defaults, collections: [], devices: GamingDevice.defaults)
            try db.replaceLibrary(definitions: clean, games: [], markPersonalDirty: false)
        }

        let reopened = try LibraryDatabase(path: dbURL.path)
        let snap = try reopened.loadSnapshot()
        #expect(!snap.isEmpty)
        #expect(snap.games.isEmpty)
        #expect(snap.definitions.name == "My Library")
        #expect(snap.definitions.statuses.count == 6)
        #expect(snap.definitions.devices.count == 4)
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
