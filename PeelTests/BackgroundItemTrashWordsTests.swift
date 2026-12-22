import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct BackgroundItemTrashWordsTests {
    private func job(_ source: BackgroundItem.Source) -> BackgroundItem {
        BackgroundItem(
            label: "org.example.agent", kind: .agent, source: source, plistURL: URL(filePath: "/x/org.example.agent.plist"),
            program: "/usr/local/bin/agent", runsAtLoad: true, keepsAlive: false, ownerBundleIdentifier: nil,
            ownerName: nil, ownerURL: nil, isOrphan: false, state: .loaded, isDisabled: false
        )
    }

    private func words(_ job: BackgroundItem, openApp: String? = nil) -> [String] {
        job.whenTrashed(openApp: openApp).map { String(localized: $0) }
    }

    @Test func saysWhatAMoveDoesForEveryAccountThatRunsTheAgent() {
        #expect(words(job(.systemLibrary)) == [String(localized: "Peel stops the job for your account once its file is in the Trash. Other accounts logged in now run it until they log out, and none starts it again.")])
        #expect(words(job(.userLibrary)) == [String(localized: "Peel stops the job once its file is in the Trash.")])
    }

    @Test func saysWhatBecomesOfTheOpenAppTheJobRuns() {
        var atLogin = job(.userLibrary)
        atLogin.state = .running(pid: 42)
        atLogin.startsByItself = false
        var keptAlive = atLogin
        keptAlive.startsByItself = true
        var unknown = atLogin
        unknown.startsByItself = nil
        let quits = [
            String(localized: "\("Tide") is open, so Peel asks it to quit first."),
            String(localized: "Peel stops the job once its file is in the Trash."),
        ]

        #expect(words(atLogin, openApp: "Tide") == [String(localized: "\("Tide") stays open, and this job no longer opens it.")])
        #expect(words(keptAlive, openApp: "Tide") == quits)
        #expect(words(unknown, openApp: "Tide") == quits)
    }

    @Test func saysWhenAJobStillRunningEnds() {
        var agent = job(.userLibrary)
        agent.state = .unknown
        var daemon = BackgroundItem(
            label: "org.example.daemon", kind: .daemon, source: .systemLibrary,
            plistURL: URL(filePath: "/x/org.example.daemon.plist"), program: "/usr/local/bin/daemon", runsAtLoad: true,
            keepsAlive: false, ownerBundleIdentifier: nil, ownerName: nil, ownerURL: nil, isOrphan: false,
            state: .unknown, isDisabled: false
        )
        daemon.isNamedByItsFile = true
        agent.isNamedByItsFile = true
        var inTheBackground = agent
        inTheBackground.loadsInTheBackgroundSession = true
        let atLogout = String(localized: "macOS won’t start it again: it stops for good when you log out.")
        let atRestart = String(localized: "macOS won’t start it again: it stops for good when the Mac restarts.")

        #expect(words(agent) == [atLogout])
        #expect(words(daemon) == [atRestart])
        #expect(words(inTheBackground) == [atRestart])
    }

    @Test func promisesNothingForAFileLaunchdDoesNotHaveLoaded() {
        var copy = job(.userLibrary)
        copy.loadedInstead = .anotherFile
        var notLoaded = job(.userLibrary)
        notLoaded.state = .notLoaded

        #expect(words(copy).isEmpty)
        #expect(words(notLoaded).isEmpty)
    }

    @Test func promisesNoStopForARowNamedByItsFile() {
        var named = job(.userLibrary)
        named.state = .unknown
        named.isClosedToPeel = true
        named.isNamedByItsFile = true

        #expect(words(named) == [String(localized: "macOS won’t start it again: it stops for good when you log out.")])
    }
}
