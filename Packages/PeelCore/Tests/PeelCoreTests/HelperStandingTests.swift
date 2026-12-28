@testable import PeelCore
import PeelPrivileged
import ServiceManagement
import Synchronization
import Testing

struct HelperStandingTests {
    @Test(.timeLimit(.minutes(15))) func noStatusIsAskedWhileAChangeOfTheHelperIsOnItsWay() async throws {
        let lane = SlowChange.Lane()
        try #require(await PrivilegedHelper.status(after: lane) != nil, "smd answers on this Mac")
        let held = Mutex<(@Sendable ((any Error)?) -> Void)?>(nil)
        await #expect(throws: SlowChange.NotAnswered()) {
            try await lane.run(within: 0.05, completing: { done in held.withLock { $0 = done } })
        }

        #expect(await PrivilegedHelper.status(after: lane) == nil)
        let answered = Task { await PrivilegedHelper.whenStatusAnswered(after: lane) }
        held.withLock { $0 }?(nil)
        try #require(!lane.isBusy)
        await answered.value
        #expect(await PrivilegedHelper.status(after: lane) != nil)
    }

    @Test func whoseTheHelperIsStaysUnknownWhileLaunchdIsSilent() async {
        let silent = await Subprocess.run("/bin/sleep", ["600"], timeout: 0.2)
        let known = await Subprocess.run("/usr/bin/true", [], timeout: nil)
        let nobodys = await Subprocess.run("/bin/launchctl", ["print", "system/org.example.nobody"], timeout: nil)

        #expect(PrivilegedHelper.isRegistered(by: silent) == nil)
        #expect(PrivilegedHelper.isRegistered(by: known) == true)
        #expect(PrivilegedHelper.isRegistered(by: nobodys) == false)
    }

    @MainActor @Test func readsTheStatusAwayFromTheMainActor() async {
        final class Turn {
            var taken = false
        }
        let turn = Turn()
        Task { @MainActor in turn.taken = true }

        _ = await PrivilegedHelper.currentStatus()

        #expect(turn.taken)
    }

    @MainActor @Test func asksWhetherThisAccountIsAnAdministratorAwayFromTheMainActor() async {
        final class Turn {
            var taken = false
        }
        let turn = Turn()
        Task { @MainActor in turn.taken = true }

        _ = await PrivilegedHelper.isAdministratorNow()

        #expect(turn.taken)
    }

    @Test func aChangeRunsOnlyOnceApproved() async throws {
        for approval in [PrivilegedHelper.ChangeApproval.approved, .canceled, .refused] {
            var changed = false

            let answer = try await PrivilegedHelper.changeAsAnAdministrator({ changed = true }, approval: { approval })

            #expect(answer == approval)
            #expect(changed == (approval == .approved))
        }
    }

    @Test func anAdministratorIsNeverAsked() async {
        var asked = false

        let answer = await PrivilegedHelper.approvalToChange(isAdministrator: { true }) {
            asked = true
            return .refused
        }

        #expect(answer == .approved)
        #expect(!asked)
    }

    @Test func anotherAccountChangesTheHelperWithWhatAnAdministratorAnswers() async {
        for given in [PrivilegedHelper.ChangeApproval.approved, .canceled, .refused] {
            #expect(await PrivilegedHelper.approvalToChange(isAdministrator: { false }, ask: { given }) == given)
        }
    }

    @Test func everyAccountSeesWhatTheRegistrationSays() {
        func standing(_ status: PrivilegedHelper.Status, _ isResponding: Bool?) -> PrivilegedHelper.Standing {
            PrivilegedHelper.Standing(status: status, isResponding: isResponding, isTooOld: false)
        }
        #expect(standing(.enabled, true) == .ready)
        #expect(standing(.enabled, nil) == .ready)
        #expect(standing(.enabled, false) == .notAnswering)
        #expect(standing(.requiresApproval, nil) == .waitingForApproval)
        #expect(standing(.notRegistered, nil) == .notInstalled)
        #expect(standing(.notFound, nil) == .notInstalled)
        #expect(standing(.unavailable, nil) == .notInstalled)
    }

    @Test func onceANewerPeelHasRunNeitherAnInstallNorAnApprovalMakesTheHelperServe() {
        for status in [PrivilegedHelper.Status.enabled, .requiresApproval, .notRegistered, .notFound, .unavailable] {
            #expect(PrivilegedHelper.Standing(status: status, isResponding: true, isTooOld: true) == .tooOld)
        }
    }

    @Test func aHelperMacOSHasNoRecordOfReadsAsNotFound() {
        #expect(PrivilegedHelper.status(of: .notFound) == .notFound)
        #expect(PrivilegedHelper.status(of: .notRegistered) == .notRegistered)
    }

    @Test func onlyAFirstInstallOnMacOS27FromAnotherAccountLeavesTheApprovalToMacOS() {
        #expect(PrivilegedHelper.macOSAsksFirst(isAdministrator: false, status: .notFound, onMacOS27: true))
        #expect(!PrivilegedHelper.macOSAsksFirst(isAdministrator: false, status: .notFound, onMacOS27: false))
        #expect(!PrivilegedHelper.macOSAsksFirst(isAdministrator: true, status: .notFound, onMacOS27: true))
        for status in [PrivilegedHelper.Status.notRegistered, .requiresApproval, .enabled, .unavailable] {
            #expect(!PrivilegedHelper.macOSAsksFirst(isAdministrator: false, status: status, onMacOS27: true))
        }
    }

    @Test func anInstallMacOSAsksForIsNeitherApprovedFirstNorUnregistered() async {
        struct NotPermitted: Error {}
        var status = PrivilegedHelper.Status.notFound
        var asked = false
        var unregistered = false

        let answer = await PrivilegedHelper.install(
            {
                status = .requiresApproval
                throw NotPermitted()
            },
            approval: {
                asked = true
                return .refused
            },
            unregister: { unregistered = true }, status: { status }, macOSAsksFirst: true
        )

        #expect(answer.approval == .approved)
        #expect(answer.error is NotPermitted)
        #expect(!asked)
        #expect(!unregistered)
    }

    @Test func aHelperMacOSLetsRunWithoutAskingStaysOnlyOnceApproved() async {
        for given in [PrivilegedHelper.ChangeApproval.approved, .canceled, .refused] {
            var status = PrivilegedHelper.Status.notFound
            var unregistered = false

            let answer = await PrivilegedHelper.install(
                { status = .enabled }, approval: { given },
                unregister: {
                    unregistered = true
                    status = .notRegistered
                },
                status: { status }, macOSAsksFirst: true
            )

            #expect(answer.approval == given)
            #expect(answer.error == nil)
            #expect(unregistered == (given != .approved))
        }
    }

    @Test func aHelperMacOSSaysNothingOfAfterItsInstallStaysOnlyOnceApproved() async {
        var unregistered = false

        let answer = await PrivilegedHelper.install(
            {}, approval: { .refused }, unregister: { unregistered = true }, status: { nil }, macOSAsksFirst: true
        )

        #expect(answer.approval == .refused)
        #expect(unregistered)
    }

    @Test func aHelperThatCannotBeUnregisteredAgainSaysWhy() async {
        struct StillThere: Error {}
        var status = PrivilegedHelper.Status.notFound

        let answer = await PrivilegedHelper.install(
            { status = .enabled }, approval: { .refused }, unregister: { throw StillThere() }, status: { status },
            macOSAsksFirst: true
        )

        #expect(answer.approval == .refused)
        #expect(answer.error is StillThere)
    }

    @Test func anInstallMacOSDoesNotAskForIsApprovedFirst() async {
        for given in [PrivilegedHelper.ChangeApproval.approved, .canceled, .refused] {
            var registered = false

            let answer = await PrivilegedHelper.install(
                { registered = true }, approval: { given }, unregister: {}, status: { .enabled }, macOSAsksFirst: false
            )

            #expect(answer.approval == given)
            #expect(registered == (given == .approved))
        }
    }
}
