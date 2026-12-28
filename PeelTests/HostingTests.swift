import AppKit
import CoreGraphics
@testable import Peel
@testable import PeelCore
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

    @Test func theHostKeepsPeelsFilesApartFromThoseOfThePeelOnTheMac() {
        let ofTheHost = TestHost.folder.path(percentEncoded: false)
        let files = [
            RemovalHistory.defaultURL, RemovalHistory.homebrewDeletionsURL, ExclusionStore.defaultURL,
            AppMemory.url(inHome: SearchEnvironment.current.homeDirectory),
        ]
        for file in files.map({ $0.path(percentEncoded: false) }) {
            #expect(file.hasPrefix(ofTheHost), "\(file)")
        }
        let madeUp = URL(filePath: "/Users/me", directoryHint: .isDirectory)
        #expect(AppMemory.url(inHome: madeUp).path == "/Users/me/Library/Application Support/Peel/apps.json")
    }

    /// A page asks Homebrew by itself, also once the stand-in a test gave it no longer holds.
    @Test func theHostRunsNoBrewUnlessATestGivesOne() async {
        let brew = await Homebrew.brewToRun()
        #expect(brew?.executable == nil && Homebrew.executableURL == nil)
        #expect(brew?.unrunnableChoice?.refusal == .missing)
    }

    @Test func theHostKeepsPeelsCookiesInMemory() {
        #expect(PeelUpdater.cookies === TestHost.cookies)
    }
}
