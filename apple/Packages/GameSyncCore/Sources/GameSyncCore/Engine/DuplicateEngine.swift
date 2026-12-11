import Foundation

public enum DuplicateReason: String, Hashable, Sendable {
    case sameSteamAppID
    case exactTitle
    case editionVariant

    public var label: String {
        switch self {
        case .sameSteamAppID: "Same Steam ID"
        case .exactTitle: "Exact title"
        case .editionVariant: "Edition variant"
        }
    }
}

public struct DuplicateGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let reason: DuplicateReason
    public let games: [Game]

    public init(id: String, reason: DuplicateReason, games: [Game]) {
        self.id = id
        self.reason = reason
        self.games = games
    }

    public var recommendedPrimaryID: UUID {
        games.first?.id ?? UUID()
    }
}

public struct DuplicateMergeOutcome: Hashable, Sendable {
    public let mergedGame: Game
    public let removedGameIDs: [UUID]
    public let discardedSteamAppIDs: Set<Int>

    public init(mergedGame: Game, removedGameIDs: [UUID], discardedSteamAppIDs: Set<Int>) {
        self.mergedGame = mergedGame
        self.removedGameIDs = removedGameIDs
        self.discardedSteamAppIDs = discardedSteamAppIDs
    }
}

/// Pure duplicate detector and safe non-destructive merger for cross-platform game libraries.
public enum LibraryDuplicateEngine {
    /// Finds duplicate clusters across non-hidden games using Steam App ID, normalized exact title,
    /// and edition-stripped relaxed title (e.g. "DOOM Eternal" + "DOOM® Eternal Deluxe Edition",
    /// "ACE COMBAT 7: SKIES UNKNOWN" + "ACE COMBAT™7: SKIES UNKNOWN").
    public static func findDuplicates(
        in games: [Game],
        dismissedKeys: Set<String> = []
    ) -> [DuplicateGroup] {
        let candidates = games.filter { !$0.personal.hidden }
        guard candidates.count >= 2 else { return [] }

        var parent = Array(0..<candidates.count)
        var pairReasons: [Int: DuplicateReason] = [:]

        func find(_ i: Int) -> Int {
            var root = i
            while parent[root] != root {
                root = parent[root]
            }
            var node = i
            while parent[node] != root {
                let next = parent[node]
                parent[node] = root
                node = next
            }
            return root
        }

        func union(_ a: Int, _ b: Int, reason: DuplicateReason) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb {
                parent[rb] = ra
                if let existing = pairReasons[ra] {
                    pairReasons[ra] = strongerReason(existing, reason)
                } else {
                    pairReasons[ra] = reason
                }
                if let other = pairReasons[rb] {
                    pairReasons[ra] = strongerReason(pairReasons[ra] ?? reason, other)
                }
            } else {
                pairReasons[ra] = strongerReason(pairReasons[ra] ?? reason, reason)
            }
        }

        var firstBySteamID: [Int: Int] = [:]
        var firstByStrictKey: [String: Int] = [:]
        var firstByRelaxedKey: [String: Int] = [:]

        for (index, game) in candidates.enumerated() {
            if let appID = game.steam?.appID {
                if let prev = firstBySteamID[appID] {
                    union(prev, index, reason: .sameSteamAppID)
                } else {
                    firstBySteamID[appID] = index
                }
            }

            if !game.hasPlaceholderTitle {
                let strict = TitleNormalizer.strictKey(for: game.title)
                if !strict.isEmpty {
                    if let prev = firstByStrictKey[strict] {
                        union(prev, index, reason: .exactTitle)
                    } else {
                        firstByStrictKey[strict] = index
                    }
                }

                let relaxed = TitleNormalizer.relaxedKey(for: game.title)
                if !relaxed.isEmpty {
                    if let prev = firstByRelaxedKey[relaxed] {
                        let sameStrict = !strict.isEmpty && strict == TitleNormalizer.strictKey(for: candidates[prev].title)
                        union(prev, index, reason: sameStrict ? .exactTitle : .editionVariant)
                    } else {
                        firstByRelaxedKey[relaxed] = index
                    }
                }
            }
        }

        var buckets: [Int: [Game]] = [:]
        for (index, game) in candidates.enumerated() {
            buckets[find(index), default: []].append(game)
        }

