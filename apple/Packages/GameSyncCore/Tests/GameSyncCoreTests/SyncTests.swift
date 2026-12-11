import Foundation
import Testing
@testable import GameSyncCore

@Suite("iCloud Sync Merge and Conflicts")
struct SyncTests {
    @Test("Three-way merge auto-applies non-overlapping edits on different fields")
    func nonOverlappingEditsMergeCleanly() {
        let defs = LibraryDefinitions()
        let base = PersonalData(statusID: "backlog", rating: 6, favorite: false, notes: "Start", activeDeviceID: "steam-deck")

        var local = base
        local.rating = 10 // Mac changed rating

        var remote = base
        remote.statusID = "playing" // iPhone changed status
        remote.activeDeviceID = "switch-2"

        let result = SyncConflictEngine.merge(
            gameID: UUID(),
            gameTitle: "Hades",
            local: local,
            remote: remote,
            baseline: base,
            definitions: defs
        )

        #expect(result.conflicts.isEmpty)
        #expect(result.changedLocally == true)
        #expect(result.merged.rating == 10)
        #expect(result.merged.statusID == "playing")
        #expect(result.merged.activeDeviceID == "switch-2")
    }

    @Test("Concurrent edits on the same field preserve local value and emit a conflict")
    func concurrentSameFieldEmitsConflict() throws {
        let defs = LibraryDefinitions()
        let base = PersonalData(statusID: "backlog", tags: ["Action"], notes: "Original note")

        var local = base
        local.statusID = "playing"
        local.notes = "Playing on Mac"
        local.tags = ["Action", "Cozy"]

        var remote = base
        remote.statusID = "completed"
        remote.notes = "Finished on iPhone"
        remote.tags = ["Action", "Handheld"]

        let result = SyncConflictEngine.merge(
            gameID: UUID(),
            gameTitle: "Stardew Valley",
            local: local,
            remote: remote,
            baseline: base,
            definitions: defs
        )

        #expect(result.conflicts.count == 3)
        // Local values remain intact until user resolves.
        #expect(result.merged.statusID == "playing")
        #expect(result.merged.notes == "Playing on Mac")

        // Resolve notes with Keep Both.
        let notesConflict = try #require(result.conflicts.first { $0.field == .notes })
        #expect(notesConflict.field.supportsKeepBoth)
        let afterNotes = SyncConflictEngine.resolve(conflict: notesConflict, choice: .keepBoth, applyingTo: local)
        #expect(afterNotes.notes.contains("Playing on Mac"))
        #expect(afterNotes.notes.contains("Finished on iPhone"))

        // Resolve tags with Keep Both (unions without duplicates).
        let tagsConflict = try #require(result.conflicts.first { $0.field == .tags })
        let afterTags = SyncConflictEngine.resolve(conflict: tagsConflict, choice: .keepBoth, applyingTo: afterNotes)
        #expect(Set(afterTags.tags) == Set(["Action", "Cozy", "Handheld"]))

        // Resolve status with Use iCloud.
        let statusConflict = try #require(result.conflicts.first { $0.field == .status })
        let afterStatus = SyncConflictEngine.resolve(conflict: statusConflict, choice: .useRemote, applyingTo: afterTags)
        #expect(afterStatus.statusID == "completed")
    }

    @Test("SQLite v3 persists conflicts, baselines, and CKSyncEngine state blob across reopen")
    func sqliteSyncStatePersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gamesync-syncdb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("library.sqlite").path
        let demo = try DemoLibrary.load()
        let game = try #require(demo.games.first)

        let conflict = SyncConflict(
            gameID: game.id,
            gameTitle: game.title,
            field: .rating,
            localSummary: "5 / 5",
            remoteSummary: "4 / 5",
            remotePersonal: PersonalData(rating: 8)
        )

        do {
            let db = try LibraryDatabase(path: dbPath)
            _ = try db.seedIfEmpty(definitions: demo.definitions, games: demo.games)
            try db.markGamesSynced([game])
            try db.upsertConflicts([conflict])
            try db.saveSyncEngineStateData(Data([1, 2, 3, 4]))
        }

