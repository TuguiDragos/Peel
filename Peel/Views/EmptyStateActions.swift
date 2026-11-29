import PeelCore
import SwiftUI

/// The buttons of an empty state, centered: side by side when they fit the width they are given, otherwise on the
/// lines they need, each as wide as its own title. An empty state lays its actions in one row that never wraps, and
/// gives them less room than it measures them with, so a row chosen by measuring would cut a button's title.
struct EmptyStateActions<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ActionRow(alignment: .center, spacing: 6, lineSpacing: 6) { content }
    }
}
