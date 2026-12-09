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
                IntegrationsSettingsTab()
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

            Section("Sample Data") {
                HStack {
                    Text("Replace the local database with the 12 bundled sample games.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset to Sample", role: .destructive) {
                        confirmResetSample = true
                    }
                }
            }
        }
        .formStyle(.grouped)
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
    let store: AppStore

    var body: some View {
        Form {
            Section("iCloud") {
                LabeledContent("Engine", value: "CloudKit (CKSyncEngine — Batch 5)")
                LabeledContent("API Keys", value: "iCloud Keychain")
                LabeledContent("Pending local edits", value: "\(store.dirtyPersonalCount)")
                Text("Personal edits, statuses, collections, board order, and AI profiles are already tracked in SQLite for incremental iCloud sync. Steam metadata and covers stay device-local.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct IntegrationsSettingsTab: View {
    var body: some View {
        Form {
            Section("Steam") {
                Text("Connect your Steam Web API key and SteamID64 in Batch 4 to sync owned games, playtime, covers, and wishlist prices.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("AI Analysis") {
                Text("OpenAI, Anthropic, and local Ollama endpoints for Play now profile enrichment arrive in Batch 4.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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
