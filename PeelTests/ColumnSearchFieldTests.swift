import AppKit
import Observation
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct ColumnSearchFieldTests {
    @Observable
    final class Rows {
        var areThere = true
    }

    private struct Field: View {
        let rows: Rows

        var body: some View {
            ColumnSearchField(text: .constant(""), prompt: "Search", isAvailable: rows.areThere)
        }
    }

    @Test(.untilItIsAHang) func theFieldGoesWithTheRowsItSearchedAndComesInWhereNothingStood() async throws {
        let rows = Rows()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 60), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: Field(rows: rows))
        let opacity = { window.views(NSTextField.self).first.map(window.opacity(of:)) }
        #expect(opacity() == 1)

        rows.areThere = false
        #expect(opacity() == 0)

        rows.areThere = true
        #expect(try #require(opacity()) < 1)
        try await until("the field is in", pause: .milliseconds(10)) { opacity() == 1 }
    }
}