        var groups: [DuplicateGroup] = []
        for (root, members) in buckets where members.count >= 2 {
            let sortedMembers = members.sorted(by: comparePrimaryPreference)
            let groupKey = stableGroupKey(for: sortedMembers)
            if dismissedKeys.contains(groupKey) { continue }
            let reason = pairReasons[root] ?? .exactTitle
            groups.append(DuplicateGroup(id: groupKey, reason: reason, games: sortedMembers))
        }

        return groups.sorted { lhs, rhs in
            let lTitle = lhs.games.first?.title ?? ""
            let rTitle = rhs.games.first?.title ?? ""
            return lTitle.localizedStandardCompare(rTitle) == .orderedAscending
        }
    }

    /// Merges one or more duplicate entries into `primary`, preserving all platform ownership,
    /// devices, collections, tags, notes, rating, playtime, Steam metadata, cover, and About details.
    public static func merge(primary: Game, duplicates: [Game]) -> DuplicateMergeOutcome {
        var result = primary
        var removedIDs: [UUID] = []
        var discardedSteamIDs: Set<Int> = []

        for dup in duplicates where dup.id != primary.id {
            removedIDs.append(dup.id)

            // 1. Platforms: union all platforms; `.owned` always wins over `.available`.
            for platform in StorePlatform.allCases {
                let lhs = result.platformCopy(for: platform)
                let rhs = dup.platformCopy(for: platform)
                guard lhs != nil || rhs != nil else { continue }
                if let mergedCopy = mergePlatformCopy(lhs, rhs) {
                    result.personal.platformCopies[platform] = mergedCopy
                }
            }

            // 2. Devices: union installed/ready devices, preserve active device.
            for deviceID in dup.personal.installedDeviceIDs where !result.personal.installedDeviceIDs.contains(deviceID) {
                result.personal.installedDeviceIDs.append(deviceID)
            }
            if result.personal.activeDeviceID == nil {
                result.personal.activeDeviceID = dup.personal.activeDeviceID
            }

            // 3. Personal status: upgrade from backlog/wishlist if duplicate has an active status.
            if statusPriority(dup.personal.statusID) > statusPriority(result.personal.statusID) {
                result.personal.statusID = dup.personal.statusID
            }

            // 4. Personal rating, favorite, tags, collections, notes, playtime, overrides.
            if result.personal.rating == nil {
                result.personal.rating = dup.personal.rating
            }
            result.personal.favorite = result.personal.favorite || dup.personal.favorite
            for tag in dup.personal.tags {
                let exists = result.personal.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
                if !exists {
                    result.personal.tags.append(tag)
                }
            }
            for colID in dup.personal.collectionIDs where !result.personal.collectionIDs.contains(colID) {
                result.personal.collectionIDs.append(colID)
            }
            let dupNotes = dup.personal.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            let resNotes = result.personal.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if resNotes.isEmpty && !dupNotes.isEmpty {
                result.personal.notes = dup.personal.notes
            } else if !dupNotes.isEmpty && dupNotes != resNotes && !resNotes.contains(dupNotes) {
                result.personal.notes = result.personal.notes + "\n\n" + dupNotes
            }
            if let dupManual = dup.personal.manualPlaytimeMinutes, dupManual > 0 {
                result.personal.manualPlaytimeMinutes = (result.personal.manualPlaytimeMinutes ?? 0) + dupManual
            }
            if result.personal.setupPreference == nil {
                result.personal.setupPreference = dup.personal.setupPreference
            }
            if result.personal.playNowOverride == nil {
                result.personal.playNowOverride = dup.personal.playNowOverride
            }

            // 5. Steam metadata: keep the copy with real Steam playtime/ownership; record any distinct discarded AppID.
            if let dupSteam = dup.steam {
                if let resSteam = result.steam {
                    if dupSteam.appID != resSteam.appID {
                        if dupSteam.playtimeMinutes > resSteam.playtimeMinutes && result.platformAccess(for: .steam) != .owned {
                            discardedSteamIDs.insert(resSteam.appID)
                            result.steam = dupSteam
                        } else {
                            discardedSteamIDs.insert(dupSteam.appID)
                        }
                    } else if dupSteam.playtimeMinutes > resSteam.playtimeMinutes {
                        result.steam = dupSteam
                    }
                } else {
                    result.steam = dupSteam
                }
            }

            // 6. Cover, summary, About, Play now profile, Best on.
            if result.coverResource == nil {
                result.coverResource = dup.coverResource
            }
            if result.summary.isEmpty && !dup.summary.isEmpty {
                result.summary = dup.summary
            }
            if result.about == nil || (!result.effectiveAbout.hasRichMedia && dup.effectiveAbout.hasRichMedia) {
                result.about = dup.about
            }
            if result.playNowProfile == nil {
                result.playNowProfile = dup.playNowProfile
            }
            if result.bestOn == nil {
                result.bestOn = dup.bestOn
            }
        }

        // If the merged game is owned on any platform, clear stale wishlist status/state.
        if !result.ownedPlatforms.isEmpty {
            result.steam?.wishlist = nil
            if result.personal.statusID == "wishlist" {
                result.personal.statusID = "backlog"
            }
        }

        if let keptAppID = result.steam?.appID {
            discardedSteamIDs.remove(keptAppID)
        }

        return DuplicateMergeOutcome(
            mergedGame: result,
            removedGameIDs: removedIDs,
            discardedSteamAppIDs: discardedSteamIDs
        )
    }

    /// Stable, order-independent key for a duplicate group so "Keep Separate" stays valid across launches.
    public static func stableGroupKey(for games: [Game]) -> String {
        let ids = games.map { $0.id.uuidString.lowercased() }.sorted()
        return "dup:" + ids.joined(separator: "|")
    }

    private static func strongerReason(_ lhs: DuplicateReason, _ rhs: DuplicateReason) -> DuplicateReason {
        func rank(_ r: DuplicateReason) -> Int {
            switch r {
            case .sameSteamAppID: 3
            case .exactTitle: 2
            case .editionVariant: 1
            }
        }
        return rank(lhs) >= rank(rhs) ? lhs : rhs
    }

    private static func comparePrimaryPreference(_ lhs: Game, _ rhs: Game) -> Bool {
        // 1. Prefer owned over wishlist-only.
        let lOwned = !lhs.ownedPlatforms.isEmpty && !lhs.isWishlisted
        let rOwned = !rhs.ownedPlatforms.isEmpty && !rhs.isWishlisted
        if lOwned != rOwned { return lOwned }

        // 2. Prefer cleaner title (no ™/® symbols and no edition suffix).
        let lClean = isCleanCanonicalTitle(lhs.title)
        let rClean = isCleanCanonicalTitle(rhs.title)
        if lClean != rClean { return lClean }

        // 3. Prefer entries with a cover.
        let lCover = lhs.coverResource != nil
        let rCover = rhs.coverResource != nil
        if lCover != rCover { return lCover }

        // 4. Prefer richer personal data or higher playtime.
        if lhs.playtimeMinutes != rhs.playtimeMinutes {
            return lhs.playtimeMinutes > rhs.playtimeMinutes
        }
        if lhs.title.count != rhs.title.count {
            return lhs.title.count < rhs.title.count
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func isCleanCanonicalTitle(_ title: String) -> Bool {
        if title.contains("™") || title.contains("®") || title.contains("©") {
            return false
        }
        return TitleNormalizer.strictKey(for: title) == TitleNormalizer.relaxedKey(for: title)
    }

    private static func statusPriority(_ statusID: String) -> Int {
        switch statusID {
        case "playing": 5
        case "completed": 4
        case "paused": 3
        case "dropped": 2
        case "backlog": 1
        case "wishlist": 0
        default: 1
        }
    }

    private static func mergePlatformCopy(_ lhs: PlatformCopy?, _ rhs: PlatformCopy?) -> PlatformCopy? {
        switch (lhs, rhs) {
        case (let a?, nil): return a
        case (nil, let b?): return b
        case (nil, nil): return nil
        case (let a?, let b?):
            let state: PlatformAccessState = (a.state == .owned || b.state == .owned) ? .owned : .available
            let playtime: Int? = {
                switch (a.playtimeMinutes, b.playtimeMinutes) {
                case (let x?, let y?): max(x, y)
                case (let x?, nil): x
                case (nil, let y?): y
                case (nil, nil): nil
                }
            }()
            return PlatformCopy(
                state: state,
                format: a.format ?? b.format,
                source: a.source == .manual ? b.source : a.source,
                externalID: a.externalID ?? b.externalID,
                playtimeMinutes: playtime
            )
        }
    }
}
