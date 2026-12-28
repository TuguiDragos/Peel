import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HelperChangeUnansweredTests {
    @Test func aChangeMacOSDoesNotAnswerIsNoFailureAndTheHelperIsCheckedUntilItAnswers() async throws {
        var openedLoginItems = false
        var status: PrivilegedHelper.Status?
        var answers: [CheckedContinuation<Void, Never>] = []
        let helper = HelperModel(
            performing: { _ in throw SlowChange.NotAnswered() },
            announcing: { _ in },
            status: .requiresApproval,
            reading: {
                HelperModel.Reading(
                    status: status, isAdministrator: true, isResponding: status == .enabled ? true : nil,
                    isRegisteredByAnotherCopy: false
                )
            },
            whenMacOSAnswers: { await withCheckedContinuation { answers.append($0) } },
            approving: { .approved },
            openingLoginItems: { openedLoginItems = true }
        )

        #expect(await helper.install() == nil)
        #expect(await helper.repair() == nil)
        #expect(await helper.uninstall() == nil)
        #expect(await helper.uninstallForRemovePeel() == .notAnswered)

        #expect(!helper.isChanging && !openedLoginItems)
        #expect(helper.stateWords == "Checking…")

        status = .enabled
        let deadline = ContinuousClock.now + .seconds(900)
        while answers.isEmpty, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(answers.count == 1)
        answers.removeFirst().resume()
        while !helper.hasChecked, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(helper.canAct)
    }

    @Test func whenPeelStaysWithoutTheRecordOfItsHelperItNamesFinderAndNotTheRecordAsTheWayBack() {
        let finder = String(localized: "The Peel helper keeps a record of what it moves, and that record is already in the Trash. History can no longer put back what the helper moved, but you can drag it out of the Trash in Finder.")
        for (moved, none) in [
            (SelfRemoval.Stay.helperStayed(reason: nil, ledger: .moved), .helperStayed(reason: nil, ledger: .none)),
            (.helperIsBack(ledger: .moved), .helperIsBack(ledger: .none)),
            (.helperNotKnown(ledger: .moved), .helperNotKnown(ledger: .none)),
            (.appStayed(failures: [], ledger: .moved), .appStayed(failures: [], ledger: .none)),
        ] as [(SelfRemoval.Stay, SelfRemoval.Stay)] {
            #expect(SelfUninstall.failure(for: moved).components(separatedBy: "\n\n").contains(finder))
            #expect(!SelfUninstall.failure(for: none).contains(finder))
        }
    }

    @Test func removePeelSaysWhatMacOSDidNotSayAsNotKnown() {
        let notKnown = SelfUninstall.failure(for: .helperNotKnown(ledger: .none))

        #expect(notKnown != SelfUninstall.failure(for: .helperStayed(reason: nil, ledger: .none)))
        #expect(notKnown == String(localized: "macOS did not say whether the Peel helper is installed, so Peel stayed where it was. Try again in a moment."))
        #expect(SelfUninstall.loginItemLine(opensAtLogin: nil, in: nil) == String(localized: "macOS did not say whether Peel still opens at login. If System Settings > General > Login Items & Extensions lists it, remove it there."))
        #expect(SelfUninstall.loginItemLine(opensAtLogin: false, in: nil) == nil)
    }
}
