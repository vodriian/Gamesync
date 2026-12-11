import GameSyncCore
import SwiftUI

struct IOSCoverArtwork: View {
    let title: String
    let coverResource: String?
    var cornerRadius: CGFloat = 12
    var maxPixelSize: Int = 560
    var showsFallbackTitle: Bool = true

    var body: some View {
        // Color.clear strictly owns the 2:3 layout frame so 1:1 PS5 or 16:9 RAWG covers never overflow grid cells.
        Color(.secondarySystemGroupedBackground)
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                if let uiImage = IOSCoverCache.shared.image(for: coverResource, maxPixelSize: maxPixelSize) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [Color.secondary.opacity(0.22), Color.secondary.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        VStack(spacing: 6) {
                            Image(systemName: "gamecontroller")
                                .font(.title2.weight(.light))
                                .foregroundStyle(.secondary)
                            if showsFallbackTitle {
                                Text(title)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                                    .padding(.horizontal, 10)
                            }
                        }
                    }
                }
            }
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
            }
    }
}

/// Physical iOS game card driven by CoreMotion gyroscope (plus touch tilt fallback)
/// with our runtime-compiled Metal clear-coat reflection shader.
struct IOSPhysicalCardView: View {
    let game: Game
    let statusName: String
    let statusColor: Color
    let deviceName: String?
    let yaw: Double
    let pitch: Double
    let reduceMotion: Bool
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var motionDisabled: Bool {
        reduceMotion || systemReduceMotion
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    IOSCoverArtwork(
                        title: game.title,
                        coverResource: game.coverResource,
                        cornerRadius: 12,
                        maxPixelSize: 720
                    )

                    if game.personal.favorite {
                        Image(systemName: "heart.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(.black.opacity(0.45), in: Circle())
                            .padding(10)
                    }
                }
                .padding(10)

                VStack(alignment: .leading, spacing: 5) {
                    Text(game.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 7, height: 7)
                        Text(statusName)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if let deviceName {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(deviceName)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                                .lineLimit(1)
                        }

                        Spacer()

                        if let rating = game.personal.rating {
                            HStack(spacing: 2) {
                                Image(systemName: "star.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                                Text(Double(rating) / 2.0, format: .number.precision(.fractionLength(rating.isMultiple(of: 2) ? 0 : 1)))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                if !motionDisabled && (abs(yaw) > 0.01 || abs(pitch) > 0.01) {
                    IOSCardClearCoatOverlay(
                        yaw: Float(yaw),
                        pitch: Float(pitch),
                        cornerRadius: 18,
                        intensity: 1.0
                    )
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            }
            .rotation3DEffect(.radians(motionDisabled ? 0 : yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .rotation3DEffect(.radians(motionDisabled ? 0 : pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
            .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
    }
}
