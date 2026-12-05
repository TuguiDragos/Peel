import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HelperReasonTests {
    @Test func saysWhyTheHelperCannotActWithoutPromisingItWillSoon() {
        let reason = { (standing: PrivilegedHelper.Standing, anotherCopy: Bool) in
            String(localized: standing.whyItCannotAct(registeredByAnotherCopy: anotherCopy))
        }

        #expect(reason(.notInstalled, false) == String(localized: "Install Peel’s helper, which does this as an administrator in the system folders it serves."))
        #expect(reason(.notInstalled, true) == String(localized: "Peel’s helper was installed by another copy of Peel, and this copy can’t use it. Open the copy of Peel that installed it."))
        #expect(reason(.notAnswering, false) == String(localized: "Peel’s helper isn’t answering. Repair it in Settings."))
    }

    /// A copy signed otherwise, as one built from source is, reads the helper as not found, so it asks launchd too
    /// whether another copy registered it, and offers no install that would fail.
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
