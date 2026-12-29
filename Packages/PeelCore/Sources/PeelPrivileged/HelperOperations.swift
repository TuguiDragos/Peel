import Darwin
import Foundation

/// What the helper does for each request, apart from XPC: the account behind it and the tools it works with come in,
/// so the rules it keeps can be tested. `account` is the account behind the connection, for a request refused before
/// it is known whose it is.
enum HelperOperations {
    /// The account behind a request, given the administrator's approval the request carries.
    typealias Caller = (_ approval: Data) -> Result<HelperRequest.Caller, HelperRefusal>

    /// Moves `paths` to the caller's Trash, each recorded before anything moves: where each moved item went, and why
    /// each other one didn't.
    static func moveToTrash(
        account: uid_t?,
        version: Int,
        approval: Data,
        paths: [String],
        caller: Caller,
        policy: (HelperRequest.Caller) -> PrivilegedPathPolicy,
        until deadline: ContinuousClock.Instant = HelperRequest.deadline(ofOneSentAt: HelperRequest.now),
        ledger: () -> HelperLedger? = { HelperLedger() }
    ) -> (moved: [String: String], failed: [String: String]) {
        let request = "Move to the Trash"
        func refusal(_ reason: HelperRefusal, for user: uid_t?) -> (moved: [String: String], failed: [String: String]) {
            HelperLog.note(request, for: user, "refused. \(reason.rawValue)")
            let failed = paths.prefix(HelperRequest.maximumItems).map { ($0, reason.rawValue) }
            return ([:], Dictionary(failed) { first, _ in first })
        }
        let admitted: HelperRequest.Caller
        switch HelperRequest.admit(
            version: version, until: deadline, items: paths.count, caller: { caller(approval) }
        ) {
        case .success(let account): admitted = account
        case .failure(let refused): return refusal(refused, for: account)
        }
        let policy = policy(admitted)
        guard let trash = policy.openTrash(ownedBy: admitted.user, making: true) else {
            return refusal(.noTrash, for: admitted.user)
        }

        // The app asks to move only what the person chose, so a folder too full for a quick look is read whole, as
        // the app reads it, until the request's time runs out.
        let look = ProtectedData.WholeLook(stoppingWhen: { ContinuousClock.now >= deadline })
        let (items, failed) = open(paths, by: policy, under: look, until: deadline)
        // Recorded before anything moves, so no item reaches the Trash without a record. The helper puts
        // back only what its ledger lists.
        guard
            let ledger = ledger(),
            let result = TrashMover.moveRecorded(
                items, into: trash, ledger: ledger, movedBy: admitted.user, until: deadline
            )
        else {
            return refusal(.cannotKeepRecord, for: admitted.user)
        }
        let left = failed.merging(result.failed) { refused, _ in refused }
        HelperLog.note(request, for: admitted.user, "\(result.moved.count) moved, \(left.count) refused")
        for (path, reason) in left.sorted(by: { $0.key < $1.key }) {
            HelperLog.left(path, by: request, for: admitted.user, because: reason)
        }
        return (result.moved, left)
    }

    /// Opens each of `paths` for a move, under `look`. A look told to stop found nothing either way, so its path is
    /// said to have run out of time, never to hold what Peel keeps.
    static func open(
        _ paths: [String], by policy: PrivilegedPathPolicy, under look: ProtectedData.WholeLook,
        until deadline: ContinuousClock.Instant
    ) -> (items: [(path: String, item: OpenItem)], failed: [String: String]) {
        var failed: [String: String] = [:]
        var items: [(path: String, item: OpenItem)] = []
        for path in paths {
            guard !HelperRequest.isTooLong(path) else {
                failed[path] = HelperRefusal.pathTooLong.rawValue
                continue
            }
            guard ContinuousClock.now < deadline else {
                failed[path] = HelperRefusal.ranOutOfTime.rawValue
                continue
            }
            let stops = look.stopCount
            switch ProtectedData.WholeLook.$current.withValue(look, operation: { policy.open(path) }) {
            case .failure(let rejection):
                failed[path] = look.stopCount == stops ? rejection.explanation : HelperRefusal.ranOutOfTime.rawValue
            case .success(let item): items.append((path, item))
            }
        }
        return (items, failed)
    }

