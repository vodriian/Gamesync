import GameSyncCore
import SwiftUI

@main
struct GameSyncIOSApp: App {
    @State private var store = IOSAppStore()

    var body: some Scene {
        WindowGroup {
            RootTabView(store: store)
                .preferredColorScheme(store.appearanceMode.colorScheme)
        }
    }
}
