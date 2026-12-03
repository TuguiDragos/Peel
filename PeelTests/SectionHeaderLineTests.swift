import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct SectionHeaderLineTests {
    private struct Measured {
        let heading = Counter(), buttons = Counter()

        var measuredHeading: some View {
            Counting(counter: heading) {
                HStack(spacing: 5) {
                    Text(verbatim: "Review Before Removing")
                    Button(String("i")) {}
                }
            }
        }

        var measuredButtons: some View {
            Counting(counter: buttons) { Button(String("Select")) {} }
        }

        func size(of view: some View, width: CGFloat) -> (heading: Int, buttons: Int) {
            let host = NSHostingController(rootView: view)
            heading.reset()
            buttons.reset()
            _ = host.sizeThatFits(in: CGSize(width: width, height: 200))
            return (heading.value, buttons.value)
        }
    }

    @Test(arguments: [CGFloat(600), 160, 40])
    func measuresEachPartAsOftenAsAPlainRow(width: CGFloat) {
        let header = Measured(), row = Measured()
        let inHeader = header.size(
            of: SectionHeaderLine {
                header.measuredHeading
            } count: {
                Text(verbatim: "8 items")
            } actions: {
                header.measuredButtons
            },
            width: width
        )
        let inRow = row.size(
            of: HStack(spacing: 8) {
                row.measuredHeading
                Spacer(minLength: 8)
                Text(verbatim: "8 items")
                row.measuredButtons
            },
            width: width
        )
        #expect(inHeader.heading <= inRow.heading)
        #expect(inHeader.buttons <= inRow.buttons)
    }

    @Test(arguments: [false, true])
    func theCountSitsOnTheBaselineOfTheHeading(withNote: Bool) throws {
        let pixels = try Rendered(of: SectionHeaderLine {
            if withNote {
                heading("Hxe Heading", "What more there is to know.")
            } else {
                Text(verbatim: "Hxe Heading")
            }
        } count: {
            Text(verbatim: "5 items · 127 kB").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        } actions: {
            EmptyView()
        }
        .font(.subheadline.weight(.semibold)), width: 520, scale: 4)

        let isHeading = { (gray: Int) in gray < 60 }
        let isCount = { (gray: Int) in (60..<200).contains(gray) }
        let headingColumns = (0..<pixels.columns).filter { x in
            (0..<pixels.lines).contains { isHeading(pixels.gray(x, $0)) }
        }
        let countColumns = (pixels.columns / 2..<pixels.columns).filter { x in
            (0..<pixels.lines).contains { isCount(pixels.gray(x, $0)) }
        }
        let headingBaseline = try #require(pixels.baseline(of: headingColumns, in: 0..<pixels.lines, isInk: isHeading))
        let countBaseline = try #require(pixels.baseline(of: countColumns, in: 0..<pixels.lines, isInk: isCount))

        #expect(abs(countBaseline - headingBaseline) <= 0.25, "count at \(countBaseline), heading at \(headingBaseline)")
    }
}
