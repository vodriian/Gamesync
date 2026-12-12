import GameSyncCore
import SwiftUI

struct SettingsView: View {
    @Bindable var store: AppStore

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsTab(store: store)
            }

            Tab("iCloud Sync", systemImage: "icloud") {
                SyncSettingsTab(store: store)
            }

            Tab("Platforms", systemImage: "gamecontroller") {
                PlatformsSettingsTab(store: store)
            }

            Tab("AI", systemImage: "sparkles") {
                AISettingsTab(store: store)
            }

            Tab("Appearance", systemImage: "paintbrush") {
                AppearanceSettingsTab(store: store)
            }
        }
        .frame(width: 580, height: 520)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var store: AppStore
    @State private var confirmResetSample = false
    @State private var confirmClearLibrary = false
    @State private var newDeviceName = ""

    var body: some View {
        Form {
            Section("Library") {
                LabeledContent("Active Library", value: store.definitions.name)
                LabeledContent("Games", value: "\(store.games.count)")
                Toggle("Show Hidden games in sidebar", isOn: $store.showHiddenInSidebar)
            }

            Section("Devices") {
                ForEach(store.definitions.devices) { device in
                    HStack {
                        Label(device.name, systemImage: device.symbolName)
                        Spacer()
                        Button {
                            store.removeDevice(id: device.id)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove \(device.name)")
                    }
                }

                HStack {
                    TextField("Add device (e.g. ROG Ally, iPad)", text: $newDeviceName)
                        .onSubmit {
                            addNewDevice()
                        }
                    Button("Add") {
                        addNewDevice()
                    }
                    .disabled(newDeviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("Storage & Import") {
                LabeledContent("Multi-Platform Import") {
                    HStack(spacing: 8) {
                        Button("Import Switch List…") {
                            store.activeImportSource = .switchList
                        }
                        Button("Import from PS5…") {
                            store.activeImportSource = .playStation
                        }
                    }
                }

                LabeledContent("Database") {
                    HStack(spacing: 8) {
                        Text(store.databaseFileURL.lastPathComponent)
                            .foregroundStyle(.secondary)
                        Button("Show in Finder") {
                            store.revealDatabaseInFinder()
                        }
                    }
                }

                if let legacyURL = store.detectedLegacyLibraryURL {
                    LabeledContent("Existing Legacy Library") {
                        Button("Import Now") {
                            store.importLegacyLibrary(from: legacyURL)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                HStack(spacing: 10) {
                    Button("Import Library Folder…") {
                        store.presentImportPanel()
                    }
                    Button("Export JSON…") {
                        store.presentExportJSONPanel()
                    }
                    Button("Export Markdown…") {
                        store.presentExportMarkdownPanel()
                    }
                }

                Text("Importing reads an existing library folder without changing or deleting source files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Library Data") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Clear Library (Start Fresh)")
                            .font(.callout.weight(.medium))
                        Text("Delete all sample or local games and collections. Your statuses, devices, and API keys stay intact.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Clear Library…", role: .destructive) {
                        confirmClearLibrary = true
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sample Library")
                            .font(.callout.weight(.medium))
                        Text("Replace the local database with the 12 bundled sample games.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset to Sample") {
                        confirmResetSample = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Delete all games and start fresh?",
            isPresented: $confirmClearLibrary,
            titleVisibility: .visible
        ) {
            Button("Delete All Games", role: .destructive) {
                store.clearLibrary()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes all dummy or local games and collections so you can start clean with real data and iCloud sync. Statuses, devices, and Keychain keys are kept.")
        }
        .confirmationDialog(
            "Reset to the sample library?",
            isPresented: $confirmResetSample,
            titleVisibility: .visible
        ) {
            Button("Reset to Sample", role: .destructive) {
                store.resetToSampleLibrary()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the current SQLite library on this Mac. Export JSON first if you want a backup.")
        }
    }

    private func addNewDevice() {
        store.addDevice(named: newDeviceName)
        newDeviceName = ""
    }
}

private struct SyncSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section("iCloud Sync") {
                Toggle("Sync personal library via iCloud", isOn: $store.iCloudSyncEnabled)

                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.cloudSyncAvailability.isLive ? .green : .orange)
                            .frame(width: 7, height: 7)
                        Text(store.cloudSyncAvailability.statusLabel)
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("Pending local edits", value: "\(store.dirtyPersonalCount)")

                if let lastSync = store.lastCloudSyncAt {
                    LabeledContent("Last synced") {
                        Text(lastSync, style: .relative)
                            .foregroundStyle(.secondary)
                    }
                }

                if let error = store.cloudSyncError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack {
                    Button("Sync iCloud Now") {
                        store.syncICloudNow()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.cloudSyncAvailability.isLive || store.isSyncingCloud)

                    if !store.conflicts.isEmpty {
                        Button("Review Conflicts (\(store.conflicts.count))") {
                            store.showConflictReview = true
                        }
                    }

                    Spacer()

                    #if DEBUG
                    Button("Test Conflict Review") {
                        store.simulateSampleConflict()
                    }
                    .controlSize(.small)
                    #endif
                }
            }

            Section("API Keys") {
                Toggle("Sync API keys with iCloud Keychain", isOn: $store.syncAPIKeysViaICloud)
                Text("Personal edits, statuses, collections, devices, and AI profiles sync privately via CloudKit (CKSyncEngine). Steam metadata and covers stay device-local.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !store.cloudSyncAvailability.isLive {
                Section("Enable Live iCloud Sync") {
                    Text("Sign Picked with your Apple Developer Team in Xcode and enable iCloud (CloudKit) + Keychain Sharing to activate private sync.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct PlatformsSettingsTab: View {
    @Bindable var store: AppStore
    @State private var steamAPIKey = ""
    @State private var rawgAPIKey = ""
    @State private var igdbClientID = ""
    @State private var igdbClientSecret = ""

    var body: some View {
        Form {
            Section("Steam") {
                TextField(
                    "SteamID64 or profile URL",
                    text: $store.steamAccountInput,
                    prompt: Text("76561198… or steamcommunity.com/id/…")
                )

                SecureField("Steam Web API Key", text: $steamAPIKey, prompt: Text("Stored in macOS Keychain"))
                    .onChange(of: steamAPIKey) { _, newValue in
                        store.saveSecret(newValue, for: .steamAPIKey)
                    }

                LabeledContent("Store Region") {
                    SearchableRegionPicker(selectedCode: $store.storeCountry)
                }

                Toggle("Add deleted games on sync", isOn: $store.readdDeletedSteamGamesOnSync)

                if !store.definitions.deletedSteamAppIDs.isEmpty {
                    HStack {
                        let count = store.definitions.deletedSteamAppIDs.count
                        Text("\(count) deleted Steam \(count == 1 ? "game" : "games") skipped on sync.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset Skipped") {
                            store.clearDeletedSteamGamesList()
                        }
                        .controlSize(.small)
                    }
                }

                HStack {
                    if store.isSyncingSteam {
                        ProgressView()
                            .controlSize(.small)
                        Text(store.lastSteamSyncMessage ?? "Syncing…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel") {
                            store.cancelSteamSync()
                        }
                    } else {
                        Text(store.lastSteamSyncMessage ?? "Locally installed on this Mac: \(store.installedSteamAppIDs.count) Steam games")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Sync Steam Now") {
                            store.triggerSteamSync()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }

            Section("Switch & PlayStation") {
                HStack(spacing: 10) {
                    Button {
                        store.activeImportSource = .switchList
                    } label: {
                        Label("Import Switch List…", systemImage: "dpad")
                    }

                    Button {
                        store.activeImportSource = .playStation
                    } label: {
                        Label("Import from PlayStation (PS5)…", systemImage: "tv")
                    }
                }

                Text("Imported games automatically fetch covers, critic scores, and descriptions in the background.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Covers & Game Details") {
                if store.isEnrichingLibrary {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text(store.libraryEnrichmentProgress ?? "Fetching covers & details…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("Cancel") {
                                store.cancelLibraryEnrichment()
                            }
                        }
                        ProgressView(value: store.libraryEnrichmentFraction, total: 1.0)
                    }
                } else {
                    HStack {
                        let missingCount = store.gamesNeedingMetadataCount
                        Text(
                            missingCount == 0
                                ? "All games have covers and details."
                                : "\(missingCount) \(missingCount == 1 ? "game" : "games") missing cover art or About details."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Spacer()

                        Button("Fetch Missing Info") {
                            store.enrichMissingLibraryMetadata()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.gamesNeedingMetadataCount == 0)
                    }
                }

                Divider()

                HStack {
                    let dupCount = store.duplicateGroups.count
                    Text(
                        dupCount == 0
                            ? "No duplicate games detected."
                            : "\(dupCount) duplicate \(dupCount == 1 ? "group" : "groups") found across your platforms."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    if !store.definitions.dismissedDuplicateKeys.isEmpty {
                        Button("Reset Ignored") {
                            store.resetDismissedDuplicates()
                        }
                        .controlSize(.small)
                    }

                    Button(dupCount > 0 ? "Review Duplicates" : "Find Duplicates") {
                        store.openDuplicatesReview()
                    }
                }
            }

            Section("Game Catalog & Search (RAWG / IGDB)") {
                SecureField("RAWG API Key", text: $rawgAPIKey, prompt: Text("Stored in macOS Keychain"))
                    .onChange(of: rawgAPIKey) { _, newValue in
                        store.saveSecret(newValue, for: .rawgAPIKey)
                    }

                HStack {
                    Text("Powers live Switch, PS5, and PC autosuggestions and Switch/PS5 cover & detail lookups (20,000 free requests/month).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Link("Get RAWG key", destination: URL(string: "https://rawg.io/apidocs")!)
                        .font(.caption)
                }

                Divider()

                TextField("Twitch Client ID (IGDB)", text: $igdbClientID, prompt: Text("Optional · macOS Keychain"))
                    .onChange(of: igdbClientID) { _, newValue in
                        store.saveSecret(newValue, for: .igdbClientID)
                    }

                SecureField("Twitch Client Secret (IGDB)", text: $igdbClientSecret, prompt: Text("Optional · macOS Keychain"))
                    .onChange(of: igdbClientSecret) { _, newValue in
                        store.saveSecret(newValue, for: .igdbClientSecret)
                    }

                HStack {
                    Text("Steam Store & OpenCritic work with no key. Add RAWG or IGDB for Switch/PS5 exclusives, box art, and platform availability.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Link("Get IGDB key", destination: URL(string: "https://dev.twitch.tv/console/apps")!)
                        .font(.caption)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            steamAPIKey = store.readSecret(.steamAPIKey)
            rawgAPIKey = store.readSecret(.rawgAPIKey)
            igdbClientID = store.readSecret(.igdbClientID)
            igdbClientSecret = store.readSecret(.igdbClientSecret)
        }
    }
}

private struct AISettingsTab: View {
    @Bindable var store: AppStore
    @State private var aiAPIKey = ""

    private var selectedProvider: AIProviderDescriptor {
        AIProviderDescriptor.provider(id: store.aiProviderID) ?? AIProviderDescriptor.all[0]
    }

    var body: some View {
        Form {
            Section("AI Profile Analysis") {
                Picker("Provider", selection: $store.aiProviderID) {
                    ForEach(AIProviderDescriptor.all) { provider in
                        Text(provider.name).tag(provider.id)
                    }
                }
                .onChange(of: store.aiProviderID) { _, newID in
                    if let provider = AIProviderDescriptor.provider(id: newID) {
                        store.aiModel = provider.defaultModel
                        aiAPIKey = provider.isLocal ? "" : store.readSecret(.aiProviderKey(provider.id))
                        store.resetAIModels()
                        store.loadAIModelsIfNeeded()
                    }
                }

                // Order follows the setup flow: key → Test Connection → pick a model.
                if selectedProvider.isLocal {
                    TextField("Local server URL", text: $store.aiLocalEndpoint, prompt: Text("http://localhost:11434"))
                        .onSubmit {
                            store.resetAIModels()
                            store.loadAIModelsIfNeeded()
                        }
                } else {
                    SecureField("\(selectedProvider.name) API Key", text: $aiAPIKey, prompt: Text("Stored in macOS Keychain"))
                        .onChange(of: aiAPIKey) { oldValue, newValue in
                            store.saveSecret(newValue, for: .aiProviderKey(selectedProvider.id))
                            if oldValue != newValue {
                                store.resetAIModels()
                            }
                        }
                }

                modelRow

                HStack {
                    if store.isAnalyzingAI {
                        ProgressView()
                            .controlSize(.small)
                        Text(store.aiProgressMessage ?? "Working…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel") {
                            store.cancelAIAnalysis()
                        }
                    } else {
                        if let status = store.aiProgressMessage {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                                .textSelection(.enabled)
                                .help(status)
                        }
                        Spacer()
                        Button("Test Connection") {
                            store.testAIConnection()
                        }
                        Button("Analyze Missing") {
                            store.analyzeMissingProfilesWithAI()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Text("AI analysis updates Play now suggestions without ever overwriting your manual overrides.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if !selectedProvider.isLocal {
                aiAPIKey = store.readSecret(.aiProviderKey(selectedProvider.id))
            }
            store.loadAIModelsIfNeeded()
        }
    }

    /// Picker of the models the key can use. Before a list loads it shows the saved
    /// model and a hint; the saved model stays selectable even if the list omits it.
    @ViewBuilder
    private var modelRow: some View {
        let models = store.aiAvailableModels
        if models.isEmpty {
            LabeledContent("Model") {
                HStack(spacing: 8) {
                    if store.isLoadingAIModels {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(store.aiModel.isEmpty ? selectedProvider.defaultModel : store.aiModel)
                        .foregroundStyle(.secondary)
                }
            }
            Text("Test Connection to load the models your key can use.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Picker("Model", selection: $store.aiModel) {
                if !models.contains(where: { $0.id == store.aiModel }) {
                    Text("\(store.aiModel) (not available)").tag(store.aiModel)
                    Divider()
                }
                ForEach(models) { model in
                    Text(model.displayName == model.id ? model.id : "\(model.displayName) (\(model.id))")
                        .tag(model.id)
                }
            }
        }
    }
}

private struct StoreRegionOption: Identifiable, Hashable {
    let code: String
    let name: String
    var id: String { code }
    var displayLabel: String { "\(name) (\(code))" }

    static let all: [StoreRegionOption] = {
        let english = Locale(identifier: "en_US")
        return Locale.Region.isoRegions
            .compactMap { region -> StoreRegionOption? in
                let code = region.identifier
                guard code.count == 2, code.allSatisfy(\.isLetter) else { return nil }
                guard let name = english.localizedString(forRegionCode: code), !name.isEmpty else { return nil }
                return StoreRegionOption(code: code.uppercased(), name: name)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    static func label(for code: String) -> String {
        let upper = code.uppercased()
        return all.first(where: { $0.code == upper })?.displayLabel ?? upper
    }
}

private struct SearchableRegionPicker: View {
    @Binding var selectedCode: String
    @State private var isPresented = false
    @State private var searchText = ""

    private var filtered: [StoreRegionOption] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return StoreRegionOption.all }
        return StoreRegionOption.all.filter {
            $0.name.localizedStandardContains(q) || $0.code.localizedStandardContains(q)
        }
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(StoreRegionOption.label(for: selectedCode))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Search country (e.g. Ukraine, UA)…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)

                Divider()

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { option in
                            let isSelected = option.code.caseInsensitiveCompare(selectedCode) == .orderedSame
                            Button {
                                selectedCode = option.code
                                searchText = ""
                                isPresented = false
                            } label: {
                                HStack {
                                    Text(option.name)
                                        .font(.callout.weight(isSelected ? .semibold : .regular))
                                    Spacer()
                                    Text(option.code)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.accentColor.opacity(0.12) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                }
                .frame(height: 240)
            }
            .frame(width: 260)
        }
    }
}

private struct AppearanceSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $store.appearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Motion") {
                Toggle("Reduce card 3D tilt and shader animations", isOn: $store.reduceMotionOverride)
            }
        }
        .formStyle(.grouped)
    }
}
