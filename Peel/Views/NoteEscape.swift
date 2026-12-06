import AppKit
import SwiftUI

/// Closes the note it stands in at Escape, and keeps the key from going further: a note's popover never takes the
/// keyboard, so Escape would reach the window under it, where a search field above the list clears its search.
struct ClosesNoteAtEscape: NSViewRepresentable {
    let close: () -> Void

    func makeNSView(context: Context) -> Anchor {
        Anchor()
    }

    func updateNSView(_ anchor: Anchor, context: Context) {
        anchor.watch.close = close
    }

    /// No room, so the anchor draws nothing, not even where a view of AppKit's is drawn as a placeholder.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Anchor, context: Context) -> CGSize? {
        .zero
    }

    static func dismantleNSView(_ anchor: Anchor, coordinator: ()) {
        anchor.watch.stop()
    }

    final class Anchor: NSView {
        private(set) lazy var watch = EscapeWatch { [weak self] in self?.window?.isVisible == true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { watch.stop() } else { watch.start() }
        }
    }
}

/// The watch for Escape while a note shows. SwiftUI says nothing to a note that goes with the row it was opened from,
/// so at an Escape that finds the note gone the watch ends itself and lets the key go on.
final class EscapeWatch {
    var close: () -> Void = {}
    private let isShown: () -> Bool
    private var monitor: Any?

    var isWatching: Bool { monitor != nil }

    init(isShown: @escaping () -> Bool) {
        self.isShown = isShown
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard NoteCard.isEscape(event) else { return event }
            return MainActor.assumeIsolated { self?.closesTheNote() ?? false } ? nil : event
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private func closesTheNote() -> Bool {
        guard isShown() else {
            stop()
            return false
        }
        close()
        return true
    }

    isolated deinit {
        monitor.map(NSEvent.removeMonitor)
    }
}
