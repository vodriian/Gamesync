import GameSyncCore
import SwiftUI

/// Shared right-click context menu for Grid, Cards, Table, and Board.
struct GameContextMenuItems: View {
    let game: Game
    let store: AppStore

    var body: some View {
        Button("Open Details") {
            store.openedGameID = game.id
        }

        if !game.isWishlisted {
            Button(game.personal.favorite ? "Remove from Favorites" : "Add to Favorites") {
                store.toggleFavorite(for: game.id)
            }

            Menu("Status") {
                ForEach(store.definitions.statuses) { status in
                    Button {
                        store.setStatus(status.id, for: game.id)
                    } label: {
                        if game.personal.statusID == status.id {
                            Label(status.name, systemImage: "checkmark")
                        } else {
                            Text(status.name)
                        }
                    }
                }
            }

            if !store.definitions.collections.isEmpty {
                Menu("Collections") {
                    ForEach(store.definitions.collections) { collection in
                        let included = game.personal.collectionIDs.contains(collection.id)
                        Button {
                            store.toggleCollection(collection.id, for: game.id)
                        } label: {
                            if included {
                                Label(collection.name, systemImage: "checkmark")
                            } else {
                                Text(collection.name)
                            }
                        }
                    }
                }
            }

            Menu("Rating") {
                Button("Unrated") {
                    store.setRating(nil, for: game.id)
                }
                Divider()
                ForEach((1...5).reversed(), id: \.self) { stars in
                    Button("\(stars) \(stars == 1 ? "Star" : "Stars")") {
                        store.setRating(stars * 2, for: game.id)
                    }
                }
            }
        }

        Divider()

        Button(game.personal.hidden ? "Unhide Game" : "Hide Game") {
            store.setHidden(!game.personal.hidden, for: game.id)
        }
    }
}
