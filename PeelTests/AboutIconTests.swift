import AppKit
@testable import Peel
import PeelCore
import Testing

@MainActor
struct AboutIconTests {
    @Test func closingAboutWhileTheFaceIsAwakeLetsTheIconGo() async throws {
        weak var shown: AboutIconView?
        do {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 120, height: 120), styleMask: [.titled], backing: .buffered,
                defer: true
            )
            window.isReleasedWhenClosed = false
            let icon = AboutIconView()
            window.contentView?.addSubview(icon)
            icon.answer(AboutIcon.Reaction(start: CACurrentMediaTime(), answer: .wake, reducingMotion: false))
            shown = icon
            window.close()
        }
        for _ in 0..<200 where shown != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(shown == nil)
    }

    /// About's window can close without the icon leaving it, since SwiftUI keeps the window to show it again, and the
    /// About page in the main window takes the icon out when another page is chosen. Either way the scene ends.
    @Test(arguments: [false, true])
    func closingAboutWhileTheFaceIsAwakeEndsTheScene(byClosingTheWindow: Bool) async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 120), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let icon = AboutIconView()
        var finished = 0
        icon.finished = { finished += 1 }
        window.contentView?.addSubview(icon)
        icon.answer(AboutIcon.Reaction(start: CACurrentMediaTime(), answer: .wake, reducingMotion: false))

        if byClosingTheWindow { window.close() } else { icon.removeFromSuperview() }
        for _ in 0..<100 where finished == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(finished == 1)
    }
}
