import Observation
import PeelCore
import SwiftUI

/// What a task has to say once it ends, kept by the window or popover it was asked for in: the page may be gone.
@Observable
final class WindowAlerts {
    struct Alert {
        struct Step {
            let title: LocalizedStringResource
            let take: () -> Void
        }

        let title: Text
        var message = Text(verbatim: "")
        var step: Step?
        /// A question ends with Cancel rather than OK.
        var isAQuestion = false
    }

    /// What a view no window shows is given, never optional: a task awaited inside `tell` would otherwise not run.
    static let outsideAnyWindow = WindowAlerts()

    private var waiting = AlertQueue<Alert>()
    /// The window that shows them once this one has closed.
    private var next: WindowAlerts?

    var current: Alert? { waiting.current }

    func tell(_ alert: Alert?) {
        guard let alert else { return }
        if let next { next.tell(alert) } else { waiting.add(alert) }
    }

    func dismissCurrent() {
        waiting.dismissCurrent()
    }

    func opens() {
        next = nil
    }

    func closes(leavingTheRestTo window: WindowAlerts) {
        next = window
        while let alert = current {
            window.tell(alert)
            dismissCurrent()
        }
    }
}
