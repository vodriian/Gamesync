import Foundation

/// Pure library querying, sorting, grouping, and summary calculation.
public enum LibraryQuery {
    public static func contains(_ game: Game, in scope: LibraryScope) -> Bool {
        if scope == .hidden {
            return game.personal.hidden
        }
        if game.personal.hidden {
            return false
        }
        if scope == .wishlist {
            return game.isWishlisted || game.personal.statusID == "wishlist"
        }
        if game.isWishlisted {
            return false
        }

        switch scope {
        case .all:
            return true
        case .favorites:
            return game.personal.favorite
        case .collection(let id):
            return game.personal.collectionIDs.contains(id)
        case .smart(let rule):
            return rule.matches(game)
        case .wishlist, .hidden:
            return false
        }
    }

    public static func count(games: [Game], in scope: LibraryScope) -> Int {
        games.reduce(into: 0) { count, game in
            if contains(game, in: scope) {
                count += 1
            }
        }
    }

    public static func filteredAndSorted(
        games: [Game],
        definitions: LibraryDefinitions,
        scope: LibraryScope,
        filter: LibraryFilter,
        sort: SortField,
        descending: Bool
    ) -> [Game] {
        let query = filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        let matched = games.filter { game in
            guard contains(game, in: scope) else { return false }

            if let statusID = filter.statusID, game.personal.statusID != statusID {
                return false
            }
            if let collectionID = filter.collectionID, !game.personal.collectionIDs.contains(collectionID) {
                return false
            }
            if let deviceID = filter.deviceID {
                let deviceName = definitions.device(for: deviceID)?.name ?? ""
                if !game.matchesDevice(id: deviceID, name: deviceName) {
                    return false
                }
            }
            if let platform = filter.ownedPlatform {
                // In Wishlist scope, platform filter matches availability; in library scopes, it matches ownership.
                let matchesPlatform = (scope == .wishlist)
                    ? game.platformAccess(for: platform) != nil
                    : game.platformAccess(for: platform) == .owned
                if !matchesPlatform {
                    return false
                }
            }
            if filter.favoritesOnly && !game.personal.favorite {
                return false
            }
            if !query.isEmpty {
                let matchesTitle = game.title.localizedStandardContains(query)
                let matchesSummary = game.summary.localizedStandardContains(query)
                let matchesTag = game.personal.tags.contains { $0.localizedStandardContains(query) }
                let matchesNotes = game.personal.notes.localizedStandardContains(query)
                let matchesGenre = game.steam?.genres.contains { $0.localizedStandardContains(query) } ?? false
                guard matchesTitle || matchesSummary || matchesTag || matchesNotes || matchesGenre else {
                    return false
                }
            }
            return true
        }

        let statusOrder = Dictionary(
            uniqueKeysWithValues: definitions.statuses.enumerated().map { ($1.id, $0) }
        )
        let collectionNames = Dictionary(
            uniqueKeysWithValues: definitions.collections.map { ($0.id, $0.name) }
        )

        return matched.sorted { lhs, rhs in
            let order: ComparisonResult
            switch sort {
            case .title:
                order = lhs.title.localizedStandardCompare(rhs.title)
            case .status:
                let leftRank = statusOrder[lhs.personal.statusID] ?? Int.max
                let rightRank = statusOrder[rhs.personal.statusID] ?? Int.max
                order = compare(leftRank, rightRank, fallback: lhs.title.localizedStandardCompare(rhs.title))
            case .playtime:
                order = compare(lhs.playtimeMinutes, rhs.playtimeMinutes, fallback: lhs.title.localizedStandardCompare(rhs.title))
            case .rating:
                let leftRating = lhs.personal.rating ?? -1
                let rightRating = rhs.personal.rating ?? -1
                order = compare(leftRating, rightRating, fallback: lhs.title.localizedStandardCompare(rhs.title))
            case .collection:
                let leftName = firstCollectionName(for: lhs, names: collectionNames) ?? ""
                let rightName = firstCollectionName(for: rhs, names: collectionNames) ?? ""
                if leftName == rightName {
                    order = lhs.title.localizedStandardCompare(rhs.title)
                } else {
                    order = leftName.localizedStandardCompare(rightName)
                }
            }

            if order == .orderedSame {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return descending ? (order == .orderedDescending) : (order == .orderedAscending)
        }
    }

    public static func sections(
        from games: [Game],
        definitions: LibraryDefinitions,
        groupBy: GroupBy
    ) -> [GameSection] {
        switch groupBy {
        case .none:
            return [GameSection(id: "all", title: "", games: games)]

        case .status:
            var result: [GameSection] = []
            for status in definitions.statuses {
                let matching = games.filter { $0.personal.statusID == status.id }
                if !matching.isEmpty {
                    result.append(GameSection(id: "status:\(status.id)", title: status.name, games: matching))
                }
            }
            let knownIDs = Set(definitions.statuses.map(\.id))
            let unknown = games.filter { !knownIDs.contains($0.personal.statusID) }
            if !unknown.isEmpty {
                result.append(GameSection(id: "status:other", title: "Other", games: unknown))
            }
            return result

        case .collection:
            var result: [GameSection] = []
            for collection in definitions.collections {
                let matching = games.filter { $0.personal.collectionIDs.contains(collection.id) }
                if !matching.isEmpty {
                    result.append(GameSection(id: "collection:\(collection.id.uuidString)", title: collection.name, games: matching))
                }
            }
            let unassigned = games.filter { $0.personal.collectionIDs.isEmpty }
            if !unassigned.isEmpty {
                result.append(GameSection(id: "collection:none", title: "No collection", games: unassigned))
            }
            return result

        case .device:
            var result: [GameSection] = []
            for device in definitions.devices {
                let matching = games.filter { $0.matchesDevice(id: device.id, name: device.name) }
                if !matching.isEmpty {
                    result.append(GameSection(id: "device:\(device.id)", title: device.name, games: matching))
                }
            }
            let unassigned = games.filter { game in
                !definitions.devices.contains { game.matchesDevice(id: $0.id, name: $0.name) }
            }
            if !unassigned.isEmpty {
                result.append(GameSection(id: "device:none", title: "No device assigned", games: unassigned))
            }
            return result
        }
    }

    public static func smartGroups(
        from games: [Game],
        definitions: LibraryDefinitions = LibraryDefinitions()
    ) -> [SmartGroup] {
        let visibleOwned = games.filter { contains($0, in: .all) }

        return SmartKind.allCases.map { kind in
            switch kind {
            case .ownedOn:
                let items = StorePlatform.allCases.compactMap { platform -> SmartGroupItem? in
                    let rule = SmartRule.ownedOn(platform)
                    let total = visibleOwned.reduce(into: 0) { if rule.matches($1) { $0 += 1 } }
                    return total > 0 ? SmartGroupItem(rule: rule, count: total) : nil
                }
                return SmartGroup(kind: kind, items: items)

            case .playingOn:
                let items = definitions.devices.compactMap { device -> SmartGroupItem? in
                    let rule = SmartRule.playingOn(id: device.id, name: device.name)
                    let total = visibleOwned.reduce(into: 0) { if rule.matches($1) { $0 += 1 } }
                    return total > 0 ? SmartGroupItem(rule: rule, count: total) : nil
                }
                return SmartGroup(kind: kind, items: items)

            case .status:
                let items = definitions.statuses.compactMap { status -> SmartGroupItem? in
                    let rule = SmartRule.status(id: status.id, name: status.name)
                    let total = visibleOwned.reduce(into: 0) { if rule.matches($1) { $0 += 1 } }
                    return total > 0 ? SmartGroupItem(rule: rule, count: total) : nil
                }
                return SmartGroup(kind: kind, items: items)

            case .bestOn:
                let items = BestOnTarget.allCases.compactMap { target -> SmartGroupItem? in
                    let rule = SmartRule.bestOn(target)
                    let total = visibleOwned.reduce(into: 0) { if rule.matches($1) { $0 += 1 } }
                    return total > 0 ? SmartGroupItem(rule: rule, count: total) : nil
                }
                return SmartGroup(kind: kind, items: items)

            case .rating:
                let items = RatingBand.allCases.compactMap { band -> SmartGroupItem? in
                    let rule = SmartRule.rating(band)
                    let total = visibleOwned.reduce(into: 0) { if rule.matches($1) { $0 += 1 } }
                    return total > 0 ? SmartGroupItem(rule: rule, count: total) : nil
                }
                return SmartGroup(kind: kind, items: items)

            case .playtime:
                let items = PlaytimeBand.allCases.compactMap { band -> SmartGroupItem? in
                    let rule = SmartRule.playtime(band)
                    let total = visibleOwned.reduce(into: 0) { if rule.matches($1) { $0 += 1 } }
                    return total > 0 ? SmartGroupItem(rule: rule, count: total) : nil
                }
                return SmartGroup(kind: kind, items: items)

            case .genre:
                var counts: [String: Int] = [:]
                for game in visibleOwned {
                    for genre in Set(game.steam?.genres ?? []) {
                        counts[genre, default: 0] += 1
                    }
                }
                let items = counts
                    .sorted { lhs, rhs in
                        lhs.value != rhs.value
                            ? lhs.value > rhs.value
                            : lhs.key.localizedStandardCompare(rhs.key) == .orderedAscending
                    }
                    .prefix(12)
                    .map { SmartGroupItem(rule: .genre($0.key), count: $0.value) }
                return SmartGroup(kind: kind, items: items)

            case .tag:
                var counts: [String: Int] = [:]
                for game in visibleOwned {
                    let combined = Set(game.personal.tags + (game.steam?.storeTags ?? []))
                    for tag in combined {
                        counts[tag, default: 0] += 1
                    }
                }
                let items = counts
                    .sorted { lhs, rhs in
                        lhs.value != rhs.value
                            ? lhs.value > rhs.value
                            : lhs.key.localizedStandardCompare(rhs.key) == .orderedAscending
                    }
                    .prefix(12)
                    .map { SmartGroupItem(rule: .tag($0.key), count: $0.value) }
                return SmartGroup(kind: kind, items: items)
            }
        }
    }

    public static func homeSummary(
        from games: [Game],
        definitions: LibraryDefinitions = LibraryDefinitions()
    ) -> HomeSummary {
        let owned = games.filter { contains($0, in: .all) }
        let wishlist = games.filter { contains($0, in: .wishlist) }
        let playing = owned
            .filter { $0.personal.statusID == "playing" }
            .sorted { ($0.steam?.lastPlayedDaysAgo ?? Int.max) < ($1.steam?.lastPlayedDaysAgo ?? Int.max) }
        let completedCount = owned.reduce(into: 0) { if $1.personal.statusID == "completed" { $0 += 1 } }
        let totalMinutes = owned.reduce(into: 0) { $0 += $1.playtimeMinutes }
        let favorites = owned
            .filter { $0.personal.favorite }
            .sorted { ($0.personal.rating ?? 0) > ($1.personal.rating ?? 0) }

        let playingByDevice: [DevicePlayingGroup] = definitions.devices.compactMap { device in
            let matching = playing.filter { game in
                if game.associatedDeviceIDs.isEmpty {
                    return game.matchesDevice(id: device.id, name: device.name)
                }
                return game.associatedDeviceIDs.contains(device.id)
            }
            return matching.isEmpty ? nil : DevicePlayingGroup(device: device, games: matching)
        }

        return HomeSummary(
            totalOwned: owned.count,
            playingCount: playing.count,
            completedCount: completedCount,
            wishlistCount: wishlist.count,
            totalHours: totalMinutes / 60,
            continuePlaying: Array(playing.prefix(6)),
            playingByDevice: playingByDevice,
            favorites: Array(favorites.prefix(8))
        )
    }

    private static func compare<T: Comparable>(_ lhs: T, _ rhs: T, fallback: ComparisonResult) -> ComparisonResult {
        if lhs < rhs { return .orderedAscending }
        if lhs > rhs { return .orderedDescending }
        return fallback
    }

    private static func firstCollectionName(for game: Game, names: [UUID: String]) -> String? {
        game.personal.collectionIDs
            .compactMap { names[$0] }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .first
    }
}
