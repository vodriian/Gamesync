import GameSyncCore
import SwiftUI

struct LibraryTableView: View {
    let games: [Game]
    @Bindable var store: AppStore

    var body: some View {
        Table(games, selection: $store.selectedGameIDs) {
            TableColumn("Game") { game in
                HStack(spacing: 10) {
                    GameCoverArtwork(
                        title: game.title,
                        coverResource: game.coverResource,
                        cornerRadius: 4,
                        maxPixelSize: 120
                    )
                    .frame(width: 26, height: 39)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(game.title)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                        if !game.personal.tags.isEmpty {
                            Text(game.personal.tags.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .width(min: 220, ideal: 300)

            TableColumn("Status") { game in
                if game.isWishlisted {
                    Text(game.steam?.wishlist?.priceText ?? "Wishlist")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.statusColor(for: game.personal.statusID))
                            .frame(width: 7, height: 7)
                        Text(store.statusName(for: game.personal.statusID))
                            .font(.callout)
                    }
                }
            }
            .width(min: 100, ideal: 120)

            TableColumn("Rating") { game in
                if game.isWishlisted {
                    Text("—")
                        .foregroundStyle(.tertiary)
                } else {
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                let target = star * 2
                                store.setRating(game.personal.rating == target ? nil : target, for: game.id)
                            } label: {
                                Image(systemName: star <= game.wholeStars ? "star.fill" : "star")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(star <= game.wholeStars ? .orange : .secondary.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .width(min: 88, ideal: 100)

            TableColumn("Playtime") { game in
                Text(game.formattedPlaytime)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(game.playtimeMinutes > 0 ? .primary : .tertiary)
            }
            .width(min: 72, ideal: 88)

            TableColumn("Fav") { game in
                if !game.isWishlisted {
                    Button {
                        store.toggleFavorite(for: game.id)
                    } label: {
                        Image(systemName: game.personal.favorite ? "heart.fill" : "heart")
                            .foregroundStyle(game.personal.favorite ? .pink : .secondary.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }
            .width(min: 40, ideal: 44, max: 52)
        }
        .contextMenu(forSelectionType: Game.ID.self) { ids in
            if let first = ids.first, let game = store.game(id: first) {
                GameContextMenuItems(game: game, store: store)
            }
        } primaryAction: { ids in
            if let first = ids.first {
                store.openedGameID = first
            }
        }
    }
}
