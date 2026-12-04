import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct ChooserRowTests {
    @Test func theChosenRowIsDrawnAsMacOSDrawsAChosenRow() throws {
        let app = InstalledApp(url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: nil, name: "Example")
        let row = ChooserRow(choice: .app(app), place: nil, isHighlighted: true, height: 28, choose: {}, hover: {})
        let image = try Rendered(inAWindowOf: row, width: 260)
        let middle = Int((20 + 14) * image.scale)
        var resolved: NSColor?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            resolved = NSColor.selectedContentBackgroundColor.usingColorSpace(.sRGB)
        }
        let selection = try #require(resolved)

        let fill = image.color(Int((20 + 240) * image.scale), middle)
        #expect(abs(fill.red - Int(selection.redComponent * 255)) <= 12, "\(fill)")
        #expect(abs(fill.green - Int(selection.greenComponent * 255)) <= 12, "\(fill)")
        #expect(abs(fill.blue - Int(selection.blueComponent * 255)) <= 12, "\(fill)")
        let words = Int((20 + 40) * image.scale)..<Int((20 + 140) * image.scale)
        let rows = Int((20 + 4) * image.scale)..<Int((20 + 24) * image.scale)
        #expect(!rows.contains { y in words.contains { image.gray($0, y) < 90 } }, "dark words on the chosen row")
    }
}
