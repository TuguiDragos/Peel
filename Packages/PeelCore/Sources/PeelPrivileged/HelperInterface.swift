public import Foundation

public enum HelperIdentity {
    public static let appIdentifier = "com.tuguidragos.Peel"
    public static let helperIdentifier = "com.tuguidragos.Peel.Helper"
    public static let machServiceName = "com.tuguidragos.Peel.Helper"
    public static let launchdPlistName = "com.tuguidragos.Peel.Helper.plist"
    /// Raise it whenever the helper changes, so Peel never works with a helper of another version. The helper
    /// refuses requests that carry any other version.
    public static let protocolVersion = 31
}

/// The complete set of privileged operations. The helper validates every argument itself.
///
/// Each call carries the protocol version of the app making it. Any administrator can write to
/// `/Applications`, so an older copy of Peel, signed by the same team but with older checks, can be put
/// there. The helper answers only the version it was installed with, and only a build no older than its own, so
/// that copy gets nothing from it, nor from its own helper once a newer one has run (`NewestHelper`). A request that
/// changes anything carries `approval`: empty from an administrator, and from any other account the external form of an
/// administrator's approval (`AdministratorAuthorization`). It carries `sentAt` (`HelperRequest.now`) too: launchd
/// keeps a request for a helper it cannot start, and hands it over once it can, however long after.
@objc public protocol PeelHelperProtocol {
    func protocolVersion(withReply reply: @escaping @Sendable (Int) -> Void)

    /// Replies with two dictionaries keyed by original path: where each moved item now is in the user's
    /// Trash, and why each other item failed.
    func moveItemsToTrash(
        version: Int,
        sentAt: UInt64,
        approval: Data,
        atPaths paths: [String],
        withReply reply: @escaping @Sendable ([String: String], [String: String]) -> Void
    )

    /// Runs `launchctl` with `command` for the system daemon `label`. Replies with nil on success, or a
    /// failure description.
    func runDaemonCommand(
        version: Int,
        sentAt: UInt64,
        approval: Data,
        command: String,
        label: String,
        withReply reply: @escaping @Sendable (String?) -> Void
    )

    /// Moves items back from the user's Trash, in order, each only when the helper's own ledger says it moved that
    /// item from exactly there. `trashPaths` and `destinations` pair up. Replies with why each item that stayed did,
    /// keyed by its path in the Trash.
    func restoreItems(
        version: Int,
        sentAt: UInt64,
        approval: Data,
        fromTrashPaths trashPaths: [String],
        toPaths destinations: [String],
        withReply reply: @escaping @Sendable ([String: String]) -> Void
    )

    /// Moves the helper's own ledger to the user's Trash, for Remove Peel just before it unregisters the helper, which
    /// only an administrator does. Replies with nil once it is there or when there is none, or a failure description.
    func moveLedgerToTrash(version: Int, sentAt: UInt64, withReply reply: @escaping @Sendable (String?) -> Void)

    /// Makes the user's Trash on the startup disk, where macOS makes none for an account whose home folder is on
    /// another disk, so the app's own moves reach it. Replies with nil once it is there, or a failure description.
    func makeTrash(
        version: Int, sentAt: UInt64, approval: Data, withReply reply: @escaping @Sendable (String?) -> Void
    )

    /// Replies with the team that signed the program each of the other vendors' daemons `labels` runs, keyed by label,
    /// read as root for an account kept out of those programs' folders. It moves and starts nothing.
    func teamsOfDaemonPrograms(
        version: Int, labels: [String], withReply reply: @escaping @Sendable ([String: String]) -> Void
    )
}

public enum DaemonCommand: String, Sendable {
    case bootstrap
    case bootout
    case kickstart
    /// `kickstart -k`: the running instance is ended first.
    case restart
    case enable
    case disable
}
