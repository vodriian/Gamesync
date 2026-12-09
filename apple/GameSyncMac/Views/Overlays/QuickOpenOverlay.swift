import GameSyncCore
import SwiftUI

/// Things-style ⌘K Quick Open palette for instant keyboard jumping.
struct QuickOpenOverlay: View {
    @Bindable var store: AppStore
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var matchingGames: [Game] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = store.games.filter { !$0.personal.hidden }
        if trimmed.isEmpty {
            return Array(visible.prefix(6))
        }
        return Array(
            visible
                .filter { $0.title.localizedStandardContains(trimmed) }
                .prefix(8)
        )
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    dismiss()
                }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 16))
                    TextField("Jump to a game or section…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 16))
                        .focused($searchFocused)
                        .onSubmit {
                            if let first = matchingGames.first {
                                open(game: first)
                            }
                        }
                    Button {
                        dismiss()
                    } label: {
                        Text("ESC")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if query.isEmpty {
                            quickNavButton(title: "Home", symbol: "house", destination: .home)
                            quickNavButton(title: "Play now", symbol: "rectangle.stack", destination: .playNow)
                            quickNavButton(title: "All games", symbol: "square.grid.2x2", destination: .scope(.all))
                            Divider().padding(.vertical, 4)
                        }

                        ForEach(matchingGames) { game in
                            Button {
                                open(game: game)
                            } label: {
                                HStack(spacing: 10) {
                                    GameCoverArtwork(
                                        title: game.title,
                                        coverResource: game.coverResource,
                                        cornerRadius: 4,
                                        maxPixelSize: 96
                                    )
                                    .frame(width: 24, height: 36)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(game.title)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(.primary)
                                        Text(game.isWishlisted ? "Wishlist" : store.statusName(for: game.personal.statusID))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    if game.playtimeMinutes > 0 {
                                        Text(game.formattedPlaytime)
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 340)
            }
            .frame(width: 520)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
        }
        .onAppear {
            searchFocused = true
        }
    }

    private func quickNavButton(title: String, symbol: String, destination: SidebarDestination) -> some View {
        Button {
            store.destination = destination
            dismiss()
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open(game: Game) {
        store.openedGameID = game.id
        dismiss()
    }

    private func dismiss() {
        withAnimation(.snappy(duration: 0.16)) {
            store.showQuickOpen = false
        }
    }
}
