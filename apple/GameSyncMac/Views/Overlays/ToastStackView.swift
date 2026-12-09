import SwiftUI

/// Bottom-right completion toast stack (24pt inset, max 3 visible, 5s auto-dismiss).
struct ToastStackView: View {
    let store: AppStore

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Spacer()
            ForEach(store.toasts) { toast in
                ToastCardView(toast: toast) {
                    store.dismissToast(id: toast.id)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(24)
        .allowsHitTesting(!store.toasts.isEmpty)
    }
}

private struct ToastCardView: View {
    let toast: ToastItem
    let onDismiss: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .foregroundStyle(iconColor)
                .font(.system(size: 14, weight: .semibold))

            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(.system(size: 12.5, weight: .semibold))
                if let detail = toast.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
        .onHover { hovering in
            isHovering = hovering
        }
        .task(id: isHovering) {
            guard !isHovering else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled {
                onDismiss()
            }
        }
    }

    private var iconName: String {
        switch toast.kind {
        case .success: "checkmark.circle.fill"
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    private var iconColor: Color {
        switch toast.kind {
        case .success: .green
        case .info: .accentColor
        case .warning: .orange
        }
    }
}
