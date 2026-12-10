import GameSyncCore
import SwiftUI

/// Full filter sheet opened from the Play now Tune button.
struct PlayNowTuneSheet: View {
    @Bindable var store: IOSAppStore
    let definitions: LibraryDefinitions
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Mode") {
                    Toggle(isOn: $store.playNowRequest.brainDead) {
                        Label("Autopilot (brain-dead friendly)", systemImage: "brain")
                    }
                    Toggle("Favorites only", isOn: $store.playNowRequest.favoritesOnly)
                }

                Section("Device") {
                    Picker("Playing on", selection: $store.playNowRequest.deviceID) {
                        Text("Any device").tag(String?.none)
                        ForEach(definitions.devices) { device in
                            Label(device.name, systemImage: device.symbolName)
                                .tag(Optional(device.id))
                        }
                    }
                }

                Section("Vibe") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                        activityButton(title: "Anything", symbol: "sparkles", selected: store.playNowRequest.activity == nil) {
                            store.playNowRequest.activity = nil
                        }
                        ForEach(PlayActivity.allCases) { activity in
                            activityButton(
                                title: activity.label,
                                symbol: activity.symbolName,
                                selected: store.playNowRequest.activity == activity
                            ) {
                                store.playNowRequest.activity = (store.playNowRequest.activity == activity) ? nil : activity
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Scope") {
                    Picker("Include", selection: $store.playNowRequest.scope) {
                        ForEach(PlayNowScope.allCases) { scope in
                            Text(scope.label).tag(scope)
                        }
                    }
                }
            }
            .navigationTitle("Tune Play now")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        store.playNowRequest = PlayNowRequest()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func activityButton(title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? .white : .primary)
                .background(selected ? Color.accentColor : Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Atmospheric empty state explaining why games were filtered out with one-tap relaxation.
struct PlayNowEmptyCard: View {
    let selection: PlayNowSelection
    @Bindable var store: IOSAppStore
    let onHaptic: () -> Void

    var body: some View {
        let reasons = selection.actionableRejections.prefix(3)
        let summary = reasons.isEmpty
            ? "No eligible games match your current dock settings."
            : reasons.map { "\($0.count) \($0.reason.label.lowercased())" }.joined(separator: " · ")

        ContentUnavailableView {
            Label("No games match", systemImage: "gamecontroller")
        } description: {
            Text(summary)
        } actions: {
            HStack(spacing: 10) {
                if store.playNowRequest.deviceID != nil {
                    Button("Any device") {
                        onHaptic()
                        withAnimation(.snappy(duration: 0.2)) {
                            store.playNowRequest.deviceID = nil
                        }
                    }
                    .buttonStyle(.bordered)
                    .clipShape(Capsule())
                }
                Button("Reset Dock") {
                    onHaptic()
                    withAnimation(.snappy(duration: 0.2)) {
                        store.playNowRequest = PlayNowRequest()
                    }
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
            }
        }
        .padding(.vertical, 24)
    }
}
