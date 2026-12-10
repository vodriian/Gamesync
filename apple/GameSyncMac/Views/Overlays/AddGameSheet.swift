import GameSyncCore
import SwiftUI

struct AddGameSheet: View {
    let store: AppStore

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isSearchFocused: Bool

    private enum Stage {
        case search
        case confirm
    }

    @State private var stage: Stage = .search
    @State private var query = ""
    @State private var suggestions: [GameSearchSuggestion] = []
    @State private var queryCache: [String: [GameSearchSuggestion]] = [:]
    @State private var isSearching = false
    @State private var hasSearchedCurrentQuery = false
    @State private var searchTask: Task<Void, Never>?

    // Confirm step state
    @State private var selectedSuggestion: GameSearchSuggestion?
    @State private var title = ""
    @State private var summary = ""
    @State private var statusID = "backlog"
    @State private var ownedPlatforms: Set<StorePlatform> = []
    @State private var playingDeviceIDs: Set<String> = []
    @State private var rating: Int?
    @State private var tagsText = ""
    @State private var selectedCollectionIDs: Set<UUID> = []
    @State private var notes = ""
    @State private var showMoreOptions = false
    @State private var allowSimilarDuplicate = false

    private var activeDuplicate: LibraryDuplicateMatch? {
        store.duplicateMatch(for: title, steamAppID: selectedSuggestion?.steamAppID)
    }

