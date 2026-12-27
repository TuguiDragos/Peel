import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HelperReasonTests {
    @Test func everyPageThatNeedsTheHelperSaysTheStepOfHome() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let notInstalled = HelperModel(status: .notRegistered, reading: {
            .init(status: .notRegistered, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false)
        })
        let home = HomeModel(
            helper: notInstalled, defaults: madeUp.defaults, frontmost: FrontmostApp(observing: false),
            readsFullDiskAccess: { .missing }, readsModelName: { nil }
        )
        await home.refresh()
        #expect(home.step == .turnOnFullDiskAccess)
        #expect(home.helperStep == .installTheHelper(.administrator))
    }

    @Test func settingsCallsAWaitingHelperAsHomeDoes() async {
        let waiting = HelperModel(status: .requiresApproval, reading: {
            .init(status: .requiresApproval, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false)
        })
        await waiting.checkConnection()
        #expect(waiting.stateWords == "Waiting to be allowed")
    }

    @Test func aHelperANewerPeelHasOvertakenCannotActAndPeelSaysToUpdate() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let overtaken = HelperModel(status: .enabled, reading: {
            .init(
                status: .enabled, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false,
                isTooOld: true
            )
        })
        let home = HomeModel(
            helper: overtaken, defaults: madeUp.defaults, frontmost: FrontmostApp(observing: false),
            readsFullDiskAccess: { .granted }, readsModelName: { nil }
        )
        await home.refresh()

        #expect(!overtaken.canAct, "Peel would ask apps to quit and reset their permissions for a move that is refused")
        #expect(overtaken.stateWords == "Needs a newer Peel")
        #expect(home.status(of: .helper) == "Needs a newer Peel")
        #expect(home.step == .helperTooOld && home.helperStep == .helperTooOld)
        #expect(home.action(for: .helper) == nil && PermissionStep.helperTooOld.button == nil)
        #expect(home.needsAttention)
    }

    @Test func aCopySignedOtherwiseAsksWhetherAnotherCopyRegisteredTheHelper() {
        #expect(HelperModel.asksWhetherAnotherCopyRegistered(.notRegistered))
        #expect(HelperModel.asksWhetherAnotherCopyRegistered(.unavailable))
        #expect(!HelperModel.asksWhetherAnotherCopyRegistered(.enabled))
        #expect(!HelperModel.asksWhetherAnotherCopyRegistered(.requiresApproval))
    }

    @Test func offersNoInstallToACopyThatDidNotRegisterIt() {
        #expect(PrivilegedHelper.Standing.notInstalled.offersInstall(registeredByAnotherCopy: false))
        #expect(!PrivilegedHelper.Standing.notInstalled.offersInstall(registeredByAnotherCopy: true))
        #expect(!PrivilegedHelper.Standing.ready.offersInstall(registeredByAnotherCopy: false))
    }
}
