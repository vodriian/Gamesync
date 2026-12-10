import GameSyncCore
import SwiftUI

/// Explicit field-level conflict review UI. Never displays raw JSON.
struct ConflictReviewSheet: View {
    let store: AppStore

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review Sync Conflicts")
                        .font(.headline)
                    Text("\(store.conflicts.count) \(store.conflicts.count == 1 ? "field changed" : "fields changed") on two devices at the same time.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if !store.conflicts.isEmpty {
                    Button("Keep All Local") {
                        store.resolveAllConflicts(choice: .keepLocal)
                    }
                    Button("Use All iCloud") {
                        store.resolveAllConflicts(choice: .useRemote)
                    }
                }

                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            if store.conflicts.isEmpty {
                ContentUnavailableView {
                    Label("All conflicts resolved", systemImage: "checkmark.circle.fill")
                } description: {
                    Text("Your personal edits are in sync with no unresolved fields.")
                } actions: {
                    Button("Close") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.conflicts.prefix(50)) { conflict in
                            ConflictRowCard(conflict: conflict) { choice in
                                withAnimation(.snappy(duration: 0.2)) {
                                    store.resolveConflict(conflict, choice: choice)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .frame(width: 720, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct ConflictRowCard: View {
    let conflict: SyncConflict
    let onResolve: (ConflictResolutionChoice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(conflict.gameTitle)
                    .font(.system(size: 14, weight: .semibold))
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(conflict.field.label)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(conflict.detectedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            HStack(alignment: .top, spacing: 12) {
                valueBox(title: "This Mac", value: conflict.localSummary, tint: .accentColor)
                valueBox(title: "iCloud", value: conflict.remoteSummary, tint: .blue)
            }

            HStack(spacing: 8) {
                Button("Keep This Mac") {
                    onResolve(.keepLocal)
                }
                .controlSize(.small)

                Button("Use iCloud") {
                    onResolve(.useRemote)
                }
                .controlSize(.small)

                if conflict.field.supportsKeepBoth {
                    Button("Keep Both") {
                        onResolve(.keepBoth)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
        }
    }

    private func valueBox(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
                .textCase(.uppercase)
            Text(value)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
    }
}
