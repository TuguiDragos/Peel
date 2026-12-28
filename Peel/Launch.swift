import AppKit
import PeelCore
import SwiftUI

/// Where Peel starts: Peel itself, or, for the PeelTests scheme, a host that only runs the tests, which only a
/// Debug build carries.
@main
enum Launch {
    static func main() {
        #if DEBUG
        if PeelApp.isHostingTests {
            PeelFolder.keepForTheTestHost(in: TestHost.folder.appending(path: "Peel", directoryHint: .isDirectory))
            TestHost.chooseNoBrewOfThisMac()
            TestHost.main()
            return
        }
        #endif
        PeelApp.main()
    }
}

#if DEBUG
/// The app the tests of Peel's models run in. It builds none of Peel's scenes, so nothing of Peel's starts or shows,
/// and AppKit records nothing under Peel's name, such as whether its menu bar item is hidden.
struct TestHost: App {
    @NSApplicationDelegateAdaptor(TestHostDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

extension TestHost {
    /// Where the host keeps Peel's preferences and files for the run, taken away when the host ends.
    nonisolated static let folder: URL = {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "PeelTestHost-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        atexit { _ = try? FileManager.default.removeItem(at: TestHost.folder) }
        return folder
    }()

    /// Chooses a `brew` that is not there, so Peel runs none for a test that gave no stand-in, or whose page asks again
    /// once its stand-in no longer holds.
    static func chooseNoBrewOfThisMac() {
        let why = HomebrewChoice().save(folder.appending(path: "no-homebrew/bin/brew"))
        precondition(why == nil, "The test host could not choose its brew")
    }

    static let preferences: UserDefaults = {
        let file = folder.appending(path: "org.example.peel-test-host.plist").path(percentEncoded: false)
        guard let preferences = UserDefaults(suiteName: file) else { preconditionFailure("No store at \(file)") }
        return preferences
    }()

    /// Where the host keeps Peel's cookies for the run: in memory only.
    static let cookies: HTTPCookieStorage = {
        guard let cookies = URLSessionConfiguration.ephemeral.httpCookieStorage else {
            preconditionFailure("No store of cookies in memory")
        }
        return cookies
    }()
}

final class TestHostDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.prohibited)
    }

    /// AppKit asks this with no window open, and the test runner ends the host once the tests are done.
    func applicationShouldTerminateAfterLastWindowClosed(_ application: NSApplication) -> Bool {
        false
    }
}
#endif
