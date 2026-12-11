import GameSyncCore
import SwiftUI

struct IOSSettingsView: View {
    @Bindable var store: IOSAppStore
    @State private var steamAPIKey = ""
    @State private var rawgAPIKey = ""
    @State private var igdbClientID = ""
    @State private var igdbClientSecret = ""
    @State private var newDeviceName = ""
    @State private var confirmReset = false
    @State private var confirmClearLibrary = false
    @State private var showingDuplicatesSheet = false

    var body: some View {
        NavigationStack {
            Form {
                Section("iCloud Sync") {
                    Toggle("Sync personal library", isOn: $store.iCloudSyncEnabled)
                    LabeledContent("Status", value: store.cloudSyncAvailability.statusLabel)
                    LabeledContent("Pending local edits", value: "\(store.dirtyPersonalCount)")
                    Toggle("Sync API keys with iCloud Keychain", isOn: $store.syncAPIKeysViaICloud)

                    if !store.conflicts.isEmpty {
                        Button("Review Conflicts (\(store.conflicts.count))") {
                            store.showConflictReview = true
                        }
                    }

                    #if DEBUG
                    Button("Test Conflict Review") {
                        store.simulateSampleConflict()
                    }
                    #endif
                }

                Section("Devices") {
                    ForEach(store.definitions.devices) { device in
                        Label(device.name, systemImage: device.symbolName)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.removeDevice(id: store.definitions.devices[idx].id)
                        }
                    }

                    HStack {
                        TextField("Add device (e.g. ROG Ally)", text: $newDeviceName)
                        Button("Add") {
                            store.addDevice(named: newDeviceName)
                            newDeviceName = ""
                        }
                        .disabled(newDeviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Steam") {
                    TextField("SteamID64 or profile URL", text: $store.steamAccountInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Steam Web API Key", text: $steamAPIKey)
                        .onChange(of: steamAPIKey) { _, val in
                            store.saveSecret(val, for: .steamAPIKey)
                        }
                    NavigationLink {
                        IOSRegionPickerView(selectedCode: $store.storeCountry)
                    } label: {
                        LabeledContent("Store Region", value: IOSRegionPickerView.label(for: store.storeCountry))
                    }
                    Toggle("Add deleted games on sync", isOn: $store.readdDeletedSteamGamesOnSync)
                    if !store.definitions.deletedSteamAppIDs.isEmpty {
                        Button("Reset Skipped Steam Games (\(store.definitions.deletedSteamAppIDs.count))") {
                            store.clearDeletedSteamGamesList()
                        }
                    }
                    Button {
                        store.syncSteamNow()
                    } label: {
                        HStack {
                            Text(store.isSyncingSteam ? "Syncing Steam…" : "Sync Steam Now")
                            Spacer()
                            if store.isSyncingSteam { ProgressView() }
                        }
                    }
                    .disabled(store.isSyncingSteam)
                }

                Section("Multi-Platform Import") {
                    Button {
                        store.activeImportSource = .switchList
                    } label: {
                        Label("Import Switch List", systemImage: "dpad")
                    }
                    Button {
                        store.activeImportSource = .playStation
                    } label: {
                        Label("Import from PlayStation (PS5)", systemImage: "tv")
                    }
                }

                Section {
                    if store.isEnrichingLibrary {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                ProgressView()
                                Text(store.libraryEnrichmentProgress ?? "Fetching covers & details…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Button("Cancel", role: .destructive) {
                                    store.cancelLibraryEnrichment()
                                }
                                .font(.caption.weight(.semibold))
                            }
                            ProgressView(value: store.libraryEnrichmentFraction, total: 1.0)
                        }
                    } else {
                        let missing = store.gamesNeedingMetadataCount
                        Button {
                            store.enrichMissingLibraryMetadata()
                        } label: {
                            HStack {
                                Label("Fetch Missing Covers & Details", systemImage: "photo.on.rectangle.angled")
                                Spacer()
                                if missing > 0 {
                                    Text("\(missing)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(missing == 0)
                    }

                    let dupCount = store.duplicateGroups.count
                    Button {
                        if dupCount > 0 {
                            showingDuplicatesSheet = true
                        } else {
                            store.showToast(title: "No duplicates found")
                        }
                    } label: {
                        HStack {
                            Label(dupCount > 0 ? "Review Duplicates" : "Find Duplicates", systemImage: "square.on.square")
                            Spacer()
                            if dupCount > 0 {
                                Text("\(dupCount)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.orange)
                            }
                        }
                    }

                    SecureField("RAWG API Key", text: $rawgAPIKey)
                        .onChange(of: rawgAPIKey) { _, val in
                            store.saveSecret(val, for: .rawgAPIKey)
                        }
                    Link("Get free RAWG API key", destination: URL(string: "https://rawg.io/apidocs")!)

                    TextField("Twitch Client ID (IGDB)", text: $igdbClientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: igdbClientID) { _, val in
                            store.saveSecret(val, for: .igdbClientID)
                        }
                    SecureField("Twitch Client Secret (IGDB)", text: $igdbClientSecret)
                        .onChange(of: igdbClientSecret) { _, val in
                            store.saveSecret(val, for: .igdbClientSecret)
                        }
                    Link("Create free Twitch / IGDB app", destination: URL(string: "https://dev.twitch.tv/console/apps")!)
                } header: {
                    Text("Game Catalog & Search (RAWG / IGDB)")
                } footer: {
                    Text("Stored in Keychain. Steam Store & OpenCritic work with no key; add RAWG or IGDB for Switch/PS5 exclusives, box art, and platform availability.")
                }

                Section("Appearance") {
                    Picker("Theme", selection: $store.appearanceMode) {
                        ForEach(IOSAppearanceMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Reduce card tilt & shimmer", isOn: $store.reduceMotionOverride)
                }

                Section {
                    Button("Clear Library (Start Fresh)", role: .destructive) {
                        confirmClearLibrary = true
                    }
                    Button("Reset to Sample Library") {
                        confirmReset = true
                    }
                } header: {
                    Text("Library Data")
                } footer: {
                    Text("Clear Library removes all dummy or local games so you can start clean with real data and iCloud sync. Statuses, devices, and Keychain keys stay intact.")
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                steamAPIKey = store.readSecret(.steamAPIKey)
                rawgAPIKey = store.readSecret(.rawgAPIKey)
                igdbClientID = store.readSecret(.igdbClientID)
                igdbClientSecret = store.readSecret(.igdbClientSecret)
            }
            .sheet(isPresented: $showingDuplicatesSheet) {
                IOSDuplicatesSheet(store: store)
            }
            .confirmationDialog("Delete all games and start fresh?", isPresented: $confirmClearLibrary) {
                Button("Delete All Games", role: .destructive) { store.clearLibrary() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes all games and collections while keeping your statuses, devices, and API keys.")
            }
            .confirmationDialog("Reset to Sample Library?", isPresented: $confirmReset) {
                Button("Reset", role: .destructive) { store.resetToSampleLibrary() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

private struct IOSRegionPickerView: View {
    @Binding var selectedCode: String
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    struct RegionOption: Identifiable, Hashable {
        let code: String
        let name: String
        var id: String { code }
        var displayLabel: String { "\(name) (\(code))" }
    }

    static let allRegions: [RegionOption] = {
        let english = Locale(identifier: "en_US")
        return Locale.Region.isoRegions
            .compactMap { region -> RegionOption? in
                let code = region.identifier
                guard code.count == 2, code.allSatisfy(\.isLetter) else { return nil }
                guard let name = english.localizedString(forRegionCode: code), !name.isEmpty else { return nil }
                return RegionOption(code: code.uppercased(), name: name)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    static func label(for code: String) -> String {
        let upper = code.uppercased()
        return allRegions.first(where: { $0.code == upper })?.displayLabel ?? upper
    }

    private var filtered: [RegionOption] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Self.allRegions }
        return Self.allRegions.filter {
            $0.name.localizedStandardContains(q) || $0.code.localizedStandardContains(q)
        }
    }

    var body: some View {
        List(filtered) { option in
            Button {
                selectedCode = option.code
                dismiss()
            } label: {
                HStack {
                    Text(option.name)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(option.code)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    if option.code.caseInsensitiveCompare(selectedCode) == .orderedSame {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        .navigationTitle("Store Region")
        .searchable(text: $searchText, prompt: "Search country (e.g. Ukraine, UA)")
    }
}

struct IOSAddGameSheet: View {
    let store: IOSAppStore
    @Environment(\.dismiss) private var dismiss

    @State private var steamInput = ""
    @State private var title = ""
    @State private var summary = ""
    @State private var statusID = "backlog"
    @State private var deviceID: String?
    @State private var isFetching = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Add from Steam (Optional)") {
                    TextField("Steam Store URL or App ID", text: $steamInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        fetchAndAddSteam()
                    } label: {
                        HStack {
                            Text("Fetch & Add from Steam")
                            Spacer()
                            if isFetching { ProgressView() }
                        }
                    }
                    .disabled(steamInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isFetching)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section("Or Add Manually") {
                    TextField("Title (e.g. Zelda, Astro Bot)", text: $title)
                    TextField("Short description", text: $summary)
                    Picker("Status", selection: $statusID) {
                        ForEach(store.definitions.statuses) { status in
                            Text(status.name).tag(status.id)
                        }
                    }
                    Picker("Playing on", selection: $deviceID) {
                        Text("None").tag(String?.none)
                        ForEach(store.definitions.devices) { device in
                            Text(device.name).tag(Optional(device.id))
                        }
                    }
                }
            }
            .navigationTitle("Add Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        store.addManualGame(title: title, summary: summary, statusID: statusID, deviceID: deviceID)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                statusID = store.definitions.defaultStatusID
            }
        }
    }

    private func fetchAndAddSteam() {
        errorMessage = nil
        isFetching = true
        let input = steamInput
        Task {
            defer { isFetching = false }
            do {
                try await store.addFromSteam(input: input, statusID: statusID, deviceID: deviceID)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct IOSConflictReviewSheet: View {
    let store: IOSAppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.conflicts.isEmpty {
                    ContentUnavailableView("All resolved", systemImage: "checkmark.circle.fill")
                } else {
                    ForEach(store.conflicts) { conflict in
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(conflict.gameTitle) · \(conflict.field.label)")
                                .font(.headline)
                            LabeledContent("This Device", value: conflict.localSummary)
                            LabeledContent("iCloud", value: conflict.remoteSummary)

                            HStack(spacing: 8) {
                                Button("Keep Local") {
                                    store.resolveConflict(conflict, choice: .keepLocal)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Use iCloud") {
                                    store.resolveConflict(conflict, choice: .useRemote)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                if conflict.field.supportsKeepBoth {
                                    Button("Keep Both") {
                                        store.resolveConflict(conflict, choice: .keepBoth)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Sync Conflicts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct IOSDuplicatesSheet: View {
    @Bindable var store: IOSAppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let groups = store.duplicateGroups
                if groups.isEmpty {
                    ContentUnavailableView("No duplicates found", systemImage: "checkmark.circle.fill")
                } else {
                    ForEach(groups) { group in
                        let primary = group.games.first!
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(primary.title)
                                    .font(.headline)
                                Spacer()
                                Text(group.reason.label)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            ForEach(group.games) { game in
                                HStack(spacing: 8) {
                                    Text(game.title)
                                        .font(.subheadline)
                                        .lineLimit(1)
                                    Spacer()
                                    let platforms = game.isWishlisted ? game.availablePlatforms : game.ownedPlatforms
                                    ForEach(platforms) { platform in
                                        Image(systemName: platform.symbolName)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }

                            HStack(spacing: 10) {
                                Button("Keep Separate") {
                                    store.dismissDuplicateGroup(group)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Merge") {
                                    store.mergeDuplicateGroup(group, keeping: primary.id)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Duplicates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
