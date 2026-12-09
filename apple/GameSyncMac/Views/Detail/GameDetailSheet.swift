import GameSyncCore
import SwiftUI

/// Focused two-page game detail sheet ("open book"):
/// Left page holds the physical cover, playtime, and Best on summary.
/// Right page separates personal edits from Steam metadata.
struct GameDetailSheet: View {
    let gameID: UUID
    let store: AppStore

    @Environment(\.dismiss) private var dismiss
    @State private var newTagText = ""

    var body: some View {
        if let game = store.game(id: gameID) {
            VStack(spacing: 0) {
                topBar(for: game)

                Divider()

                HStack(alignment: .top, spacing: 0) {
                    leftPage(for: game)
                        .frame(width: 310)

                    Divider()

                    rightPage(for: game)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 860, height: 600)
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
            }

            Spacer()

            if !game.isWishlisted {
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
        .padding(.vertical, 13)
    }

    private func leftPage(for game: Game) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GameCoverArtwork(
                    title: game.title,
                    coverResource: game.coverResource,
                    cornerRadius: 12,
                    maxPixelSize: 800
                )
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)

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
                            HStack(spacing: 10) {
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

                if let bestOn = game.bestOn {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Best on")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        fitRow(label: "Steam Deck", fit: bestOn.steamDeck)
                        fitRow(label: "Desktop", fit: bestOn.pc)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(22)
        }
    }

    private func rightPage(for game: Game) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !game.isWishlisted {
                    personalSection(for: game)
                    Divider()
                }

                storeSection(for: game)
            }
            .padding(24)
        }
    }

    private func personalSection(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Personal")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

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
                    .frame(width: 160)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Rating")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 5) {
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
                        Text(game.ratingLabel)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                    }
                }
            }

            if !store.definitions.collections.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Collections")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    FlowChipRow(items: store.definitions.collections) { collection in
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
                        .frame(width: 90)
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
                .frame(minHeight: 110)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                }
            }
        }
    }

    private func storeSection(for game: Game) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Store info")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Text(game.summary)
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

    private func fitRow(label: String, fit: SetupFit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.caption.weight(.medium))
                Spacer()
                if let score = fit.score {
                    Text("\(score)%")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(score >= 75 ? .green : .orange)
                } else {
                    Text("Blocked")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }
            Text(fit.blocker ?? fit.reason)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
}

private struct FlowChipRow<Item: Identifiable, Content: View>: View {
    let items: [Item]
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(items) { item in
                    content(item)
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
