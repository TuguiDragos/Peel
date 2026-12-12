import Foundation
@testable import Peel
import Testing

@MainActor
struct FrontmostAppTests {
    @Test func remembersThatSystemSettingsWasInFront() {
        let frontmost = FrontmostApp(observing: false)

        let shown = Date(timeIntervalSince1970: 1_000)
        frontmost.note("org.example.other")
        frontmost.note("com.apple.systempreferences", at: shown)
        frontmost.note("org.example.other", at: shown.addingTimeInterval(60))

        #expect(frontmost.systemSettingsShows == 1)
        #expect(frontmost.hasShownSystemSettings)
        #expect(frontmost.systemSettingsLastShown == shown)
        #expect(frontmost.bundleIdentifier == "org.example.other")
    }

    @Test func systemSettingsInFrontWhenPeelStartsHasNotComeToTheFrontSince() {
        let frontmost = FrontmostApp(observing: false, frontmost: "com.apple.systempreferences")

        #expect(frontmost.bundleIdentifier == "com.apple.systempreferences")
        #expect(!frontmost.hasShownSystemSettings)
    }
}
