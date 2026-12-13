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
