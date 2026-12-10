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

            Tab("Steam & AI", systemImage: "sparkles") {
                IntegrationsSettingsTab(store: store)
            }

            Tab("Appearance", systemImage: "paintbrush") {
                AppearanceSettingsTab(store: store)
            }
        }
        .frame(width: 560, height: 470)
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
                    LabeledContent("Existing GameSync Library") {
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

                Text("Importing reads your existing GameSync.library or Steam.library folder without changing or deleting source files.")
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
                    Text("Open apple/GameSync.xcodeproj in Xcode, pick your Apple Developer Team in Signing & Capabilities, and add iCloud (CloudKit) + Keychain Sharing using GameSyncMac.entitlements.template.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct IntegrationsSettingsTab: View {
    @Bindable var store: AppStore
    @State private var steamAPIKey = ""
    @State private var aiAPIKey = ""
    @State private var rawgAPIKey = ""
    @State private var igdbClientID = ""
    @State private var igdbClientSecret = ""

    private var selectedProvider: AIProviderDescriptor {
        AIProviderDescriptor.provider(id: store.aiProviderID) ?? AIProviderDescriptor.all[0]
    }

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

                Picker("Store Region", selection: $store.storeCountry) {
                    Text("United States (US)").tag("US")
                    Text("European Union (DE)").tag("DE")
                    Text("United Kingdom (GB)").tag("GB")
                    Text("Canada (CA)").tag("CA")
                    Text("Australia (AU)").tag("AU")
                    Text("Japan (JP)").tag("JP")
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
                    }
                }

                TextField("Model", text: $store.aiModel, prompt: Text(selectedProvider.defaultModel))

                if selectedProvider.isLocal {
                    TextField("Local server URL", text: $store.aiLocalEndpoint, prompt: Text("http://localhost:11434"))
                } else {
                    SecureField("\(selectedProvider.name) API Key", text: $aiAPIKey, prompt: Text("Stored in macOS Keychain"))
                        .onChange(of: aiAPIKey) { _, newValue in
                            store.saveSecret(newValue, for: .aiProviderKey(selectedProvider.id))
                        }
                }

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
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Test Connection") {
                            store.testAIConnection()
                        }
                        Button("Analyze Missing") {
                            store.analyzeMissingProfilesWithAI()
                        }
                    }
                }

                Text("AI analysis updates Play now suggestions without ever overwriting your manual overrides.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Game Catalog & Search (RAWG / IGDB)") {
                SecureField("RAWG API Key", text: $rawgAPIKey, prompt: Text("Stored in macOS Keychain"))
                    .onChange(of: rawgAPIKey) { _, newValue in
                        store.saveSecret(newValue, for: .rawgAPIKey)
                    }

                HStack {
                    Text("Powers live Switch, PS5, and PC autosuggestions when adding games (20,000 free requests/month).")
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
            if !selectedProvider.isLocal {
                aiAPIKey = store.readSecret(.aiProviderKey(selectedProvider.id))
            }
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
