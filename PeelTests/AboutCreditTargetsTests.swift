import AppKit
@testable import Peel
import Testing

@MainActor
struct AboutCreditTargetsTests {
    /// Tab takes targets that meet as one row.
    @Test func eachCreditIsATargetOfTwentyPointsApartFromTheNext() {
        let line = NSLayoutManager().defaultLineHeight(for: NSFont.preferredFont(forTextStyle: .callout))

        #expect(line + 2 * AboutContent.creditReach >= 20)
        #expect(2 * AboutContent.creditReach < AboutContent.creditSpacing)
    }
}
