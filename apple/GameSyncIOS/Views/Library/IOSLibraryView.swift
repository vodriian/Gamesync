import GameSyncCore
import SwiftUI

struct IOSLibraryView: View {
    @Bindable var store: IOSAppStore

    private let columns = [
        GridItem(.adaptive(minimum: 106, maximum: 150), spacing: 14, alignment: .top)
    ]

    var body: some View {
        let games = store.displayedGames

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    scopeStrip

                    if games.isEmpty {
                        ContentUnavailableView {
                            Label("No games", systemImage: "square.grid.2x2")
                        } description: {
                            Text("Try clearing search or picking another section.")
                        }
                        .padding(.top, 40)
                    } else {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(games) { game in
                                Button {
                                    store.openedGameID = game.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ZStack(alignment: .topTrailing) {
                                            IOSCoverArtwork(
                                                title: game.title,
                                                coverResource: game.coverResource,
                                                cornerRadius: 10,
                                                maxPixelSize: 360
                                            )
                                            if game.personal.favorite {
                                                Image(systemName: "heart.fill")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .padding(5)
                                                    .background(.black.opacity(0.45), in: Circle())
                                                    .padding(6)
                                            }
                                        }

                                        Text(game.title)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        HStack(spacing: 4) {
                                            if game.isWishlisted {
                                                Text(game.steam?.wishlist?.priceText ?? "Wishlist")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            } else {
                                                Circle()
                                                    .fill(store.statusColor(for: game.personal.statusID))
                                                    .frame(width: 5.5, height: 5.5)
                                                Text(store.statusName(for: game.personal.statusID))
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if !game.isWishlisted {
                                        Button(game.personal.favorite ? "Unfavorite" : "Favorite") {
                                            store.toggleFavorite(for: game.id)
                                        }
                                        Menu("Status") {
                                            ForEach(store.definitions.statuses) { status in
                                                Button(status.name) {
                                                    store.setStatus(status.id, for: game.id)
                                                }
                                            }
                                        }
                                        Menu("Playing on") {
                                            Button("None") { store.setActiveDevice(nil, for: game.id) }
                                            ForEach(store.definitions.devices) { device in
                                                Button(device.name) {
                                                    store.setActiveDevice(device.id, for: game.id)
                                                }
                                            }
                                        }
                                    }
                                    Button(game.personal.hidden ? "Unhide" : "Hide") {
                                        store.setHidden(!game.personal.hidden, for: game.id)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(store.scopeTitle(for: store.activeScope))
            .searchable(text: $store.filter.searchText, prompt: "Search games")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: $store.sort) {
                            ForEach(SortField.allCases) { field in
                                Text(field.label).tag(field)
                            }
                        }
                        Toggle("Descending", isOn: $store.sortDescending)
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }

                    Button {
                        store.showAddGameSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    private var scopeStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                scopeChip(.all, title: "All", count: store.count(for: .all))
                scopeChip(.favorites, title: "Favorites", count: store.count(for: .favorites))
                scopeChip(.wishlist, title: "Wishlist", count: store.count(for: .wishlist))
                ForEach(store.definitions.collections) { col in
                    let scope = LibraryScope.collection(col.id)
                    scopeChip(scope, title: col.name, count: store.count(for: scope))
                }
                ForEach(store.definitions.devices) { device in
                    let scope = LibraryScope.smart(.device(id: device.id, name: device.name))
                    let count = store.count(for: scope)
                    if count > 0 {
                        scopeChip(scope, title: device.name, count: count)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func scopeChip(_ scope: LibraryScope, title: String, count: Int) -> some View {
        let active = store.activeScope == scope
        return Button {
            withAnimation(.snappy(duration: 0.18)) {
                store.activeScope = scope
            }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                Text(count, format: .number)
                    .font(.caption2.monospacedDigit())
                    .opacity(0.75)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(active ? Color.white : Color.primary)
            .background(active ? Color.accentColor : Color(.secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
