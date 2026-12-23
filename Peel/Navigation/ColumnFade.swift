import AppKit
import SwiftUI

extension View {
    /// Fades the column in again when `value` changes on screen, but not for the first value, while a fade runs, or for
    /// what a scan the person asked for changed (`answer` counts those that answered).
    func fadesInColumn(on value: some Hashable, quietly: Bool = false, answering answer: Int? = nil) -> some View {
        background(ColumnFade(value: AnyHashable(value), quietly: quietly, answer: answer))
    }

    /// Fades the column in again when its rows change, such as after a Move to Trash or a rescan that finds
    /// something else. On macOS 26.0 a `List` cannot animate rows as they are removed, so the whole list fades in
    /// instead. Pass the rows as found, not as filtered, so typing in a search field fades nothing. A detail page
    /// is rebuilt for each selection, so choosing another row does not count as a change.
    func fadesInColumn<ID: Hashable>(whenRowsChange rows: [ID]?) -> some View {
        fadesInColumn(on: rows)
    }
}

private struct ColumnFade: NSViewRepresentable {
    let value: AnyHashable
    let quietly: Bool
    let answer: Int?

    func makeNSView(context: Context) -> Anchor {
        Anchor()
    }

    func updateNSView(_ anchor: Anchor, context: Context) {
        if anchor.value != value, anchor.value != nil, !quietly, anchor.answer == answer, anchor.window != nil,
           !anchor.isFading {
            anchor.fadeIn()
        }
        anchor.value = value
        anchor.answer = answer
    }

    final class Anchor: NSView {
        var value: AnyHashable?
        var answer: Int?

        var isFading: Bool {
            column?.layer?.animation(forKey: "fade") != nil
        }

        func fadeIn() {
            guard let layer = column?.layer else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.duration = Motion.step.duration
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "fade")
        }

        /// The ancestor two levels below the `NSSplitView`, found by walking up the view tree, because a split
        /// view that was just built does not report `enclosingSplitViewItem` yet. This structure is not API (see
        /// `PrivateStructure`). Outside a split view, such as in a sheet, it is nil and nothing fades.
        private var column: NSView? {
            var view = superview
            while let current = view, !(current.superview?.superview is NSSplitView) {
                view = current.superview
            }
            return view
        }

        /// A column in a split view should find its view; in a sheet there is no split view, and nothing to find.
        override func layout() {
            super.layout()
            if column != nil {
                PrivateStructure.found(.columnFade)
            } else if sequence(first: superview, next: { $0?.superview }).contains(where: { $0 is NSSplitView }) {
                PrivateStructure.check(.columnFade)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}
