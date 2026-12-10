import GameSyncCore
import SwiftUI

@main
struct GameSyncMacApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup(store.definitions.name) {
            MainShellView(store: store)
                .preferredColorScheme(store.appearanceMode.colorScheme)
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1280, height: 820)
        .commands {
            GameSyncCommands(store: store)
        }

        Settings {
            SettingsView(store: store)
                .preferredColorScheme(store.appearanceMode.colorScheme)
        }
    }
}

struct GameSyncCommands: Commands {
    let store: AppStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Game…") {
                store.showAddGameSheet = true
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("Quick Open…") {
                withAnimation(.snappy(duration: 0.18)) {
                    store.showQuickOpen.toggle()
                }
            }
            .keyboardShortcut("k", modifiers: .command)

            Divider()

            Button("Import Switch List…") {
                store.activeImportSource = .switchList
            }

            Button("Import from PlayStation (PS5)…") {
                store.activeImportSource = .playStation
            }

            Button("Import GameSync Library…") {
                store.presentImportPanel()
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])

            Menu("Export Library") {
                Button("Export as JSON…") {
                    store.presentExportJSONPanel()
                }
                Button("Export as Markdown…") {
                    store.presentExportMarkdownPanel()
                }
            }

            Divider()

            Button("Sync Steam") {
                store.triggerSteamSync()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(store.isSyncingSteam)
        }

        CommandGroup(replacing: .undoRedo) {
            Button(store.undoManager.canUndo ? "Undo \(store.undoManager.undoActionName)" : "Undo") {
                store.undoManager.undo()
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!store.undoManager.canUndo)

            Button(store.undoManager.canRedo ? "Redo \(store.undoManager.redoActionName)" : "Redo") {
                store.undoManager.redo()
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!store.undoManager.canRedo)
        }

        CommandMenu("Go") {
            Button("Home") {
                store.destination = .home
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])

            Button("Play now") {
                store.destination = .playNow
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])

            Button("All games") {
                store.destination = .scope(.all)
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])

            Divider()

            ForEach(Array(LibraryViewMode.allCases.enumerated()), id: \.element.id) { index, mode in
                Button(mode.label) {
                    if store.currentScope == nil {
                        store.destination = .scope(.all)
                    }
                    store.setViewMode(mode)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                .disabled(store.currentScope == .wishlist && mode == .board)
            }
        }
    }
}
