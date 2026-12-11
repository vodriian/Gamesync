import GameSyncCore
import SwiftUI

/// Floating right-hand side drawer for game details:
/// Clean top chrome (`status · devices ... ♡ ⋯ ×`), compact hero header with cover,
/// segmented `About | Library | Play now` tabs, and generous single-column scrolling.
struct GameDetailSheet: View {
    let gameID: UUID
    @Bindable var store: AppStore
    var onClose: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Namespace private var detailTabNamespace
    @State private var newTagText = ""
    @State private var isAddingCollection = false
    @State private var newCollectionText = ""
    @State private var isHoveringAddCollection = false
    @FocusState private var isCollectionFieldFocused: Bool
    @State private var confirmDelete = false

    private var motionDisabled: Bool {
        store.reduceMotionOverride || systemReduceMotion
    }

    private var detailTabBar: some View {
        HStack(spacing: 2) {
            ForEach(GameDetailTab.allCases) { tab in
                let isSelected = store.openedDetailTab == tab
                Button {
                    if motionDisabled {
                        store.openedDetailTab = tab
                    } else {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.openedDetailTab = tab
                        }
                    }
                } label: {
                    Text(tab.label)
                        .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                                    }
                                    .shadow(color: Color.black.opacity(0.07), radius: 1.5, x: 0, y: 0.5)
                                    .matchedGeometryEffect(id: "detailActiveTab", in: detailTabNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            Color.primary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private func closeDrawer() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    var body: some View {
        if let game = store.game(id: gameID) {
            VStack(spacing: 0) {
                topBar(for: game)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        heroHeader(for: game)

                        if !game.isWishlisted {
                            detailTabBar
                        }

                        Divider()

                        if game.isWishlisted {
                            MacAboutGameSection(game: game, store: store)
                            Divider()
                            platformsCard(for: game)
                        } else {
                            switch store.openedDetailTab {
                            case .about:
                                MacAboutGameSection(game: game, store: store)
                            case .personal:
                                personalSection(for: game)
                            case .playNow:
                                MacPlayNowEditorSection(game: game, store: store)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .confirmationDialog(
                "Delete “\(game.title)”?",
                isPresented: $confirmDelete,
                titleVisibility: .visible
            ) {
                Button("Delete Game", role: .destructive) {
                    store.deleteGame(id: game.id)
                    closeDrawer()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if game.steam != nil {
                    Text("Removes this game from your library. Steam sync will skip it unless “Add deleted games on sync” is enabled in Settings.")
                } else {
                    Text("Removes this game from your library.")
                }
            }
        } else {
            EmptyView()
        }
    }

    private func topBar(for game: Game) -> some View {
        let activeDevices = store.definitions.devices.filter { game.associatedDeviceIDs.contains($0.id) }

        return HStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(game.isWishlisted ? Color.blue : store.statusColor(for: game.personal.statusID))
                    .frame(width: 7.5, height: 7.5)

                Text(game.isWishlisted ? "Wishlist" : store.statusName(for: game.personal.statusID))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                if !activeDevices.isEmpty {
                    Text(activeDevices.map(\.name).joined(separator: " · "))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                if !game.isWishlisted {
                    Button {
                        store.toggleFavorite(for: game.id)
                    } label: {
                        Image(systemName: game.personal.favorite ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(game.personal.favorite ? .pink : .secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(game.personal.favorite ? "Remove from Favorites" : "Add to Favorites")
                }

                Menu {
                    if store.isInstalledLocally(game) {
                        Button {
                            store.launchInSteam(game)
                        } label: {
                            Label("Launch in Steam", systemImage: "play.fill")
                        }
                    }
                    if !game.isWishlisted {
                        Button {
                            store.startSession(for: game)
                        } label: {
                            Label("Start Session", systemImage: "hourglass")
                        }
                        Menu("Log Session") {
                            Button("+ 15 min") { store.logManualPlaytime(minutes: 15, for: game.id) }
                            Button("+ 30 min") { store.logManualPlaytime(minutes: 30, for: game.id) }
                            Button("+ 1 hour") { store.logManualPlaytime(minutes: 60, for: game.id) }
                            if (game.personal.manualPlaytimeMinutes ?? 0) > 0 {
                                Divider()
                                Button("Clear manual playtime", role: .destructive) {
                                    store.clearManualPlaytime(for: game.id)
                                }
                            }
                        }
                    }
                    Button {
                        store.enrichAboutMetadata(for: game.id)
                    } label: {
                        Label("Refresh About Info", systemImage: "arrow.clockwise")
                    }
                    Divider()
                    Button(game.personal.hidden ? "Unhide Game" : "Hide Game") {
                        store.setHidden(!game.personal.hidden, for: game.id)
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete Game…", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More actions")

                Button {
                    closeDrawer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Close (Esc)")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func heroHeader(for game: Game) -> some View {
        let about = game.effectiveAbout
        let owned = game.ownedPlatforms

        return HStack(alignment: .top, spacing: 16) {
            GameCoverArtwork(
                title: game.title,
                coverResource: game.coverResource,
                cornerRadius: 10,
                maxPixelSize: 480
            )
            .frame(width: 78)
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)

            VStack(alignment: .leading, spacing: 7) {
                Text(game.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if let year = about.releaseYear {
                        Text(year)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if let playtime = game.formattedPlaytimeOrNil {
                        if about.releaseYear != nil {
                            Text("·")
                                .foregroundStyle(.tertiary)
                        }
                        Text(playtime)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if !owned.isEmpty {
                        if about.releaseYear != nil || game.hasPlaytime {
                            Text("·")
                                .foregroundStyle(.tertiary)
                        }
                        HStack(spacing: 10) {
                            ForEach(owned) { platform in
                                HStack(spacing: 4) {
                                    Image(systemName: platform.symbolName)
                                    Text(platform.label)
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                HStack(spacing: 12) {
                    if !game.isWishlisted {
                        HStack(spacing: 4) {
                            ForEach(1...5, id: \.self) { star in
                                let value = star * 2
                                Button {
                                    store.setRating(game.personal.rating == value ? nil : value, for: game.id)
                                } label: {
                                    Image(systemName: star <= game.wholeStars ? "star.fill" : "star")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(star <= game.wholeStars ? .orange : .secondary.opacity(0.32))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if store.isInstalledLocally(game) {
                        Button {
                            store.launchInSteam(game)
                        } label: {
                            Label("Launch", systemImage: "play.fill")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Simplified Personal Section

    private func personalSection(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            // 1. Status & Rating
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Status")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Picker(
                        "Status",
                        selection: Binding(
                            get: { game.personal.statusID },
                            set: { store.setStatus($0, for: game.id) }
                        )
                    ) {
                        ForEach(store.definitions.statuses) { status in
                            Text(status.name).tag(status.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 168)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Rating")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                let target = star * 2
                                store.setRating(game.personal.rating == target ? nil : target, for: game.id)
                            } label: {
                                Image(systemName: star <= game.wholeStars ? "star.fill" : "star")
                                    .font(.system(size: 16))
                                    .foregroundStyle(star <= game.wholeStars ? .orange : .secondary.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 3)
                }

                Spacer()
            }

            // 2. Multi-select "Playing on" devices
            if !store.definitions.devices.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Playing on")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        ForEach(store.definitions.devices) { device in
                            let active = game.associatedDeviceIDs.contains(device.id)
                            Button {
                                withAnimation(.snappy(duration: 0.16)) {
                                    store.togglePlayingDevice(device.id, for: game.id)
                                }
                            } label: {
                                Label(device.name, systemImage: device.symbolName)
                                    .font(.callout.weight(active ? .semibold : .regular))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(active ? Color.accentColor : Color.primary)
                                    .background(
                                        active ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                                        in: Capsule()
                                    )
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(
                                                active ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                                                lineWidth: 1
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 3. Calm Platforms card — only active states carry tint (zero bright blue "—" segments)
            platformsCard(for: game)

            // 4. Compact Collections & Tags
            VStack(alignment: .leading, spacing: 8) {
                Text("Collections")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(store.definitions.collections) { col in
                        let active = game.personal.collectionIDs.contains(col.id)
                        Button {
                            store.toggleCollection(col.id, for: game.id)
                        } label: {
                            HStack(spacing: 4) {
                                if active {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.bold())
                                }
                                Text(col.name)
                            }
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                            .background(
                                active ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if isAddingCollection {
                        HStack(spacing: 4) {
                            TextField("New collection…", text: $newCollectionText)
                                .textFieldStyle(.plain)
                                .font(.caption)
                                .frame(minWidth: 100, maxWidth: 150)
                                .focused($isCollectionFieldFocused)
                                .onSubmit {
                                    commitInlineCollection(for: game.id)
                                }
                                .onExitCommand {
                                    cancelInlineCollection()
                                }
                            Button {
                                cancelInlineCollection()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Cancel")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(nsColor: .textBackgroundColor), in: Capsule())
                        .overlay {
                            Capsule()
                                .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
                        }
                        .onChange(of: isCollectionFieldFocused) { _, focused in
                            if !focused && newCollectionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                isAddingCollection = false
                            }
                        }
                    } else {
                        Button {
                            newCollectionText = ""
                            isAddingCollection = true
                            isCollectionFieldFocused = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 18, weight: .regular))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(
                                    Color(nsColor: .controlBackgroundColor),
                                    isHoveringAddCollection ? AnyShapeStyle(.primary.opacity(0.65)) : AnyShapeStyle(.secondary)
                                )
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .onHover { isHoveringAddCollection = $0 }
                        .help("New collection")
                        .accessibilityLabel("New collection")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Tags")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                let allTags = store.allPersonalTags
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(allTags, id: \.self) { tag in
                        let active = game.personal.tags.contains {
                            $0.caseInsensitiveCompare(tag) == .orderedSame
                        }
                        Button {
                            store.toggleTag(tag, for: game.id)
                        } label: {
                            HStack(spacing: 4) {
                                if active {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.bold())
                                }
                                Text(tag)
                            }
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                            .background(
                                active ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    TextField("Add tag…", text: $newTagText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .frame(width: 96)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 4)
                        .onSubmit {
                            store.addTag(newTagText, to: game.id)
                            newTagText = ""
                        }
                }
            }

            // 5. Notes
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                TextEditor(
                    text: Binding(
                        get: { game.personal.notes },
                        set: { store.setNotes($0, for: game.id) }
                    )
                )
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 110)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                }
            }
        }
    }

    private func commitInlineCollection(for gameID: UUID) {
        let trimmed = newCollectionText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            store.createCollection(named: trimmed, addingTo: gameID, navigate: false)
        }
        newCollectionText = ""
        isAddingCollection = false
        isCollectionFieldFocused = false
    }

    private func cancelInlineCollection() {
        newCollectionText = ""
        isAddingCollection = false
        isCollectionFieldFocused = false
    }

    private func platformsCard(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Platforms")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(Array(StorePlatform.allCases.enumerated()), id: \.element.id) { index, platform in
                    let currentState = game.platformAccess(for: platform)
                    let copy = game.platformCopy(for: platform)

                    HStack(spacing: 10) {
                        Image(systemName: platform.symbolName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(currentState == .owned ? Color.accentColor : Color.secondary)
                            .frame(width: 18)

                        Text(platform.label)
                            .font(.callout.weight(currentState == .owned ? .semibold : .regular))
                            .foregroundStyle(currentState == nil ? .secondary : .primary)

                        if let copy, copy.state == .owned {
                            Menu {
                                Button("Unspecified") {
                                    store.setPlatformFormat(nil, for: platform, gameID: game.id)
                                }
                                ForEach(CopyFormat.allCases) { format in
                                    Button {
                                        store.setPlatformFormat(format, for: platform, gameID: game.id)
                                    } label: {
                                        if copy.format == format {
                                            Label(format.label, systemImage: "checkmark")
                                        } else {
                                            Text(format.label)
                                        }
                                    }
                                }
                            } label: {
                                Text(copy.format?.label ?? copy.source.label)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            quietStateButton(
                                title: "Available",
                                active: currentState == .available,
                                tint: .secondary,
                                showCheckmark: false
                            ) {
                                withAnimation(.snappy(duration: 0.16)) {
                                    store.setPlatformAccess(currentState == .available ? nil : .available, for: platform, gameID: game.id)
                                }
                            }

                            quietStateButton(
                                title: "Owned",
                                active: currentState == .owned,
                                tint: .accentColor,
                                showCheckmark: true
                            ) {
                                withAnimation(.snappy(duration: 0.16)) {
                                    store.setPlatformAccess(currentState == .owned ? nil : .owned, for: platform, gameID: game.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)

                    if index < StorePlatform.allCases.count - 1 {
                        Divider()
                            .padding(.leading, 40)
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            }
        }
    }

    private func quietStateButton(
        title: String,
        active: Bool,
        tint: Color,
        showCheckmark: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if active && showCheckmark {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                }
                Text(title)
            }
            .font(.caption.weight(active ? .semibold : .regular))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(active ? (tint == .secondary ? Color.primary : tint) : Color.secondary.opacity(0.75))
            .background(
                active
                    ? (tint == .secondary ? Color.primary.opacity(0.08) : tint.opacity(0.14))
                    : Color.clear,
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        active
                            ? (tint == .secondary ? Color.primary.opacity(0.20) : tint.opacity(0.40))
                            : Color.primary.opacity(0.08),
                        lineWidth: 0.85
                    )
            }
        }
        .buttonStyle(.plain)
    }

}

// MARK: - Simplified Play now Editor (1 Complexity Slider + Time Chips + Activities)

private struct MacPlayNowEditorSection: View {
    let game: Game
    let store: AppStore

    private var resolved: (profile: PlayNowProfile, source: ProfileSource) {
        PlayNowSelector.resolvedProfile(for: game)
    }

    private var hasOverride: Bool {
        game.personal.playNowOverride != nil
    }

    private let timeSlots: [PlayTimeBudget] = [.minutes15, .minutes30, .minutes60, .minutes90]

    var body: some View {
        let profile = resolved.profile
        let level = profile.complexityLevel
        let activeSlot = profile.preferredTimeSlot

        VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Session profile")
                        .font(.headline)
                    Text(hasOverride ? "Custom settings" : "Using \(resolved.source.label.lowercased()) values")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Analyze with AI") {
                    store.analyzeGamesWithAI([game])
                }
                .controlSize(.small)
                .disabled(store.isAnalyzingAI)

                if hasOverride {
                    Button("Reset") {
                        store.setPlayNowOverride(nil, for: game.id)
                    }
                    .controlSize(.small)
                }
            }

            // 1. Single Complexity Slider
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Complexity")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(complexityTitle(level))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(complexityColor(level))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(complexityColor(level).opacity(0.14), in: Capsule())
                }

                Slider(
                    value: Binding<Double>(
                        get: { Double(level) },
                        set: { next in
                            let snapped = Int(next.rounded())
                            if snapped != level {
                                updateProfile { $0.applyComplexityLevel(snapped) }
                            }
                        }
                    ),
                    in: 0...2,
                    step: 1
                )
                .tint(complexityColor(level))

                HStack {
                    Text("Chill")
                    Spacer()
                    Text("Balanced")
                    Spacer()
                    Text("Deep")
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)

                Text(complexityCaption(level))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            }

            // 2. Time Slot Chips
            VStack(alignment: .leading, spacing: 8) {
                Text("Ideal session")
                    .font(.subheadline.weight(.semibold))

                HStack(spacing: 8) {
                    ForEach(timeSlots) { slot in
                        let selected = activeSlot == slot
                        Button {
                            withAnimation(.snappy(duration: 0.16)) {
                                updateProfile { $0.applyTimeSlot(slot) }
                            }
                        } label: {
                            Text(slot.label)
                                .font(.callout.weight(selected ? .semibold : .medium).monospacedDigit())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(
                                    selected ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                                    in: Capsule()
                                )
                                .overlay {
                                    if !selected {
                                        Capsule()
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 3. Activities Chips
            VStack(alignment: .leading, spacing: 8) {
                Text("Activities")
                    .font(.subheadline.weight(.semibold))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                    ForEach(PlayActivity.allCases) { activity in
                        let active = profile.activities.contains(activity)
                        Button {
                            withAnimation(.snappy(duration: 0.16)) {
                                updateProfile { draft in
                                    if let idx = draft.activities.firstIndex(of: activity) {
                                        draft.activities.remove(at: idx)
                                    } else {
                                        draft.activities.append(activity)
                                    }
                                }
                            }
                        } label: {
                            Label(activity.label, systemImage: activity.symbolName)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .foregroundStyle(active ? Color.white : Color.primary)
                                .background(
                                    active ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                                    in: Capsule()
                                )
                                .overlay {
                                    if !active {
                                        Capsule()
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            Toggle(
                "Exclude from Play now recommendations",
                isOn: Binding(
                    get: { game.personal.playNowExcluded },
                    set: { store.setPlayNowExcluded($0, for: game.id) }
                )
            )
            .font(.callout)
        }
    }

    private func updateProfile(_ edit: (inout PlayNowProfile) -> Void) {
        var draft = resolved.profile
        edit(&draft)
        draft.isRuleEstimate = false
        store.setPlayNowOverride(draft, for: game.id)
    }

    private func complexityTitle(_ level: Int) -> String {
        switch level {
        case ...0: "Chill · Autopilot"
        case 2...: "Deep · High Focus"
        default: "Balanced"
        }
    }

    private func complexityColor(_ level: Int) -> Color {
        switch level {
        case ...0: .green
        case 2...: .orange
        default: .accentColor
        }
    }

    private func complexityCaption(_ level: Int) -> String {
        switch level {
        case ...0: "Easy to pick up and pause anytime — shows up in Autopilot mode."
        case 2...: "Demanding mechanics or story — best when you have focus and time."
        default: "Engaging sessions with natural checkpoints."
        }
    }
}

// MARK: - Rich About Game Tab (Tags, Screenshots, Critic Score, Trailers, Details)

private struct MacAboutGameSection: View {
    let game: Game
    let store: AppStore

    @State private var showMatchPicker = false
    @State private var matchQuery = ""
    @State private var suggestedMatches: [GameSearchSuggestion] = []
    @State private var isSearchingMatches = false
    @State private var hasSearchedMatches = false
    @State private var matchSearchTask: Task<Void, Never>?

    private var about: GameAboutMetadata {
        game.effectiveAbout
    }

    private var isEnriching: Bool {
        store.enrichingGameIDs.contains(game.id)
    }

    private var needsMatch: Bool {
        game.coverResource == nil || !about.hasRichMedia
    }

    private var genreAndFeaturePills: [(label: String, symbol: String?)] {
        var items: [(String, String?)] = []
        for genre in about.genres.prefix(4) {
            items.append((genre, nil))
        }
        for category in about.categories.prefix(2) {
            let symbol = category.localizedStandardContains("single") ? "person.fill" :
                (category.localizedStandardContains("co-op") || category.localizedStandardContains("multi") ? "person.2.fill" : "gamecontroller")
            items.append((category, symbol))
        }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // 1. Genre & Feature Pills + Refresh Info button
            HStack(spacing: 8) {
                if !genreAndFeaturePills.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 7) {
                            ForEach(Array(genreAndFeaturePills.enumerated()), id: \.offset) { _, pill in
                                HStack(spacing: 4) {
                                    if let symbol = pill.symbol {
                                        Image(systemName: symbol)
                                            .font(.caption2)
                                    }
                                    Text(pill.label)
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                } else {
                    Spacer()
                }

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        showMatchPicker.toggle()
                    }
                    if showMatchPicker && suggestedMatches.isEmpty {
                        loadInitialMatchSuggestions()
                    }
                } label: {
                    Label(showMatchPicker ? "Hide matches" : "Fix match", systemImage: "magnifyingglass")
                        .font(.caption.weight(.medium))
                }
                .controlSize(.small)

                Button {
                    store.enrichAboutMetadata(for: game.id)
                } label: {
                    HStack(spacing: 5) {
                        if isEnriching {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                        }
                        Text(isEnriching ? "Fetching…" : "Refresh info")
                            .font(.caption.weight(.medium))
                    }
                }
                .controlSize(.small)
                .disabled(isEnriching)
            }

            if showMatchPicker || (needsMatch && !isEnriching) {
                matchSuggestionsCard
            }

            // 2. 16:9 Screenshot Carousel (disk + memory cached)
            if !about.screenshotURLs.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(about.screenshotURLs, id: \.self) { rawURL in
                            CachedRemoteImage(urlString: rawURL, maxPixelSize: 640)
                                .frame(width: 310, height: 174)
                                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                                }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }

            // 3. Critics Consensus Card (original verdict design + direct source link)
            if let critic = about.criticSummary {
                criticConsensusCard(critic: critic)
            }

            // 4. Videos / Trailers Carousel (disk + memory cached thumbnails)
            if !about.videos.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Videos")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(about.videos) { video in
                                if let linkURL = URL(string: video.videoURL) {
                                    Link(destination: linkURL) {
                                        ZStack(alignment: .bottomLeading) {
                                            CachedRemoteImage(urlString: video.thumbnailURL, maxPixelSize: 520)
                                                .frame(width: 240, height: 135)

                                            LinearGradient(
                                                colors: [.clear, .black.opacity(0.75)],
                                                startPoint: .center,
                                                endPoint: .bottom
                                            )

                                            HStack(spacing: 6) {
                                                Image(systemName: "play.circle.fill")
                                                    .font(.title3)
                                                    .foregroundStyle(.white)
                                                Text(video.title)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                            }
                                            .padding(10)
                                        }
                                        .frame(width: 240, height: 135)
                                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }

            // 5. Overview & Facts
            VStack(alignment: .leading, spacing: 10) {
                Text("Overview")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(about.summary ?? "No description saved yet.")
                    .font(.body)
                    .foregroundStyle(.primary.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 16) {
                    if let year = about.releaseYear {
                        factItem("Released", value: year)
                    }
                    if !about.developers.isEmpty {
                        factItem("Developer", value: about.developers.joined(separator: ", "))
                    }
                    if !about.publishers.isEmpty && about.publishers != about.developers {
                        factItem("Publisher", value: about.publishers.joined(separator: ", "))
                    }
                    if let sourceLabel = about.sourceLabel {
                        factItem("Sources", value: sourceLabel)
                    }
                }
                .padding(.top, 4)

                if let rawURL = about.storeURL, let storeURL = URL(string: rawURL) {
                    Link(destination: storeURL) {
                        Label("Open on Steam Store", systemImage: "arrow.up.right.square")
                            .font(.callout.weight(.medium))
                    }
                    .padding(.top, 2)
                }
            }
        }
        .task(id: game.id) {
            showMatchPicker = false
            suggestedMatches = []
            hasSearchedMatches = false
            matchQuery = GameMetadataClient.fallbackQueries(for: game.title).last ?? game.title
            if !about.isCacheFresh && !about.hasRichMedia {
                store.enrichAboutMetadata(for: game.id, silent: true)
            }
            if needsMatch {
                loadInitialMatchSuggestions()
            }
        }
        .onChange(of: matchQuery) { _, newValue in
            guard showMatchPicker || needsMatch else { return }
            scheduleCustomMatchSearch(newValue)
        }
        .onDisappear {
            matchSearchTask?.cancel()
        }
    }

    private var matchSuggestionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(needsMatch ? "Missing cover or details?" : "Replace cover & About info")
                        .font(.subheadline.weight(.semibold))
                    Text("Pick a close catalog match below to fill in artwork, screenshots, and reviews.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(store.activeSearchProviderLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search another title or paste Steam URL…", text: $matchQuery)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if isSearchingMatches {
                    ProgressView()
                        .controlSize(.mini)
                } else if !matchQuery.isEmpty {
                    Button {
                        matchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
            }

            if !suggestedMatches.isEmpty {
                VStack(spacing: 6) {
                    ForEach(suggestedMatches.prefix(5)) { item in
                        HStack(spacing: 10) {
                            Group {
                                if let coverURL = item.coverURL {
                                    CachedRemoteImage(urlString: coverURL, maxPixelSize: 180)
                                } else {
                                    ZStack {
                                        Color.primary.opacity(0.06)
                                        Image(systemName: "gamecontroller")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .frame(width: 34, height: 46)
                            .clipShape(.rect(cornerRadius: 5, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(item.title)
                                        .font(.callout.weight(.semibold))
                                        .lineLimit(1)
                                    if let year = item.releaseYear {
                                        Text(year)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                HStack(spacing: 5) {
                                    ForEach(item.availablePlatforms) { platform in
                                        Text(platform.label)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let score = item.metacriticScore {
                                        Text("· \(score)")
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Text("· \(item.sourceName)")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            Spacer(minLength: 8)

                            Button("Use") {
                                showMatchPicker = false
                                store.applyMatchedSuggestion(item, to: game.id, replaceCover: true)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(isEnriching)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.6)
                        }
                    }
                }
            } else if hasSearchedMatches && !isSearchingMatches {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No catalog matches found for “\(matchQuery)”.")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if store.activeSearchProviderLabel == "Steam" {
                        Text("Currently searching Steam only. Add a free RAWG API key in Settings → Platforms to match Switch, PS5, and non-Steam games like Diablo III.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    } else {
                        Text("Try shortening the title (for example, remove the edition subtitle).")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
    }

    private func loadInitialMatchSuggestions() {
        matchSearchTask?.cancel()
        isSearchingMatches = true
        let title = game.title
        matchSearchTask = Task {
            let results = await store.suggestMatches(for: title)
            guard !Task.isCancelled else { return }
            suggestedMatches = results
            isSearchingMatches = false
            hasSearchedMatches = true
        }
    }

    private func scheduleCustomMatchSearch(_ rawQuery: String) {
        matchSearchTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            suggestedMatches = []
            isSearchingMatches = false
            return
        }
        isSearchingMatches = true
        matchSearchTask = Task {
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            let results = await store.searchCatalog(query: trimmed)
            guard !Task.isCancelled else { return }
            suggestedMatches = results
            isSearchingMatches = false
            hasSearchedMatches = true
        }
    }

    private func criticConsensusCard(critic: CriticReviewSummary) -> some View {
        let verdict = critic.verdict
        let tone = verdictColor(verdict)
        let ratio = max(0, min(1, Double(critic.score) / 100.0))

        return VStack(spacing: 0) {
            // Editorial verdict header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tone.opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: verdict.symbolName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tone)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(verdict.label)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)
                    Text(verdict.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(critic.sourceName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()

            // Score + Recommend split (Rotten Tomatoes–style scanability)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(critic.score, format: .number)
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text("/ 100")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(0.08))
                            Capsule()
                                .fill(tone)
                                .frame(width: geo.size.width * ratio)
                        }
                    }
                    .frame(height: 5)

                    Text("Critic Score")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                if let rec = critic.recommendPercent {
                    Divider()
                        .frame(height: 56)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(rec)%")
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(.primary)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(tone.opacity(0.75))
                                    .frame(width: geo.size.width * max(0, min(1, Double(rec) / 100.0)))
                            }
                        }
                        .frame(height: 5)

                        Text("Critics Recommend")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
            }

            if let destination = critic.resolvedURL(for: game.title) {
                Divider()
                Link(destination: destination) {
                    HStack {
                        Text("Read critic reviews on \(critic.sourceName)")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(tone)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        }
    }

    private func verdictColor(_ verdict: CriticVerdict) -> Color {
        switch verdict {
        case .certifiedHit: Color(red: 0.88, green: 0.24, blue: 0.19)
        case .freshPick: Color(red: 0.13, green: 0.62, blue: 0.36)
        case .mixed: Color(red: 0.84, green: 0.53, blue: 0.10)
        case .rough: Color.secondary
        }
    }

    private func factItem(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }
}
