import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct RowSwitchTests {
    private final class Width {
        var value: CGFloat = 0
    }

    private static let title = "A switch whose title runs long, as titles do in German and Romanian"

    @Test func theSwitchAtTheEndOfARowLeavesItsTitleWhole() async {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let needed = (Self.title as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        let width = Width()
        let form = Form {
            HStack(spacing: 10) {
                Text(verbatim: Self.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width.value = $0 }
                Spacer(minLength: 8)
                RowSwitch(title: Text(verbatim: Self.title), isOn: .constant(false))
            }
        }
        .formStyle(.grouped)
        .frame(width: needed + 160)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: needed + 200, height: 120), styleMask: [.titled],
            backing: .buffered, defer: true
        )
        window.contentView = NSHostingView(rootView: form)

        for _ in 0..<200 where width.value == 0 {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(width.value > 0)
        #expect(width.value + 1 >= needed)
    }

    @Test func aSwitchInAFormLeavesItsRowsTitleWholeAndStandsOnTheMiddleOfItsLines() throws {
        let title = "A switch whose title runs long, as titles do in German"
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [.font: font]))
        let needed = CTLineGetImageBounds(line, nil).width
        let form = Form {
            TerminalSwitchRow(
                title: LocalizedStringResource(stringLiteral: title), detail: "What the switch does.", footnote: nil,
                caption: "Takes effect in new windows", isOn: .constant(true), isDisabled: false
            )
        }
        .formStyle(.grouped)
        .frame(height: 140)

        let pixels = try Rendered(inAWindowOf: form, width: needed + 220, scale: 2)

        let rows = 0..<pixels.lines
        let words = (0..<pixels.columns).filter { x in rows.contains { pixels.gray(x, $0) < 60 } }
        let first = try #require(words.first)
        let titleColumns = words.filter { $0 < first + Int((needed + 2) * pixels.scale) }
        let drawn = CGFloat(try #require(titleColumns.last) - first + 1) / pixels.scale
        #expect(drawn >= needed - 1, "the title is drawn \(drawn) points wide, \(needed) at its own size")
        let inked = rows.filter { y in (first..<first + 80).contains { pixels.gray($0, y) < 160 } }
        // The switch is the only thing at the row's end darker than the form's light gray.
        let end = pixels.columns - Int(110 * pixels.scale)..<pixels.columns - Int(20 * pixels.scale)
        let control = rows.filter { y in end.contains { pixels.gray($0, y) < 230 } }
        let lines = (try #require(inked.first) + (try #require(inked.last))) / 2
        let middle = (try #require(control.first) + (try #require(control.last))) / 2
        #expect(abs(middle - lines) <= Int(2 * pixels.scale), "the switch's middle \(middle), the lines' \(lines)")
    }

    @Test func aSwitchRowsTitleKeepsItsSizeOverTheLineUnderIt() throws {
        let title = "A switch with a line under it"
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [.font: font]))
        let needed = CTLineGetImageBounds(line, nil).width
        let row = TerminalSwitchRow(
            title: LocalizedStringResource(stringLiteral: title), detail: "What the switch does.", footnote: nil,
            caption: "Takes effect in new windows", isOn: .constant(false), isDisabled: false
        )

        let pixels = try Rendered(of: row, width: 640, scale: 4)

        let words = 0..<Int((20 + needed + 2) * pixels.scale)
        let inked = words.filter { x in (0..<pixels.lines).contains { pixels.gray(x, $0) < 90 } }
        let first = try #require(inked.first), last = try #require(inked.last)
        let drawn = CGFloat(last - first + 1) / pixels.scale
        #expect(drawn >= needed - 1, "the title is drawn \(drawn) points wide, \(needed) at its own size")
    }
}
