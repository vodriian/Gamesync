import GameSyncCore
import SwiftUI

struct DuplicatesView: View {
    @Bindable var store: AppStore
    @State private var selectedPrimaryByGroup: [String: UUID] = [:]

    var body: some View {
        let groups = store.duplicateGroups

        VStack(spacing: 0) {
            headerBar(groups: groups)
            Divider()

            if groups.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(groups) { group in
                            DuplicateGroupCard(
                                group: group,
                                selectedPrimaryID: Binding(
                                    get: { selectedPrimaryByGroup[group.id] ?? group.recommendedPrimaryID },
                                    set: { selectedPrimaryByGroup[group.id] = $0 }
                                ),
                                store: store,
                                onMerge: { primaryID in
                                    store.mergeDuplicateGroup(group, keeping: primaryID)
                                    selectedPrimaryByGroup.removeValue(forKey: group.id)
                                },
                                onDismiss: {
                                    store.dismissDuplicateGroup(group)
                                    selectedPrimaryByGroup.removeValue(forKey: group.id)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 22)
                }
            }
        }
    }

    private func headerBar(groups: [DuplicateGroup]) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Duplicates")
                    .font(.title2.weight(.semibold))
                Text(
                    groups.isEmpty
                        ? "No duplicate games detected"
                        : "\(groups.count) \(groups.count == 1 ? "group" : "groups") to review · Merging combines platforms, devices, notes, and playtime."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if !store.definitions.dismissedDuplicateKeys.isEmpty {
                Button("Reset Ignored") {
                    store.resetDismissedDuplicates()
                }
                .controlSize(.small)
            }

            if groups.count > 1 {
                Button("Merge All (\(groups.count))") {
                    store.mergeAllRecommendedDuplicates()
                    selectedPrimaryByGroup.removeAll()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 38))
                .foregroundStyle(.green)

            Text("No duplicates found")
                .font(.title3.weight(.semibold))

            Text("Every game in your library has a unique title and Steam ID.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button("Back to All games") {
                store.destination = .scope(.all)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DuplicateGroupCard: View {
    let group: DuplicateGroup
    @Binding var selectedPrimaryID: UUID
    let store: AppStore
    let onMerge: (UUID) -> Void
    let onDismiss: () -> Void

    private var primaryGame: Game {
        group.games.first(where: { $0.id == selectedPrimaryID }) ?? group.games[0]
    }

    private var previewMerged: Game {
        let others = group.games.filter { $0.id != primaryGame.id }
        return LibraryDuplicateEngine.merge(primary: primaryGame, duplicates: others).mergedGame
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(group.reason.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())

                Text("\(group.games.count) entries")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Spacer()

                Button("Keep Separate") {
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Merge into \(primaryGame.title)") {
                    onMerge(primaryGame.id)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            HStack(alignment: .top, spacing: 12) {
                ForEach(group.games) { game in
                    let isPrimary = game.id == primaryGame.id
                    DuplicateCandidateTile(
                        game: game,
                        isPrimary: isPrimary,
                        statusName: store.statusName(for: game.personal.statusID),
                        statusColor: store.statusColor(for: game.personal.statusID),
                        onSelect: {
                            selectedPrimaryID = game.id
                        },
                        onInspect: {
                            store.openGame(game.id)
                        }
                    )
                }
            }

            let mergedPlatforms = previewMerged.ownedPlatforms
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.merge")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("Merged result:")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                if !mergedPlatforms.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(mergedPlatforms) { platform in
                            Label(platform.label, systemImage: platform.symbolName)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }

                if let playtime = previewMerged.formattedPlaytimeOrNil {
                    Text("· \(playtime)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("Click a card to choose which title & cover to keep")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 2)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        }
    }
}

private struct DuplicateCandidateTile: View {
    let game: Game
    let isPrimary: Bool
    let statusName: String
    let statusColor: Color
    let onSelect: () -> Void
    let onInspect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                GameCoverArtwork(
                    title: game.title,
                    coverResource: game.coverResource,
                    cornerRadius: 7,
                    maxPixelSize: 220
                )
                .frame(width: 56)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: isPrimary ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 13))
                            .foregroundStyle(isPrimary ? Color.accentColor : Color.secondary)

                        Text(isPrimary ? "Keep primary" : "Merge into primary")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isPrimary ? Color.accentColor : Color.secondary)

                        Spacer()

                        Button {
                            onInspect()
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Inspect game details")
                    }

                    Text(game.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 6, height: 6)
                        Text(game.isWishlisted ? "Wishlist" : statusName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        if let playtime = game.formattedPlaytimeOrNil {
                            Text("· \(playtime)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    let platforms = game.isWishlisted ? game.availablePlatforms : game.ownedPlatforms
                    if !platforms.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(platforms) { platform in
                                Label(platform.label, systemImage: platform.symbolName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isPrimary ? Color.accentColor.opacity(0.07) : Color.primary.opacity(0.025),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isPrimary ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.07),
                    lineWidth: isPrimary ? 1.5 : 0.75
                )
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
