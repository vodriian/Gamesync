import GameSyncCore
import SwiftUI

struct LibraryContainerView: View {
    let scope: LibraryScope
    @Bindable var store: AppStore
    @State private var showingDisplayPopover = false

    private var availableModes: [LibraryViewMode] {
        scope.allowsBoardView
            ? LibraryViewMode.allCases
            : LibraryViewMode.allCases.filter { $0 != .board }
    }

    var body: some View {
        let games = store.displayedGames

        Group {
            if games.isEmpty {
                emptyState
            } else {
                switch store.activeViewMode {
                case .grid:
                    LibraryGridView(sections: store.displayedSections, scope: scope, store: store)
                case .cards:
                    LibraryCardsView(sections: store.displayedSections, store: store)
                case .table:
                    LibraryTableView(games: games, store: store)
                case .board:
                    LibraryBoardView(games: games, store: store)
                }
            }
        }
        .searchable(text: $store.filter.searchText, placement: .toolbar, prompt: "Search \(store.title(for: scope).lowercased())")
        .toolbar {
            ToolbarTitleItem {
                HStack(spacing: 8) {
                    Text(store.title(for: scope))
                        .font(.system(size: 14, weight: .semibold))
                    Text(games.count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
            }

            ToolbarItem(placement: .principal) {
                Picker(
                    "View",
                    selection: Binding(
                        get: { store.activeViewMode },
                        set: { store.setViewMode($0) }
                    )
                ) {
                    ForEach(availableModes) { mode in
                        Label(mode.label, systemImage: mode.symbolName)
                            .labelStyle(.iconOnly)
                            .help(mode.label)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: scope.allowsBoardView ? 168 : 128)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.showAddGameSheet = true
                } label: {
                    Label("Add Game", systemImage: "plus")
                }
                .help("Add game (⌘N)")

                Button {
                    showingDisplayPopover.toggle()
                } label: {
                    Label("Display & Filters", systemImage: store.filter.hasActiveFacets ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .help("Filter, sort, and group")
                .popover(isPresented: $showingDisplayPopover, arrowEdge: .bottom) {
                    LibraryDisplayPopover(scope: scope, store: store)
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !store.filter.isEmpty {
            ContentUnavailableView {
                Label("No matching games", systemImage: "magnifyingglass")
            } description: {
                Text("Clear search or active filters to see all games in \(store.title(for: scope)).")
            } actions: {
                Button("Reset Filters") {
                    store.filter = LibraryFilter()
                }
            }
        } else {
            ContentUnavailableView {
                Label("Nothing in \(store.title(for: scope))", systemImage: "rectangle.stack")
            } description: {
                Text("Games matching this section will appear here.")
            }
        }
    }
}

private struct LibraryDisplayPopover: View {
    let scope: LibraryScope
    @Bindable var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if scope != .wishlist {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Filter")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if store.filter.hasActiveFacets {
                            Button("Clear") {
                                store.filter.statusID = nil
                                store.filter.collectionID = nil
                                store.filter.deviceID = nil
                                store.filter.ownedPlatform = nil
                                store.filter.favoritesOnly = false
                            }
                            .buttonStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                        }
                    }

                    Picker("Status", selection: $store.filter.statusID) {
                        Text("Any status").tag(String?.none)
                        Divider()
                        ForEach(store.definitions.statuses) { status in
                            Text(status.name).tag(Optional(status.id))
                        }
                    }

                    if !store.definitions.collections.isEmpty {
                        Picker("Collection", selection: $store.filter.collectionID) {
                            Text("Any collection").tag(UUID?.none)
                            Divider()
                            ForEach(store.definitions.collections) { collection in
                                Text(collection.name).tag(Optional(collection.id))
                            }
                        }
                    }

                    if !store.definitions.devices.isEmpty {
                        Picker("Device", selection: $store.filter.deviceID) {
                            Text("Any device").tag(String?.none)
                            Divider()
                            ForEach(store.definitions.devices) { device in
                                Text(device.name).tag(Optional(device.id))
                            }
                        }
                    }

                    Picker("Platform", selection: $store.filter.ownedPlatform) {
                        Text("Any platform").tag(StorePlatform?.none)
                        Divider()
                        ForEach(StorePlatform.allCases) { platform in
                            Label(platform.label, systemImage: platform.symbolName)
                                .tag(Optional(platform))
                        }
                    }

                    Toggle("Favorites only", isOn: $store.filter.favoritesOnly)
                }

                Divider()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Sort & Group")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("Sort by", selection: $store.sort) {
                    ForEach(SortField.allCases) { field in
                        Text(field.label).tag(field)
                    }
                }

                Picker("Direction", selection: $store.sortDescending) {
                    Text("Ascending").tag(false)
                    Text("Descending").tag(true)
                }
                .pickerStyle(.segmented)

                if store.activeViewMode != .board && store.activeViewMode != .table {
                    Picker("Group by", selection: $store.groupBy) {
                        ForEach(GroupBy.allCases) { grouping in
                            Text(grouping.label).tag(grouping)
                        }
                    }
                }
            }

            if store.activeViewMode == .grid {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Grid details")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Toggle("Show title", isOn: $store.gridOptions.showTitle)
                    Toggle("Show status & rating", isOn: $store.gridOptions.showDetails)
                }
            }
        }
        .padding(16)
        .frame(width: 268)
    }
}
