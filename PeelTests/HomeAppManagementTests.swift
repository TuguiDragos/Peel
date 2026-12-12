import Foundation
@testable import Peel
import PeelCore
import Synchronization
import Testing

@MainActor
struct HomeAppManagementTests {
    @Test func aRefusalGivesWayOnceSystemSettingsHasBeenInFront() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)

        frontmost.note("com.apple.systempreferences")
        frontmost.note("org.example.other")
        home.record(appManagement: .missing)
        home.followSystemSettings()
        #expect(home.state(of: .appManagement) == .missing)

        frontmost.note("com.apple.systempreferences")
        frontmost.note("com.tuguidragos.Peel")
        home.followSystemSettings()
        #expect(home.state(of: .appManagement) == .pending)
        #expect(home.appManagementAwaitsARemoval)

        home.record(appManagement: .granted)
        #expect(home.state(of: .appManagement) == .on)
        #expect(!home.appManagementAwaitsARemoval)
    }

    @Test func aRefusalIsTheStepUntilSystemSettingsHasBeenInFront() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let home = HomeModel(
            helper: .answering(), defaults: madeUp.defaults, frontmost: frontmost, readsFullDiskAccess: { .granted },
            readsModelName: { nil }
        )
        await home.refresh()
        #expect(home.step == nil)

        home.record(appManagement: .missing, refusedApp: "Editor")
        #expect(home.step == .appManagementRefused(app: "Editor"))
        #expect(home.action(for: .appManagement) == nil)

        frontmost.note("com.apple.systempreferences")
        frontmost.note("com.tuguidragos.Peel")
        home.followSystemSettings()
        #expect(home.step == nil)
        #expect(home.appManagementNotKnownYet.contains("macOS did not let Peel move Editor to the Trash on"))
    }

    @Test func saysHowToAddPeelUntilMacOSHasListedIt() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)
        let howToAdd = "To allow Peel before then, click + under that list in System Settings and choose Peel."

        #expect(home.appManagementNotKnownYet.hasSuffix(howToAdd))

        frontmost.note("com.apple.systempreferences")
        frontmost.note("org.example.other")
        home.record(appManagement: .missing)
        frontmost.note("com.apple.systempreferences")
        home.followSystemSettings()
        #expect(home.state(of: .appManagement) == .pending)
        #expect(!home.appManagementNotKnownYet.contains(howToAdd))
    }

    @Test func aRefusalFromAnEarlierLaunchWaitsForTheNextRemoval() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)
            .record(appManagement: .missing)

        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)

        #expect(home.state(of: .appManagement) != .missing)
        #expect(home.appManagementAwaitsARemoval)
    }

    @Test func saysWhenPeelLearnsItsAnswer() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)
        await home.refresh()
        #expect(home.status(of: .appManagement) == "Not known yet")

        frontmost.note("com.apple.systempreferences")
        frontmost.note("org.example.other")
        home.record(appManagement: .missing)
        frontmost.note("com.apple.systempreferences")
        frontmost.note("com.tuguidragos.Peel")
        home.followSystemSettings()
        #expect(home.status(of: .appManagement) == "Not known yet")
    }

    @Test func keepsTheRefusedAppAndTheDayUntilAnotherAnswer() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let before = Date.now
        HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)
            .record(appManagement: .missing, refusedApp: "Editor")
        let after = Date.now

        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)
        #expect(home.appManagementRefusal?.app == "Editor")
        #expect(home.appManagementRefusal.map { (before...after).contains($0.day) } == true)

        home.record(appManagement: .granted)
        #expect(home.appManagementRefusal == nil)
        let afterTheAnswer = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)
        #expect(afterTheAnswer.appManagementRefusal == nil)
    }

    @Test func neverHavingAskedIsNotWaiting() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)

        #expect(!home.appManagementAwaitsARemoval)
    }

    @Test func theRowsDontWaitForTheQuestionAboutAnotherCopy() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let (gate, opens) = AsyncStream.makeStream(of: Void.self)
        let home = HomeModel(
            helper: .notAsking(), defaults: madeUp.defaults, readsFinderExtension: (
                isEnabled: { false },
                runsFromAnotherCopy: {
                    for await _ in gate {}
                    return true
                }
            ), readsModelName: { nil }
        )

        let refresh = Task { await home.refresh() }
        while !home.hasChecked { await Task.yield() }
        #expect(!home.isFinderExtensionFromAnotherCopy)
        opens.finish()
        await refresh.value

        #expect(home.isFinderExtensionFromAnotherCopy)
    }

    @Test func asksForTheMacsNameOnceALaunchWhenNothingAnswers() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let asked = Mutex(0)
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, readsModelName: {
            asked.withLock { $0 += 1 }
            return nil
        })

        await home.refresh()
        await home.refresh()

        #expect(asked.withLock { $0 } == 1)
    }
}
