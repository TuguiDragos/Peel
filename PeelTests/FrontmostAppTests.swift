@testable import Peel
import Testing

@MainActor
struct FrontmostAppTests {
    @Test func remembersThatSystemSettingsWasInFront() {
        let frontmost = FrontmostApp(observing: false)

        frontmost.note("org.example.other")
        frontmost.note("com.apple.systempreferences")
        frontmost.note("org.example.other")

        #expect(frontmost.systemSettingsShows == 1)
        #expect(frontmost.hasShownSystemSettings)
        #expect(frontmost.bundleIdentifier == "org.example.other")
    }

    @Test func systemSettingsInFrontWhenPeelStartsHasNotComeToTheFrontSince() {
        let frontmost = FrontmostApp(observing: false, frontmost: "com.apple.systempreferences")

        #expect(frontmost.bundleIdentifier == "com.apple.systempreferences")
        #expect(!frontmost.hasShownSystemSettings)
    }
}
