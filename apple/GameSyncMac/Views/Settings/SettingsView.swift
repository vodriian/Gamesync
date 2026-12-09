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
                SyncSettingsTab()
            }

            Tab("Steam & AI", systemImage: "sparkles") {
                IntegrationsSettingsTab()
            }

            Tab("Appearance", systemImage: "paintbrush") {
                AppearanceSettingsTab(store: store)
            }
        }
        .frame(width: 520, height: 360)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section("Library") {
                LabeledContent("Active Library", value: store.definitions.name)
                LabeledContent("Games", value: "\(store.games.count)")
                Toggle("Show Hidden games in sidebar", isOn: $store.showHiddenInSidebar)
            }

            Section("Data") {
                Text("SQLite storage and one-time import from GameSync.library arrive in Batch 2.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct SyncSettingsTab: View {
    var body: some View {
        Form {
            Section("iCloud") {
                LabeledContent("Engine", value: "CloudKit (CKSyncEngine)")
                LabeledContent("API Keys", value: "iCloud Keychain")
                Text("Personal edits, statuses, collections, board order, and AI profiles sync privately across macOS and iOS. Steam metadata and covers stay device-local.")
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
