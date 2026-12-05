import AppKit
import SwiftUI

extension View {
    /// Gives the keyboard focus to this column's list whenever nothing in the window holds it, or to the list beside a
    /// page that went away while it held the focus, as an app's page does once its app is in the Trash.
    ///
    /// The whole pages (`ContentView.isWholePage`) sit in a split view of two columns and the tools in one of
    /// three, so going from one to the other builds the sidebar again, and AppKit leaves the window itself as the
    /// first responder. The sidebar's selection is then drawn in the unfocused gray. Asking SwiftUI for the focus
    /// from the new sidebar (`.task`, `.defaultFocus`) is not reliable here, so this sets it through AppKit.
    func takesFocusWhenNothingHasIt() -> some View {
        background(ListFocus())
    }
}

private struct ListFocus: NSViewRepresentable {
    func makeNSView(context: Context) -> Anchor {
        Anchor()
    }

    func updateNSView(_ nsView: Anchor, context: Context) {}

    final class Anchor: NSView {
        private var observation: NSKeyValueObservation?
        private var hasFoundTheList = false
        private var focusWasOnAPage = false

        // Takes the focus at once, never on a later turn of the run loop, so no frame is drawn with the
        // selection in the unfocused gray first.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // `firstResponder` is KVO compliant (`NSWindow.h`), and AppKit changes it on the main thread.
            observation = window?.observe(\.firstResponder, options: [.initial, .new]) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    self?.noteWhereTheFocusIs()
                    self?.takeFocusIfNothingHasIt()
                }
            }
        }

        /// Whether a view on the page of a window of three columns, the one after the list, holds the focus.
        private func noteWhereTheFocusIs() {
            guard let view = window?.firstResponder as? NSView else { return }
            let columns = enclosingSplitViewController?.splitViewItems ?? []
            focusWasOnAPage = columns.count == 3 && view.isDescendant(of: columns[2].viewController.view)
        }

        /// Checks again on layout, because the list can reach the window after this view does, and layout runs
        /// before the frame is drawn.
        override func layout() {
            super.layout()
            if !hasFoundTheList {
                hasFoundTheList = enclosingSplitViewItem?.viewController.view.firstList() != nil
                hasFoundTheList ? PrivateStructure.found(.sidebarFocus) : PrivateStructure.check(.sidebarFocus)
            }
            takeFocusIfNothingHasIt()
        }

        private func takeFocusIfNothingHasIt() {
            guard let window, window.firstResponder === window else { return }
            let columns = enclosingSplitViewController?.splitViewItems ?? []
            let lists = [
                focusWasOnAPage && columns.count == 3 ? columns[1].viewController.view.firstList() : nil,
                enclosingSplitViewItem?.viewController.view.firstList(),
            ]
            // As a tree of views comes into a window this view can get there before the list, and AppKit refuses a
            // first responder from outside the window.
            guard let list = lists.compactMap(\.self).first(where: { $0.window === window }) else { return }
            window.makeFirstResponder(list)
        }
    }
}

extension NSView {
    /// The first list in this view or under it: the outline view a SwiftUI `List` is built on.
    func firstList() -> NSOutlineView? {
        if let outline = self as? NSOutlineView { return outline }
        for child in subviews {
            if let outline = child.firstList() { return outline }
        }
        return nil
    }
}