        let reopened = try LibraryDatabase(path: dbPath)
        #expect(try reopened.loadSyncBaseline(gameID: game.id) == game.personal)
        #expect(try reopened.loadConflicts().count == 1)
        #expect(try reopened.loadSyncEngineStateData() == Data([1, 2, 3, 4]))

        try reopened.deleteConflict(id: conflict.id)
        #expect(try reopened.loadConflicts().isEmpty)
    }

    @Test("Indexing games by sync key deduplicates colliding Steam App IDs without crashing")
    func indexGamesBySyncKeyHandlesDuplicateSteamIDs() throws {
        let nonSteam = Game(
            title: "DOOM Eternal (PS5)",
            summary: "",
            personal: PersonalData(
                platformCopies: [
                    .ps5: PlatformCopy(state: .owned, source: .psnImport),
                    .steam: PlatformCopy(state: .available, source: .manual)
                ]
            ),
            steam: SteamMetadata(appID: 782330, playtimeMinutes: 0)
        )
        let steamOwned = Game(
            title: "DOOM Eternal",
            summary: "",
            personal: PersonalData(
                platformCopies: [.steam: PlatformCopy(state: .owned, source: .steamSync)]
            ),
            steam: SteamMetadata(appID: 782330, playtimeMinutes: 420)
        )

        let indexed = SyncConflictEngine.indexGamesBySyncKey([nonSteam, steamOwned])
        #expect(indexed.count == 1)
        let winner = try #require(indexed["steam:782330"])
        #expect(winner.id == steamOwned.id)
    }

    @Test("Cloud record system fields persist and advancing sync baseline prevents resolved conflict loops")
    func systemFieldsAndBaselinePreventConflictLoop() throws {
        let dbPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gs-sysfields-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: dbPath) }

        let db = try LibraryDatabase(path: dbPath)
        let dummyFields = Data([0x62, 0x70, 0x6C, 0x69, 0x73, 0x74])
        try db.saveCloudRecordSystemFields(dummyFields, recordName: "definitions")
        #expect(try db.loadCloudRecordSystemFields(recordName: "definitions") == dummyFields)

        let gameID = UUID()
        let remote = PersonalData(platformCopies: [.nintendoSwitch: PlatformCopy(state: .owned, source: .switchImport)])
        let local = PersonalData(platformCopies: [
            .steam: PlatformCopy(state: .available, source: .manual),
            .nintendoSwitch: PlatformCopy(state: .owned, source: .switchImport),
            .ps5: PlatformCopy(state: .owned, source: .psnImport)
        ])

        // Before resolution (no baseline), merge surfaces a platforms conflict.
        let initial = SyncConflictEngine.merge(
            gameID: gameID,
            gameTitle: "Overwatch 2",
            local: local,
            remote: remote,
            baseline: nil,
            definitions: LibraryDefinitions()
        )
        #expect(initial.conflicts.count == 1)

        // After resolving and advancing baseline to the reviewed remote state, re-merging emits zero conflicts.
        let conflict = try #require(initial.conflicts.first)
        let resolved = SyncConflictEngine.resolve(conflict: conflict, choice: .keepBoth, applyingTo: local)
        try db.upsertGame(Game(id: gameID, title: "Overwatch 2", summary: "", personal: resolved))
        try db.saveSyncBaseline(remote, gameID: gameID)
        let savedBaseline = try db.loadSyncBaseline(gameID: gameID)
        let afterResolve = SyncConflictEngine.merge(
            gameID: gameID,
            gameTitle: "Overwatch 2",
            local: resolved,
            remote: remote,
            baseline: savedBaseline,
            definitions: LibraryDefinitions()
        )
        #expect(afterResolve.conflicts.isEmpty)
        #expect(afterResolve.merged.platformCopies[.ps5]?.state == .owned)
        #expect(afterResolve.merged.platformCopies[.nintendoSwitch]?.state == .owned)
    }
}
