import AppKit
import Observation
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct ColumnFadeTests {
    @Observable
    final class Listed {
        var rows = ["Atlas", "Beacon"]
        var askedAnswers = 0
    }

    private struct Column: View {
        let listed: Listed

        var body: some View {
            Color.clear.fadesInColumn(on: listed.rows, answering: listed.askedAnswers)
        }
    }

    @Test func aColumnFadesForTheRowsThatChangeButNotForWhatARescanFound() {
        let listed = Listed()
        let column = NSHostingView(rootView: Column(listed: listed))
        let item = NSView()
        item.addSubview(column)
        let split = NSSplitView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        split.addArrangedSubview(item)
        column.frame = item.bounds
        let window = NSWindow(contentRect: split.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = split
        window.layoutIfNeeded()
        let fades = { column.layer?.animation(forKey: "fade") != nil }

        listed.rows = ["Atlas"]
        listed.askedAnswers = 1
        window.layoutIfNeeded()
        #expect(!fades())

        listed.rows = []
        window.layoutIfNeeded()
        #expect(fades())
    }
}
