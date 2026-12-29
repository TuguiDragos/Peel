import Foundation
@testable import PeelCore
@testable import PeelPrivileged
import Synchronization
import Testing

struct HelperServiceTests {
    /// A refused `teams` answers with no team, and gives no reason.
    enum Request: CaseIterable {
        case move, putBack, takeLedger, makeTrash, runDaemon, teams

        static let sayingWhy = allCases.filter { $0 != .teams }
        static let withApproval: [Request] = [.move, .putBack, .makeTrash, .runDaemon]
    }

    private static let account: uid_t = 4_242
    private static let standardAccount = uid_t(bitPattern: -2)
    private static let approval = Data("an approval".utf8)

    /// Asks `service` for one request and answers why it was refused.
    private func refusal(
        of request: Request, by service: HelperService, version: Int = HelperIdentity.protocolVersion,
        sentAt: UInt64 = HelperRequest.now, approval: Data = Self.approval
    ) throws -> String? {
        let directory = try TemporaryDirectory()
        let item = try directory.file("org.example.tide").path(percentEncoded: false)
        let refusal = Mutex<String?>(nil)
        let note = { @Sendable (answer: String?) in refusal.withLock { $0 = answer } }
        switch request {
        case .move:
            service.moveItemsToTrash(version: version, sentAt: sentAt, approval: approval, atPaths: [item]) {
                note($1[item])
            }
        case .putBack:
            service.restoreItems(
                version: version, sentAt: sentAt, approval: approval, fromTrashPaths: [item], toPaths: [item]
            ) { note($0[item]) }
        case .takeLedger: service.moveLedgerToTrash(version: version, sentAt: sentAt) { note($0) }
        case .makeTrash: service.makeTrash(version: version, sentAt: sentAt, approval: approval) { note($0) }
        case .runDaemon:
            service.runDaemonCommand(
                version: version, sentAt: sentAt, approval: approval, command: "kickstart", label: "org.example.tide"
            ) { note($0) }
        case .teams: service.teamsOfDaemonPrograms(version: version, labels: ["org.example.tide"]) { _ in }
        }
        return refusal.withLock { $0 }
    }

    private func idle() -> HelperLifetime { HelperLifetimeTests.Clock().lifetime() }

    @Test(arguments: Request.sayingWhy)
    func servesNobodyForAMessageThatCameOnNoConnection(request: Request) throws {
        #expect(try refusal(of: request, by: HelperService(lifetime: idle())) == HelperRefusal.notAllowed.rawValue)
    }

    @Test func servesTheAccountBehindTheConnection() async {
        let asked = Mutex<uid_t?>(nil)
        let service = HelperService(lifetime: idle(), admission: { user, _ in
            asked.withLock { $0 = user }
            return .failure(.notAuthorized)
        })
        let door = OpenDoor(to: service)
        let listener = NSXPCListener.anonymous()
        listener.delegate = door
        listener.resume()
        let endpoint = listener.endpoint

        let answer: String? = await PrivilegedHelper.ask(
            connecting: { NSXPCConnection(listenerEndpoint: endpoint) },
            waitingAtMost: PrivilegedHelper.requestWait, fallback: nil
        ) { helper, finish in
            helper.makeTrash(
                version: HelperIdentity.protocolVersion, sentAt: HelperRequest.now, approval: Data()
            ) { finish($0) }
        }

        #expect(answer == HelperRefusal.notAuthorized.rawValue)
        #expect(asked.withLock { $0 } == getuid())
        withExtendedLifetime(door) { listener.invalidate() }
    }

    @Test(arguments: Request.sayingWhy)
    func servesAStandardAccountNothingWithoutAnApproval(request: Request) throws {
        let service = HelperService(lifetime: idle(), account: { Self.standardAccount })
        #expect(try refusal(of: request, by: service) == HelperRefusal.notAuthorized.rawValue)
    }

