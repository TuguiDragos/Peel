import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct DestructiveButtonTests {
    @Test func itIsRedOnlyWhileItCanBePressed() throws {
        #expect(try Self.redPixels(isOff: false, offFromAbove: false) > 0)
        #expect(try Self.redPixels(isOff: true, offFromAbove: false) == 0)
        #expect(try Self.redPixels(isOff: false, offFromAbove: true) == 0)
    }

    /// The button in a form's footer, as a page's buttons stand, turned off by itself or by what holds it.
    private static func redPixels(isOff: Bool, offFromAbove: Bool) throws -> Int {
        let page = Form {
            Section {
                Text("Excluded in Settings")
            } footer: {
                HStack {
                    Spacer()
                    DestructiveButton("Uninstall") {}
                        .disabled(isOff)
                }
                .disabled(offFromAbove)
            }
        }
        .formStyle(.grouped)
        .frame(height: 120)
        let image = try Rendered(inAWindowOf: page, width: 360)
        return (0..<image.lines).reduce(0) { count, y in
            count + (0..<image.columns).count { image.isRed($0, y) }
        }
    }
}
