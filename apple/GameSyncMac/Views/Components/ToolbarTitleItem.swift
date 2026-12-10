import SwiftUI

/// Non-interactive toolbar title that opts out of macOS 26+ Liquid Glass button capsules.
struct ToolbarTitleItem<Content: View>: ToolbarContent {
    @ViewBuilder let content: () -> Content

    var body: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .navigation) {
                content()
                    .padding(.leading, 16)
                    .padding(.trailing, 4)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigation) {
                content()
                    .padding(.leading, 16)
                    .padding(.trailing, 4)
            }
        }
    }
}
