import AppKit
import SwiftUI

extension View {
    /// A list that begins with a heading, and gets its first rows all at once, keeps them at the height AppKit guesses
    /// for rows not made yet, which cuts them. This has the list measure them.
    func measuresFirstRows(_ haveCome: Bool) -> some View {
        background(FirstRows(haveCome: haveCome))
    }
}

private struct FirstRows: NSViewRepresentable {
    let haveCome: Bool

    func makeNSView(context: Context) -> Anchor {
        Anchor()
    }

    func updateNSView(_ anchor: Anchor, context: Context) {
        anchor.follow(haveCome)
    }

    final class Anchor: NSView {
        /// Nil until it is told, since a list made with its rows measures them.
        private var hadRows: Bool?
        private var asks = false

        func follow(_ haveCome: Bool) {
            if haveCome, hadRows == false {
                asks = true
                needsLayout = true
            }
            hadRows = haveCome
        }

        /// By the time this view is laid out, behind the list, the rows are in it and not drawn yet.
        override func layout() {
            super.layout()
            guard asks else { return }
            asks = false
            guard let list = sequence(first: superview, next: { $0?.superview }).lazy
                .compactMap({ $0?.firstList() }).first
            else {
                PrivateStructure.check(.firstRows)
                return
            }
            PrivateStructure.found(.firstRows)
            var made = IndexSet()
            list.enumerateAvailableRowViews { _, row in made.insert(row) }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                list.noteHeightOfRows(withIndexesChanged: made)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}
