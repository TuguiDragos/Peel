import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HelperStatusUnansweredTests {
    @Test func aCheckMacOSLeavesUnansweredSaysCheckingAndKeepsTheHelperFromActingUntilItAnswers() async throws {
        var status: PrivilegedHelper.Status?
        var answer: CheckedContinuation<Void, Never>?
        let helper = HelperModel(
            status: .enabled,
            reading: {
                HelperModel.Reading(
                    status: status, isAdministrator: true, isResponding: status == .enabled ? true : nil,
                    isRegisteredByAnotherCopy: false
                )
            },
            whenMacOSAnswers: { await withCheckedContinuation { answer = $0 } }
        )
        #expect(helper.canAct)

        await helper.checkConnection()
        #expect(!helper.hasChecked && !helper.canAct)
        #expect(helper.stateWords == "Checking…")

        status = .enabled
        let deadline = ContinuousClock.now + .seconds(900)
        while answer == nil, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(answer != nil)
        answer?.resume()
        while !helper.hasChecked, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(helper.canAct)
    }

    @Test func aCheckMacOSLeavesUnansweredKeepsNoStatusFromBefore() async throws {
        var answered = false
        var answer: CheckedContinuation<Void, Never>?
        let helper = HelperModel(
            status: .enabled,
            reading: {
                HelperModel.Reading(
                    status: answered ? .notRegistered : nil, isAdministrator: false, isResponding: nil,
                    isRegisteredByAnotherCopy: false
                )
            },
            whenMacOSAnswers: { await withCheckedContinuation { answer = $0 } }
        )

        await helper.checkConnection()
        #expect(helper.status == nil)
        #expect(helper.isRegistered == nil)
        #expect(helper.standing == nil)

        answered = true
        let deadline = ContinuousClock.now + .seconds(900)
        while answer == nil, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(answer != nil)
        answer?.resume()
        while !helper.hasChecked, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(helper.isRegistered == false)
    }
}
