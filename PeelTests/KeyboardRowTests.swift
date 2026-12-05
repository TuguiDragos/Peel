import Foundation
@testable import Peel
import Testing

@MainActor
struct KeyboardRowTests {
    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    /// Space on the row the keyboard stands on does what a click on the row does, and only where a click could.
    @Test func spaceFlipsTheCheckboxOfTheRowTheKeyboardIsOn() {
        let rows = Rows()
        let file = URL(filePath: "/org.example/file.txt")
        let held = URL(filePath: "/org.example/held.txt")

        #expect(rows.toggle(file, among: [file]))
        #expect(rows.isSelected(file))
        #expect(rows.toggle(file, among: [file]))
        #expect(!rows.isSelected(file))
        #expect(!rows.toggle(held, among: [file]))
        #expect(!rows.isSelected(held))
        #expect(!rows.toggle(nil, among: [file]))
    }
}
