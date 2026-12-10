import GameSyncCore
import SwiftUI

struct IOSLibraryView: View {
    @Bindable var store: IOSAppStore
    @State private var collapsedSectionIDs: Set<String> = []
    @State private var hapticCounter = 0

    private let columns = [
        GridItem(.adaptive(minimum: 106, maximum: 150), spacing: 14, alignment: .top)
    ]

    var body: some View {
        let sections = store.groupedSections
        let isEmpty = sections.allSatisfy(\.games.isEmpty)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    scopeStrip

                    if isEmpty {
                        ContentUnavailableView {
                            Label("No games", systemImage: "square.grid.2x2")
                        } description: {
                            Text("Try clearing search or picking another section.")
                        }
                        .padding(.top, 40)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(sections) { section in
                                sectionView(section)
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
            .sensoryFeedback(.selection, trigger: hapticCounter)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    groupMenu
                    sortMenu

                    Button {
                        store.showAddGameSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add game")
                }
            }
            .onChange(of: store.groupBy) { _, _ in
                collapsedSectionIDs.removeAll()
            }
        }
    }

    // MARK: - Toolbar Menus

    private var groupMenu: some View {
        Menu {
            Picker("Group by", selection: Binding(
                get: { store.groupBy },
                set: { next in
                    hapticCounter += 1
                    withAnimation(.snappy(duration: 0.22)) {
                        store.groupBy = next
                    }
                }
            )) {
                Label("None", systemImage: "square.grid.2x2").tag(GroupBy.none)
                Label("By Status", systemImage: "flag").tag(GroupBy.status)
                Label("By Device", systemImage: "gamecontroller").tag(GroupBy.device)
                Label("By Collection", systemImage: "folder").tag(GroupBy.collection)
            }
        } label: {
            Image(systemName: store.groupBy == .none ? "rectangle.3.group" : "rectangle.3.group.fill")
                .foregroundStyle(store.groupBy == .none ? Color.primary : Color.accentColor)
        }
        .accessibilityLabel("Group library")
    }

    private var sortMenu: some View {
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
        .accessibilityLabel("Sort library")
    }

    // MARK: - Sections & Grid Tiles

    @ViewBuilder
    private func sectionView(_ section: GameSection) -> some View {
        let isCollapsed = collapsedSectionIDs.contains(section.id)

        VStack(alignment: .leading, spacing: 12) {
            if !section.title.isEmpty {
                sectionHeader(section, isCollapsed: isCollapsed)
            }

            if !isCollapsed {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(section.games) { game in
                        gameTile(game, in: section)
                    }
                }
            }
        }
    }

    private func sectionHeader(_ section: GameSection, isCollapsed: Bool) -> some View {
        Button {
            hapticCounter += 1
            withAnimation(.snappy(duration: 0.22)) {
                if isCollapsed {
                    collapsedSectionIDs.remove(section.id)
                } else {
                    collapsedSectionIDs.insert(section.id)
                }
            }
        } label: {
            HStack(spacing: 8) {
                sectionLeadingBadge(for: section)

                Text(section.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(section.games.count, format: .number)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.07), in: Capsule())

                Spacer(minLength: 8)

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(section.title), \(section.games.count) games")
        .accessibilityHint(isCollapsed ? "Double tap to expand" : "Double tap to collapse")
    }

    @ViewBuilder
    private func sectionLeadingBadge(for section: GameSection) -> some View {
        if section.id.hasPrefix("status:") {
            let statusID = String(section.id.dropFirst("status:".count))
            Circle()
                .fill(store.statusColor(for: statusID))
                .frame(width: 9, height: 9)
        } else if section.id.hasPrefix("device:") {
            let deviceID = String(section.id.dropFirst("device:".count))
            let symbol = store.definitions.device(for: deviceID)?.symbolName ?? "questionmark.circle"
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(deviceID == "none" ? Color.secondary : Color.accentColor)
        } else if section.id.hasPrefix("collection:") {
            Image(systemName: "folder.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func gameTile(_ game: Game, in section: GameSection) -> some View {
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

                tileSubtitle(for: game, in: section)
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

    @ViewBuilder
    private func tileSubtitle(for game: Game, in section: GameSection) -> some View {
        if game.isWishlisted {
            Text(game.steam?.wishlist?.priceText ?? "Wishlist")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else if section.id.hasPrefix("status:") {
            // Avoid repeating status under every card when already grouped by status.
            if let deviceID = game.personal.activeDeviceID,
               let device = store.definitions.device(for: deviceID) {
                Label(device.name, systemImage: device.symbolName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let rating = game.personal.rating {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                    Text(Double(rating) / 2.0, format: .number.precision(.fractionLength(rating.isMultiple(of: 2) ? 0 : 1)))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(game.playtimeMinutes > 0 ? "\(game.playtimeMinutes / 60)h" : "Not played")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 4) {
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

    // MARK: - Scope & Quick Group Strip

    private var scopeStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if store.groupBy != .none {
                    Button {
                        hapticCounter += 1
                        withAnimation(.snappy(duration: 0.2)) {
                            store.groupBy = .none
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "rectangle.3.group.fill")
                                .font(.caption2.weight(.semibold))
                            Text(store.groupBy.label)
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .opacity(0.75)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .foregroundStyle(Color.accentColor)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Grouped by \(store.groupBy.label). Tap to clear grouping.")
                }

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
