import AppKit
import CoreGraphics
@testable import Peel
import Testing

struct HostingTests {
    @Test func peelShowsNothingWhileItHostsThem() {
        #expect(PeelApp.isHostingTests)
        #expect(NSApp.activationPolicy() == .prohibited)
        // On the screen only: other tests lay out windows they never show, which `.optionAll` lists as well.
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let own = windows.filter {
            $0[kCGWindowOwnerPID as String] as? pid_t == ProcessInfo.processInfo.processIdentifier
        }
        #expect(own.isEmpty)
        // AppKit records whether a status item is hidden in Peel's own preferences, which the Mac's Peel reads.
        #expect(!NSApp.windows.contains { $0.className == "NSStatusBarWindow" })
    }

    @Test func theHostNeverQuitsByItself() {
        #expect(NSApp.delegate?.applicationShouldTerminateAfterLastWindowClosed?(NSApp) == false)
    }

    @Test func theHostKeepsPeelsPreferencesApartFromThoseOfThePeelOnTheMac() throws {
        try #require(PeelPreferences.store !== UserDefaults.standard)
        let key = "org.example.peel.hostingTests"
        PeelPreferences.store.set(true, forKey: key)
        defer { PeelPreferences.store.removeObject(forKey: key) }
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }

    @Test func theHostKeepsPeelsCookiesInMemory() {
        #expect(PeelUpdater.cookies === TestHost.cookies)
    }
}