    /// Why each item stayed in the Trash, keyed by its path there; empty once every item is back at its destination.
    /// `trashPaths` and `destinations` pair up in order, which is the order the items go back in.
    static func putBack(
        account: uid_t?,
        version: Int,
        approval: Data,
        from trashPaths: [String],
        to destinations: [String],
        caller: Caller,
        policy: (HelperRequest.Caller) -> PrivilegedPathPolicy,
        until deadline: ContinuousClock.Instant = HelperRequest.deadline(ofOneSentAt: HelperRequest.now),
        ledger: () -> HelperLedger? = { HelperLedger() }
    ) -> [String: String] {
        let request = "Put Back"
        func refusal(_ reason: HelperRefusal, for user: uid_t?) -> [String: String] {
            HelperLog.note(request, for: user, "refused. \(reason.rawValue)")
            let asked = trashPaths.prefix(HelperRequest.maximumItems)
            return Dictionary(asked.map { ($0, reason.rawValue) }) { one, _ in one }
        }
        guard trashPaths.count == destinations.count else { return refusal(.invalidRequest, for: account) }
        let admitted: HelperRequest.Caller
        switch HelperRequest.admit(
            version: version, until: deadline, items: trashPaths.count, paths: trashPaths + destinations,
            caller: { caller(approval) }
        ) {
        case .success(let account): admitted = account
        case .failure(let refused): return refusal(refused, for: account)
        }
        let answers = HelperPutBack.run(
            zip(trashPaths, destinations).map { HelperPutBack.Request($0, to: $1) },
            for: admitted.user, policy: policy(admitted), until: deadline, ledger: ledger
        )
        var left: [String: String] = [:]
        for (path, answer) in zip(trashPaths, answers) {
            guard let answer else { continue }
            left[path] = answer
            HelperLog.left(path, by: request, for: admitted.user, because: answer)
        }
        HelperLog.note(request, for: admitted.user, "\(trashPaths.count - left.count) back, \(left.count) left")
        return left
    }

