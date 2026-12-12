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
