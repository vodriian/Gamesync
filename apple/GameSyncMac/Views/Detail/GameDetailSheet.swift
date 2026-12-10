import GameSyncCore
import SwiftUI

/// Focused two-page game detail sheet ("open book"):
/// Left page holds the physical cover, active device, playtime, and Best on badge.
/// Right page switches cleanly between Personal edits, Play now profile, and Best on evidence.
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
                        .frame(width: 300)

                    Divider()

                    rightPage(for: game)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 880, height: 630)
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
            } else if let deviceID = game.personal.activeDeviceID,
                      let device = store.definitions.device(for: deviceID) {
                Label(device.name, systemImage: device.symbolName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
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

                if let steam = game.steam {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Playtime")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack {
                            Text(game.formattedPlaytime)
                                .font(.title3.weight(.semibold).monospacedDigit())
                            Spacer()
                            if let days = steam.lastPlayedDaysAgo {
                                Text(days == 0 ? "Played today" : "\(days)d ago")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if steam.platformPlaytime.totalMinutes > 0 {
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

                if let effective = game.effectiveBestOn {
                    Button {
                        store.openedDetailTab = .bestOn
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: effective.symbolName)
                                .foregroundStyle(bestOnColor(effective))
                                .font(.system(size: 16))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Best on \(effective.label)")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(game.personal.setupPreference == nil ? "From setup evidence" : "Personal choice")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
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
                    platformsMatrixCard(for: game)
                    Divider()
                    storeSection(for: game)
                } else {
                    switch store.openedDetailTab {
                    case .personal:
                        personalSection(for: game)
                        Divider()
                        storeSection(for: game)
                    case .playNow:
                        PlayNowProfileEditorSection(game: game, store: store)
                    case .bestOn:
                        BestOnDetailSection(game: game, store: store)
                    }
                }
            }
            .padding(24)
        }
    }

    private func personalSection(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Status")
                        .font(.caption)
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
                    .frame(width: 156)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Playing on")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker(
                        "Playing on",
                        selection: Binding(
                            get: { game.personal.activeDeviceID },
                            set: { store.setActiveDevice($0, for: game.id) }
                        )
                    ) {
                        Text("None").tag(String?.none)
                        Divider()
                        ForEach(store.definitions.devices) { device in
                            Label(device.name, systemImage: device.symbolName)
                                .tag(Optional(device.id))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 156)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Rating")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                let target = star * 2
                                store.setRating(game.personal.rating == target ? nil : target, for: game.id)
                            } label: {
                                Image(systemName: star <= game.wholeStars ? "star.fill" : "star")
                                    .font(.system(size: 15))
                                    .foregroundStyle(star <= game.wholeStars ? .orange : .secondary.opacity(0.4))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            platformsMatrixCard(for: game)

            if !store.definitions.devices.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ready on devices")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(store.definitions.devices) { device in
                            let installed = game.associatedDeviceIDs.contains(device.id)
                            Button {
                                store.toggleInstalledDevice(device.id, for: game.id)
                            } label: {
                                Label(device.name, systemImage: device.symbolName)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(installed ? Color.white : Color.primary)
                                    .background(
                                        installed ? Color.accentColor : Color.primary.opacity(0.07),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !store.definitions.collections.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Collections")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(store.definitions.collections) { collection in
                                let included = game.personal.collectionIDs.contains(collection.id)
                                Button {
                                    store.toggleCollection(collection.id, for: game.id)
                                } label: {
                                    Label(collection.name, systemImage: included ? "checkmark" : "folder")
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .foregroundStyle(included ? Color.white : Color.primary)
                                        .background(
                                            included ? Color.accentColor : Color.primary.opacity(0.07),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Tags")
                    .font(.caption)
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
                        .background(Color.primary.opacity(0.07), in: Capsule())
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

            VStack(alignment: .leading, spacing: 6) {
                Text("Notes")
                    .font(.caption)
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
                .frame(minHeight: 105)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                }
            }
        }
    }

    private func platformsMatrixCard(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Platforms")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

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
                            .font(.callout.weight(.medium))
                            .frame(width: 62, alignment: .leading)

                        Picker(
                            platform.label,
                            selection: Binding<Int>(
                                get: {
                                    switch currentState {
                                    case nil: 0
                                    case .available: 1
                                    case .owned: 2
                                    }
                                },
                                set: { idx in
                                    let next: PlatformAccessState? = switch idx {
                                    case 1: .available
                                    case 2: .owned
                                    default: nil
                                    }
                                    store.setPlatformAccess(next, for: platform, gameID: game.id)
                                }
                            )
                        ) {
                            Text("—").tag(0)
                            Text("Available").tag(1)
                            Text("Owned").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 204)

                        Spacer(minLength: 8)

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
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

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

    private func storeSection(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Store info")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Text(game.summary.isEmpty ? "No description saved." : game.summary)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let genres = game.steam?.genres, !genres.isEmpty {
                HStack(spacing: 6) {
                    ForEach(genres, id: \.self) { genre in
                        Text(genre)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.05), in: Capsule())
                    }
                }
            }
        }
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

    private func bestOnColor(_ target: BestOnTarget) -> Color {
        switch target {
        case .steamDeck: .blue
        case .pc: .purple
        case .both: .green
        case .needsReview: .orange
        }
    }
}

/// Editable personal Play now overrides; never overwritten by estimates or AI analysis.
private struct PlayNowProfileEditorSection: View {
    let game: Game
    let store: AppStore

    private var resolved: (profile: PlayNowProfile, source: ProfileSource) {
        PlayNowSelector.resolvedProfile(for: game)
    }

    private var hasOverride: Bool {
        game.personal.playNowOverride != nil
    }

    var body: some View {
        let profile = resolved.profile

        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Session profile")
                        .font(.headline)
                    Text(hasOverride ? "Using your manual overrides" : "Using \(resolved.source.label.lowercased()) values")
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
                    Button("Reset to Estimate") {
                        store.setPlayNowOverride(nil, for: game.id)
                    }
                    .controlSize(.small)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                effortRow("Mechanical effort", value: profile.mechanicalEffort) { newValue in
                    updateProfile { $0.mechanicalEffort = newValue }
                }
                effortRow("Cognitive effort", value: profile.cognitiveEffort) { newValue in
                    updateProfile { $0.cognitiveEffort = newValue }
                }
                effortRow("Narrative load", value: profile.narrativeEffort) { newValue in
                    updateProfile { $0.narrativeEffort = newValue }
                }
                effortRow("Onboarding friction", value: profile.onboardingEffort) { newValue in
                    updateProfile { $0.onboardingEffort = newValue }
                }
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stopping flexibility")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker(
                        "Stopping",
                        selection: Binding(
                            get: { profile.stopping },
                            set: { newValue in updateProfile { $0.stopping = newValue } }
                        )
                    ) {
                        ForEach(PlayStopping.allCases, id: \.self) { stopping in
                            Text(stopping.label).tag(stopping)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("Brain dead ready")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Label(
                        profile.isBrainDeadFriendly ? "Yes" : "No",
                        systemImage: profile.isBrainDeadFriendly ? "checkmark.circle.fill" : "minus.circle"
                    )
                    .font(.callout.weight(.medium))
                    .foregroundStyle(profile.isBrainDeadFriendly ? .green : .secondary)
                }
            }

            HStack(spacing: 20) {
                minuteStepper("Min session", value: profile.minSessionMinutes, range: 5...120, step: 5) { newValue in
                    updateProfile {
                        $0.minSessionMinutes = newValue
                        if $0.idealSessionMinutes < newValue { $0.idealSessionMinutes = newValue }
                    }
                }
                minuteStepper("Ideal session", value: profile.idealSessionMinutes, range: 10...180, step: 5) { newValue in
                    updateProfile {
                        $0.idealSessionMinutes = newValue
                        if $0.minSessionMinutes > newValue { $0.minSessionMinutes = newValue }
                    }
                }
                minuteStepper("Setup time", value: profile.setupMinutes, range: 0...15, step: 1) { newValue in
                    updateProfile { $0.setupMinutes = newValue }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Activities")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(PlayActivity.allCases) { activity in
                        let selected = profile.activities.contains(activity)
                        Button {
                            updateProfile { p in
                                if let idx = p.activities.firstIndex(of: activity) {
                                    p.activities.remove(at: idx)
                                } else {
                                    p.activities.append(activity)
                                }
                            }
                        } label: {
                            Label(activity.label, systemImage: activity.symbolName)
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(
                                    selected ? Color.accentColor : Color.primary.opacity(0.06),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            Toggle(
                "Exclude this game from Play now suggestions",
                isOn: Binding(
                    get: { game.personal.playNowExcluded },
                    set: { store.setPlayNowExcluded($0, for: game.id) }
                )
            )
        }
    }

    private func updateProfile(_ mutation: (inout PlayNowProfile) -> Void) {
        var next = resolved.profile
        next.isRuleEstimate = false
        mutation(&next)
        store.setPlayNowOverride(next, for: game.id)
    }

    private func effortRow(_ title: String, value: PlayEffort, onChange: @escaping (PlayEffort) -> Void) -> some View {
        GridRow {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            Picker(title, selection: Binding(get: { value }, set: onChange)) {
                ForEach(PlayEffort.allCases, id: \.self) { effort in
                    Text(effort.label).tag(effort)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
        }
    }

    private func minuteStepper(
        _ title: String,
        value: Int,
        range: ClosedRange<Int>,
        step: Int,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Stepper(
                value: Binding(get: { value }, set: onChange),
                in: range,
                step: step
            ) {
                Text("\(value)m")
                    .font(.callout.weight(.medium).monospacedDigit())
                    .frame(width: 44, alignment: .leading)
            }
        }
    }
}

/// Best on evidence and personal setup override kept visibly distinct.
private struct BestOnDetailSection: View {
    let game: Game
    let store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your preference")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    "Preference",
                    selection: Binding(
                        get: { game.personal.setupPreference },
                        set: { store.setSetupPreference($0, for: game.id) }
                    )
                ) {
                    Text("Automatic").tag(SetupPreference?.none)
                    ForEach(SetupPreference.allCases) { pref in
                        Text(pref.label).tag(Optional(pref))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text("Personal choices override the displayed Best on label without replacing setup evidence.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let steam = game.steam {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ProtonDB (community report)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(steam.protonDBTier.map { $0.capitalized } ?? "Not fetched yet")
                            .font(.callout.weight(.medium))
                    }
                    Spacer()
                    Button(steam.protonDBTier == nil ? "Fetch ProtonDB" : "Refresh") {
                        store.fetchProtonDBTier(for: game.id)
                    }
                    .controlSize(.small)
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if let assessment = game.bestOn {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Setup evidence")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Automatic: \(assessment.recommendation.label)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    SetupFitCard(title: "Steam Deck", symbol: "gamecontroller", fit: assessment.steamDeck)
                    SetupFitCard(title: "Desktop / PC", symbol: "desktopcomputer", fit: assessment.pc)
                }
            } else {
                ContentUnavailableView {
                    Label("No setup evidence yet", systemImage: "checkmark.seal")
                } description: {
                    Text("Connect Steam and ProtonDB in Batch 4 to evaluate setup compatibility, or pick your preference above.")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
        }
    }
}

private struct SetupFitCard: View {
    let title: String
    let symbol: String
    let fit: SetupFit

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: symbol)
                    .font(.headline)
                Spacer()
                if let blocker = fit.blocker, !blocker.isEmpty {
                    Text("Blocked")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.red.opacity(0.12), in: Capsule())
                } else if let score = fit.score {
                    Text("\(score)%")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(score >= 75 ? .green : (score >= 50 ? .orange : .red))
                } else {
                    Text("Unknown")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let score = fit.score, fit.blocker == nil {
                ProgressView(value: Double(score), total: 100)
                    .tint(score >= 75 ? .green : (score >= 50 ? .orange : .red))
            }

            if let blocker = fit.blocker, !blocker.isEmpty {
                Label(blocker, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Text(fit.reason)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
    }
}
