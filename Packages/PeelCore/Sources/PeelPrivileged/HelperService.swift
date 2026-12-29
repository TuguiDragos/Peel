import Darwin
import Foundation

final class HelperService: NSObject, PeelHelperProtocol {
    /// Tracks each request from its start until its reply is sent, so the helper never exits in the middle of one.
    private let lifetime: HelperLifetime
    private let account: @Sendable () -> uid_t?
    private let admission: @Sendable (uid_t?, Data) -> Result<HelperRequest.Caller, HelperRefusal>
    private let ledger: @Sendable () -> HelperLedger?

    init(
        lifetime: HelperLifetime,
        account: @escaping @Sendable () -> uid_t? = { NSXPCConnection.current()?.effectiveUserIdentifier },
        admission: @escaping @Sendable (uid_t?, Data) -> Result<HelperRequest.Caller, HelperRefusal> = {
            HelperRequest.caller(user: $0, approval: $1)
        },
        ledger: @escaping @Sendable () -> HelperLedger? = { HelperLedger() }
    ) {
        self.lifetime = lifetime
        self.account = account
        self.admission = admission
        self.ledger = ledger
    }

    /// The account behind the connection the message came on, and its home folder, when it is an administrator or
    /// `approval` holds an administrator's approval now. It is asked for each message, so an account that stops being
    /// an administrator is refused from its next request. It says whose connection it is, not which process sent the
    /// message: `xpc_connection_create(3)` warns that a client can hand its connection to another process.
    private func caller(approval: Data) -> Result<HelperRequest.Caller, HelperRefusal> {
        admission(account(), approval)
    }

    /// The `peel` tool of the app the helper runs from, found from the program the kernel says it runs.
    private static let ownTool = RunningProgram.path(of: getpid())
        .flatMap(PrivilegedPathPolicy.peelTool(besideHelperAt:))

    private static func policy(for caller: HelperRequest.Caller) -> PrivilegedPathPolicy {
        PrivilegedPathPolicy(homeDirectory: caller.homeDirectory, ownTool: ownTool)
    }

    private func tracked(_ finish: @escaping @Sendable (String?) -> Void) -> @Sendable (String?) -> Void {
        { [lifetime] answer in
            finish(answer)
            lifetime.requestFinished()
        }
    }

    func protocolVersion(withReply reply: @escaping @Sendable (Int) -> Void) {
        reply(HelperIdentity.protocolVersion)
    }

    func moveItemsToTrash(
        version: Int,
        sentAt: UInt64,
        approval: Data,
        atPaths paths: [String],
        withReply finish: @escaping @Sendable ([String: String], [String: String]) -> Void
    ) {
        lifetime.requestStarted()
        let result = HelperOperations.moveToTrash(
            account: account(), version: version, approval: approval, paths: paths, caller: caller(approval:),
            policy: Self.policy(for:), until: HelperRequest.deadline(ofOneSentAt: sentAt), ledger: ledger
        )
        finish(result.moved, result.failed)
        lifetime.requestFinished()
    }

    func restoreItems(
        version: Int,
        sentAt: UInt64,
        approval: Data,
        fromTrashPaths trashPaths: [String],
        toPaths destinations: [String],
        withReply finish: @escaping @Sendable ([String: String]) -> Void
    ) {
        lifetime.requestStarted()
        finish(HelperOperations.putBack(
            account: account(), version: version, approval: approval, from: trashPaths, to: destinations,
            caller: caller(approval:), policy: Self.policy(for:),
            until: HelperRequest.deadline(ofOneSentAt: sentAt), ledger: ledger
        ))
        lifetime.requestFinished()
    }

    func moveLedgerToTrash(version: Int, sentAt: UInt64, withReply finish: @escaping @Sendable (String?) -> Void) {
        lifetime.requestStarted()
        tracked(finish)(HelperOperations.moveLedgerToTrash(
            account: account(), version: version, caller: caller(approval:), policy: Self.policy(for:),
            until: HelperRequest.deadline(ofOneSentAt: sentAt)
        ))
    }

    func makeTrash(
        version: Int, sentAt: UInt64, approval: Data, withReply finish: @escaping @Sendable (String?) -> Void
    ) {
        lifetime.requestStarted()
        tracked(finish)(HelperOperations.makeTrash(
            account: account(), version: version, approval: approval, caller: caller(approval:),
            policy: Self.policy(for:), until: HelperRequest.deadline(ofOneSentAt: sentAt)
        ))
    }

    func teamsOfDaemonPrograms(
        version: Int, labels: [String], withReply finish: @escaping @Sendable ([String: String]) -> Void
    ) {
        lifetime.requestStarted()
        finish(HelperOperations.teamsOfDaemonPrograms(
            account: account(), version: version, labels: labels, caller: caller(approval:)
        ))
        lifetime.requestFinished()
    }

    func runDaemonCommand(
        version: Int,
        sentAt: UInt64,
        approval: Data,
        command: String,
        label: String,
        withReply finish: @escaping @Sendable (String?) -> Void
    ) {
        lifetime.requestStarted()
        let reply = tracked(finish)
        let account = self.account()
        let arguments: [String]
        switch HelperOperations.daemonArguments(
            account: account, version: version, approval: approval, command: command, label: label,
            caller: caller(approval:), until: HelperRequest.deadline(ofOneSentAt: sentAt)
        ) {
        case .success(let given): arguments = given
        case .failure(let refused): return reply(refused.rawValue)
        }
        Task { reply(await HelperOperations.launchctl(arguments, for: account)) }
    }
}
