@testable import Peel
import Testing

@MainActor
struct FrontmostAppTests {
    @Test func remembersThatSystemSettingsWasInFront() {
        let frontmost = FrontmostApp(observing: false)

        frontmost.note("org.example.other")
        let before = frontmost.systemSettingsShows
        frontmost.note("com.apple.systempreferences")
        frontmost.note("org.example.other")

        #expect(frontmost.systemSettingsShows == before + 1)
        #expect(frontmost.hasShownSystemSettings)
        #expect(frontmost.bundleIdentifier == "org.example.other")
    }
}
