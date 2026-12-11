import SwiftUI

/// Collapsible sidebar section header.
///
/// The chevron sits next to the title instead of the trailing edge, and the
/// chevron and accessory controls appear only while the pointer is over the
/// header. Use it with a plain `Section` (not `Section(isExpanded:)`), so
/// macOS does not also draw its own trailing disclosure control.
struct SidebarSectionHeader<Accessory: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    let motionDisabled: Bool
    /// Keeps the controls visible while the header is not hovered, for example
    /// while a popover from the accessory is open.
    var pinsControls = false
    @ViewBuilder var accessory: () -> Accessory

    @State private var isHovering = false

    private var controlsVisible: Bool { isHovering || pinsControls }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggle) {
                HStack(spacing: 4) {
                    Text(title)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                        .opacity(controlsVisible ? 1 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Collapse section" : "Expand section")

            Spacer(minLength: 8)

            accessory()
                .opacity(controlsVisible ? 1 : 0)
        }
        // Sidebar section headers extend past the row content inset. This pulls
        // the accessory in, so its glyph edge lines up with the row counts.
        .padding(.trailing, 11)
        .frame(minHeight: 22)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(motionDisabled ? nil : .easeOut(duration: 0.15), value: controlsVisible)
        .animation(motionDisabled ? nil : .snappy(duration: 0.2), value: isExpanded)
    }

    private func toggle() {
        if motionDisabled {
            isExpanded.toggle()
        } else {
            withAnimation(.snappy(duration: 0.22)) { isExpanded.toggle() }
        }
    }
}

extension SidebarSectionHeader where Accessory == EmptyView {
    init(title: String, isExpanded: Binding<Bool>, motionDisabled: Bool) {
        self.init(title: title, isExpanded: isExpanded, motionDisabled: motionDisabled) { EmptyView() }
    }
}

/// Filled "plus in circle" add control for sidebar section headers.
struct SidebarAddButton: View {
    let help: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 15, weight: .regular))
                // Palette: the plus matches the sidebar surface, so it reads as a cut-out.
                .symbolRenderingMode(.palette)
                .foregroundStyle(
                    Color(nsColor: .controlBackgroundColor),
                    isHovering ? AnyShapeStyle(.primary.opacity(0.65)) : AnyShapeStyle(.secondary)
                )
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
