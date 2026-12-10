import GameSyncCore
import SwiftUI

struct SidebarView: View {
    @Bindable var store: AppStore
    @State private var collectionsExpanded = true
    @State private var smartExpanded = false
    @State private var expandedSmartKinds: Set<SmartKind> = [.genre]
    @State private var showingNewCollectionPopover = false
    @State private var newCollectionName = ""
    @State private var renamingCollection: GameCollection?
    @State private var renameCollectionText = ""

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

                    if store.showHiddenInSidebar || store.count(for: .hidden) > 0 {
                        scopeRow(.hidden, title: "Hidden", symbol: "eye.slash", filledSymbol: "eye.slash.fill")
                    }
                }

                Section(isExpanded: $collectionsExpanded) {
                    if store.definitions.collections.isEmpty {
                        Text("No collections yet")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(store.definitions.collections) { collection in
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
                    HStack {
                        Text("Collections")
                        Spacer()
                        Button {
                            newCollectionName = ""
                            showingNewCollectionPopover = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("New collection")
                        .popover(isPresented: $showingNewCollectionPopover, arrowEdge: .trailing) {
                            newCollectionPopover
                        }
                    }
                }

                Section(isExpanded: $smartExpanded) {
                    ForEach(store.smartGroups) { group in
                        if !group.items.isEmpty {
                            DisclosureGroup(
                                isExpanded: Binding(
                                    get: { expandedSmartKinds.contains(group.kind) },
                                    set: { isOpen in
                                        if isOpen {
                                            expandedSmartKinds.insert(group.kind)
                                        } else {
                                            expandedSmartKinds.remove(group.kind)
                                        }
                                    }
                                )
                            ) {
                                ForEach(group.items) { item in
                                    let scope = LibraryScope.smart(item.rule)
                                    HStack(spacing: 8) {
                                        Text(item.rule.label)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(item.count, format: .number)
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .tag(SidebarDestination.scope(scope))
                                }
                            } label: {
                                Label(group.kind.label, systemImage: group.kind.symbolName)
                                    .font(.callout)
                            }
                        }
                    }
                } header: {
                    Text("Smart")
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
    }

    private func sidebarRow(destination: SidebarDestination, title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .tag(destination)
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
    }

    private var sidebarFooter: some View {
        HStack(spacing: 10) {
            Text("GameSync")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            if !store.conflicts.isEmpty {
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

            SyncSpinButton(isSyncing: store.isSyncingSteam, reduceMotion: store.reduceMotionOverride) {
                store.triggerSteamSync()
            }
            .help(store.isSyncingSteam ? (store.lastSteamSyncMessage ?? "Syncing Steam…") : "Sync Steam (⌘R)")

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

private struct SyncSpinButton: View {
    let isSyncing: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var angle: Double = 0

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.trianglehead.2.clockwise")
                .font(.system(size: 13.5))
                .foregroundStyle(isSyncing ? Color.accentColor : .secondary)
                .rotationEffect(.degrees(angle))
        }
        .buttonStyle(.plain)
        .disabled(isSyncing)
        .onChange(of: isSyncing) { _, running in
            if running && !(reduceMotion || systemReduceMotion) {
                withAnimation(.linear(duration: 1.0).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            } else {
                withAnimation(.easeOut(duration: 0.2)) {
                    angle = 0
                }
            }
        }
    }
}
