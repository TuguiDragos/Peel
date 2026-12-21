import AppKit
@testable import Peel
import SwiftUI
import Testing

struct PageTitleTests {
    @Test func aPageTitleShrinksForItsWidthAndNeverForItsHeight() {
        let title = NSHostingController(rootView: Text(verbatim: "Microsoft OneNote").pageTitle())
        let whole = title.sizeThatFits(in: CGSize(width: 2_000, height: 2_000))
        let squeezed = title.sizeThatFits(in: CGSize(width: 2_000, height: whole.height / 2))
        let narrow = title.sizeThatFits(in: CGSize(width: whole.width * 0.8, height: 2_000))

        #expect(squeezed.height == whole.height)
        #expect(narrow.width <= whole.width * 0.8 + 1 && narrow.height < whole.height)
    }
}
