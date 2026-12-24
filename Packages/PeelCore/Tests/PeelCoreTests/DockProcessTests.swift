import AppKit
@testable import PeelCore
import Testing

struct DockProcessTests {
    @Test func findsTheDockThatRunsForThisAccount() {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        #expect(DockProcess.identifier == running?.processIdentifier)
    }
}