    /// Nil once the helper's ledger is in the caller's Trash, otherwise why it isn't. No approval counts here: only an
    /// administrator's own account takes the record of what the helper moved.
    static func moveLedgerToTrash(
        account: uid_t?,
        version: Int,
        caller: Caller,
        policy: (HelperRequest.Caller) -> PrivilegedPathPolicy,
        until deadline: ContinuousClock.Instant = HelperRequest.deadline(ofOneSentAt: HelperRequest.now),
        moveFolder: (DirectoryHandle, uid_t) -> Result<String?, POSIXError> = {
            HelperLedger.moveFolder(into: $0, givingTo: $1)
        }
    ) -> String? {
        let request = "Its ledger to the Trash"
        let admitted: HelperRequest.Caller
        switch HelperRequest.admit(version: version, until: deadline, caller: { caller(Data()) }) {
        case .success(let account): admitted = account
        case .failure(let refused):
            HelperLog.note(request, for: account, "refused. \(refused.rawValue)")
            return refused.rawValue
        }
        guard let trash = policy(admitted).openTrash(ownedBy: admitted.user, making: true) else {
            HelperLog.note(request, for: admitted.user, "refused. \(HelperRefusal.noTrash.rawValue)")
            return HelperRefusal.noTrash.rawValue
        }
        switch moveFolder(trash, admitted.user) {
        case .success:
            HelperLog.note(request, for: admitted.user, "done")
            return nil
        case .failure(let error):
            HelperLog.note(request, for: admitted.user, "refused. \(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    /// Nil once the caller's Trash on the disk the helper moves on is there, made as macOS makes one when it wasn't,
    /// otherwise why it isn't.
    static func makeTrash(
        account: uid_t?,
        version: Int,
        approval: Data,
        caller: Caller,
        policy: (HelperRequest.Caller) -> PrivilegedPathPolicy,
        until deadline: ContinuousClock.Instant = HelperRequest.deadline(ofOneSentAt: HelperRequest.now)
    ) -> String? {
        let request = "Make its Trash"
        switch HelperRequest.admit(version: version, until: deadline, caller: { caller(approval) }) {
        case .success(let admitted):
            guard policy(admitted).openTrash(ownedBy: admitted.user, making: true) != nil else {
                HelperLog.note(request, for: admitted.user, "refused. \(HelperRefusal.noTrash.rawValue)")
                return HelperRefusal.noTrash.rawValue
            }
            HelperLog.note(request, for: admitted.user, "done")
            return nil
        case .failure(let refused):
            HelperLog.note(request, for: account, "refused. \(refused.rawValue)")
            return refused.rawValue
        }
    }

    /// What `launchctl` is run with for `command` on the daemon `label`, or why it isn't run.
    static func daemonArguments(
        account: uid_t?,
        version: Int,
        approval: Data,
        command: String,
        label: String,
        caller: Caller,
        until deadline: ContinuousClock.Instant = HelperRequest.deadline(ofOneSentAt: HelperRequest.now),
        files: (String) -> [String] = { SystemDaemons.files(declaring: $0) }
    ) -> Result<[String], HelperRefusal> {
        let request = "launchctl \(command) \(label)"
        func refusal(_ reason: HelperRefusal) -> Result<[String], HelperRefusal> {
            HelperLog.note(request, for: account, "refused. \(reason.rawValue)")
            return .failure(reason)
        }
        let admitted = HelperRequest.admit(version: version, until: deadline, caller: { caller(approval) })
        if case .failure(let refused) = admitted { return refusal(refused) }
        guard let command = DaemonCommand(rawValue: command), PrivilegedPathPolicy.allowsDaemon(label) else {
            return refusal(.invalidRequest)
        }
        let target = "system/\(label)"
        // The job's file is found by the `Label` inside it, since a file's name does not always match its label.
        let plists = command == .bootstrap ? files(label) : []
        if command == .bootstrap, plists.count != 1 {
            return refusal(plists.isEmpty ? .missingConfiguration : .declaredTwice)
        }
        let arguments = switch command {
        case .bootstrap: ["bootstrap", "system", plists[0]]
        case .bootout: ["bootout", target]
        case .kickstart: ["kickstart", target]
        case .restart: ["kickstart", "-k", target]
        case .enable: ["enable", target]
        case .disable: ["disable", target]
        }
        return .success(arguments)
    }

    /// The team that signed the program each of the other vendors' daemons `labels` runs, keyed by label, read as root
    /// for an account kept out of those programs' folders; a label refused or without a team is left out.
    static func teamsOfDaemonPrograms(
        account: uid_t?,
        version: Int,
        labels: [String],
        caller: Caller,
        files: (String) -> [String] = { SystemDaemons.files(declaring: $0) },
        team: (URL) -> String? = CodeSignature.teamIdentifier(at:)
    ) -> [String: String] {
        let admitted = HelperRequest.admit(version: version, items: labels.count, caller: { caller(Data()) })
        if case .failure(let refused) = admitted {
            HelperLog.note("Teams of \(labels.count) programs", for: account, "refused. \(refused.rawValue)")
            return [:]
        }
        var teams: [String: String] = [:]
        for label in labels {
            let request = "Team of the program of \(label)"
            guard PrivilegedPathPolicy.allowsDaemon(label) else {
                HelperLog.note(request, for: account, "refused. \(HelperRefusal.invalidRequest.rawValue)")
                continue
            }
            let plists = files(label)
            guard plists.count == 1, let program = program(declaredIn: plists[0]), program.hasPrefix("/") else {
                HelperLog.note(request, for: account, "no program")
                continue
            }
            let found = team(URL(filePath: program))
            HelperLog.note(request, for: account, found.map { "signed by \($0)" } ?? "no team")
            teams[label] = found
        }
        return teams
    }

    /// The program a job file names, as launchd reads it: `Program`, else the first of `ProgramArguments`.
    static func program(declaredIn plist: String) -> String? {
        guard let data = FileManager.default.contents(atPath: plist),
              let job = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return job["Program"] as? String ?? (job["ProgramArguments"] as? [String])?.first
    }

    /// Runs `launchctl` with `arguments` for `account`: nil once it ended well, otherwise what it said. 30 seconds,
    /// since `kickstart -k` waits for the job to exit and start again, and the helper never waits forever.
    static func launchctl(
        _ arguments: [String],
        for account: uid_t?,
        run: @Sendable ([String]) async -> Result<Subprocess.Output, Subprocess.Failure> = {
            await Subprocess.run("/bin/launchctl", $0, timeout: 30)
        }
    ) async -> String? {
        let request = "launchctl \(arguments.joined(separator: " "))"
        switch await run(arguments) {
        case .success(let output):
            HelperLog.note(request, for: account, "exit status \(output.status)")
            return output.status == 0 ? nil : output.text + output.errorText
        case .failure(let failure):
            HelperLog.note(request, for: account, failure.explanation)
            return failure.explanation
        }
    }

    /// The interface the helper exports, with every collection it takes or gives back limited to strings.
    /// `NSXPCConnection.h` makes this optional for property list types, and here it keeps a client from sending
    /// anything else.
    static func exportedInterface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: (any PeelHelperProtocol).self)
        let trash = #selector((any PeelHelperProtocol).moveItemsToTrash(version:sentAt:approval:atPaths:withReply:))
        interface.setClasses(classes(NSArray.self, NSString.self), for: trash, argumentIndex: 3, ofReply: false)
        for index in 0...1 {
            interface.setClasses(
                classes(NSDictionary.self, NSString.self), for: trash, argumentIndex: index, ofReply: true
            )
        }
        let back = #selector(
            (any PeelHelperProtocol).restoreItems(version:sentAt:approval:fromTrashPaths:toPaths:withReply:)
        )
        for index in 3...4 {
            interface.setClasses(classes(NSArray.self, NSString.self), for: back, argumentIndex: index, ofReply: false)
        }
        interface.setClasses(classes(NSDictionary.self, NSString.self), for: back, argumentIndex: 0, ofReply: true)
        let teams = #selector((any PeelHelperProtocol).teamsOfDaemonPrograms(version:labels:withReply:))
        interface.setClasses(classes(NSArray.self, NSString.self), for: teams, argumentIndex: 1, ofReply: false)
        interface.setClasses(classes(NSDictionary.self, NSString.self), for: teams, argumentIndex: 0, ofReply: true)
        return interface
    }

    private static func classes(_ allowed: AnyClass...) -> Set<AnyHashable> {
        NSSet(array: allowed) as? Set<AnyHashable> ?? []
    }
}
