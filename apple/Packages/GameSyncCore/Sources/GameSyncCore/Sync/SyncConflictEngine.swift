import Foundation

/// Human-readable personal fields tracked for field-level conflict detection.
public enum SyncField: String, CaseIterable, Hashable, Codable, Sendable {
    case status
    case rating
    case favorite
    case hidden
    case activeDevice
    case installedDevices
    case collections
    case tags
    case notes
    case setupPreference
    case playNowExcluded
    case playNowOverride
    case platforms
    case manualPlaytime

    public var label: String {
        switch self {
        case .status: "Status"
        case .rating: "Rating"
        case .favorite: "Favorite"
        case .hidden: "Hidden"
        case .activeDevice: "Playing on"
        case .installedDevices: "Ready on devices"
        case .collections: "Collections"
        case .tags: "Tags"
        case .notes: "Notes"
        case .setupPreference: "Best on preference"
        case .playNowExcluded: "Play now eligibility"
        case .playNowOverride: "Play now profile"
        case .platforms: "Platforms"
        case .manualPlaytime: "Playtime"
        }
    }

    public var supportsKeepBoth: Bool {
        self == .notes || self == .tags || self == .platforms
    }
}

public enum ConflictResolutionChoice: Hashable, Sendable {
    case keepLocal
    case useRemote
    case keepBoth
}

/// One unresolved concurrent edit on a single personal field.
/// Stores both human-readable descriptions and the full remote PersonalData snapshot
/// so resolving never loses user edits or requires raw JSON display.
public struct SyncConflict: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let gameID: UUID
    public let gameTitle: String
    public let field: SyncField
    public let localSummary: String
    public let remoteSummary: String
    public let remotePersonal: PersonalData
    public let detectedAt: Date

    public init(
        id: UUID = UUID(),
        gameID: UUID,
        gameTitle: String,
        field: SyncField,
        localSummary: String,
        remoteSummary: String,
        remotePersonal: PersonalData,
        detectedAt: Date = Date()
    ) {
        self.id = id
        self.gameID = gameID
        self.gameTitle = gameTitle
        self.field = field
        self.localSummary = localSummary
        self.remoteSummary = remoteSummary
        self.remotePersonal = remotePersonal
        self.detectedAt = detectedAt
    }
}

public struct PersonalMergeResult: Sendable {
    public let merged: PersonalData
    public let conflicts: [SyncConflict]
    public let changedLocally: Bool

    public init(merged: PersonalData, conflicts: [SyncConflict], changedLocally: Bool) {
        self.merged = merged
        self.conflicts = conflicts
        self.changedLocally = changedLocally
    }
}

/// Deterministic 3-way field-level merge for PersonalData.
/// Never silently discards concurrent edits on the same field.
public enum SyncConflictEngine {
    /// Stable cross-device key matching `plan/data-sync.md` (`steam:<appID>` or `game:<uuid>`).
    public static func syncTargetKey(for game: Game) -> String {
        if let appID = game.steam?.appID {
            return "steam:\(appID)"
        }
        return "game:\(game.id.uuidString.lowercased())"
    }

    /// Indexes games by `syncTargetKey` without crashing if two local entries share a Steam App ID.
    /// Prefers Steam-owned entries, then higher playtime / richer personal metadata.
    public static func indexGamesBySyncKey(_ games: [Game]) -> [String: Game] {
        var map: [String: Game] = [:]
        map.reserveCapacity(games.count)
        for game in games {
            let key = syncTargetKey(for: game)
            if let existing = map[key] {
                if shouldPrefer(game, over: existing) {
                    map[key] = game
                }
            } else {
                map[key] = game
            }
        }
        return map
    }

    private static func shouldPrefer(_ candidate: Game, over current: Game) -> Bool {
        let candidateOwnedSteam = candidate.platformAccess(for: .steam) == .owned
        let currentOwnedSteam = current.platformAccess(for: .steam) == .owned
        if candidateOwnedSteam != currentOwnedSteam {
            return candidateOwnedSteam
        }
        if candidate.playtimeMinutes != current.playtimeMinutes {
            return candidate.playtimeMinutes > current.playtimeMinutes
        }
        let candidateRichness = personalRichnessScore(candidate.personal)
        let currentRichness = personalRichnessScore(current.personal)
        if candidateRichness != currentRichness {
            return candidateRichness > currentRichness
        }
        return candidate.id.uuidString < current.id.uuidString
    }

    private static func personalRichnessScore(_ personal: PersonalData) -> Int {
        var score = 0
        if personal.rating != nil { score += 2 }
        if personal.favorite { score += 2 }
        if !personal.notes.isEmpty { score += 2 }
        if !personal.tags.isEmpty { score += 1 }
        if !personal.collectionIDs.isEmpty { score += 1 }
        if personal.statusID != "backlog" { score += 1 }
        return score
    }

