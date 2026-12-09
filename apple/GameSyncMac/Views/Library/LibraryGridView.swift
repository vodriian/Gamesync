import GameSyncCore
import SwiftUI

struct LibraryGridView: View {
    let sections: [GameSection]
    let scope: LibraryScope
    let store: AppStore

    private let columns = [
        GridItem(.adaptive(minimum: 148, maximum: 184), spacing: 18, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        if !section.title.isEmpty {
                            HStack(spacing: 8) {
                                Text(section.title)
                                    .font(.headline)
                                Text(section.games.count, format: .number)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(section.games) { game in
                                GridGameTile(
                                    game: game,
                                    statusName: store.statusName(for: game.personal.statusID),
                                    statusColor: store.statusColor(for: game.personal.statusID),
                                    options: store.gridOptions,
                                    isSelected: store.selectedGameIDs.contains(game.id),
                                    reduceMotion: store.reduceMotionOverride,
                                    onSelect: {
                                        store.selectedGameIDs = [game.id]
                                    },
                                    onOpen: {
                                        store.openGame(game.id)
                                    }
                                )
                                .contextMenu {
                                    GameContextMenuItems(game: game, store: store)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .left: store.stepSelection(by: -1)
            case .right: store.stepSelection(by: 1)
            case .up: store.stepSelection(by: -4)
            case .down: store.stepSelection(by: 4)
            default: break
            }
        }
        .onKeyPress(.return) {
            store.openSelectedGame()
            return .handled
        }
        .onKeyPress(.space) {
            store.openSelectedGame()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "fF")) { _ in
            if let id = store.selectedGameIDs.first {
                store.toggleFavorite(for: id)
                return .handled
            }
            return .ignored
        }
    }
}

private struct GridGameTile: View {
    let game: Game
    let statusName: String
    let statusColor: Color
    let options: GridDisplayOptions
    let isSelected: Bool
    let reduceMotion: Bool
    let onSelect: () -> Void
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var isHovering = false

    private var motionDisabled: Bool {
        reduceMotion || systemReduceMotion
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button(action: onOpen) {
                ZStack(alignment: .topTrailing) {
                    GameCoverArtwork(
                        title: game.title,
                        coverResource: game.coverResource,
                        cornerRadius: 10,
                        maxPixelSize: 480
                    )
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 2.5)
                        }
                    }
                    .shadow(
                        color: .black.opacity(isHovering ? 0.22 : 0.10),
                        radius: isHovering ? 12 : 5,
                        x: 0,
                        y: isHovering ? 6 : 2
                    )
                    .offset(y: isHovering && !motionDisabled ? -3 : 0)
                    .animation(.spring(duration: 0.22, bounce: 0.15), value: isHovering)

                    if game.personal.favorite {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(.black.opacity(0.45), in: Circle())
                            .padding(7)
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovering = hovering
            }

            if options.showTitle || options.showDetails {
                VStack(alignment: .leading, spacing: 3) {
                    if options.showTitle {
                        Text(game.title)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    if options.showDetails {
                        HStack(spacing: 5) {
                            if game.isWishlisted {
                                Text(game.steam?.wishlist?.priceText ?? "Wishlist")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                if let discount = game.steam?.wishlist?.discountPercent {
                                    Text("-\(discount)%")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.green)
                                }
                            } else {
                                Circle()
                                    .fill(statusColor)
                                    .frame(width: 5.5, height: 5.5)
                                Text(statusName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            if let rating = game.personal.rating {
                                HStack(spacing: 2) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(.orange)
                                    Text(Double(rating) / 2.0, format: .number.precision(.fractionLength(rating.isMultiple(of: 2) ? 0 : 1)))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
                .onTapGesture(perform: onSelect)
            }
        }
    }
}
