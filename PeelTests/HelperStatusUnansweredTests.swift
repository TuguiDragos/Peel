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

    @Test func aCheckThatCannotSayWhoseTheHelperIsOffersNoInstallUntilItCan() async throws {
        var isAnotherCopys: Bool?
        var answer: CheckedContinuation<Void, Never>?
        let helper = HelperModel(
            status: .notRegistered,
            reading: {
                HelperModel.Reading(
                    status: .notRegistered, isAdministrator: true, isResponding: nil,
                    isRegisteredByAnotherCopy: isAnotherCopys
                )
            },
            whenMacOSAnswers: { await withCheckedContinuation { answer = $0 } }
        )

        await helper.checkConnection()
        #expect(helper.standing == nil)
        #expect(helper.stateWords == "Checking…")

        isAnotherCopys = true
        try await until("the helper is asked about again") { answer != nil }
        answer?.resume()
        try await until("the check has its answer") { helper.hasChecked }
        #expect(helper.isRegisteredByAnotherCopy)
    }

    @Test(arguments: [true, nil] as [Bool?])
    func anInstallStopsOnceTheHelperMayBeAnotherCopys(isAnotherCopys: Bool?) async {
        var isAnotherCopys = isAnotherCopys
        var installs = 0
        let (silence, launchd) = AsyncStream<Void>.makeStream()
        let helper = HelperModel(
            performing: { _ in installs += 1 },
            announcing: { _ in },
            status: .notRegistered,
            reading: {
                HelperModel.Reading(
                    status: .notRegistered, isAdministrator: true, isResponding: nil,
                    isRegisteredByAnotherCopy: isAnotherCopys
                )
            },
            whenMacOSAnswers: { for await _ in silence {} },
            approving: { .approved },
            openingLoginItems: {}
        )

        #expect(await helper.install() == nil)

        #expect(installs == 0)
        #expect(!helper.isChanging)
        #expect(helper.standing?.offersInstall(registeredByAnotherCopy: helper.isRegisteredByAnotherCopy) != true)

        isAnotherCopys = false
        launchd.finish()
    }
}