    /// Merges `local` and `remote` against the last mutually synced `baseline`.
    /// - If only one side changed a field relative to `baseline`, that change wins cleanly.
    /// - If both sides changed the same field to different values (or `baseline` is nil and they differ),
    ///   the local value is kept in place and a `SyncConflict` is emitted for user review.
    public static func merge(
        gameID: UUID,
        gameTitle: String,
        local: PersonalData,
        remote: PersonalData,
        baseline: PersonalData?,
        definitions: LibraryDefinitions,
        now: Date = Date()
    ) -> PersonalMergeResult {
        var merged = local
        var conflicts: [SyncConflict] = []
        var changedLocally = false

        func mergeField<T: Equatable>(
            _ field: SyncField,
            keyPath: WritableKeyPath<PersonalData, T>,
            describe: (T) -> String
        ) {
            let localVal = local[keyPath: keyPath]
            let remoteVal = remote[keyPath: keyPath]
            guard localVal != remoteVal else { return }

            if let base = baseline {
                let baseVal = base[keyPath: keyPath]
                if localVal == baseVal {
                    // Only remote changed -> take remote silently.
                    merged[keyPath: keyPath] = remoteVal
                    changedLocally = true
                    return
                }
                if remoteVal == baseVal {
                    // Only local changed -> keep local silently.
                    return
                }
            }

            // Concurrent modification (or first join with differing values) -> preserve local and surface conflict.
            conflicts.append(
                SyncConflict(
                    gameID: gameID,
                    gameTitle: gameTitle,
                    field: field,
                    localSummary: describe(localVal),
                    remoteSummary: describe(remoteVal),
                    remotePersonal: remote,
                    detectedAt: now
                )
            )
        }

        mergeField(.status, keyPath: \.statusID) { id in
            definitions.status(for: id)?.name ?? id.capitalized
        }
        mergeField(.rating, keyPath: \.rating) { rating in
            guard let rating else { return "Unrated" }
            let stars = Double(rating) / 2.0
            return stars.formatted(.number.precision(.fractionLength(rating.isMultiple(of: 2) ? 0 : 1))) + " / 5"
        }
        mergeField(.favorite, keyPath: \.favorite) { $0 ? "Favorite" : "Not favorite" }
        mergeField(.hidden, keyPath: \.hidden) { $0 ? "Hidden" : "Visible" }
        mergeField(.activeDevice, keyPath: \.activeDeviceID) { id in
            guard let id else { return "None" }
            return definitions.device(for: id)?.name ?? id
        }
        mergeField(.installedDevices, keyPath: \.installedDeviceIDs) { ids in
            if ids.isEmpty { return "None" }
            return ids.map { definitions.device(for: $0)?.name ?? $0 }.joined(separator: ", ")
        }
        mergeField(.collections, keyPath: \.collectionIDs) { ids in
            if ids.isEmpty { return "No collections" }
            return ids.compactMap { definitions.collection(for: $0)?.name }.joined(separator: ", ")
        }
        mergeField(.tags, keyPath: \.tags) { tags in
            tags.isEmpty ? "No tags" : tags.joined(separator: ", ")
        }
        mergeField(.notes, keyPath: \.notes) { notes in
            let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return "Empty" }
            return trimmed.count > 90 ? String(trimmed.prefix(90)) + "…" : trimmed
        }
        mergeField(.setupPreference, keyPath: \.setupPreference) { pref in
            pref?.label ?? "Automatic"
        }
        mergeField(.playNowExcluded, keyPath: \.playNowExcluded) { $0 ? "Excluded" : "Eligible" }
        mergeField(.playNowOverride, keyPath: \.playNowOverride) { profile in
            guard let profile else { return "Estimate" }
            return "\(profile.minSessionMinutes)–\(profile.idealSessionMinutes)m · \(profile.cognitiveEffort.label) load"
        }
        mergeField(.platforms, keyPath: \.platformCopies) { copies in
            if copies.isEmpty { return "None" }
            return StorePlatform.allCases.compactMap { platform in
                guard let copy = copies[platform] else { return nil }
                return "\(platform.label): \(copy.state.label)"
            }.joined(separator: ", ")
        }
        mergeField(.manualPlaytime, keyPath: \.manualPlaytimeMinutes) { minutes in
            guard let minutes, minutes > 0 else { return "None" }
            return "\(minutes)m"
        }

        return PersonalMergeResult(merged: merged, conflicts: conflicts, changedLocally: changedLocally)
    }

    /// Applies the user's chosen conflict resolution to `local` and returns the updated `PersonalData`.
    public static func resolve(
        conflict: SyncConflict,
        choice: ConflictResolutionChoice,
        applyingTo local: PersonalData
    ) -> PersonalData {
        var result = local
        let remote = conflict.remotePersonal

        switch choice {
        case .keepLocal:
            return result

        case .useRemote:
            switch conflict.field {
            case .status: result.statusID = remote.statusID
            case .rating: result.rating = remote.rating
            case .favorite: result.favorite = remote.favorite
            case .hidden: result.hidden = remote.hidden
            case .activeDevice: result.activeDeviceID = remote.activeDeviceID
            case .installedDevices: result.installedDeviceIDs = remote.installedDeviceIDs
            case .collections: result.collectionIDs = remote.collectionIDs
            case .tags: result.tags = remote.tags
            case .notes: result.notes = remote.notes
            case .setupPreference: result.setupPreference = remote.setupPreference
            case .playNowExcluded: result.playNowExcluded = remote.playNowExcluded
            case .playNowOverride: result.playNowOverride = remote.playNowOverride
            case .platforms: result.platformCopies = remote.platformCopies
            case .manualPlaytime: result.manualPlaytimeMinutes = remote.manualPlaytimeMinutes
            }
            return result

        case .keepBoth:
            switch conflict.field {
            case .platforms:
                var combined = local.platformCopies
                for (platform, remoteCopy) in remote.platformCopies {
                    if let localCopy = combined[platform] {
                        if remoteCopy.state == .owned && localCopy.state != .owned {
                            combined[platform] = remoteCopy
                        }
                    } else {
                        combined[platform] = remoteCopy
                    }
                }
                result.platformCopies = combined
            case .notes:
                let lhs = local.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                let rhs = remote.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                if lhs.isEmpty {
                    result.notes = rhs
                } else if rhs.isEmpty || lhs == rhs {
                    result.notes = lhs
                } else {
                    result.notes = "\(lhs)\n\n---\n\n\(rhs)"
                }
            case .tags:
                var combined = local.tags
                for tag in remote.tags {
                    if !combined.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                        combined.append(tag)
                    }
                }
                result.tags = combined
            default:
                break
            }
            return result
        }
    }
}