    @Test(arguments: Request.allCases)
    func admitsEachRequestByItsAccountItsApprovalAndItsVersion(request: Request) throws {
        let asked = Mutex<[(uid_t?, Data)]>([])
        let service = HelperService(lifetime: idle(), account: { Self.account }, admission: { user, approval in
            asked.withLock { $0.append((user, approval)) }
            return .failure(.notAuthorized)
        })

        let older = try refusal(of: request, by: service, version: HelperIdentity.protocolVersion - 1)
        #expect(older == (request == .teams ? nil : HelperRefusal.outOfDate.rawValue))
        #expect(asked.withLock { $0.isEmpty })

        _ = try refusal(of: request, by: service)
        let admissions = asked.withLock { $0 }
        #expect(admissions.map(\.0) == [Self.account])
        #expect(admissions.map(\.1) == [Request.withApproval.contains(request) ? Self.approval : Data()])
    }

    /// launchd hands a request over whenever the helper can start again, long after Peel said that it wasn't served.
    @Test(arguments: Request.sayingWhy)
    func servesNoRequestPeelNoLongerWaitsFor(request: Request) throws {
        let asked = Mutex(0)
        let service = HelperService(lifetime: idle(), account: { Self.account }, admission: { _, _ in
            asked.withLock { $0 += 1 }
            return .failure(.notAuthorized)
        })

        let sentAsTheMacStarted = try refusal(of: request, by: service, sentAt: 0)
        #expect(sentAsTheMacStarted == HelperRefusal.ranOutOfTime.rawValue)
        #expect(asked.withLock { $0 } == 0)
        #expect(try refusal(of: request, by: service) == HelperRefusal.notAuthorized.rawValue)
    }

    @Test func movesAndPutsBackOnlyInTheFoldersTheHelperServes() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false) + "home"
        try directory.directory("home/.Trash")
        try directory.directory("elsewhere")
        let served = try directory.file("home/Library/Caches/org.example.tide").path(percentEncoded: false)
        let outside = try directory.file("elsewhere/org.example.tide").path(percentEncoded: false)
        let ledger = try #require(HelperLedger(at: directory.url.appending(path: "private/moved.plist")))
        let service = HelperService(
            lifetime: idle(),
            admission: { _, _ in .success(HelperRequest.Caller(user: getuid(), homeDirectory: home)) },
            ledger: { ledger }
        )
        let kept = PrivilegedPathPolicy.Rejection.outsideAllowedLocations.explanation
        let answer = Mutex<(moved: [String: String], failed: [String: String])>(([:], [:]))
        func putBack(_ item: String, to path: String) -> [String: String] {
            service.restoreItems(
                version: HelperIdentity.protocolVersion, sentAt: HelperRequest.now, approval: Data(),
                fromTrashPaths: [item], toPaths: [path]
            ) { failed in
                answer.withLock { $0.failed = failed }
            }
            return answer.withLock { $0.failed }
        }

        service.moveItemsToTrash(
            version: HelperIdentity.protocolVersion, sentAt: HelperRequest.now, approval: Data(),
            atPaths: [served, outside]
        ) { moved, failed in
            answer.withLock { $0 = (moved, failed) }
        }
        let (moved, failed) = answer.withLock { $0 }
        #expect(failed == [outside: kept])
        #expect(!FileManager.default.fileExists(atPath: served))
        let trashed = try #require(moved[served])

        #expect(putBack(trashed, to: outside + ".back") == [trashed: kept])
        #expect(putBack(trashed, to: served) == [:])
        #expect(FileManager.default.fileExists(atPath: served))
    }

    @Test(arguments: Request.allCases)
    func leavesTheHelperIdleOnceItAnswered(request: Request) throws {
        let clock = HelperLifetimeTests.Clock()
        _ = try refusal(of: request, by: HelperService(lifetime: clock.lifetime(), account: { nil }))
        clock.runChecks()
        #expect(clock.exitCount == 1)
    }
}

/// Serves whoever connects, so a program turned away was turned away by the listener.
final class OpenDoor: NSObject, NSXPCListenerDelegate {
    private let service: HelperService

    init(to service: HelperService) {
        self.service = service
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = HelperOperations.exportedInterface()
        connection.exportedObject = service
        connection.resume()
        return true
    }
}