    private var canSubmit: Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let dup = activeDuplicate {
            if dup.kind == .exact { return false }
            if dup.kind == .similar && !allowSimilarDuplicate { return false }
        }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            Group {
                switch stage {
                case .search:
                    searchStageView
                case .confirm:
                    confirmStageView
                }
            }
            .animation(.snappy(duration: 0.2), value: stage)
        }
        .frame(width: 540, height: 560)
        .onAppear {
            statusID = store.definitions.defaultStatusID
            isSearchFocused = true
        }
        .onDisappear {
            searchTask?.cancel()
        }
        .onChange(of: query) { _, newValue in
            scheduleSearch(for: newValue)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            if stage == .confirm {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        stage = .search
                        allowSimilarDuplicate = false
                    }
                    isSearchFocused = true
                } label: {
                    Label("Search", systemImage: "chevron.left")
                        .font(.callout.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            Text(stage == .search ? "Add Game" : "Confirm Details")
                .font(.headline)

            if stage == .search {
                Text(store.activeSearchProviderLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }

            Spacer()

            Button("Cancel") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            if stage == .confirm {
                Button("Add Game") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Stage 1: Live Search & Smart Duplicate Guard

    private var searchStageView: some View {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let manualDuplicate = trimmedQuery.count >= 2 ? store.duplicateMatch(for: trimmedQuery) : nil

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("Search games or paste a Steam URL…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
                    .onSubmit {
                        if let firstNew = suggestions.first(where: {
                            store.duplicateMatch(for: $0.title, steamAppID: $0.steamAppID) == nil
                        }) {
                            selectSuggestion(firstNew)
                        } else if trimmedQuery.count >= 2, manualDuplicate == nil {
                            startManualEntry(title: trimmedQuery)
                        }
                    }

                if isSearching {
                    ProgressView()
                        .controlSize(.small)
                } else if !query.isEmpty {
                    Button {
                        query = ""
                        suggestions = []
                        hasSearchedCurrentQuery = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.85)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView {
                LazyVStack(spacing: 6) {
                    if trimmedQuery.count < 2 {
                        searchEmptyPrompt
                    } else {
                        if !suggestions.isEmpty {
                            ForEach(suggestions) { item in
                                suggestionRow(item)
                            }
                        } else if hasSearchedCurrentQuery && !isSearching {
                            VStack(spacing: 6) {
                                Text("No catalog matches for “\(trimmedQuery)”")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Text("You can still add it manually below.")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                        }

                        // Manual entry / duplicate guard footer
                        manualFallbackRow(query: trimmedQuery, duplicate: manualDuplicate)
                            .padding(.top, suggestions.isEmpty ? 4 : 8)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }

    private var searchEmptyPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)

            VStack(spacing: 4) {
                Text("Type a game title to search")
                    .font(.callout.weight(.semibold))
                Text("We’ll fetch cover art, platforms, and check if it’s already in your library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }

            if store.activeSearchProviderLabel == "Steam" {
                Text("Tip: Add a free RAWG or IGDB key in Settings → Integrations for Switch & PS5 exclusives.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 76)
    }

    private func suggestionRow(_ item: GameSearchSuggestion) -> some View {
        let duplicate = store.duplicateMatch(for: item.title, steamAppID: item.steamAppID)

        return HStack(spacing: 12) {
            Group {
                if let coverURL = item.coverURL {
                    CachedRemoteImage(urlString: coverURL, maxPixelSize: 220)
                } else {
                    ZStack {
                        Color.primary.opacity(0.06)
                        Image(systemName: "gamecontroller")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(width: 44, height: 58)
            .clipShape(.rect(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let year = item.releaseYear {
                        Text(year)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }

                if let duplicate {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(store.statusColor(for: duplicate.game.personal.statusID))
                                .frame(width: 6, height: 6)
                            Text("In library · \(store.statusName(for: duplicate.game.personal.statusID))")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(0.06), in: Capsule())

                        let owned = duplicate.game.ownedPlatforms
                        if !owned.isEmpty {
                            Text(owned.map(\.label).joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        ForEach(item.availablePlatforms) { platform in
                            HStack(spacing: 3) {
                                Image(systemName: platform.symbolName)
                                    .font(.system(size: 9))
                                Text(platform.label)
                                    .font(.caption2.weight(.medium))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.05), in: Capsule())
                        }

                        if let score = item.metacriticScore {
                            Text("\(score)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(score >= 80 ? .green : .secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.05), in: Capsule())
                        }
                    }
                }
            }

            Spacer(minLength: 8)

            if let duplicate {
                HStack(spacing: 6) {
                    // Offer quick one-click platform copy additions if this game isn't owned on all detected platforms yet.
                    let addablePlatforms = item.availablePlatforms.filter {
                        duplicate.game.platformAccess(for: $0) != .owned
                    }
                    if let firstAddable = addablePlatforms.first {
                        Button {
                            store.setPlatformAccess(.owned, for: firstAddable, gameID: duplicate.game.id)
                            store.pushToast(title: "Added \(firstAddable.label) copy", detail: duplicate.game.title)
                        } label: {
                            Text("+ \(firstAddable.label)")
                                .font(.caption.weight(.medium))
                        }
                        .controlSize(.small)
                    }

                    Button("Open") {
                        let targetID = duplicate.game.id
                        dismiss()
                        store.openGame(targetID)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                Button {
                    selectSuggestion(item)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .help("Select \(item.title)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            duplicate != nil
                ? Color.primary.opacity(0.025)
                : Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if duplicate == nil {
                selectSuggestion(item)
            }
        }
    }

    private func manualFallbackRow(query: String, duplicate: LibraryDuplicateMatch?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: duplicate != nil ? "checkmark.circle.fill" : "square.and.pencil")
                .font(.callout)
                .foregroundStyle(duplicate != nil ? Color.orange : Color.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                if let duplicate {
                    Text("“\(duplicate.game.title)” is already in your library")
                        .font(.callout.weight(.medium))
                    Text("Status: \(store.statusName(for: duplicate.game.personal.statusID))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Add “\(query)” manually")
                        .font(.callout.weight(.medium))
                    Text("Create a custom entry without catalog metadata")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let duplicate {
                Button("Open existing") {
                    let targetID = duplicate.game.id
                    dismiss()
                    store.openGame(targetID)
                }
                .controlSize(.small)
            } else {
                Button("Create") {
                    startManualEntry(title: query)
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        }
    }

    // MARK: - Stage 2: Quick Confirm (2-Second Add)

    private var confirmStageView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Selected game preview + editable title
                HStack(spacing: 14) {
                    Group {
                        if let coverURL = selectedSuggestion?.coverURL {
                            CachedRemoteImage(urlString: coverURL, maxPixelSize: 280)
                        } else {
                            ZStack {
                                Color.primary.opacity(0.06)
                                Image(systemName: "gamecontroller")
                                    .font(.title2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .frame(width: 60, height: 80)
                    .clipShape(.rect(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Game title", text: $title)
                            .textFieldStyle(.plain)
                            .font(.title3.weight(.bold))

                        HStack(spacing: 6) {
                            if let year = selectedSuggestion?.releaseYear {
                                Text(year)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            if let source = selectedSuggestion?.sourceName {
                                Text("Matched via \(source)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            } else {
                                Text("Custom entry")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                    }

                    Spacer()
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                }

                // Live Duplicate Validation Banner
                if let dup = activeDuplicate {
                    HStack(spacing: 10) {
                        Image(systemName: dup.kind == .exact ? "exclamationmark.triangle.fill" : "info.circle.fill")
                            .foregroundStyle(dup.kind == .exact ? Color.red : Color.orange)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                dup.kind == .exact
                                    ? "“\(dup.game.title)” is already in your library"
                                    : "Similar game found: “\(dup.game.title)”"
                            )
                            .font(.callout.weight(.semibold))
                            Text("Open the existing game to edit status or add another platform copy.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if dup.kind == .similar {
                            Toggle("Add anyway", isOn: $allowSimilarDuplicate)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                        }

                        Button("Open") {
                            let targetID = dup.game.id
                            dismiss()
                            store.openGame(targetID)
                        }
                        .controlSize(.small)
                    }
                    .padding(12)
                    .background(
                        (dup.kind == .exact ? Color.red : Color.orange).opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder((dup.kind == .exact ? Color.red : Color.orange).opacity(0.28), lineWidth: 0.85)
                    }
                }

                // Status Pills
                VStack(alignment: .leading, spacing: 8) {
                    Text("Status")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 102), spacing: 8)], spacing: 8) {
                        ForEach(store.definitions.statuses) { status in
                            let selected = statusID == status.id
                            Button {
                                withAnimation(.snappy(duration: 0.16)) {
                                    statusID = status.id
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(store.statusColor(for: status.id))
                                        .frame(width: 7, height: 7)
                                    Text(status.name)
                                        .font(.callout.weight(selected ? .semibold : .regular))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .padding(.horizontal, 8)
                                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                                .background(
                                    selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            selected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                                            lineWidth: selected ? 1.1 : 0.75
                                        )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Owned on Platforms
                VStack(alignment: .leading, spacing: 8) {
                    Text(statusID == "wishlist" ? "Available / Target Platforms" : "Owned on")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        ForEach(StorePlatform.allCases) { platform in
                            let selected = ownedPlatforms.contains(platform)
                            let detected = selectedSuggestion?.availablePlatforms.contains(platform) == true
                            Button {
                                withAnimation(.snappy(duration: 0.16)) {
                                    if selected {
                                        ownedPlatforms.remove(platform)
                                    } else {
                                        ownedPlatforms.insert(platform)
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : platform.symbolName)
                                        .font(.callout)
                                    Text(platform.label)
                                        .font(.callout.weight(selected ? .semibold : .regular))
                                    if detected && !selected {
                                        Text("Avail")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                                .background(
                                    selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            selected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                                            lineWidth: selected ? 1.1 : 0.75
                                        )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Playing on Devices (shown when status is Playing)
                if statusID == "playing" && !store.definitions.devices.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Playing on")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            ForEach(store.definitions.devices) { device in
                                let selected = playingDeviceIDs.contains(device.id)
                                Button {
                                    withAnimation(.snappy(duration: 0.16)) {
                                        if selected {
                                            playingDeviceIDs.remove(device.id)
                                        } else {
                                            playingDeviceIDs.insert(device.id)
                                        }
                                    }
                                } label: {
                                    Label(device.name, systemImage: device.symbolName)
                                        .font(.caption.weight(selected ? .semibold : .medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                                        .background(
                                            selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                                            in: Capsule()
                                        )
                                        .overlay {
                                            Capsule()
                                                .strokeBorder(
                                                    selected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                                                    lineWidth: 0.85
                                                )
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Collapsible More Details
                DisclosureGroup("More details (collections, tags, rating, notes)", isExpanded: $showMoreOptions) {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Short description")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Optional summary", text: $summary)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack {
                            Text("Rating")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 5) {
                                ForEach(1...5, id: \.self) { star in
                                    let value = star * 2
                                    Button {
                                        rating = (rating == value) ? nil : value
                                    } label: {
                                        Image(systemName: (rating ?? 0) >= value ? "star.fill" : "star")
                                            .foregroundStyle((rating ?? 0) >= value ? .orange : .secondary.opacity(0.4))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if !store.definitions.collections.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Collections")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                FlowRowChips(items: store.definitions.collections) { col in
                                    let active = selectedCollectionIDs.contains(col.id)
                                    Button {
                                        if active {
                                            selectedCollectionIDs.remove(col.id)
                                        } else {
                                            selectedCollectionIDs.insert(col.id)
                                        }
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
                            }
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Tags")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Comma-separated, e.g. Cozy, Puzzle", text: $tagsText)
                                .textFieldStyle(.roundedBorder)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Notes")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextEditor(text: $notes)
                                .font(.callout)
                                .frame(minHeight: 68)
                                .padding(6)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                                }
                        }
                    }
                    .padding(.top, 10)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    // MARK: - Search & Actions

    private func scheduleSearch(for rawQuery: String) {
        searchTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            suggestions = []
            isSearching = false
            hasSearchedCurrentQuery = false
            return
        }

        let cacheKey = trimmed.lowercased()
        if let cached = queryCache[cacheKey] {
            suggestions = cached
            isSearching = false
            hasSearchedCurrentQuery = true
            return
        }

        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            let results = await store.searchCatalog(query: trimmed)
            guard !Task.isCancelled else { return }
            queryCache[cacheKey] = results
            suggestions = results
            isSearching = false
            hasSearchedCurrentQuery = true
        }
    }

    private func selectSuggestion(_ item: GameSearchSuggestion) {
        selectedSuggestion = item
        title = item.title
        summary = item.summary ?? ""
        allowSimilarDuplicate = false
        // If only a single platform was detected and status isn't wishlist, pre-select it for speed.
        if statusID != "wishlist", item.availablePlatforms.count == 1, let only = item.availablePlatforms.first {
            ownedPlatforms = [only]
        } else {
            ownedPlatforms = []
        }
        withAnimation(.snappy(duration: 0.2)) {
            stage = .confirm
        }
    }

    private func startManualEntry(title rawTitle: String) {
        selectedSuggestion = nil
        title = rawTitle
        summary = ""
        ownedPlatforms = []
        allowSimilarDuplicate = false
        withAnimation(.snappy(duration: 0.2)) {
            stage = .confirm
        }
    }

    private func submit() {
        let tags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let effectiveOwned: Set<StorePlatform> = (statusID == "wishlist") ? [] : ownedPlatforms
        store.addGameFromSuggestion(
            selectedSuggestion,
            title: title,
            summary: summary,
            statusID: statusID,
            ownedPlatforms: effectiveOwned,
            playingDeviceIDs: statusID == "playing" ? playingDeviceIDs : [],
            rating: rating,
            tags: tags,
            collectionIDs: Array(selectedCollectionIDs),
            notes: notes
        )
        dismiss()
    }
}

private struct FlowRowChips<Item: Identifiable, Content: View>: View {
    let items: [Item]
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                content(item)
            }
        }
    }
}
