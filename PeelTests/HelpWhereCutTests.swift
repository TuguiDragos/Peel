import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct HelpWhereCutTests {
    /// The words of the tooltips in `view`, which VoiceOver hears as hints. SwiftUI makes the elements that say them
    /// only while something like VoiceOver listens.
    private func tooltips(in view: some View, width: CGFloat) -> [String] {
        let listening = "accessibilityEnhancedUserInterface"
        let before = NSApp.value(forKey: listening)
        NSApp.setValue(true, forKey: listening)
        defer { NSApp.setValue(before, forKey: listening) }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 80), styleMask: [.borderless], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.frame(width: width, height: 80, alignment: .top))
        window.contentView = host
        defer { window.contentView = nil }
        window.layoutIfNeeded()
        return hints(under: host)
    }

    private func hints(under element: NSObject) -> [String] {
        let children = element.value(forKey: "accessibilityChildren") as? [NSObject] ?? []
        return [element.value(forKey: "accessibilityHelp") as? String].compactMap(\.self) + children.flatMap(hints)
    }

    @Test func aLineHasATooltipOnlyWhereItIsCut() {
        let line = Text(verbatim: "/Library/Caches/org.example.tide").lineLimit(1)
        let words = Text(verbatim: "Everything it says")
        #expect(tooltips(in: line.help(words), width: 400) == ["Everything it says"])
        #expect(tooltips(in: line.helpWhereCut(words), width: 400).isEmpty)
        #expect(tooltips(in: line.helpWhereCut(words), width: 60) == ["Everything it says"])
    }

    @Test func aTooltipNeverChangesHowALineIsLaidOut() throws {
        let line = Text(verbatim: "/Library/Caches/org.example.tide").lineLimit(1).truncationMode(.middle)
        for width in [60.0, 400] {
            let without = try Rendered(inAWindowOf: beside(line), width: width)
            let with = try Rendered(inAWindowOf: beside(line.helpWhereCut(Text(verbatim: "Words"))), width: width)
            #expect(with.looksLike(without))
        }
    }

    private func beside(_ line: some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            line
            Text(verbatim: "42")
        }
    }
}
