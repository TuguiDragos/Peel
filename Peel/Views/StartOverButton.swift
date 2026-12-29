import Accessibility
import AppKit
import PeelCore
import SwiftUI

/// Starts one of Peel's files that can't be read over: VoiceOver hears `startedOver` once it did, and an alert says
/// when the old file couldn't be set aside, which leaves everything as it was.
struct StartOverButton: View {
    let file: URL
    let startedOver: LocalizedStringResource
    let startOver: () async -> StartOver
    @Environment(\.windowAlerts) private var alerts

    var body: some View {
        Button("Start Over") {
            Task {
                switch await startOver() {
                case .started: AccessibilityNotification.Announcement(AttributedString(localized: startedOver)).post()
                case .couldNotSetAside(let why): alerts.tell(notSetAside(why))
                case .notNeeded: break
                }
            }
        }
    }

    private func notSetAside(_ why: FileProblem) -> WindowAlerts.Alert {
        WindowAlerts.Alert(
            title: Text("Peel couldn’t set the old file aside"),
            message: Text(verbatim: why.said(after: String(localized: "Nothing changed."), about: file)),
            step: .init(title: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        )
    }
}
