import GameSyncCore
import SwiftUI

struct LibraryBoardView: View {
    let games: [Game]
    let store: AppStore

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(store.definitions.statuses.enumerated()), id: \.element.id) { index, status in
                    BoardColumnView(
                        status: status,
                        columnIndex: index,
                        totalColumns: store.definitions.statuses.count,
                        statusColor: store.statusColor(for: status.id),
                        games: games.filter { $0.personal.statusID == status.id },
                        store: store
                    )
                }
            }
            .animation(.snappy(duration: 0.24), value: store.definitions.statuses.map(\.id))
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }
}

private struct BoardColumnView: View {
    let status: StatusDefinition
    let columnIndex: Int
    let totalColumns: Int
    let statusColor: Color
    let games: [Game]
    let store: AppStore

    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(status.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(games.count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                Spacer()

                Menu {
                    Button {
                        withAnimation(.snappy(duration: 0.24)) {
                            store.moveStatusColumn(id: status.id, offset: -1)
                        }
                    } label: {
                        Label("Move Left", systemImage: "arrow.left")
                    }
                    .disabled(columnIndex == 0)

                    Button {
                        withAnimation(.snappy(duration: 0.24)) {
                            store.moveStatusColumn(id: status.id, offset: 1)
                        }
                    } label: {
                        Label("Move Right", systemImage: "arrow.right")
                    }
                    .disabled(columnIndex >= totalColumns - 1)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Move column")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .draggable("column:\(status.id)") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(status.name)
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
            }

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(games) { game in
                        let devices = store.definitions.devices.filter {
                            game.associatedDeviceIDs.contains($0.id)
                        }
                        BoardCardRow(game: game, devices: devices) {
                            store.openedGameID = game.id
                        }
                        .draggable("game:\(game.id.uuidString)")
                        .contextMenu {
                            GameContextMenuItems(game: game, store: store)
                        }
                    }

                    if games.isEmpty {
                        Text("Drop games here")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
                .padding(2)
            }
        }
        .padding(12)
        .frame(width: 264)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            isDropTargeted
                ? Color.accentColor.opacity(0.09)
                : Color(nsColor: .controlBackgroundColor).opacity(0.55),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.primary.opacity(0.07),
                    lineWidth: isDropTargeted ? 1.5 : 0.75
                )
        }
        .dropDestination(for: String.self) { items, _ in
            var handled = false
            for payload in items {
                if payload.hasPrefix("column:") {
                    let sourceStatusID = String(payload.dropFirst("column:".count))
                    if sourceStatusID != status.id {
                        withAnimation(.snappy(duration: 0.24)) {
                            store.moveStatusColumn(id: sourceStatusID, to: status.id)
                        }
                        handled = true
                    }
                } else {
                    let rawID = payload.hasPrefix("game:")
                        ? String(payload.dropFirst("game:".count))
                        : payload
                    if let uuid = UUID(uuidString: rawID) {
                        withAnimation(.snappy(duration: 0.22)) {
                            store.setStatus(status.id, for: uuid)
                        }
                        handled = true
                    }
                }
            }
            return handled
        } isTargeted: { targeted in
            withAnimation(.easeOut(duration: 0.14)) {
                isDropTargeted = targeted
            }
        }
    }
}

private struct BoardCardRow: View {
    let game: Game
    let devices: [GamingDevice]
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                GameCoverArtwork(
                    title: game.title,
                    coverResource: game.coverResource,
                    cornerRadius: 6,
                    maxPixelSize: 180
                )
                .frame(width: 40, height: 60)

                VStack(alignment: .leading, spacing: 4) {
                    Text(game.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        if let rating = game.personal.rating {
                            HStack(spacing: 2) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.orange)
                                Text(Double(rating) / 2.0, format: .number.precision(.fractionLength(rating.isMultiple(of: 2) ? 0 : 1)))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if !devices.isEmpty {
                            HStack(spacing: 5) {
                                ForEach(devices) { device in
                                    Image(systemName: device.symbolName)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .help(device.name)
                                        .accessibilityLabel(device.name)
                                }
                            }
                        }

                        Spacer()

                        if game.personal.favorite {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.pink)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
    }
}
