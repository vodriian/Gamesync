import CloudKit
import Foundation
import Security

public enum CloudSyncAvailability: Equatable, Sendable {
    case available(containerID: String)
    case unsignedLocalBuild
    case disabledByUser
    case unavailable(reason: String)

    public var isLive: Bool {
        if case .available = self { return true }
        return false
    }

    public var statusLabel: String {
        switch self {
        case .available:
            "Active"
        case .unsignedLocalBuild:
            "Requires Apple Developer signing"
        case .disabledByUser:
            "Paused"
        case .unavailable(let reason):
            reason
        }
    }
}

public struct CloudSyncUpdate: Sendable {
    public let syncedAt: Date
    public let appliedRemoteGames: Int
    public let newConflicts: Int
    public let errorMessage: String?

    public init(syncedAt: Date = Date(), appliedRemoteGames: Int = 0, newConflicts: Int = 0, errorMessage: String? = nil) {
        self.syncedAt = syncedAt
        self.appliedRemoteGames = appliedRemoteGames
        self.newConflicts = newConflicts
        self.errorMessage = errorMessage
    }
}

/// Checks whether the running binary carries CloudKit entitlements before touching `CKContainer`.
/// Prevents Obj-C NSExceptions on locally ad-hoc signed builds without an Apple Developer Team.
public enum CloudKitEntitlementChecker {
    public static func containerIdentifier() -> String? {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        guard let value = SecTaskCopyValueForEntitlement(
            task,
            "com.apple.developer.icloud-container-identifiers" as CFString,
            nil
        ) else {
            return nil
        }
        if let containers = value as? [String], let first = containers.first, !first.isEmpty {
            return first
        }
        return nil
        #else
        if let containerID = Bundle.main.object(forInfoDictionaryKey: "GameSyncICloudContainerID") as? String,
           !containerID.isEmpty {
            return containerID
        }
        return nil
        #endif
    }
}

/// Coordinates private-database CloudKit sync via Apple's `CKSyncEngine`.
/// Syncs ONLY personal game data, AI profiles, and library definitions — never Steam metadata or covers.
public final class CloudKitSyncCoordinator: NSObject, @unchecked Sendable {
    public static let zoneID = CKRecordZone.ID(zoneName: "GameSyncPersonalZone", ownerName: CKCurrentUserDefaultName)
    public static let gameRecordType = "PersonalGame"
    public static let definitionsRecordType = "LibraryDefinitions"

    private let databasePath: String
    private let onUpdate: @Sendable (CloudSyncUpdate) -> Void
    private var syncEngine: CKSyncEngine?

    public private(set) var availability: CloudSyncAvailability = .unsignedLocalBuild

    public init(databasePath: String, onUpdate: @escaping @Sendable (CloudSyncUpdate) -> Void) {
        self.databasePath = databasePath
        self.onUpdate = onUpdate
        super.init()
    }

    public func start(enabled: Bool) {
        guard enabled else {
            syncEngine = nil
            availability = .disabledByUser
            return
        }

        guard let containerID = CloudKitEntitlementChecker.containerIdentifier() else {
            syncEngine = nil
            availability = .unsignedLocalBuild
            return
        }

        let container = CKContainer(identifier: containerID)
        let savedState: CKSyncEngine.State.Serialization? = {
            guard let db = try? LibraryDatabase(path: databasePath),
                  let data = try? db.loadSyncEngineStateData() else { return nil }
            return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        }()

        let config = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: savedState,
            delegate: self
        )
        let engine = CKSyncEngine(config)
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
        self.syncEngine = engine
        self.availability = .available(containerID: containerID)
    }

    public func stop() {
        syncEngine = nil
        availability = .disabledByUser
    }

    public func schedulePushForDirtyRecords() {
        guard let engine = syncEngine,
              let db = try? LibraryDatabase(path: databasePath),
              let dirty = try? db.dirtyPersonalGames() else { return }

        var seenKeys = Set<String>()
        var pending: [CKSyncEngine.PendingRecordZoneChange] = []
        for game in dirty {
            let key = SyncConflictEngine.syncTargetKey(for: game)
            if seenKeys.insert(key).inserted {
                pending.append(.saveRecord(CKRecord.ID(recordName: key, zoneID: Self.zoneID)))
            }
        }
        pending.append(.saveRecord(CKRecord.ID(recordName: "definitions", zoneID: Self.zoneID)))
        engine.state.add(pendingRecordZoneChanges: pending)
    }

    public func syncNow() async {
        guard let engine = syncEngine else { return }
        schedulePushForDirtyRecords()
        do {
            try await engine.fetchChanges()
            do {
                try await engine.sendChanges()
            } catch let ckError as CKError where ckError.code == .partialFailure && !engine.state.pendingRecordZoneChanges.isEmpty {
                // First pass captured serverRecord system fields (etags) for pre-existing records; retry once to update cleanly.
                try await engine.sendChanges()
            }
            onUpdate(CloudSyncUpdate(syncedAt: Date()))
        } catch {
            onUpdate(CloudSyncUpdate(syncedAt: Date(), errorMessage: error.localizedDescription))
        }
    }
}

