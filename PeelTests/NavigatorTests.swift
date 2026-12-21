import AppKit
@testable import Peel
import Synchronization
import Testing

/// One at a time, `UninstallPlanTests` included, since a wait for an app to quit holds back every request in the one
/// navigator.
@MainActor
@Suite(.serialized)
struct NavigatorTests {
    @Test func aRequestFromOutsideWaitsUnderASheetAndWhileSomethingWaitsForAQuit() {
        let navigator = Navigator.shared
        let waiter = NSObject()

        #expect(navigator.mayApplyRequests(windowHasASheet: false))
        #expect(!navigator.mayApplyRequests(windowHasASheet: true))
        navigator.noteWaitingForAQuit(waiter, true)
        #expect(!navigator.mayApplyRequests(windowHasASheet: false))
        navigator.noteWaitingForAQuit(waiter, false)
        #expect(navigator.mayApplyRequests(windowHasASheet: false))
    }

    @Test func aRequestFromOutsideWaitsWhileAnAppIsAskedToQuit() {
        let quitting = QuitBeforeRemoving()

        quitting.quit()
        #expect(!Navigator.shared.mayApplyRequests(windowHasASheet: false))
        quitting.giveUp()
        #expect(Navigator.shared.mayApplyRequests(windowHasASheet: false))
    }

    /// SwiftUI lets go of the state of a page in the middle of an update of the window, and a change made then to state
    /// the window follows ends Peel.
    @Test func aPageThatNeverWaitedForAQuitChangesNothingTheWindowFollows() {
        var quitting: QuitBeforeRemoving? = QuitBeforeRemoving()

        let gaveUp = Self.changesWhatTheWindowFollows { quitting?.giveUp() }
        let wentAway = Self.changesWhatTheWindowFollows { quitting = nil }

        #expect(!gaveUp, "giving up a wait that never began")
        #expect(!wentAway, "letting the page go")
    }

    @Test func thePageOfTheMainWindowIsKnownWhateverWindowIsInFrontAndNoneOnceItIsClosed() {
        let navigator = Navigator.shared
        let (window, page) = (navigator.mainWindow, navigator.mainPage)
        defer { (navigator.mainWindow, navigator.mainPage) = (window, page) }
        let main = StandInWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
        main.onScreen = true
        (navigator.mainWindow, navigator.mainPage) = (main, .settings)

        #expect(navigator.openPage == .settings)
        (main.onScreen, main.minimized) = (false, true)
        #expect(navigator.openPage == .settings, "it waits in the Dock")
        main.minimized = false
        #expect(navigator.openPage == nil)
    }

    @Test func appsOpenedTogetherAreTakenTogether() {
        let navigator = Navigator.shared
        let editor = URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory)
        let viewer = URL(filePath: "/Applications/Viewer.app", directoryHint: .isDirectory)

        navigator.open([editor])
        #expect(navigator.takeOpenedApps().isEmpty)
        PeelAppDelegate().application(NSApplication.shared, open: [viewer])

        #expect(navigator.takeOpenedApps() == [editor, viewer])
        #expect(navigator.takeOpenedApps().isEmpty)
    }

    /// SwiftUI hands `onOpenURL` only the first of the URLs Peel is given at once, and the app delegate the rest.
    @Test func theAppsGivenAfterTheFirstReachTheWindowThroughTheAppDelegate() {
        let navigator = Navigator.shared
        let viewer = URL(filePath: "/Applications/Viewer.app", directoryHint: .isDirectory)
        let notes = URL(filePath: "/Users/Shared/Notes.txt")
        let link = URL(string: "peel://open?path=/Applications/Editor.app/")!

        PeelAppDelegate().application(NSApplication.shared, open: [viewer, notes, link])

        let editor = URL(filePath: "/Applications/Editor.app/", directoryHint: .isDirectory)
        #expect(navigator.takeOpenedApps() == [viewer, editor])
    }

    @Test func theListWithNoAppChosenIsAskedForOnceAndInPlaceOfOneApp() {
        let navigator = Navigator.shared
        defer { navigator.requestedApp = nil }
        navigator.requestedApp = URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory)

        navigator.requestNoChosenApp()

        #expect(navigator.requestedApp == nil)
        #expect(navigator.takeNoChosenApp())
        #expect(!navigator.takeNoChosenApp())
    }

    private static func changesWhatTheWindowFollows(_ change: () -> Void) -> Bool {
        let changed = Mutex(false)
        withObservationTracking {
            _ = Navigator.shared.waitingForAQuit
        } onChange: {
            changed.withLock { $0 = true }
        }
        change()
        return changed.withLock { $0 }
    }
}
