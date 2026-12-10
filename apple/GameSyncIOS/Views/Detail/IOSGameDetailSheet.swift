import GameSyncCore
import SwiftUI

struct IOSGameDetailSheet: View {
    let gameID: UUID
    let store: IOSAppStore

    @Environment(\.dismiss) private var dismiss
    @State private var selectedSection = 0
    @State private var hapticCounter = 0

    var body: some View {
        NavigationStack {
            if let game = store.game(id: gameID) {
                Form {
                    Section {
                        HStack(alignment: .top, spacing: 14) {
                            IOSCoverArtwork(title: game.title, coverResource: game.coverResource, cornerRadius: 10, maxPixelSize: 400)
                                .frame(width: 96)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(game.title)
                                    .font(.headline)
                                Text(game.formattedPlaytime)
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                if let deviceID = game.personal.activeDeviceID,
                                   let device = store.definitions.device(for: deviceID) {
                                    Label(device.name, systemImage: device.symbolName)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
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
                                                    .foregroundStyle(star <= game.wholeStars ? .orange : .secondary.opacity(0.4))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }

                    if !game.isWishlisted {
                        Section {
                            Picker("Section", selection: $selectedSection) {
                                Text("Personal").tag(0)
                                Text("Play now").tag(1)
                                Text("Best on").tag(2)
                            }
                            .pickerStyle(.segmented)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

                        if selectedSection == 0 {
                            personalSections(for: game)
                        } else if selectedSection == 1 {
                            playNowSection(for: game)
                        } else {
                            bestOnSection(for: game)
                        }
                    } else {
                        platformsSection(for: game)

                        Section("Store Info") {
                            Text(game.summary.isEmpty ? "No description." : game.summary)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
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
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func personalSections(for game: Game) -> some View {
        Section("Tracking") {
            Picker("Status", selection: Binding(get: { game.personal.statusID }, set: { store.setStatus($0, for: game.id) })) {
                ForEach(store.definitions.statuses) { status in
                    Text(status.name).tag(status.id)
                }
            }

            Picker("Playing on", selection: Binding(get: { game.personal.activeDeviceID }, set: { store.setActiveDevice($0, for: game.id) })) {
                Text("None").tag(String?.none)
                ForEach(store.definitions.devices) { device in
                    Text(device.name).tag(Optional(device.id))
                }
            }
        }

        platformsSection(for: game)

        Section("Ready on Devices") {
            ForEach(store.definitions.devices) { device in
                Toggle(
                    device.name,
                    isOn: Binding(
                        get: { game.associatedDeviceIDs.contains(device.id) },
                        set: { _ in store.toggleInstalledDevice(device.id, for: game.id) }
                    )
                )
            }
        }

        Section("Notes") {
            TextEditor(
                text: Binding(
                    get: { game.personal.notes },
                    set: { store.setNotes($0, for: game.id) }
                )
            )
            .frame(minHeight: 90)
        }

        Section("About") {
            Text(game.summary.isEmpty ? "No description saved." : game.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func platformsSection(for game: Game) -> some View {
        Section {
            ForEach(StorePlatform.allCases) { platform in
                let currentState = game.platformAccess(for: platform)
                let copy = game.platformCopy(for: platform)

                HStack(spacing: 10) {
                    Image(systemName: platform.symbolName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(currentState == .owned ? Color.accentColor : Color.secondary)
                        .frame(width: 20)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(platform.label)
                            .font(.subheadline.weight(.medium))

                        if let copy, copy.state == .owned {
                            let details = [copy.format?.label, copy.source.label].compactMap { $0 }.joined(separator: " · ")
                            Text(details)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 6)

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
                                hapticCounter += 1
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
                        Text("Avail").tag(1)
                        Text("Owned").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 154)

                    if currentState == .owned {
                        Menu {
                            Button("Unspecified") {
                                store.setPlatformFormat(nil, for: platform, gameID: game.id)
                            }
                            ForEach(CopyFormat.allCases) { format in
                                Button {
                                    store.setPlatformFormat(format, for: platform, gameID: game.id)
                                } label: {
                                    if copy?.format == format {
                                        Label(format.label, systemImage: "checkmark")
                                    } else {
                                        Text(format.label)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                        }
                        .accessibilityLabel("\(platform.label) copy format")
                    } else {
                        Color.clear
                            .frame(width: 22, height: 22)
                    }
                }
            }
        } header: {
            Text("Platforms")
        } footer: {
            Text("Mark where a game is available or owned. Owning a copy never changes your status or notes.")
        }
    }

    @ViewBuilder
    private func playNowSection(for game: Game) -> some View {
        let resolved = PlayNowSelector.resolvedProfile(for: game)
        let profile = resolved.profile

        Section("Session Profile (\(resolved.source.label))") {
            Picker("Mechanical", selection: profileBinding(game, profile, \.mechanicalEffort)) {
                ForEach(PlayEffort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker("Cognitive", selection: profileBinding(game, profile, \.cognitiveEffort)) {
                ForEach(PlayEffort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker("Stopping", selection: profileBinding(game, profile, \.stopping)) {
                ForEach(PlayStopping.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Stepper("Min session: \(profile.minSessionMinutes)m", value: profileBinding(game, profile, \.minSessionMinutes), in: 5...120, step: 5)
            Stepper("Ideal session: \(profile.idealSessionMinutes)m", value: profileBinding(game, profile, \.idealSessionMinutes), in: 10...180, step: 5)
            Toggle(
                "Exclude from Play now",
                isOn: Binding(
                    get: { game.personal.playNowExcluded },
                    set: { store.setPlayNowExcluded($0, for: game.id) }
                )
            )
            if game.personal.playNowOverride != nil {
                Button("Reset to Estimate", role: .destructive) {
                    store.setPlayNowOverride(nil, for: game.id)
                }
            }
        }
    }

    @ViewBuilder
    private func bestOnSection(for game: Game) -> some View {
        Section("Your Preference") {
            Picker("Best on", selection: Binding(get: { game.personal.setupPreference }, set: { store.setSetupPreference($0, for: game.id) })) {
                Text("Automatic").tag(SetupPreference?.none)
                ForEach(SetupPreference.allCases) { pref in
                    Text(pref.label).tag(Optional(pref))
                }
            }
        }

        if let steam = game.steam {
            Section("ProtonDB (Community)") {
                HStack {
                    Text(steam.protonDBTier?.capitalized ?? "Not fetched")
                    Spacer()
                    Button("Fetch") {
                        store.fetchProtonDBTier(for: game.id)
                    }
                }
            }
        }

        if let bestOn = game.bestOn {
            Section("Setup Evidence") {
                LabeledContent("Steam Deck", value: bestOn.steamDeck.blocker ?? bestOn.steamDeck.score.map { "\($0)%" } ?? "Unknown")
                LabeledContent("Desktop / PC", value: bestOn.pc.blocker ?? bestOn.pc.score.map { "\($0)%" } ?? "Unknown")
            }
        }
    }

    private func profileBinding<T>(
        _ game: Game,
        _ current: PlayNowProfile,
        _ keyPath: WritableKeyPath<PlayNowProfile, T>
    ) -> Binding<T> {
        Binding(
            get: { current[keyPath: keyPath] },
            set: { newValue in
                var updated = current
                updated.isRuleEstimate = false
                updated[keyPath: keyPath] = newValue
                store.setPlayNowOverride(updated, for: game.id)
            }
        )
    }
}
