import GameSyncCore
import SwiftUI

struct RootTabView: View {
    @Bindable var store: IOSAppStore

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $store.selectedTab) {
                Tab("Home", systemImage: "house", value: IOSTab.home) {
                    IOSHomeView(store: store)
                }

                Tab("Play now", systemImage: "rectangle.stack", value: IOSTab.playNow) {
                    IOSPlayNowView(store: store)
                }

                Tab("Library", systemImage: "square.grid.2x2", value: IOSTab.library) {
                    IOSLibraryView(store: store)
                }

                Tab("Settings", systemImage: "gearshape", value: IOSTab.settings) {
                    IOSSettingsView(store: store)
                }
                .badge(store.conflicts.count)
            }
            .tabViewStyle(.sidebarAdaptable)

            if let toast = store.currentToast {
                HStack(spacing: 8) {
                    Image(systemName: toast.isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(toast.isWarning ? .orange : .green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(toast.title)
                            .font(.footnote.weight(.semibold))
                        if let detail = toast.detail {
                            Text(detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(
            item: Binding(
                get: { store.openedGame },
                set: { store.openedGameID = $0?.id }
            )
        ) { game in
            IOSGameDetailSheet(gameID: game.id, store: store)
        }
        .sheet(isPresented: $store.showAddGameSheet) {
            IOSAddGameSheet(store: store)
        }
        .sheet(isPresented: $store.showConflictReview) {
            IOSConflictReviewSheet(store: store)
        }
        .sheet(item: $store.activeImportSource) { source in
            IOSMultiSourceImportSheet(source: source, store: store)
        }
    }
}
