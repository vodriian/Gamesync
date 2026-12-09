import GameSyncCore
import SwiftUI

struct LibraryCardsView: View {
    let sections: [GameSection]
    let store: AppStore

    private let columns = [
        GridItem(.adaptive(minimum: 215, maximum: 260), spacing: 26, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 16) {
                        if !section.title.isEmpty {
                            HStack(spacing: 8) {
                                Text(section.title)
                                    .font(.headline)
                                Text(section.games.count, format: .number)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        LazyVGrid(columns: columns, spacing: 28) {
                            ForEach(section.games) { game in
                                PhysicalGameCardView(
                                    game: game,
                                    statusName: store.statusName(for: game.personal.statusID),
                                    statusColor: store.statusColor(for: game.personal.statusID),
                                    isSelected: store.selectedGameIDs.contains(game.id),
                                    reduceMotion: store.reduceMotionOverride,
                                    onOpen: {
                                        store.selectedGameIDs = [game.id]
                                        store.openedGameID = game.id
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
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
    }
}
