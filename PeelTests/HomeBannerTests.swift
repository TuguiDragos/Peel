import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HomeBannerTests {
    @Test func eachStepSaysItsDeedThenWhatToDoAfterItsButton() {
        let fullDiskAccess = PermissionStep.turnOnFullDiskAccess
        #expect(fullDiskAccess.title.key == "Turn on Full Disk Access")
        #expect(fullDiskAccess.button?.key == "Open System Settings")
        for release in [PermissionStep.Release.macOS26, .macOS27] {
            #expect(fullDiskAccess.line(on: release)?.key == "In the list that opens, turn on Peel. If macOS asks, click Quit & Reopen.")
        }
        #expect(fullDiskAccess.line(on: .macOS27Point3)?.key == "Click Full Disk Access and turn on Peel.\nWhen macOS offers folders, click Bypass System Protections, then Turn On Full Disk Access.")

        #expect(PermissionStep.allowTheHelper.line(on: .macOS26)?.key == "In the list that opens, turn on the switch beside Peel.")
        #expect(PermissionStep.allowTheHelper.line(on: .macOS27Point3)?.key == "In the list that opens, under Background App Activity, turn on the switch beside Peel.")
        #expect(PermissionStep.allowTheHelper.button?.key == "Open Login Items & Extensions")

        #expect(PermissionStep.installTheHelper(.administrator).line(on: .macOS26)?.key == "It moves what needs an administrator. macOS asks you to allow it once.")
        #expect(PermissionStep.installTheHelper(.peelAsks).line(on: .macOS26)?.key == "It moves what needs an administrator. Peel first asks for an administrator name and password.")
        #expect(PermissionStep.installTheHelper(.macOSAsks).line(on: .macOS27)?.key == "It moves what needs an administrator. macOS asks for an administrator name and password.")

        #expect(PermissionStep.reopenForFullDiskAccess.button?.key == "Reopen Peel")
        #expect(PermissionStep.appManagementRefused(app: "Editor").title.key == "macOS did not let Peel move %@")
        #expect(PermissionStep.appManagementRefused(app: nil).title.key == "macOS did not let Peel move an app")
    }

    @Test func aHelperStillWaitingSaysTheNextStepAndGivesTheCommandAfterARestart() {
        let still = PermissionStep.helperStillWaiting
        #expect(still.title.key == "The Peel helper is still waiting")
        #expect(still.line(on: .macOS26)?.key == "If the switch beside Peel is already on, restart your Mac.")
        #expect(still.button?.key == "Open Login Items & Extensions")
        #expect(still.isButtonQuiet)
        #expect(!PermissionStep.allowTheHelper.isButtonQuiet)
        #expect(still.command == nil)

        let administrator = PermissionStep.helperWaitingAfterARestart(isAdministrator: true)
        #expect(administrator.title.key == "Still waiting after a restart")
        #expect(administrator.line(on: .macOS26)?.key == "Run this in Terminal, then restart again. Other apps may then ask again for this approval.")
        #expect(administrator.button == nil)
        #expect(administrator.command == "sudo sfltool resetbtm")
        let standard = PermissionStep.helperWaitingAfterARestart(isAdministrator: false)
        #expect(standard.line(on: .macOS27Point3)?.key == "Run this in Terminal, enter an administrator name and password, then restart.\nOther apps may then ask again for this approval.")
        #expect(standard.command == "sfltool resetbtm")
    }

    @Test func aHelperStillWaitingClimbsFromSystemSettingsToARestartAndIsForgottenOnceAllowed() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let status = StatusOfAHelper(.requiresApproval)
        let frontmost = FrontmostApp(observing: false)
        let model = HomeModel(
            helper: status.helper(), defaults: madeUp.defaults, frontmost: frontmost,
            readsFullDiskAccess: { .granted }, readsModelName: { nil }, bootedAt: .distantPast
        )
        await model.refresh()
        #expect(model.step == .allowTheHelper)
        frontmost.note("com.apple.systempreferences")
        await model.refresh()
        #expect(model.step == .helperStillWaiting)

        func reopened(bootedAt: Date) async -> PermissionStep? {
            let model = HomeModel(
                helper: status.helper(), defaults: madeUp.defaults, frontmost: FrontmostApp(observing: false),
                readsFullDiskAccess: { .granted }, readsModelName: { nil }, bootedAt: bootedAt
            )
            await model.refresh()
            return model.step
        }
        #expect(await reopened(bootedAt: .distantPast) == .helperStillWaiting)
        #expect(await reopened(bootedAt: .now) == .helperWaitingAfterARestart(isAdministrator: true))

        status.value = .enabled
        await model.refresh()
        #expect(model.step == nil)
        status.value = .requiresApproval
        #expect(await reopened(bootedAt: .now) == .allowTheHelper)
    }

    @Test func aStepWithNoButtonLeavesItsRowItsOwn() {
        #expect(PermissionStep.checkFullDiskAccess.title.key == "Check %@ in System Settings")
        #expect(PermissionStep.checkFullDiskAccess.line(on: .macOS27Point3) == nil)
        #expect(PermissionStep.checkFullDiskAccess.button == nil)
        #expect(PermissionStep.helperOfAnotherCopy.button == nil)
    }

    @Test func theRowTheCardIsAboutLeavesItsButtonToTheCard() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let off = home(.notAsking(), fullDiskAccess: .missing, defaults: madeUp.defaults)
        await off.refresh()
        #expect(off.step == .turnOnFullDiskAccess)
        #expect(off.action(for: .fullDiskAccess) == nil)
        #expect(off.action(for: .helper)?.key == "Install")
        #expect(off.needsAttention)

        let on = home(.notAsking(), fullDiskAccess: .granted, defaults: madeUp.defaults)
        await on.refresh()
        #expect(on.step == .installTheHelper(.administrator))
        #expect(on.action(for: .helper) == nil)

        let unknown = home(.answering(), fullDiskAccess: .unknown, defaults: madeUp.defaults)
        await unknown.refresh()
        #expect(unknown.step == .checkFullDiskAccess)
        #expect(unknown.action(for: .fullDiskAccess)?.key == "Open System Settings")
        #expect(!unknown.needsAttention)
    }

    @Test func aWaitingHelperIsAStepToTake() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let waiting = HelperModel(status: .requiresApproval, reading: {
            .init(status: .requiresApproval, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false)
        })
        let model = home(waiting, fullDiskAccess: .granted, defaults: madeUp.defaults)
        await model.refresh()
        #expect(model.step == .allowTheHelper)
        #expect(model.needsAttention)
        #expect(model.action(for: .helper) == nil)
    }

    @Test func theStepAfterSystemSettingsIsTheOneOfTheReleaseHomeIsFor() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        frontmost.note("com.apple.systempreferences")
        for (release, step) in [
            (PermissionStep.Release.macOS26, PermissionStep.reopenForFullDiskAccess),
            (.macOS27, .turnOnFullDiskAccess), (.macOS27Point3, .fullDiskAccessStillOff),
        ] {
            let model = HomeModel(
                helper: .answering(), defaults: madeUp.defaults, frontmost: frontmost,
                readsFullDiskAccess: { .missing }, readsModelName: { nil }, release: release
            )
            await model.refresh()
            #expect(model.step == step)
        }
    }

    private func home(_ helper: HelperModel, fullDiskAccess: AccessState, defaults: UserDefaults) -> HomeModel {
        HomeModel(
            helper: helper, defaults: defaults, frontmost: FrontmostApp(observing: false),
            readsFullDiskAccess: { fullDiskAccess }, readsModelName: { nil }
        )
    }

    @Test func theCircledINotesSayWhatEachPermissionDoes() {
        #expect(HomeModel.Permission.helper.detail.key == "Moves the leftovers that sit in folders only an administrator can change. macOS asks you to approve it once, in Login Items & Extensions.")
        #expect(HomeModel.Permission.notifications.detail.key == "Tells you about app updates and Homebrew upgrades and, if you turn them on in Settings, about apps you move to the Trash and a disk that is almost full.")
    }
}
