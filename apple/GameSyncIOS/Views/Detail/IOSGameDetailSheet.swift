import GameSyncCore
import SwiftUI

private enum IOSDetailTab: String, CaseIterable, Identifiable {
    case about
    case personal
    case playNow

    var id: String { rawValue }

    var label: String {
        switch self {
        case .about: "About"
        case .personal: "Personal"
        case .playNow: "Play now"
        }
    }
}

struct IOSGameDetailSheet: View {
    let gameID: UUID
    let store: IOSAppStore

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: IOSDetailTab = .about
    @State private var hapticCounter = 0
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            if let game = store.game(id: gameID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        heroHeader(for: game)
                            .padding(.horizontal, 20)

                        if !game.isWishlisted {
                            Picker("Section", selection: $selectedTab) {
                                ForEach(IOSDetailTab.allCases) { tab in
                                    Text(tab.label).tag(tab)
                                }
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal, 20)

                            switch selectedTab {
                            case .about:
                                IOSAboutGameSection(game: game, store: store)
                            case .personal:
                                IOSPersonalDetailSection(
                                    game: game,
                                    store: store,
                                    onHaptic: { hapticCounter += 1 }
                                )
                            case .playNow:
                                IOSPlayNowDetailSection(
                                    game: game,
                                    store: store,
                                    onHaptic: { hapticCounter += 1 }
                                )
                            }
                        } else {
                            IOSAboutGameSection(game: game, store: store)

                            IOSPlatformsCard(
                                game: game,
                                store: store,
                                onHaptic: { hapticCounter += 1 }
                            )
                            .padding(.horizontal, 20)
                        }
                    }
                    .padding(.vertical, 16)
                }
                .background(Color(.systemGroupedBackground))
                .navigationTitle(game.title)
                .navigationBarTitleDisplayMode(.inline)
                .sensoryFeedback(.selection, trigger: hapticCounter)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if !game.isWishlisted {
                            Button {
                                hapticCounter += 1
                                store.toggleFavorite(for: game.id)
                            } label: {
                                Image(systemName: game.personal.favorite ? "heart.fill" : "heart")
                                    .foregroundStyle(game.personal.favorite ? .pink : .secondary)
                            }
                        }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                store.enrichAboutMetadata(for: game.id)
                            } label: {
                                Label("Refresh About Info", systemImage: "arrow.clockwise")
                            }
                            Button(game.personal.hidden ? "Unhide Game" : "Hide Game") {
                                store.setHidden(!game.personal.hidden, for: game.id)
                            }
                            Divider()
                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Label("Delete Game", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }

                        Button("Done") { dismiss() }
                    }
                }
                .confirmationDialog("Delete “\(game.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete Game", role: .destructive) {
                        store.deleteGame(id: game.id)
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if game.steam != nil {
                        Text("Steam sync will skip this game unless “Add deleted games on sync” is enabled in Settings.")
                    } else {
                        Text("Removes this game from your library.")
                    }
                }
                .onAppear {
                    #if DEBUG
                    if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--detail-tab=") }) {
                        let raw = String(arg.dropFirst("--detail-tab=".count))
                        if let parsed = IOSDetailTab(rawValue: raw) {
                            selectedTab = parsed
                        }
                    }
                    #endif
                }
            }
        }
    }

    private func heroHeader(for game: Game) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IOSCoverArtwork(
                title: game.title,
                coverResource: game.coverResource,
                cornerRadius: 12,
                maxPixelSize: 400
            )
            .frame(width: 84)
            .shadow(color: .black.opacity(0.14), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: 6) {
                Text(game.title)
                    .font(.headline)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    if let playtime = game.formattedPlaytimeOrNil {
                        Text(playtime)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    let activeDevices = store.definitions.devices.filter { game.associatedDeviceIDs.contains($0.id) }
                    if !activeDevices.isEmpty {
                        if game.hasPlaytime {
                            Text("·")
                                .foregroundStyle(.tertiary)
                        }
                        Label(
                            activeDevices.map(\.name).joined(separator: " · "),
                            systemImage: activeDevices[0].symbolName
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                    }
                }

                if !game.isWishlisted {
                    HStack(spacing: 6) {
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                hapticCounter += 1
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
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Simplified Personal Tab

private struct IOSPersonalDetailSection: View {
    let game: Game
    let store: IOSAppStore
    let onHaptic: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // 1. Status + Playing on (one clean card)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Status")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Picker(
                        "Status",
                        selection: Binding(
                            get: { game.personal.statusID },
                            set: {
                                onHaptic()
                                store.setStatus($0, for: game.id)
                            }
                        )
                    ) {
                        ForEach(store.definitions.statuses) { status in
                            Text(status.name).tag(status.id)
                        }
                    }
                    .labelsHidden()
                    .tint(.accentColor)
                }

                if !store.definitions.devices.isEmpty {
                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Playing on")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(store.definitions.devices) { device in
                                    let active = game.associatedDeviceIDs.contains(device.id)
                                    Button {
                                        onHaptic()
                                        withAnimation(.snappy(duration: 0.16)) {
                                            store.togglePlayingDevice(device.id, for: game.id)
                                        }
                                    } label: {
                                        Label(device.name, systemImage: device.symbolName)
                                            .font(.subheadline.weight(active ? .semibold : .regular))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .foregroundStyle(active ? Color.accentColor : Color.primary)
                                            .background(
                                                active ? Color.accentColor.opacity(0.14) : Color(.tertiarySystemGroupedBackground),
                                                in: Capsule()
                                            )
                                            .overlay {
                                                Capsule()
                                                    .strokeBorder(
                                                        active ? Color.accentColor.opacity(0.42) : Color.clear,
                                                        lineWidth: 1
                                                    )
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
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // 2. Calm Platforms card (no loud blue "—" segments)
            IOSPlatformsCard(game: game, store: store, onHaptic: onHaptic)

            // 3. Notes
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)

                TextEditor(
                    text: Binding(
                        get: { game.personal.notes },
                        set: { store.setNotes($0, for: game.id) }
                    )
                )
                .scrollContentBackground(.hidden)
                .font(.body)
                .frame(minHeight: 100)
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(.horizontal, 20)
    }
}

private struct IOSPlatformsCard: View {
    let game: Game
    let store: IOSAppStore
    let onHaptic: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Platforms")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                ForEach(Array(StorePlatform.allCases.enumerated()), id: \.element.id) { index, platform in
                    let currentState = game.platformAccess(for: platform)
                    let copy = game.platformCopy(for: platform)

                    HStack(spacing: 10) {
                        Image(systemName: platform.symbolName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(currentState == .owned ? Color.accentColor : Color.secondary)
                            .frame(width: 20)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(platform.label)
                                .font(.subheadline.weight(currentState == .owned ? .semibold : .regular))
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
                                    HStack(spacing: 3) {
                                        Text(copy.format?.label ?? copy.source.label)
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.system(size: 8))
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                .tint(.secondary)
                            }
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            quietPill(
                                title: "Avail",
                                active: currentState == .available,
                                tint: .secondary,
                                showCheckmark: false
                            ) {
                                onHaptic()
                                withAnimation(.snappy(duration: 0.16)) {
                                    store.setPlatformAccess(currentState == .available ? nil : .available, for: platform, gameID: game.id)
                                }
                            }

                            quietPill(
                                title: "Owned",
                                active: currentState == .owned,
                                tint: .accentColor,
                                showCheckmark: true
                            ) {
                                onHaptic()
                                withAnimation(.snappy(duration: 0.16)) {
                                    store.setPlatformAccess(currentState == .owned ? nil : .owned, for: platform, gameID: game.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if index < StorePlatform.allCases.count - 1 {
                        Divider()
                            .padding(.leading, 44)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func quietPill(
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
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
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
                            ? (tint == .secondary ? Color.primary.opacity(0.20) : tint.opacity(0.42))
                            : Color.primary.opacity(0.09),
                        lineWidth: 0.85
                    )
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Simplified Play now Tab (1 Complexity Slider + Time Chips + Activities)

private struct IOSPlayNowDetailSection: View {
    let game: Game
    let store: IOSAppStore
    let onHaptic: () -> Void

    private let timeSlots: [PlayTimeBudget] = [.minutes15, .minutes30, .minutes60, .minutes90]

    var body: some View {
        let resolved = PlayNowSelector.resolvedProfile(for: game)
        let profile = resolved.profile
        let level = profile.complexityLevel
        let activeSlot = profile.preferredTimeSlot

        VStack(alignment: .leading, spacing: 20) {
            // 1. Complexity Slider
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Complexity")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(complexityTitle(level))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(complexityColor(level))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(complexityColor(level).opacity(0.14), in: Capsule())
                }

                Slider(
                    value: Binding<Double>(
                        get: { Double(level) },
                        set: { next in
                            let snapped = Int(next.rounded())
                            if snapped != level {
                                onHaptic()
                                updateProfile(from: profile) { $0.applyComplexityLevel(snapped) }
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
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // 2. Time Slot Chips
            VStack(alignment: .leading, spacing: 10) {
                Text("Ideal session")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)

                HStack(spacing: 8) {
                    ForEach(timeSlots) { slot in
                        let selected = activeSlot == slot
                        Button {
                            onHaptic()
                            withAnimation(.snappy(duration: 0.16)) {
                                updateProfile(from: profile) { $0.applyTimeSlot(slot) }
                            }
                        } label: {
                            Text(slot.label)
                                .font(.subheadline.weight(selected ? .semibold : .medium).monospacedDigit())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(
                                    selected ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 3. Activities Chips
            VStack(alignment: .leading, spacing: 10) {
                Text("Activities")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 102), spacing: 8)], spacing: 8) {
                    ForEach(PlayActivity.allCases) { activity in
                        let active = profile.activities.contains(activity)
                        Button {
                            onHaptic()
                            withAnimation(.snappy(duration: 0.16)) {
                                updateProfile(from: profile) { draft in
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
                                .padding(.vertical, 9)
                                .foregroundStyle(active ? Color.white : Color.primary)
                                .background(
                                    active ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 4. Quiet exclusion & reset
            VStack(spacing: 0) {
                Toggle(
                    "Exclude from Play now",
                    isOn: Binding(
                        get: { game.personal.playNowExcluded },
                        set: {
                            onHaptic()
                            store.setPlayNowExcluded($0, for: game.id)
                        }
                    )
                )
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if game.personal.playNowOverride != nil {
                    Divider()
                        .padding(.leading, 16)
                    Button("Reset to Estimate", role: .destructive) {
                        onHaptic()
                        store.setPlayNowOverride(nil, for: game.id)
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.horizontal, 20)
    }

    private func updateProfile(from current: PlayNowProfile, _ edit: (inout PlayNowProfile) -> Void) {
        var draft = current
        edit(&draft)
        draft.isRuleEstimate = false
        store.setPlayNowOverride(draft, for: game.id)
    }

    private func complexityTitle(_ level: Int) -> String {
        switch level {
        case ...0: "Chill · Autopilot"
        case 2...: "Deep"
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
        case ...0: "Easy to pick up and pause anytime — eligible for Autopilot."
        case 2...: "Demanding mechanics or story — best with focus and time."
        default: "Engaging sessions with natural checkpoints."
        }
    }
}

// MARK: - Rich About Game Tab (Tags, Screenshots, Critic Score, Videos, Overview)

private struct IOSAboutGameSection: View {
    let game: Game
    let store: IOSAppStore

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
            // 1. Genre & Feature Pills
            if !genreAndFeaturePills.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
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
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
            }

            // 2. 16:9 Screenshot Carousel (disk + memory cached)
            if !about.screenshotURLs.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(about.screenshotURLs, id: \.self) { rawURL in
                            IOSCachedRemoteImage(urlString: rawURL, maxPixelSize: 640)
                                .frame(width: 316, height: 178)
                                .clipShape(.rect(cornerRadius: 16, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                                }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
            }

            // 3. Critics Consensus Card (original verdict design + direct source link)
            if let critic = about.criticSummary {
                iosCriticConsensusCard(critic: critic)
                    .padding(.horizontal, 20)
            }

            // 4. Videos / Trailers Carousel (disk + memory cached thumbnails)
            if !about.videos.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Videos")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)

                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(about.videos) { video in
                                if let linkURL = URL(string: video.videoURL) {
                                    Link(destination: linkURL) {
                                        ZStack(alignment: .bottomLeading) {
                                            IOSCachedRemoteImage(urlString: video.thumbnailURL, maxPixelSize: 520)
                                                .frame(width: 264, height: 148)

                                            LinearGradient(
                                                colors: [.clear, .black.opacity(0.76)],
                                                startPoint: .center,
                                                endPoint: .bottom
                                            )

                                            HStack(spacing: 7) {
                                                Image(systemName: "play.circle.fill")
                                                    .font(.title3)
                                                    .foregroundStyle(.white)
                                                Text(video.title)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                            }
                                            .padding(12)
                                        }
                                        .frame(width: 264, height: 148)
                                        .clipShape(.rect(cornerRadius: 16, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                }
            }

            // 5. Overview, Facts & Refresh Info
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Overview")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            showMatchPicker.toggle()
                        }
                        if showMatchPicker && suggestedMatches.isEmpty {
                            loadInitialMatchSuggestions()
                        }
                    } label: {
                        Label(showMatchPicker ? "Hide" : "Fix match", systemImage: "magnifyingglass")
                            .font(.caption.weight(.semibold))
                    }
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
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .disabled(isEnriching)
                }

                if showMatchPicker || (needsMatch && !isEnriching) {
                    iosMatchSuggestionsCard
                }

                Text(about.summary ?? "No description saved yet.")
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.88))

                let hasFacts = about.releaseYear != nil || !about.developers.isEmpty || !about.publishers.isEmpty || about.sourceLabel != nil
                if hasFacts {
                    VStack(spacing: 0) {
                        if let year = about.releaseYear {
                            factRow("Released", value: year)
                        }
                        if !about.developers.isEmpty {
                            if about.releaseYear != nil { Divider().padding(.leading, 16) }
                            factRow("Developer", value: about.developers.joined(separator: ", "))
                        }
                        if !about.publishers.isEmpty && about.publishers != about.developers {
                            Divider().padding(.leading, 16)
                            factRow("Publisher", value: about.publishers.joined(separator: ", "))
                        }
                        if let sourceLabel = about.sourceLabel {
                            Divider().padding(.leading, 16)
                            factRow("Sources", value: sourceLabel)
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if let rawURL = about.storeURL, let storeURL = URL(string: rawURL) {
                    Link(destination: storeURL) {
                        Label("Open on Steam Store", systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 20)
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

    private var iosMatchSuggestionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(needsMatch ? "Match cover & details" : "Replace cover & About info")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search title…", text: $matchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if isSearchingMatches {
                    ProgressView()
                        .controlSize(.mini)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if !suggestedMatches.isEmpty {
                VStack(spacing: 8) {
                    ForEach(suggestedMatches.prefix(5)) { item in
                        HStack(spacing: 10) {
                            if let coverURL = item.coverURL {
                                IOSCachedRemoteImage(urlString: coverURL, maxPixelSize: 180)
                                    .frame(width: 34, height: 46)
                                    .clipShape(.rect(cornerRadius: 6, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text([item.releaseYear, item.sourceName].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Use") {
                                showMatchPicker = false
                                store.applyMatchedSuggestion(item, to: game.id, replaceCover: true)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(isEnriching)
                        }
                    }
                }
            } else if hasSearchedMatches && !isSearchingMatches {
                Text(
                    store.activeSearchProviderLabel == "Steam"
                        ? "No Steam match found. Add a free RAWG key in Settings for Switch/PS5 and non-Steam titles."
                        : "No matches found. Try shortening the title."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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

    private func iosCriticConsensusCard(critic: CriticReviewSummary) -> some View {
        let verdict = critic.verdict
        let tone = iosVerdictColor(verdict)
        let ratio = max(0, min(1, Double(critic.score) / 100.0))

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tone.opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: verdict.symbolName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(tone)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(verdict.label)
                        .font(.subheadline.weight(.bold))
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
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(critic.score, format: .number)
                            .font(.system(size: 30, weight: .bold).monospacedDigit())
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
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                if let rec = critic.recommendPercent {
                    Divider()
                        .frame(height: 58)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(rec)%")
                            .font(.system(size: 30, weight: .bold).monospacedDigit())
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
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }

            if let destination = critic.resolvedURL(for: game.title) {
                Divider()
                Link(destination: destination) {
                    HStack {
                        Text("Read critic reviews on \(critic.sourceName)")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(tone)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func iosVerdictColor(_ verdict: CriticVerdict) -> Color {
        switch verdict {
        case .certifiedHit: Color(red: 0.88, green: 0.24, blue: 0.19)
        case .freshPick: Color(red: 0.13, green: 0.62, blue: 0.36)
        case .mixed: Color(red: 0.84, green: 0.53, blue: 0.10)
        case .rough: Color.secondary
        }
    }

    private func factRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}