extension CloudKitSyncCoordinator: CKSyncEngineDelegate {
    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) {
        switch event {
        case .stateUpdate(let update):
            if let data = try? JSONEncoder().encode(update.stateSerialization),
               let db = try? LibraryDatabase(path: databasePath) {
                try? db.saveSyncEngineStateData(data)
            }

        case .fetchedRecordZoneChanges(let fetched):
            applyFetchedChanges(fetched.modifications.map(\.record))

        case .sentRecordZoneChanges(let sent):
            handleSentChanges(sent)

        case .accountChange(let change):
            if case .signOut = change.changeType,
               let db = try? LibraryDatabase(path: databasePath) {
                try? db.clearSyncEngineState()
            }

        default:
            break
        }
    }

    public func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard let db = try? LibraryDatabase(path: databasePath),
              let snapshot = try? db.loadSnapshot() else {
            return nil
        }

        let scope = context.options.scope
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !pending.isEmpty else { return nil }

        let gamesByKey = SyncConflictEngine.indexGamesBySyncKey(snapshot.games)
        var systemFieldsByName: [String: Data] = [:]
        for change in pending {
            if case .saveRecord(let recordID) = change,
               let data = try? db.loadCloudRecordSystemFields(recordName: recordID.recordName) {
                systemFieldsByName[recordID.recordName] = data
            }
        }
        let cachedSystemFields = systemFieldsByName

        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { recordID in
            if recordID.recordName == "definitions" {
                let record = Self.makeRecord(
                    recordType: Self.definitionsRecordType,
                    recordID: recordID,
                    systemFieldsData: cachedSystemFields[recordID.recordName]
                )
                if let data = try? JSONEncoder().encode(snapshot.definitions) {
                    record["payload"] = data as CKRecordValue
                }
                return record
            }

            guard let game = gamesByKey[recordID.recordName] else { return nil }
            let record = Self.makeRecord(
                recordType: Self.gameRecordType,
                recordID: recordID,
                systemFieldsData: cachedSystemFields[recordID.recordName]
            )
            record["title"] = game.title as CKRecordValue
            record["gameID"] = game.id.uuidString as CKRecordValue
            if let personalData = try? JSONEncoder().encode(game.personal) {
                record["personal"] = personalData as CKRecordValue
            }
            if let aiProfile = game.playNowProfile,
               let aiData = try? JSONEncoder().encode(aiProfile) {
                record["aiProfile"] = aiData as CKRecordValue
            }
            return record
        }
    }

    // MARK: - CloudKit record system fields (preserves server etags so updates never fail as duplicate inserts)

    private static func makeRecord(recordType: String, recordID: CKRecord.ID, systemFieldsData: Data?) -> CKRecord {
        if let systemFieldsData,
           let restored = Self.decodeRecord(from: systemFieldsData),
           restored.recordID == recordID,
           restored.recordType == recordType {
            return restored
        }
        return CKRecord(recordType: recordType, recordID: recordID)
    }

    private static func encodeSystemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    private static func decodeRecord(from data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = true
        let record = CKRecord(coder: unarchiver)
        unarchiver.finishDecoding()
        return record
    }

    // MARK: - Merge incoming CloudKit records into SQLite

    private func applyFetchedChanges(_ records: [CKRecord], fromServerConflict: Bool = false) {
        guard !records.isEmpty,
              let db = try? LibraryDatabase(path: databasePath),
              var snapshot = try? db.loadSnapshot() else { return }

        var applied = 0
        var allNewConflicts: [SyncConflict] = []
        var requeueRecordIDs: [CKRecord.ID] = []
        var gamesByKey = SyncConflictEngine.indexGamesBySyncKey(snapshot.games)

        for record in records {
            // Always capture the server's latest system fields (etag) so subsequent saves update cleanly.
            try? db.saveCloudRecordSystemFields(
                Self.encodeSystemFields(of: record),
                recordName: record.recordID.recordName
            )

            if record.recordType == Self.definitionsRecordType,
               let data = record["payload"] as? Data,
               let remoteDefs = try? JSONDecoder().decode(LibraryDefinitions.self, from: data) {
                if fromServerConflict {
                    let mergedDefs = Self.mergeDefinitions(local: snapshot.definitions, remote: remoteDefs)
                    try? db.saveDefinitions(mergedDefs)
                    snapshot = (try? db.loadSnapshot()) ?? snapshot
                    if mergedDefs != remoteDefs {
                        requeueRecordIDs.append(record.recordID)
                    }
                } else {
                    try? db.saveDefinitions(remoteDefs)
                    snapshot = (try? db.loadSnapshot()) ?? snapshot
                }
                continue
            }

            guard record.recordType == Self.gameRecordType,
                  let personalData = record["personal"] as? Data,
                  let remotePersonal = try? JSONDecoder().decode(PersonalData.self, from: personalData) else {
                continue
            }

            let remoteAI: PlayNowProfile? = (record["aiProfile"] as? Data).flatMap {
                try? JSONDecoder().decode(PlayNowProfile.self, from: $0)
            }

            if var localGame = gamesByKey[record.recordID.recordName] {
                let baseline = try? db.loadSyncBaseline(gameID: localGame.id)
                let merge = SyncConflictEngine.merge(
                    gameID: localGame.id,
                    gameTitle: localGame.title,
                    local: localGame.personal,
                    remote: remotePersonal,
                    baseline: baseline,
                    definitions: snapshot.definitions
                )

                localGame.personal = merge.merged
                if localGame.playNowProfile == nil, let remoteAI {
                    localGame.playNowProfile = remoteAI
                }

                if merge.conflicts.isEmpty {
                    let needsPush = (localGame.personal != remotePersonal)
                    try? db.upsertGame(localGame, markPersonalDirty: needsPush)
                    if needsPush {
                        try? db.saveSyncBaseline(remotePersonal, gameID: localGame.id)
                        requeueRecordIDs.append(record.recordID)
                    } else {
                        try? db.markGamesSynced([localGame])
                    }
                } else {
                    try? db.upsertGame(localGame, markPersonalDirty: true)
                    allNewConflicts.append(contentsOf: merge.conflicts)
                }
                gamesByKey[record.recordID.recordName] = localGame
                applied += 1
            } else if record.recordID.recordName.hasPrefix("game:") {
                // Sync manual games created on another Apple device directly.
                let title = (record["title"] as? String) ?? "Synced Game"
                let uuid = (record["gameID"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
                let created = Game(
                    id: uuid,
                    title: title,
                    summary: "",
                    personal: remotePersonal,
                    playNowProfile: remoteAI
                )
                try? db.upsertGame(created, markPersonalDirty: false)
                try? db.markGamesSynced([created])
                gamesByKey[record.recordID.recordName] = created
                applied += 1
            }
        }

        if !allNewConflicts.isEmpty {
            try? db.upsertConflicts(allNewConflicts)
        }

        if !requeueRecordIDs.isEmpty, let engine = syncEngine {
            engine.state.add(pendingRecordZoneChanges: requeueRecordIDs.map { .saveRecord($0) })
        }

        onUpdate(CloudSyncUpdate(syncedAt: Date(), appliedRemoteGames: applied, newConflicts: allNewConflicts.count))
    }

    private static func mergeDefinitions(local: LibraryDefinitions, remote: LibraryDefinitions) -> LibraryDefinitions {
        var merged = local
        for collection in remote.collections where !merged.collections.contains(where: { $0.id == collection.id }) {
            merged.collections.append(collection)
        }
        for device in remote.devices where !merged.devices.contains(where: { $0.id == device.id }) {
            merged.devices.append(device)
        }
        merged.deletedSteamAppIDs.formUnion(remote.deletedSteamAppIDs)
        return merged
    }

    private func handleSentChanges(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) {
        guard let db = try? LibraryDatabase(path: databasePath),
              let snapshot = try? db.loadSnapshot() else { return }

        let gamesByKey = SyncConflictEngine.indexGamesBySyncKey(snapshot.games)

        // Persist updated server system fields (new etags) for every record that saved cleanly.
        for record in sent.savedRecords {
            try? db.saveCloudRecordSystemFields(
                Self.encodeSystemFields(of: record),
                recordName: record.recordID.recordName
            )
        }

        let savedGames = sent.savedRecords.compactMap { gamesByKey[$0.recordID.recordName] }
        if !savedGames.isEmpty {
            try? db.markGamesSynced(savedGames)
        }

        // Handle serverRecordChanged conflicts by saving the server record's etag and feeding it through our 3-way merger.
        var serverConflicts: [CKRecord] = []
        var retryFreshInsertIDs: [CKRecord.ID] = []
        for failure in sent.failedRecordSaves {
            if failure.error.code == .serverRecordChanged, let serverRecord = failure.error.serverRecord {
                serverConflicts.append(serverRecord)
            } else if failure.error.code == .unknownItem {
                try? db.deleteCloudRecordSystemFields(recordName: failure.record.recordID.recordName)
                retryFreshInsertIDs.append(failure.record.recordID)
            }
        }
        if !serverConflicts.isEmpty {
            applyFetchedChanges(serverConflicts, fromServerConflict: true)
        }
        if !retryFreshInsertIDs.isEmpty, let engine = syncEngine {
            engine.state.add(pendingRecordZoneChanges: retryFreshInsertIDs.map { .saveRecord($0) })
        }
    }
}
