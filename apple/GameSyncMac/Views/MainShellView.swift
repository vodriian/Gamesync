import GameSyncCore
import SwiftUI

struct MainShellView: View {
    @Bindable var store: AppStore
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        ZStack {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                SidebarView(store: store)
                    .navigationSplitViewColumnWidth(min: 220, ideal: 248, max: 290)
            } detail: {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
            }

            if store.showQuickOpen {
                QuickOpenOverlay(store: store)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(50)
            }

            ToastStackView(store: store)
                .zIndex(40)
        }
        .sheet(
            item: Binding(
                get: { store.openedGame },
                set: { store.openedGameID = $0?.id }
            )
        ) { game in
            GameDetailSheet(gameID: game.id, store: store)
        }
        .sheet(isPresented: $store.showAddGameSheet) {
            AddGameSheet(store: store)
        }
        .sheet(isPresented: $store.showConflictReview) {
            ConflictReviewSheet(store: store)
        }
        .sheet(item: $store.activeImportSource) { source in
            MultiSourceImportSheet(source: source, store: store)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.destination {
        case .home:
            HomeView(store: store)
        case .playNow:
            PlayNowView(store: store)
        case .scope(let scope):
            LibraryContainerView(scope: scope, store: store)
        }
    }
}
