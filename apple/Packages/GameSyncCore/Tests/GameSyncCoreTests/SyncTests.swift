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
}
