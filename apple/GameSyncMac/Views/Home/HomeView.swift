import GameSyncCore
import SwiftUI

struct HomeView: View {
    let store: AppStore

    var body: some View {
        let summary = store.homeSummary

        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                headerRow(summary: summary)

                metricsStrip(summary: summary)

                playNowCallout

                if !summary.continuePlaying.isEmpty {
                    shelfSection(title: "Continue Playing", games: summary.continuePlaying)
                }

                if !summary.favorites.isEmpty {
                    shelfSection(title: "Favorites", games: summary.favorites)
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text("Home")
                    .font(.system(size: 14, weight: .semibold))
            }
        }
    }

    private func headerRow(summary: HomeSummary) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.definitions.name)
                    .font(.system(size: 26, weight: .semibold))
                Text("\(summary.totalOwned) owned games · \(summary.totalHours) hours logged")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                store.destination = .scope(.all)
            } label: {
                Label("Browse Library", systemImage: "square.grid.2x2")
            }
            .controlSize(.large)
        }
    }

    private func metricsStrip(summary: HomeSummary) -> some View {
        HStack(spacing: 14) {
            HomeStatTile(title: "Playing", value: "\(summary.playingCount)", symbol: "play.circle.fill", tint: .green) {
                store.filter = LibraryFilter(statusID: "playing")
                store.destination = .scope(.all)
            }
            HomeStatTile(title: "Completed", value: "\(summary.completedCount)", symbol: "checkmark.circle.fill", tint: .purple) {
                store.filter = LibraryFilter(statusID: "completed")
                store.destination = .scope(.all)
            }
            HomeStatTile(title: "Wishlist", value: "\(summary.wishlistCount)", symbol: "tag.fill", tint: .blue) {
                store.filter = LibraryFilter()
                store.destination = .scope(.wishlist)
            }
            HomeStatTile(title: "Hours Played", value: "\(summary.totalHours)h", symbol: "clock.fill", tint: .orange) {
                store.sort = .playtime
                store.sortDescending = true
                store.filter = LibraryFilter()
                store.destination = .scope(.all)
            }
        }
    }

    private var playNowCallout: some View {
        HStack(spacing: 18) {
            Image(systemName: "rectangle.stack.fill")
                .font(.system(size: 26))
                .foregroundStyle(Color.accentColor)
                .frame(width: 48, height: 48)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("Not sure what to play?")
                    .font(.headline)
                Text("Pick your time, energy, and mood to get three focused recommendations.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Open Play now") {
                store.destination = .playNow
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
    }

    private func shelfSection(title: String, games: [Game]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title3.weight(.semibold))

            ScrollView(.horizontal) {
                HStack(spacing: 18) {
                    ForEach(games) { game in
                        Button {
                            store.openedGameID = game.id
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                GameCoverArtwork(
                                    title: game.title,
                                    coverResource: game.coverResource,
                                    cornerRadius: 10,
                                    maxPixelSize: 440
                                )
                                .frame(width: 144)
                                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)

                                Text(game.title)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .frame(width: 144, alignment: .leading)

                                Text(game.formattedPlaytime)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            GameContextMenuItems(game: game, store: store)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct HomeStatTile: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol)
                        .foregroundStyle(tint)
                        .font(.system(size: 15))
                    Spacer()
                }
                Text(value)
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
    }
}
