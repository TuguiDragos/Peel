import AppKit
@testable import PeelCore
import Synchronization
import Testing

extension OpenApps {
    /// For a test that makes up the processes it names, so none of them is taken for an app this Mac has open.
    static let noneOpen = OpenApps(isOpen: { _ in false }, askToQuit: { _ in })
}

struct OpenAppsTests {
    /// Finder and Control Center run on every Mac: one in the Dock, the other in the menu bar alone.
    @Test func anOpenAppIsInTheDockOrCanBeInTheMenuBarAlone() throws {
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        let controlCenter = try #require(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first
        )

        #expect(OpenApps.isOpen(finder.processIdentifier))
        #expect(OpenApps.isOpen(controlCenter.processIdentifier))
        #expect(!OpenApps.isOpen(getpid()))
    }

    @Test func aHelperOfAnotherAppIsNoneThePersonOpened() {
        let agent = URL.homeDirectory.appending(path: "Library/Tide/Tide Agent.app").path(percentEncoded: false)

        #expect(OpenApps.standsAlone("/Applications/Tide.app"))
        #expect(!OpenApps.standsAlone("/Applications/Tide.app/Contents/Library/LoginItems/Tide Helper.app"))
        #expect(!OpenApps.standsAlone("/Library/Application Support/Tide/Tide Updater.app"))
        #expect(!OpenApps.standsAlone(agent))
    }

    @Test func anAppThatDoesNotQuitInTimeStaysOpen() async throws {
        let directory = try TemporaryDirectory()
        let program = try directory.runningProgram("Tide.app/Contents/MacOS/Tide")
        defer { program.terminate() }
        let asked = Mutex<[pid_t]>([])

        let stays = await OpenApps(askToQuit: { pid in asked.withLock { $0.append(pid) } }, patience: 0.2)
            .quits(program.processIdentifier)
        let quits = await OpenApps(askToQuit: { kill($0, SIGTERM) }).quits(program.processIdentifier)

        #expect(!stays)
        #expect(asked.withLock { $0 } == [program.processIdentifier])
        #expect(quits)
    }

    @Test func answersTheProgramsThatStillRunOnceEachWasAskedToQuit() async throws {
        let directory = try TemporaryDirectory()
        let programs = try directory.runningPrograms(["Quits", "Stays"].map { "Tide.app/Contents/MacOS/\($0)" })
        defer { programs.forEach { $0.terminate() } }
        let (quits, stays) = (programs[0].processIdentifier, programs[1].processIdentifier)

        let left = await OpenApps(askToQuit: { if $0 == quits { kill($0, SIGTERM) } }, patience: 1)
            .stillRunning(afterAsking: [quits, stays])

        #expect(left == [stays])
        #expect(await OpenApps.noneOpen.stillRunning(afterAsking: []).isEmpty)
    }
}
