import GameSyncCore
import SwiftUI

/// Renders a downsampled 2:3 game cover with a calm placeholder when artwork is missing.
/// Checks memory cache synchronously (zero flicker on hits) and decodes misses off-main-thread
/// so fast scrolling never stalls the UI thread.
struct GameCoverArtwork: View {
    let title: String
    let coverResource: String?
    var cornerRadius: CGFloat = 10
    var maxPixelSize: Int = 480

    @State private var loadedImage: NSImage?
    @State private var loadedKey: CoverLoadKey?

    private struct CoverLoadKey: Equatable {
        let resource: String?
        let bucket: Int
    }

    private var currentKey: CoverLoadKey {
        CoverLoadKey(
            resource: coverResource,
            bucket: CoverImageCache.bucketSize(for: maxPixelSize)
        )
    }

    var body: some View {
        let key = currentKey
        let resolved: NSImage? = {
            if loadedKey == key, let loadedImage {
                return loadedImage
            }
            return CoverImageCache.shared.cachedImage(for: coverResource, maxPixelSize: maxPixelSize)
        }()

        // Color.clear strictly owns the 2:3 layout frame so 1:1 PS5 or 16:9 RAWG covers never overflow grid cells.
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                if let nsImage = resolved {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [
                                Color.secondary.opacity(0.22),
                                Color.secondary.opacity(0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        VStack(spacing: 8) {
                            Image(systemName: "gamecontroller")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .padding(.horizontal, 12)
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
            .task(id: key) {
                guard let resource = key.resource, !resource.isEmpty else {
                    loadedImage = nil
                    loadedKey = key
                    return
                }
                if let cached = CoverImageCache.shared.cachedImage(for: resource, maxPixelSize: key.bucket) {
                    loadedImage = cached
                    loadedKey = key
                    return
                }
                let decoded = await CoverImageCache.shared.loadImage(for: resource, maxPixelSize: key.bucket)
                guard !Task.isCancelled else { return }
                loadedImage = decoded
                loadedKey = key
            }
    }
}

/// Tactile physical game card with 3D pointer tilt and our Metal clear-coat specular shader.
struct PhysicalGameCardView: View {
    let game: Game
    let statusName: String
    let statusColor: Color
    var isSelected: Bool = false
    var reduceMotion: Bool = false
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var isHovering = false
    @State private var pointerNormalized = CGPoint(x: 0.5, y: 0.5)

    private var motionDisabled: Bool {
        reduceMotion || systemReduceMotion
    }

    private var tiltYaw: Double {
        guard isHovering, !motionDisabled else { return 0 }
        return (Double(pointerNormalized.x) - 0.5) * 0.24
    }

    private var tiltPitch: Double {
        guard isHovering, !motionDisabled else { return 0 }
        return -(Double(pointerNormalized.y) - 0.5) * 0.20
    }

    var body: some View {
        Button(action: onOpen) {
            cardSurface
                .overlay {
                    if isHovering && !motionDisabled {
                        CardClearCoatOverlay(
                            yaw: Float(tiltYaw),
                            pitch: Float(tiltPitch),
                            cornerRadius: 14,
                            intensity: 1.0
                        )
                        .allowsHitTesting(false)
                    }
                }
                .rotation3DEffect(
                    .radians(tiltYaw),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.42
                )
                .rotation3DEffect(
                    .radians(tiltPitch),
                    axis: (x: 1, y: 0, z: 0),
                    perspective: 0.42
                )
                .scaleEffect(isHovering && !motionDisabled ? 1.022 : 1.0)
                .animation(.spring(duration: 0.28, bounce: 0.18), value: isHovering)
                .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.85), value: pointerNormalized)
        }
        .buttonStyle(.plain)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let location):
                // Card frame width is roughly 210–250pt; normalize smoothly without GeometryReader churn.
                let nx = min(max(location.x / 230.0, 0), 1)
                let ny = min(max(location.y / 360.0, 0), 1)
                pointerNormalized = CGPoint(x: nx, y: ny)
                if !isHovering { isHovering = true }
            case .ended:
                isHovering = false
                pointerNormalized = CGPoint(x: 0.5, y: 0.5)
            }
        }
    }

    private var cardSurface: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                GameCoverArtwork(
                    title: game.title,
                    coverResource: game.coverResource,
                    cornerRadius: 10,
                    maxPixelSize: 480
                )

                if game.personal.favorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(8)
                }
            }
            .padding(8)

            VStack(alignment: .leading, spacing: 5) {
                Text(game.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if game.isWishlisted {
                        if let price = game.steam?.wishlist?.priceText {
                            Text(price)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        if let discount = game.steam?.wishlist?.discountPercent {
                            Text("-\(discount)%")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.green.opacity(0.14), in: Capsule())
                        }
                    } else {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 6, height: 6)
                        Text(statusName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    let cardPlatforms = game.isWishlisted ? game.availablePlatforms : game.ownedPlatforms
                    if !cardPlatforms.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(cardPlatforms) { platform in
                                Image(systemName: platform.symbolName)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .help(platform.label)
                            }
                        }
                        .accessibilityLabel(
                            (game.isWishlisted ? "Available on " : "Owned on ") +
                            cardPlatforms.map(\.label).joined(separator: ", ")
                        )
                    }

                    if let rating = game.personal.rating {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.orange)
                            Text(Double(rating) / 2.0, format: .number.precision(.fractionLength(rating.isMultiple(of: 2) ? 0 : 1)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .padding(.bottom, 12)
        }
        .background {
            // Apply drop shadow to the simple card shape instead of the composited view tree
            // so CoreAnimation avoids offscreen alpha-channel shadow passes per card.
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(
                    color: .black.opacity(isHovering ? 0.28 : 0.14),
                    radius: isHovering ? 22 : 10,
                    x: 0,
                    y: isHovering ? 14 : 6
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.10),
                    lineWidth: isSelected ? 2 : 0.75
                )
        }
    }
}

