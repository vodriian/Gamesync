import GameSyncCore
import SwiftUI

struct IOSHomeView: View {
    let store: IOSAppStore

    var body: some View {
        let summary = store.homeSummary

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    statsGrid(summary: summary)

                    if !summary.playingByDevice.isEmpty {
                        playingByDeviceSection(groups: summary.playingByDevice)
                    }

                    if !summary.continuePlaying.isEmpty {
                        horizontalShelf(title: "Continue Playing", games: summary.continuePlaying)
                    }

                    if !summary.favorites.isEmpty {
                        horizontalShelf(title: "Favorites", games: summary.favorites)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.showAddGameSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    private func statsGrid(summary: HomeSummary) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            statCard(title: "Playing", value: "\(summary.playingCount)", symbol: "play.circle.fill", tint: .green)
            statCard(title: "Owned", value: "\(summary.totalOwned)", symbol: "square.grid.2x2.fill", tint: .accentColor)
            statCard(title: "Finished", value: "\(summary.completedCount)", symbol: "checkmark.circle.fill", tint: .purple)
            statCard(title: "Hours", value: "\(summary.totalHours)h", symbol: "clock.fill", tint: .orange)
        }
    }

    private func statCard(title: String, value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func playingByDeviceSection(groups: [DevicePlayingGroup]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Playing by Device")
                .font(.title3.weight(.semibold))

            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(group.device.name, systemImage: group.device.symbolName)
                            .font(.headline)
                        Spacer()
                        Button("Pick") {
                            store.playNowRequest.deviceID = group.device.id
                            store.selectedTab = .playNow
                        }
                        .font(.subheadline.weight(.medium))
                    }

                    ForEach(group.games) { game in
                        Button {
                            store.openedGameID = game.id
                        } label: {
                            HStack(spacing: 12) {
                                IOSCoverArtwork(title: game.title, coverResource: game.coverResource, cornerRadius: 6, maxPixelSize: 120)
                                    .frame(width: 32, height: 48)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(game.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let playtime = game.formattedPlaytimeOrNil {
                                        Text(playtime)
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func horizontalShelf(title: String, games: [Game]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))

            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(games) { game in
                        Button {
                            store.openedGameID = game.id
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                IOSCoverArtwork(title: game.title, coverResource: game.coverResource, cornerRadius: 10, maxPixelSize: 360)
                                    .frame(width: 118)
                                Text(game.title)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .frame(width: 118, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}
