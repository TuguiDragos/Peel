import Darwin
public import Foundation

public enum HelperPutBack {
    /// An item to put back: where it is in the Trash, and where it goes.
    public struct Request: Sendable {
        public let trashPath: String
        public let destination: String

        public init(_ trashPath: String, to destination: String) {
            self.trashPath = trashPath
            self.destination = destination
        }
    }

    /// For each request in order, nil once the item is back at its destination, otherwise why it isn't. No item is
    /// begun after `deadline`. The ledger is read once and written once for the whole batch.
    public static func run(
        _ requests: [Request],
        for user: uid_t,
        policy: PrivilegedPathPolicy,
        until deadline: ContinuousClock.Instant = .now + .seconds(HelperRequest.timeToMove),
        ledger: () -> HelperLedger? = { HelperLedger() }
    ) -> [String?] {
        run(
            requests, for: user, policy: policy, stoppingWhen: { ContinuousClock.now >= deadline }, ledger: ledger,
            exclusively: TrashMover.renameExclusively
        )
    }

    static func run(
        _ requests: [Request],
        for user: uid_t,
        policy: PrivilegedPathPolicy,
        stoppingWhen isOutOfTime: () -> Bool = { false },
        ledger: () -> HelperLedger?,
        exclusively: TrashMover.ExclusiveRename
    ) -> [String?] {
        guard let trash = policy.openTrash(ownedBy: user) else {
            return requests.map { _ in HelperRefusal.notInTrash.rawValue }
        }
        // The request comes from History's record, which any process the user runs can rewrite. So an item goes back
        // only if the ledger shows the helper moved it, and only to the path recorded there.
        guard let ledger = ledger(), let known = try? ledger.snapshot() else {
            return requests.map { _ in HelperRefusal.cannotReadRecord.rawValue }
        }
        var moved: [OpenItem] = []
        // Each destination is opened right before its item moves: an item put back earlier in the batch can be the
        // folder the next one goes into.
        let answers = requests.map { request -> String? in
            guard !isOutOfTime() else { return HelperRefusal.ranOutOfTime.rawValue }
            guard let trashed = policy.openInTrash(request.trashPath, trash: trash) else {
                return HelperRefusal.notInTrash.rawValue
            }
            switch policy.openDestination(request.destination, for: trashed) {
            case .failure(let rejection):
                return rejection.explanation
            case .success(let target):
                guard known.origin(of: trashed, movedBy: user) == target.path else {
                    return HelperRefusal.notInRecord.rawValue
                }
                let result = ledger.whileStaging { staging in
                    TrashMover.move(
                        trashed, to: [target.name], in: target.parent, through: staging, for: user,
                        refusing: { policy.refusal(ofPuttingBack: target.path, owner: $0.st_uid, mode: $0.st_mode) },
                        exclusively: exclusively
                    )
                }
                switch result {
                case nil:
                    return HelperRefusal.cannotReadRecord.rawValue
                case .success?:
                    moved.append(trashed)
                    return nil
                case .failure(.notTheItem)?:
                    return HelperRefusal.notInRecord.rawValue
                case .failure(let failure)?:
                    return failure.explanation
                }
            }
        }
        if !moved.isEmpty { ledger.forget(moved) }
        return answers
    }
}
