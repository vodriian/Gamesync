import Foundation

/// Portable export formats so user data is never locked inside SQLite.
public enum LibraryExporter {
    public struct JSONExportPayload: Codable, Sendable {
        public let exportedAt: Date
        public let definitions: LibraryDefinitions
        public let games: [Game]

        public init(exportedAt: Date = Date(), definitions: LibraryDefinitions, games: [Game]) {
            self.exportedAt = exportedAt
            self.definitions = definitions
            self.games = games
        }
    }

    public static func exportJSON(definitions: LibraryDefinitions, games: [Game]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let payload = JSONExportPayload(definitions: definitions, games: games)
        return try encoder.encode(payload)
    }

    public static func exportMarkdown(definitions: LibraryDefinitions, games: [Game]) -> String {
        var lines: [String] = []
        lines.append("# \(definitions.name)")
        lines.append("")

        let collectionNames = Dictionary(uniqueKeysWithValues: definitions.collections.map { ($0.id, $0.name) })
        let owned = games.filter { !$0.isWishlisted && !$0.personal.hidden }
        let wishlisted = games.filter { $0.isWishlisted && !$0.personal.hidden }

        for status in definitions.statuses {
            let group = owned
                .filter { $0.personal.statusID == status.id }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            guard !group.isEmpty else { continue }

            lines.append("## \(status.name) (\(group.count))")
            lines.append("")
            for game in group {
                var meta: [String] = []
                if game.personal.favorite { meta.append("Favorite") }
                if game.personal.rating != nil { meta.append(game.ratingLabel) }
                if game.playtimeMinutes > 0 { meta.append(game.formattedPlaytime) }
                let cols = game.personal.collectionIDs.compactMap { collectionNames[$0] }
                if !cols.isEmpty { meta.append(cols.joined(separator: ", ")) }
                let suffix = meta.isEmpty ? "" : " — " + meta.joined(separator: " · ")
                lines.append("- **\(game.title)**\(suffix)")
                if !game.personal.tags.isEmpty {
                    lines.append("  - Tags: \(game.personal.tags.joined(separator: ", "))")
                }
                let trimmedNotes = game.personal.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedNotes.isEmpty {
                    lines.append("  - Notes: \(trimmedNotes.replacingOccurrences(of: "\n", with: " "))")
                }
            }
            lines.append("")
        }

        if !wishlisted.isEmpty {
            lines.append("## Wishlist (\(wishlisted.count))")
            lines.append("")
            for game in wishlisted.sorted(by: { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) {
                let price = game.steam?.wishlist?.priceText.map { " — \($0)" } ?? ""
                lines.append("- **\(game.title)**\(price)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }
}
