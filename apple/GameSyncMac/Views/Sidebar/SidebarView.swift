import GameSyncCore
import SwiftUI

struct SidebarView: View {
    @Bindable var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    // Expansion is local UI state for this Mac, so it lives in UserDefaults and
    // does not sync with the library. Defaults: sections open, Smart groups closed.
    @AppStorage("sidebar.collectionsExpanded") private var collectionsExpanded = true
    @AppStorage("sidebar.smartExpanded") private var smartExpanded = true
    /// Comma-separated `SmartKind` raw values of the open Smart groups.
    @AppStorage("sidebar.expandedSmartKinds") private var expandedSmartKindsRaw = ""
    /// Parent row that holds the Owned on and Playing on groups.
    @AppStorage("sidebar.devicesExpanded") private var devicesExpanded = false
    @State private var showingNewCollectionPopover = false
    @State private var newCollectionName = ""
    @State private var renamingCollection: GameCollection?
    @State private var renameCollectionText = ""
    @State private var renamingTag: RenamingTag?
    @State private var renameTagText = ""

    private var motionDisabled: Bool {
        store.reduceMotionOverride || systemReduceMotion
    }

    private var expandedSmartKinds: Set<SmartKind> {
        Set(expandedSmartKindsRaw.split(separator: ",").compactMap { SmartKind(rawValue: String($0)) })
    }

    private func smartKindBinding(_ kind: SmartKind) -> Binding<Bool> {
        Binding(
            get: { expandedSmartKinds.contains(kind) },
            set: { isOpen in
                var kinds = expandedSmartKinds
                if isOpen { kinds.insert(kind) } else { kinds.remove(kind) }
                // Keep a stable order so the stored value does not churn.
                expandedSmartKindsRaw = SmartKind.allCases
                    .filter(kinds.contains)
                    .map(\.rawValue)
                    .joined(separator: ",")
            }
        )
    }

    private static let deviceKinds: Set<SmartKind> = [.ownedOn, .playingOn]

