import Foundation
@testable import PeelPrivileged
import Testing

struct HelperRequestTests {
    private let someone = HelperRequest.Caller(user: 501, homeDirectory: "/Users/someone")

    private func admit(
        version: Int = HelperIdentity.protocolVersion,
        items: Int = 0,
        paths: [String] = [],
        asked: inout Int
    ) -> Result<HelperRequest.Caller, HelperRefusal> {
        HelperRequest.admit(version: version, items: items, paths: paths) {
            asked += 1
            return .success(someone)
        }
    }

    @Test func refusesAnotherVersionBeforeAskingWhoIsCalling() {
        var asked = 0
        for version in [HelperIdentity.protocolVersion - 1, HelperIdentity.protocolVersion + 1] {
            #expect(throws: HelperRefusal.outOfDate) {
                try admit(version: version, asked: &asked).get()
            }
        }
        #expect(asked == 0)
    }

    /// Peel calls every helper that answers its own number, so a method that changes here raises the number too.
    @Test func theNumberOfTheProtocolStandsForTheseMethods() {
        var count: UInt32 = 0
        let methods = protocol_copyMethodDescriptionList((any PeelHelperProtocol).self, true, true, &count)
        defer { free(methods) }
        let names = UnsafeBufferPointer(start: methods, count: Int(count)).compactMap(\.name).map(NSStringFromSelector)

        #expect(HelperIdentity.protocolVersion >= 32)
        #expect(Set(names) == [
            "protocolVersionWithReply:",
            "moveItemsToTrashWithVersion:sentAt:approval:atPaths:withReply:",
            "runDaemonCommandWithVersion:sentAt:approval:command:label:withReply:",
            "restoreItemsWithVersion:sentAt:approval:fromTrashPaths:toPaths:withReply:",
            "moveLedgerToTrashWithVersion:sentAt:withReply:",
            "makeTrashWithVersion:sentAt:approval:withReply:",
            "teamsOfDaemonProgramsWithVersion:labels:withReply:",
        ])
    }

    @Test func refusesTooManyItemsBeforeAskingWhoIsCalling() {
        var asked = 0
        #expect(throws: HelperRefusal.tooManyItems) {
            try admit(items: HelperRequest.maximumItems + 1, asked: &asked).get()
        }
        #expect(asked == 0)
        #expect((try? admit(items: HelperRequest.maximumItems, asked: &asked).get()) != nil)
    }

    @Test func refusesAPathLongerThanAnyRealOneBeforeAskingWhoIsCalling() {
        var asked = 0
        let longest = "/" + String(repeating: "a", count: HelperRequest.maximumPathLength - 1)
        #expect(throws: HelperRefusal.pathTooLong) { try admit(paths: ["/tmp", longest + "a"], asked: &asked).get() }
        #expect(asked == 0)
        #expect((try? admit(paths: [longest], asked: &asked).get()) != nil)
    }

    @Test func aRequestHasItsTimeFromWhenItWasSentHoweverLateItArrives() {
        let arrival = ContinuousClock.now, now = 500 * NSEC_PER_SEC
        func left(ofOneSentAt sent: UInt64) -> Duration {
            arrival.duration(to: HelperRequest.deadline(ofOneSentAt: sent, at: now, arriving: arrival))
        }
        #expect(left(ofOneSentAt: now) == .seconds(90))
        #expect(left(ofOneSentAt: now - 60 * NSEC_PER_SEC) == .seconds(30))
        #expect(left(ofOneSentAt: 0) == .seconds(-410))
        #expect(left(ofOneSentAt: .max) == .seconds(90), "a time still to come gives no more")
    }

    @Test func refusesAnAccountThatIsNotAllowed() {
        #expect(throws: HelperRefusal.notAllowed) {
            try HelperRequest.admit(version: HelperIdentity.protocolVersion) { .failure(.notAllowed) }.get()
        }
    }

    @Test func servesAnAdministratorWithoutAskingForAnApproval() throws {
        var asked = 0
        let caller = try HelperRequest.caller(
            user: 501, approval: Data(), isAdministrator: { _ in true },
            isApproved: { _ in
                asked += 1
                return false
            },
            homeDirectory: { _ in "/Users/someone" }
        ).get()

        #expect(caller.user == 501)
        #expect(asked == 0)
    }

    @Test func servesAnotherAccountOnlyWithAnAdministratorsApproval() throws {
        let approval = Data(repeating: 7, count: 32)
        func caller(approved: Bool) -> Result<HelperRequest.Caller, HelperRefusal> {
            HelperRequest.caller(
                user: 502, approval: approval, isAdministrator: { _ in false },
                isApproved: { $0 == approval && approved }, homeDirectory: { _ in "/Users/standard" }
            )
        }

        #expect(try caller(approved: true).get().homeDirectory == "/Users/standard")
        #expect(throws: HelperRefusal.notAuthorized) { try caller(approved: false).get() }
    }

    @Test func refusesAConnectionWithNoAccountOrNoHome() {
        #expect(throws: HelperRefusal.notAllowed) {
            try HelperRequest.caller(
                user: nil, approval: Data(), isAdministrator: { _ in true }, isApproved: { _ in true },
                homeDirectory: { _ in "/Users/someone" }
            ).get()
        }
        #expect(throws: HelperRefusal.notAllowed) {
            try HelperRequest.caller(
                user: 501, approval: Data(), isAdministrator: { _ in true }, isApproved: { _ in true },
                homeDirectory: { _ in nil }
            ).get()
        }
    }

    @Test func onceANewerPeelHasRunNobodyIsServedNorAskedForAnApproval() {
        var asked = 0
        for isAdministrator in [true, false] {
            #expect(throws: HelperRefusal.newerPeelRan) {
                try HelperRequest.caller(
                    user: 501, approval: Data(repeating: 7, count: 32), isTheNewest: { false },
                    isAdministrator: { _ in isAdministrator },
                    isApproved: { _ in
                        asked += 1
                        return true
                    },
                    homeDirectory: { _ in "/Users/someone" }
                ).get()
            }
        }
        #expect(asked == 0)
    }

    @Test func answersWithTheCallerOfASoundRequest() throws {
        var asked = 0
        let caller = try admit(items: 3, paths: ["/Library/Caches/org.example.app"], asked: &asked).get()
        #expect(caller.user == 501)
        #expect(asked == 1)
    }
}
