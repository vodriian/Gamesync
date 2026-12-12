import GameSyncCore
import SwiftUI

struct MainShellView: View {
    @Bindable var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var motionDisabled: Bool {
        store.reduceMotionOverride || systemReduceMotion
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    SidebarView(store: store)
                        .navigationSplitViewColumnWidth(min: 220, ideal: 248, max: 290)
                } detail: {
                    detailContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .windowBackgroundColor))
                }

                // Floating right-hand side drawer for Game Details (Intercom / Linear pattern).
                if let openedGame = store.openedGame {
                    Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            closeDrawer()
                        }
                        .transition(.opacity)
                        .zIndex(25)

                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        GameDetailSheet(gameID: openedGame.id, store: store, onClose: closeDrawer)
                            .frame(width: min(max(geo.size.width * 0.48, 520), 620))
                            .frame(maxHeight: .infinity)
                            .background(Color(nsColor: .windowBackgroundColor))
                            .clipShape(.rect(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(
                                        Color.primary.opacity(colorScheme == .dark ? 0.15 : 0.09),
                                        lineWidth: 0.85
                                    )
                            }
                            .shadow(
                                color: .black.opacity(colorScheme == .dark ? 0.48 : 0.16),
                                radius: 28,
                                x: -4,
                                y: 10
                            )
                            // Composite the drawer as one layer so the key-art backdrop always moves in lockstep during slide-in/out.
                            .compositingGroup()
                            .padding(10)
                    }
                    .transition(
                        motionDisabled
                            ? .opacity
                            : .move(edge: .trailing).combined(with: .opacity)
                    )
                    .zIndex(30)
                }

                if store.showQuickOpen {
                    QuickOpenOverlay(store: store)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                        .zIndex(50)
                }

                ToastStackView(store: store)
                    .zIndex(40)
            }
            .animation(motionDisabled ? nil : .spring(duration: 0.28, bounce: 0.06), value: store.openedGameID != nil)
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

    private func closeDrawer() {
        withAnimation(motionDisabled ? nil : .spring(duration: 0.24, bounce: 0.0)) {
            store.openedGameID = nil
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.destination {
        case .home:
            HomeView(store: store)
        case .playNow:
            PlayNowView(store: store)
        case .duplicates:
            DuplicatesView(store: store)
        case .scope(let scope):
            LibraryContainerView(scope: scope, store: store)
        }
    }
}
