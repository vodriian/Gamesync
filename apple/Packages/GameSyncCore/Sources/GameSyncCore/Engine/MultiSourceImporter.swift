import Foundation

/// Normalizes storefront titles across Steam, Nintendo Switch, and PlayStation
/// so cross-platform copies (e.g. "Hades", "Hades™ (PS5)", "Hades - Switch") merge cleanly.
public enum TitleNormalizer {
    private static let trailingPlatformTags = [
        "(ps5)", "(ps4)", "(ps4 & ps5)", "(ps4/ps5)", "(playstation 5)", "(playstation 4)",
        "(nintendo switch)", "(switch)", "(switch 2)", "[switch]", "[ps5]", "[ps4]",
        "- nintendo switch", "- switch", "- ps5", "- ps4", "ps5", "ps4"
    ]

    private static let editionSuffixes = [
        "digital deluxe edition", "game of the year edition", "definitive edition",
        "complete edition", "anniversary edition", "collectors edition", "collector's edition",
        "director's cut", "directors cut", "ultimate edition", "deluxe edition",
        "standard edition", "special edition", "gold edition", "royal edition",
        "launch edition", "year one edition", "goty edition", "eternal collection",
        "digital deluxe", "hd remaster", "remastered", "goty", "bundle"
    ]

    /// Strict canonical key used for automatic exact matching.
    public static func strictKey(for title: String) -> String {
        var s = title
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        // Replace trademark symbols with spaces so "ACE COMBAT™7" matches "ACE COMBAT 7".
        for symbol in ["™", "®", "©"] {
            s = s.replacingOccurrences(of: symbol, with: " ")
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)

        var stripped = true
        while stripped {
            stripped = false
            for tag in trailingPlatformTags where s.hasSuffix(tag) {
                s = String(s.dropLast(tag.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                stripped = true
            }
        }

        // Keep only alphanumeric characters separated by single spaces.
        let scalars = s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(scalars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Relaxed key that also strips common edition suffixes for "Needs review" candidate suggestions.
    public static func relaxedKey(for title: String) -> String {
        var s = strictKey(for: title)
        var stripped = true
        while stripped {
            stripped = false
            for suffix in editionSuffixes where s.hasSuffix(" " + suffix) {
                s = String(s.dropLast(suffix.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                stripped = true
            }
        }
        return s
    }
}

public struct ImportCandidate: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var platform: StorePlatform
    public var state: PlatformAccessState
    public var format: CopyFormat?
    public var source: PlatformCopySource
    public var suggestedStatusID: String?
    public var externalID: String?
    public var playtimeMinutes: Int?
    public var coverURLString: String?

    public init(
        id: UUID = UUID(),
        title: String,
        platform: StorePlatform,
        state: PlatformAccessState = .owned,
        format: CopyFormat? = nil,
        source: PlatformCopySource,
        suggestedStatusID: String? = nil,
        externalID: String? = nil,
        playtimeMinutes: Int? = nil,
        coverURLString: String? = nil
    ) {
        self.id = id
        self.title = title
        self.platform = platform
        self.state = state
        self.format = format
        self.source = source
        self.suggestedStatusID = suggestedStatusID
        self.externalID = externalID
        self.playtimeMinutes = playtimeMinutes
        self.coverURLString = coverURLString
    }
}

public struct ImportMatch: Identifiable, Hashable, Sendable {
    public var id: UUID { candidate.id }
    public let candidate: ImportCandidate
    public let existingGameID: UUID
    public let existingGameTitle: String

    public init(candidate: ImportCandidate, existingGameID: UUID, existingGameTitle: String) {
        self.candidate = candidate
        self.existingGameID = existingGameID
        self.existingGameTitle = existingGameTitle
    }
}

public struct ImportReviewItem: Identifiable, Hashable, Sendable {
    public var id: UUID { candidate.id }
    public let candidate: ImportCandidate
    public let suggestedGameID: UUID
    public let suggestedGameTitle: String

    public init(candidate: ImportCandidate, suggestedGameID: UUID, suggestedGameTitle: String) {
        self.candidate = candidate
        self.suggestedGameID = suggestedGameID
        self.suggestedGameTitle = suggestedGameTitle
    }
}

/// Three-bucket preview returned before mutating the library:
/// exact merges, ambiguous review candidates, and brand-new entries.
public struct ImportPlan: Hashable, Sendable {
    public let matched: [ImportMatch]
    public let needsReview: [ImportReviewItem]
    public let newGames: [ImportCandidate]

    public init(matched: [ImportMatch], needsReview: [ImportReviewItem], newGames: [ImportCandidate]) {
        self.matched = matched
        self.needsReview = needsReview
        self.newGames = newGames
    }

    public var totalCandidates: Int {
        matched.count + needsReview.count + newGames.count
    }
}

public enum ImportDecision: Hashable, Sendable {
    case merge(intoGameID: UUID)
    case addAsNew
    case skip
}

public struct MultiSourceImportSummary: Hashable, Sendable {
    public let mergedCount: Int
    public let addedCount: Int
    public let skippedCount: Int
}

/// Parses plain-text, Markdown bullet, and CSV Switch game lists into import candidates.
public enum SwitchListParser {
    public static func parse(
        _ rawText: String,
        definitions: LibraryDefinitions = LibraryDefinitions()
    ) -> [ImportCandidate] {
        var seenKeys = Set<String>()
        var results: [ImportCandidate] = []

        for rawLine in rawText.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            // Strip Markdown checklist / bullet / numbered list prefixes.
            for prefix in ["- [x] ", "- [X] ", "- [ ] ", "- ", "* ", "• "] {
                if line.hasPrefix(prefix) {
                    line = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }
            }
            if let numRange = line.range(of: #"^\d+[\.\)]\s+"#, options: .regularExpression) {
                line.removeSubrange(numRange)
                line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if line.isEmpty { continue }

            // Skip CSV header rows like "Title,Status,Format".
            let lower = line.lowercased()
            if lower.hasPrefix("title,") || lower.hasPrefix("game,") || lower == "title" || lower == "game" {
                continue
            }

            let parsed = splitLine(line, definitions: definitions)
            guard !parsed.title.isEmpty else { continue }

            let key = TitleNormalizer.strictKey(for: parsed.title)
            guard !key.isEmpty, seenKeys.insert(key).inserted else { continue }

            results.append(
                ImportCandidate(
                    title: parsed.title,
                    platform: .nintendoSwitch,
                    state: .owned,
                    format: parsed.format,
                    source: .switchImport,
                    suggestedStatusID: parsed.statusID
                )
            )
        }

        return results
    }

    private static func splitLine(
        _ line: String,
        definitions: LibraryDefinitions
    ) -> (title: String, statusID: String?, format: CopyFormat?) {
        // Support CSV (`Title,Status,Format`) as well as separator syntax (`Title — Playing`, `Title | Physical`).
        let parts: [String]
        if line.contains(",") {
            parts = line.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        } else if line.contains("—") {
            parts = line.components(separatedBy: "—").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else if line.contains(" | ") {
            parts = line.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else if line.contains(" - ") {
            parts = line.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            return (line, nil, nil)
        }

        guard let title = parts.first, !title.isEmpty else { return ("", nil, nil) }
        var matchedStatus: String?
        var matchedFormat: CopyFormat?

        for token in parts.dropFirst() where !token.isEmpty {
            let lower = token.lowercased()
            if matchedFormat == nil {
                if lower.contains("phys") || lower.contains("cart") || lower.contains("disc") {
                    matchedFormat = .physical
                    continue
                }
                if lower.contains("dig") || lower.contains("eshop") {
                    matchedFormat = .digital
                    continue
                }
                if lower.contains("sub") || lower.contains("plus") || lower.contains("pass") {
                    matchedFormat = .subscription
                    continue
                }
            }
            if matchedStatus == nil {
                matchedStatus = matchStatusID(token, definitions: definitions)
            }
        }

        return (title, matchedStatus, matchedFormat)
    }

    private static func matchStatusID(_ token: String, definitions: LibraryDefinitions) -> String? {
        let lower = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = definitions.statuses.first(where: {
            $0.name.lowercased() == lower || $0.id.lowercased() == lower
        }) {
            return exact.id
        }
        switch lower {
        case "done", "finished", "completed", "beaten", "beat": return definitions.status(for: "completed")?.id
        case "wishlist", "want", "wanted", "want to play", "next": return definitions.status(for: "wishlist")?.id
        case "on shelf", "shelf", "backlog": return definitions.status(for: "backlog")?.id
        case "on pause", "paused", "hold", "on hold": return definitions.status(for: "paused")?.id
        case "quit", "abandoned": return definitions.status(for: "dropped")?.id
        default: return nil
        }
    }
}

/// Pure, deterministic 3-bucket cross-platform import planner and applier.
/// Never overwrites existing personal status, rating, notes, or ownership on other platforms.
public enum MultiSourceImportEngine {
    public static func planImport(
        candidates: [ImportCandidate],
        existingGames: [Game]
    ) -> ImportPlan {
        var strictIndex: [String: Game] = [:]
        var relaxedIndex: [String: Game] = [:]

        for game in existingGames {
            let strict = TitleNormalizer.strictKey(for: game.title)
            if !strict.isEmpty, strictIndex[strict] == nil {
                strictIndex[strict] = game
            }
            let relaxed = TitleNormalizer.relaxedKey(for: game.title)
            if !relaxed.isEmpty, relaxedIndex[relaxed] == nil {
                relaxedIndex[relaxed] = game
            }
        }

        var matched: [ImportMatch] = []
        var needsReview: [ImportReviewItem] = []
        var newGames: [ImportCandidate] = []

        for candidate in candidates {
            let strict = TitleNormalizer.strictKey(for: candidate.title)
            let relaxed = TitleNormalizer.relaxedKey(for: candidate.title)

            if let exact = strictIndex[strict] {
                matched.append(
                    ImportMatch(
                        candidate: candidate,
                        existingGameID: exact.id,
                        existingGameTitle: exact.title
                    )
                )
            } else if let loose = relaxedIndex[relaxed] {
                needsReview.append(
                    ImportReviewItem(
                        candidate: candidate,
                        suggestedGameID: loose.id,
                        suggestedGameTitle: loose.title
                    )
                )
            } else if let prefixMatch = existingGames.first(where: { game in
                let existingRelaxed = TitleNormalizer.relaxedKey(for: game.title)
                guard existingRelaxed.count >= 5, relaxed.count >= 5 else { return false }
                return existingRelaxed.hasPrefix(relaxed + " ") || relaxed.hasPrefix(existingRelaxed + " ")
            }) {
                needsReview.append(
                    ImportReviewItem(
                        candidate: candidate,
                        suggestedGameID: prefixMatch.id,
                        suggestedGameTitle: prefixMatch.title
                    )
                )
            } else {
                newGames.append(candidate)
            }
        }

        return ImportPlan(matched: matched, needsReview: needsReview, newGames: newGames)
    }

    public static func defaultDecisions(for plan: ImportPlan) -> [UUID: ImportDecision] {
        var decisions: [UUID: ImportDecision] = [:]
        for item in plan.matched {
            decisions[item.candidate.id] = .merge(intoGameID: item.existingGameID)
        }
        for item in plan.needsReview {
            decisions[item.candidate.id] = .merge(intoGameID: item.suggestedGameID)
        }
        for item in plan.newGames {
            decisions[item.id] = .addAsNew
        }
        return decisions
    }

    public static func apply(
        plan: ImportPlan,
        decisions: [UUID: ImportDecision],
        into games: inout [Game],
        definitions: LibraryDefinitions
    ) -> MultiSourceImportSummary {
        let allCandidates: [ImportCandidate] =
            plan.matched.map(\.candidate) +
            plan.needsReview.map(\.candidate) +
            plan.newGames

        var mergedCount = 0
        var addedCount = 0
        var skippedCount = 0

        for candidate in allCandidates {
            let decision = decisions[candidate.id] ?? .skip
            switch decision {
            case .skip:
                skippedCount += 1

            case .merge(let targetID):
                guard let idx = games.firstIndex(where: { $0.id == targetID }) else {
                    skippedCount += 1
                    continue
                }
                var game = games[idx]
                let existingCopy = game.personal.platformCopies[candidate.platform]
                let mergedState: PlatformAccessState =
                    (existingCopy?.state == .owned || candidate.state == .owned) ? .owned : .available
                game.personal.platformCopies[candidate.platform] = PlatformCopy(
                    state: mergedState,
                    format: candidate.format ?? existingCopy?.format,
                    source: candidate.source,
                    externalID: candidate.externalID ?? existingCopy?.externalID,
                    playtimeMinutes: maxOptional(existingCopy?.playtimeMinutes, candidate.playtimeMinutes)
                )
                if mergedState == .owned {
                    if let deviceID = definitions.defaultDeviceID(for: candidate.platform),
                       !game.personal.installedDeviceIDs.contains(deviceID) {
                        game.personal.installedDeviceIDs.append(deviceID)
                    }
                    // If the game was only wishlisted before, owning a copy promotes it out of Wishlist.
                    if game.isWishlisted {
                        game.steam?.wishlist = nil
                    }
                }
                games[idx] = game
                mergedCount += 1

            case .addAsNew:
                let resolvedDeviceID = definitions.defaultDeviceID(for: candidate.platform)
                let installed = (candidate.state == .owned && resolvedDeviceID != nil) ? [resolvedDeviceID!] : []
                let copy = PlatformCopy(
                    state: candidate.state,
                    format: candidate.format,
                    source: candidate.source,
                    externalID: candidate.externalID,
                    playtimeMinutes: candidate.playtimeMinutes
                )
                let newGame = Game(
                    title: candidate.title,
                    summary: "",
                    coverResource: nil,
                    personal: PersonalData(
                        statusID: candidate.suggestedStatusID ?? definitions.defaultStatusID,
                        boardOrder: games.count,
                        installedDeviceIDs: installed,
                        platformCopies: [candidate.platform: copy]
                    )
                )
                games.append(newGame)
                addedCount += 1
            }
        }

        return MultiSourceImportSummary(
            mergedCount: mergedCount,
            addedCount: addedCount,
            skippedCount: skippedCount
        )
    }

    private static func maxOptional(_ lhs: Int?, _ rhs: Int?) -> Int? {
        switch (lhs, rhs) {
        case (let a?, let b?): max(a, b)
        case (let a?, nil): a
        case (nil, let b?): b
        case (nil, nil): nil
        }
    }
}
