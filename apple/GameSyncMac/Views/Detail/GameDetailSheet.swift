import GameSyncCore
import SwiftUI

/// Focused two-page game detail sheet:
/// Left page holds the physical cover, quick Steam launch, and playtime.
/// Right page switches cleanly between Personal, Play now, and About.
struct GameDetailSheet: View {
    let gameID: UUID
    @Bindable var store: AppStore

    @Environment(\.dismiss) private var dismiss
    @State private var newTagText = ""

    var body: some View {
        if let game = store.game(id: gameID) {
            VStack(spacing: 0) {
                topBar(for: game)

                Divider()

                HStack(alignment: .top, spacing: 0) {
                    leftPage(for: game)
                        .frame(width: 288)

                    Divider()

                    rightPage(for: game)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 880, height: 640)
            .background(Color(nsColor: .windowBackgroundColor))
        } else {
            EmptyView()
        }
    }

    private func topBar(for game: Game) -> some View {
        HStack(spacing: 12) {
            Text(game.title)
                .font(.headline)
                .lineLimit(1)

            if game.isWishlisted {
                Text("Wishlist")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            } else {
                let activeDevices = store.definitions.devices.filter { game.associatedDeviceIDs.contains($0.id) }
                if !activeDevices.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: activeDevices[0].symbolName)
                        Text(activeDevices.map(\.name).joined(separator: " · "))
                            .lineLimit(1)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
            }

            Spacer()

            if !game.isWishlisted {
                Picker("Section", selection: $store.openedDetailTab) {
                    ForEach(GameDetailTab.allCases) { tab in
                        Text(tab.label).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 248)

                Button {
                    store.toggleFavorite(for: game.id)
                } label: {
                    Image(systemName: game.personal.favorite ? "heart.fill" : "heart")
                        .foregroundStyle(game.personal.favorite ? .pink : .secondary)
                }
                .buttonStyle(.plain)
                .help(game.personal.favorite ? "Remove from Favorites" : "Add to Favorites")
            }

            Button("Done") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func leftPage(for game: Game) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GameCoverArtwork(
                    title: game.title,
                    coverResource: game.coverResource,
                    cornerRadius: 12,
                    maxPixelSize: 800
                )
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)

                if store.isInstalledLocally(game) {
                    Button {
                        store.launchInSteam(game)
                    } label: {
                        Label("Launch in Steam", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                if game.hasPlaytime {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Playtime")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Menu {
                                Button("+ 15 min") { store.logManualPlaytime(minutes: 15, for: game.id) }
                                Button("+ 30 min") { store.logManualPlaytime(minutes: 30, for: game.id) }
                                Button("+ 1 hour") { store.logManualPlaytime(minutes: 60, for: game.id) }
                                if (game.personal.manualPlaytimeMinutes ?? 0) > 0 {
                                    Divider()
                                    Button("Clear manual time", role: .destructive) {
                                        store.clearManualPlaytime(for: game.id)
                                    }
                                }
                            } label: {
                                Image(systemName: "plus.circle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }

                        HStack {
                            if let playtime = game.formattedPlaytimeOrNil {
                                Text(playtime)
                                    .font(.title3.weight(.semibold).monospacedDigit())
                            }
                            Spacer()
                            if let days = game.steam?.lastPlayedDaysAgo {
                                Text(days == 0 ? "Played today" : "\(days)d ago")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let steam = game.steam, steam.platformPlaytime.totalMinutes > 0 {
                            HStack(spacing: 6) {
                                platformBadge("Mac", minutes: steam.platformPlaytime.mac)
                                platformBadge("Deck", minutes: steam.platformPlaytime.deck)
                                platformBadge("Win", minutes: steam.platformPlaytime.windows)
                                platformBadge("Linux", minutes: steam.platformPlaytime.linux)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(20)
        }
    }

    @ViewBuilder
    private func rightPage(for game: Game) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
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
            .padding(24)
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
            if !store.definitions.collections.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Collections")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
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
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Tags")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    ForEach(game.personal.tags, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text(tag)
                                .font(.caption)
                            Button {
                                store.removeTag(tag, from: game.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }

                    TextField("Add tag…", text: $newTagText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .frame(width: 96)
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

    @ViewBuilder
    private func platformBadge(_ name: String, minutes: Int) -> some View {
        if minutes > 0 {
            let hours = max(1, minutes / 60)
            Text("\(name) \(hours)h")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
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

    private var about: GameAboutMetadata {
        game.effectiveAbout
    }

    private var isEnriching: Bool {
        store.enrichingGameIDs.contains(game.id)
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
            if !about.isCacheFresh && !about.hasRichMedia {
                store.enrichAboutMetadata(for: game.id, silent: true)
            }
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