    private func smartGroupRow(_ group: SmartGroup, showsIcon: Bool) -> some View {
        DisclosureGroup(isExpanded: smartKindBinding(group.kind)) {
            ForEach(group.items) { item in
                let scope = LibraryScope.smart(item.rule)
                HStack(spacing: 8) {
                    if case .status(let statusID, _) = item.rule {
                        Circle()
                            .fill(store.statusColor(for: statusID))
                            .frame(width: 7, height: 7)
                    }
                    Text(item.rule.label)
                        .lineLimit(1)
                    Spacer()
                    Text(item.count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .tag(SidebarDestination.scope(scope))
                .contextMenu {
                    if case .tag(let tagName) = item.rule {
                        Button("Rename Tag…") {
                            renameTagText = tagName
                            renamingTag = RenamingTag(name: tagName)
                        }
                        Divider()
                        Button("Delete Tag", role: .destructive) {
                            store.deleteTag(tagName)
                        }
                    }
                }
            }
        } label: {
            if showsIcon {
                Label(group.kind.label, systemImage: group.kind.symbolName)
                    .font(.callout)
                    .listItemTint(.monochrome)
            } else {
                Text(group.kind.label)
                    .font(.callout)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $store.destination) {
                Section {
                    sidebarRow(
                        destination: .home,
                        title: "Home",
                        symbol: store.destination == .home ? "house.fill" : "house"
                    )

                    playNowRow
                }

                Section("Library") {
                    scopeRow(.all, title: "All games", symbol: "square.grid.2x2", filledSymbol: "square.grid.2x2.fill")
                    scopeRow(.favorites, title: "Favorites", symbol: "heart", filledSymbol: "heart.fill")
                    scopeRow(.wishlist, title: "Wishlist", symbol: "tag", filledSymbol: "tag.fill")

                    let duplicateCount = store.duplicateGroups.count
                    if duplicateCount > 0 {
                        duplicatesRow(count: duplicateCount)
                    }

                    if store.showHiddenInSidebar || store.count(for: .hidden) > 0 {
                        scopeRow(.hidden, title: "Hidden", symbol: "eye.slash", filledSymbol: "eye.slash.fill")
                    }
                }

                Section {
                    // Rows stay in a ForEach so collapse and expand animate as row removals.
                    if collectionsExpanded && store.definitions.collections.isEmpty {
                        Text("No collections yet")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(collectionsExpanded ? store.definitions.collections : []) { collection in
                            let scope = LibraryScope.collection(collection.id)
                            scopeRow(
                                scope,
                                title: collection.name,
                                symbol: "folder",
                                filledSymbol: "folder.fill"
                            )
                            .contextMenu {
                                Button("Rename…") {
                                    renameCollectionText = collection.name
                                    renamingCollection = collection
                                }
                                Divider()
                                Button("Delete Collection", role: .destructive) {
                                    store.deleteCollection(id: collection.id)
                                }
                            }
                        }
                    }
                } header: {
                    SidebarSectionHeader(
                        title: "Collections",
                        isExpanded: $collectionsExpanded,
                        motionDisabled: motionDisabled,
                        pinsControls: showingNewCollectionPopover
                    ) {
                        SidebarAddButton(help: "New collection") {
                            newCollectionName = ""
                            showingNewCollectionPopover = true
                        }
                        .popover(isPresented: $showingNewCollectionPopover, arrowEdge: .trailing) {
                            newCollectionPopover
                        }
                    }
                }

                Section {
                    let groups = smartExpanded ? store.smartGroups.filter { !$0.items.isEmpty } : []
                    let deviceGroups = groups.filter { Self.deviceKinds.contains($0.kind) }

                    // Owned on and Playing on are two views of one question ("which
                    // devices?"), so they nest under a single Devices row.
                    if !deviceGroups.isEmpty {
                        DisclosureGroup(isExpanded: $devicesExpanded) {
                            ForEach(deviceGroups) { group in
                                smartGroupRow(group, showsIcon: false)
                            }
                        } label: {
                            Label("Devices", systemImage: "gamecontroller")
                                .font(.callout)
                                .listItemTint(.monochrome)
                        }
                    }

                    ForEach(groups.filter { !Self.deviceKinds.contains($0.kind) }) { group in
                        smartGroupRow(group, showsIcon: true)
                    }
                } header: {
                    SidebarSectionHeader(
                        title: "Smart Lists",
                        isExpanded: $smartExpanded,
                        motionDisabled: motionDisabled
                    )
                }
            }
            .listStyle(.sidebar)

            Divider()

            sidebarFooter
        }
        .sheet(item: $renamingCollection) { collection in
            VStack(alignment: .leading, spacing: 14) {
                Text("Rename Collection")
                    .font(.headline)
                TextField("Collection name", text: $renameCollectionText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                    .onSubmit {
                        store.renameCollection(id: collection.id, to: renameCollectionText)
                        renamingCollection = nil
                    }
                HStack {
                    Spacer()
                    Button("Cancel") {
                        renamingCollection = nil
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        store.renameCollection(id: collection.id, to: renameCollectionText)
                        renamingCollection = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(renameCollectionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
        }
        .sheet(item: $renamingTag) { tag in
            VStack(alignment: .leading, spacing: 14) {
                Text("Rename Tag")
                    .font(.headline)
                TextField("Tag name", text: $renameTagText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                    .onSubmit {
                        store.renameTag(from: tag.name, to: renameTagText)
                        renamingTag = nil
                    }
                HStack {
                    Spacer()
                    Button("Cancel") {
                        renamingTag = nil
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        store.renameTag(from: tag.name, to: renameTagText)
                        renamingTag = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(renameTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
        }
    }

    // Rows use `.listItemTint(.monochrome)` for gray icons instead of the accent
    // tint. The modifier must sit on each row; on the List it has no effect.
    private func sidebarRow(destination: SidebarDestination, title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .tag(destination)
            .listItemTint(.monochrome)
    }

    private var playNowRow: some View {
        HStack(spacing: 8) {
            Label("Play now", systemImage: store.destination == .playNow ? "rectangle.stack.fill" : "rectangle.stack")
            Spacer()
            if let session = store.activeSession {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 3) {
                        Image(systemName: "hourglass")
                            .font(.system(size: 10))
                        Text(session.formattedElapsed(at: context.date))
                            .font(.caption2.monospacedDigit())
                    }
                    .foregroundStyle(Color.accentColor)
                }
            }
        }
        .tag(SidebarDestination.playNow)
        .listItemTint(.monochrome)
    }

    private func duplicatesRow(count: Int) -> some View {
        let isSelected = store.destination == .duplicates
        return HStack(spacing: 8) {
            Label("Duplicates", systemImage: isSelected ? "square.on.square.fill" : "square.on.square")
                .lineLimit(1)
            Spacer()
            if count > 0 {
                Text(count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.orange)
            }
        }
        .tag(SidebarDestination.duplicates)
        .listItemTint(.monochrome)
    }

    private func scopeRow(
        _ scope: LibraryScope,
        title: String,
        symbol: String,
        filledSymbol: String
    ) -> some View {
        let isSelected = store.destination == .scope(scope)
        let count = store.count(for: scope)
        return HStack(spacing: 8) {
            Label(title, systemImage: isSelected ? filledSymbol : symbol)
                .lineLimit(1)
            Spacer()
            if count > 0 {
                Text(count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .tag(SidebarDestination.scope(scope))
        .listItemTint(.monochrome)
    }

    private var sidebarFooter: some View {
        HStack(spacing: 10) {
            Text("Picked")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            if store.isEnrichingLibrary {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(store.libraryEnrichmentProgress ?? "Fetching…")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Color.primary.opacity(0.06), in: Capsule())
            } else if !store.conflicts.isEmpty {
                Button {
                    store.showConflictReview = true
                } label: {
                    Text("\(store.conflicts.count) to review")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(.orange.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Review iCloud sync conflicts")
            }

            Spacer()

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var newCollectionPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New Collection")
                .font(.headline)
            TextField("Collection name", text: $newCollectionName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 210)
                .onSubmit {
                    submitNewCollection()
                }
            HStack {
                Spacer()
                Button("Cancel") {
                    showingNewCollectionPopover = false
                }
                Button("Create") {
                    submitNewCollection()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
    }

    private func submitNewCollection() {
        store.createCollection(named: newCollectionName)
        newCollectionName = ""
        showingNewCollectionPopover = false
    }
}

private struct RenamingTag: Identifiable {
    let name: String
    var id: String { name }
}
