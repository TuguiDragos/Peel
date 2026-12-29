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

        home.record(appManagement: .granted)
        #expect(home.state(of: .appManagement) == .on)
    }

    @Test func aRefusalIsTheStepUntilSystemSettingsHasBeenInFront() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let home = HomeModel(
            helper: .answering(), defaults: madeUp.defaults, frontmost: frontmost, readsFullDiskAccess: { .granted },
            readsModelName: { nil }, release: .macOS26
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
        #expect(home.appManagementNote.contains("macOS did not let Peel move Editor to the Trash on"))
    }

    @Test func aRefusalFromAnEarlierLaunchWaitsForTheNextRemoval() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)
            .record(appManagement: .missing)

        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost)

        #expect(home.state(of: .appManagement) == .pending)
    }

    @Test func saysWhenPeelLearnsItsAnswer() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let home = HomeModel(
            helper: .notAsking(), defaults: madeUp.defaults, frontmost: frontmost, release: .macOS26
        )
        await home.refresh()
        let notSeen: LocalizedStringResource = "Nothing to do now. Peel cannot see this switch until it uninstalls an app."
        #expect(home.status(of: .appManagement) == notSeen)

        frontmost.note("com.apple.systempreferences")
        frontmost.note("org.example.other")
        home.record(appManagement: .missing)
        frontmost.note("com.apple.systempreferences")
        frontmost.note("com.tuguidragos.Peel")
        home.followSystemSettings()
        #expect(home.status(of: .appManagement) == notSeen)
    }

    /// A move says nothing of App Management from macOS 27 on, though an earlier Peel kept it as an answer.
    @Test func anAnswerFromAMoveIsNotShownFromMacOS27On() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        madeUp.defaults.set("granted", forKey: "appManagementState")
        func state(on release: PermissionStep.Release) async -> HomeModel.State {
            let home = HomeModel(
                helper: .notAsking(), defaults: madeUp.defaults, frontmost: FrontmostApp(observing: false),
                readsModelName: { nil }, release: release
            )
            await home.refresh()
            return home.state(of: .appManagement)
        }

        #expect(await state(on: .macOS26) == .on)
        #expect(await state(on: .macOS27) == .pending)
        #expect(await state(on: .macOS27Point3) == .pending)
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

    /// On macOS 26 it was a move of Peel that macOS refused, and from macOS 27 on it is Homebrew.
    @Test func aRefusalKeptOnMacOS26IsNotTakenForOneOfHomebrewOnceTheMacHasMacOS27() throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        func opened(on release: PermissionStep.Release) -> HomeModel {
            HomeModel(
                helper: .notAsking(), defaults: madeUp.defaults,
                frontmost: FrontmostApp(observing: false, frontmost: nil), release: release
            )
        }
        opened(on: .macOS26).record(appManagement: .missing, refusedApp: "Editor")
        #expect(opened(on: .macOS26).appManagementRefusal?.app == "Editor")
        #expect(opened(on: .macOS27).appManagementRefusal == nil)

        opened(on: .macOS27).record(appManagement: .missing, refusedApp: "Tide")
        #expect(opened(on: .macOS27Point3).appManagementRefusal?.app == "Tide")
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
        try await until("Home checks", yielding: true) { home.hasChecked }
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
