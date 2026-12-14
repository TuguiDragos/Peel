import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HelperStatusAtLaunchTests {
    @Test func aModelMadeWithoutItsStatusIsReadyOnlyOnceMacOSAnswers() async throws {
        var answer: CheckedContinuation<PrivilegedHelper.Status?, Never>?
        let helper = HelperModel(
            launchStatus: { await withCheckedContinuation { answer = $0 } },
            reading: { Self.reading(.enabled) }
        )
        #expect(!helper.isStatusKnown && !helper.canAct)
        #expect(!helper.hasChecked)

        let deadline = ContinuousClock.now + .seconds(900)
        while answer == nil, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(answer != nil)
        answer?.resume(returning: .enabled)
        while !helper.canAct, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(helper.isStatusKnown && helper.canAct)
    }

    @Test func aStatusMacOSLeavesUnansweredAtLaunchIsReadAgainOnceItAnswers() async throws {
        var answers: CheckedContinuation<Void, Never>?
        let helper = HelperModel(
            launchStatus: { nil },
            reading: { Self.reading(.enabled) },
            whenMacOSAnswers: { await withCheckedContinuation { answers = $0 } }
        )

        let deadline = ContinuousClock.now + .seconds(900)
        while answers == nil, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(answers != nil)
        #expect(!helper.isStatusKnown && !helper.canAct)
        answers?.resume()
        while !helper.hasChecked, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(helper.isStatusKnown && helper.canAct)
    }

    @Test func aStatusGivenWhenTheModelIsMadeIsKnownAtOnce() {
        let helper = HelperModel(status: .enabled, launchStatus: { nil }, reading: { Self.reading(.enabled) })

        #expect(helper.isStatusKnown && helper.canAct)
    }

    private static func reading(_ status: PrivilegedHelper.Status) -> HelperModel.Reading {
        HelperModel.Reading(
            status: status, isAdministrator: true, isResponding: status == .enabled ? true : nil,
            isRegisteredByAnotherCopy: false
        )
    }
}
