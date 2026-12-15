import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HelperRepairAnswerTests {
    private struct NotPermitted: LocalizedError {
        var errorDescription: String? { "Operation not permitted" }
    }

    private final class Seen {
        var spoken: [AttributedString] = []
        var loginItemsOpened = 0
    }

    private func helper(
        after status: PrivilegedHelper.Status, isResponding: Bool? = nil,
        approval: PrivilegedHelper.ChangeApproval = .approved, seen: Seen
    ) -> HelperModel {
        HelperModel(
            performing: { _ in throw NotPermitted() },
            announcing: { seen.spoken.append($0) },
            status: .enabled,
            reading: {
                HelperModel.Reading(
                    status: status, isAdministrator: false, isResponding: isResponding,
                    isRegisteredByAnotherCopy: false
                )
            },
            approving: { approval },
            openingLoginItems: { seen.loginItemsOpened += 1 }
        )
    }

    @Test func aRepairThatWaitsForApprovalIsNoFailure() async {
        let seen = Seen()
        let helper = helper(after: .requiresApproval, seen: seen)

        let failure = await helper.repair()

        #expect(failure == nil)
        #expect(seen.loginItemsOpened == 1)
        let state = String(localized: "\(String(localized: "Helper")): \(String(localized: helper.stateWords))")
        #expect(seen.spoken.map { String($0.characters) } == [state])
        #expect(helper.standing == .waitingForApproval)
    }

    @Test func aRepairAfterWhichTheHelperAnswersIsNoFailure() async {
        let seen = Seen()
        let helper = helper(after: .enabled, isResponding: true, seen: seen)

        #expect(await helper.repair() == nil)
        #expect(seen.loginItemsOpened == 0)
    }

    @Test func aRepairThatLeavesTheHelperAsItWasSaysWhy() async {
        for (status, isResponding) in [(PrivilegedHelper.Status.enabled, false as Bool?), (.notRegistered, nil)] {
            let seen = Seen()
            let helper = helper(after: status, isResponding: isResponding, seen: seen)

            let failure = await helper.repair()

            #expect(failure?.action == .repair, "\(status)")
            #expect(failure?.reason == "Operation not permitted", "\(status)")
            #expect(seen.spoken.isEmpty, "\(status)")
            #expect(seen.loginItemsOpened == 0, "\(status)")
        }
    }

    @Test func aRepairNobodyApprovedOpensNothing() async {
        for approval in [PrivilegedHelper.ChangeApproval.canceled, .refused] {
            let seen = Seen()
            let helper = helper(after: .requiresApproval, approval: approval, seen: seen)

            let failure = await helper.repair()

            #expect((failure == nil) == (approval == .canceled))
            #expect(seen.loginItemsOpened == 0)
        }
    }

    @Test func anInstallThatWaitsForApprovalOpensLoginItemsOnce() async {
        let seen = Seen()
        let helper = helper(after: .requiresApproval, seen: seen)

        #expect(await helper.install() == nil)
        #expect(seen.loginItemsOpened == 1)
    }

    private final class Registration {
        var status: PrivilegedHelper.Status
        var approvals = 0
        var performed: [HelperModel.Action] = []

        init(_ status: PrivilegedHelper.Status) {
            self.status = status
        }
    }

    /// A model for an account that isn't an administrator, on a Mac where macOS asks first while it has no record of
    /// the helper; registering leaves `afterRegistering`, and unregistering works when `unregisters`.
    private func installing(
        _ registration: Registration, afterRegistering: PrivilegedHelper.Status,
        approval: PrivilegedHelper.ChangeApproval = .approved, unregisters: Bool = true, seen: Seen
    ) -> HelperModel {
        HelperModel(
            performing: { action in
                registration.performed.append(action)
                switch action {
                case .install:
                    registration.status = afterRegistering
                    if afterRegistering == .requiresApproval { throw NotPermitted() }
                case .uninstall:
                    guard unregisters else { throw NotPermitted() }
                    registration.status = .notRegistered
                case .repair:
                    break
                }
            },
            announcing: { seen.spoken.append($0) },
            status: registration.status,
            reading: {
                HelperModel.Reading(
                    status: registration.status, isAdministrator: false, isResponding: nil,
                    isRegisteredByAnotherCopy: false
                )
            },
            approving: {
                registration.approvals += 1
                return approval
            },
            openingLoginItems: { seen.loginItemsOpened += 1 },
            asksMacOSFirst: { isAdministrator, status in !isAdministrator && status == .notFound }
        )
    }

    @Test func aFirstInstallMacOSAsksForAsksPeelForNothing() async {
        let seen = Seen()
        let registration = Registration(.notFound)
        let helper = installing(registration, afterRegistering: .requiresApproval, seen: seen)
        await helper.checkConnection()

        #expect(helper.macOSAsksFirst == true)
        #expect(await helper.install() == nil)
        #expect(registration.approvals == 0)
        #expect(registration.performed == [.install])
        #expect(seen.loginItemsOpened == 1)
        #expect(helper.standing == .waitingForApproval)
    }

    @Test func anInstallMacOSRemembersAnApprovalForIsApprovedByPeelFirst() async {
        let seen = Seen()
        let registration = Registration(.notRegistered)
        let helper = installing(registration, afterRegistering: .enabled, approval: .refused, seen: seen)

        let failure = await helper.install()

        #expect(failure?.action == .install)
        #expect(registration.approvals == 1)
        #expect(registration.performed.isEmpty)
    }

    @Test func aHelperMacOSLetsRunWithoutAskingIsUnregisteredUnlessApproved() async {
        for approval in [PrivilegedHelper.ChangeApproval.approved, .canceled, .refused] {
            let seen = Seen()
            let registration = Registration(.notFound)
            let helper = installing(registration, afterRegistering: .enabled, approval: approval, seen: seen)

            let failure = await helper.install()

            #expect(registration.approvals == 1, "\(approval)")
            let performed: [HelperModel.Action] = approval == .approved ? [.install] : [.install, .uninstall]
            #expect(registration.performed == performed, "\(approval)")
            #expect(helper.status == (approval == .approved ? .enabled : .notRegistered), "\(approval)")
            #expect((failure?.action == .install) == (approval == .refused), "\(approval)")
        }
    }

    @Test func aHelperThatCannotBeUnregisteredAgainIsAFailedUninstall() async {
        let seen = Seen()
        let registration = Registration(.notFound)
        let helper = installing(
            registration, afterRegistering: .enabled, approval: .refused, unregisters: false, seen: seen
        )

        let failure = await helper.install()

        #expect(failure?.action == .uninstall)
        #expect(failure?.reason == "Operation not permitted")
        #expect(helper.status == .enabled)
    }
}
