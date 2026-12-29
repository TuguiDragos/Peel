import AppKit
import SwiftUI

extension View {
    /// A bar across the top or the foot of a scrolling page, such as a search field or a button with its note.
    /// What scrolls under a bar at the top blurs, as macOS draws it. At the foot, a glass capsule needs nothing behind
    /// it, so on macOS 27 it takes room as an inset with nothing drawn there: the first releases of macOS 27 drew a
    /// background across the page behind a bar at the foot even when nothing was under it. Words that stand on no
    /// capsule (`holdsWords`) keep macOS's blur on every macOS, so what scrolls under them never crosses them.
    @ViewBuilder
    func edgeBar(
        _ edge: VerticalEdge,
        spacing: CGFloat? = nil,
        holdsWords: Bool = false,
        @ViewBuilder content: () -> some View
    ) -> some View {
        let page = transformEnvironment(\.wordsStandAtTheFoot) { if edge == .bottom { $0 = holdsWords } }
        if #available(macOS 27, *) {
            if edge == .top {
                TopBar(page: page, spacing: spacing, bar: content())
            } else if holdsWords {
                page.safeAreaBar(edge: edge, spacing: spacing, content: content)
            } else {
                page.safeAreaInset(edge: edge, spacing: spacing ?? 0) {
                    // A click that just misses a button of the bar chooses no row under it.
                    content().background { Color.clear.contentShape(.rect).padding(.horizontal, -12) }
                }
                .background { RowsBesideTheBar() }
            }
        } else {
            page.safeAreaBar(edge: edge, spacing: spacing, content: content)
        }
    }
}

extension EnvironmentValues {
    /// Whether the bar at the foot of the page holds words. The skeleton of the page then ends above it.
    @Entry var wordsStandAtTheFoot = false
}

/// A bar at the top of a page on macOS 27, put on the page inside a view of its own: there, a bar put directly on a
/// case of a `switch` can crash SwiftUI when that case is chosen.
@available(macOS 27, *)
private struct TopBar<Page: View, Bar: View>: View {
    let page: Page
    let spacing: CGFloat?
    let bar: Bar

    var body: some View {
        page.safeAreaBar(edge: .top, spacing: spacing) { bar }
    }
}

/// macOS gives a list no click where a bar takes room from it. With nothing drawn there, its rows still show, so what
/// the bar leaves goes to them.
@available(macOS 27, *)
private struct RowsBesideTheBar: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Catcher() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Catcher: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let superview, let page = window?.contentView else { return nil }
            let place = superview.convert(point, to: nil)
            guard let list = list(under: place, in: page) else { return nil }
            return list.documentView?.hitTest(list.contentView.convert(place, from: nil))
        }

        private func list(under place: NSPoint, in view: NSView) -> NSScrollView? {
            if let list = view as? NSScrollView {
                let frame = list.convert(list.bounds, to: nil)
                if frame.contains(place), place.y < frame.minY + list.contentInsets.bottom { return list }
            }
            return view.subviews.lazy.compactMap { self.list(under: place, in: $0) }.first
        }
    }
}
