import Darwin
import Foundation
@testable import PeelPrivileged

extension HelperPutBack {
    /// One item put back, as a batch of one.
    static func run(
        _ trashPath: String,
        to destination: String,
        for user: uid_t,
        policy: PrivilegedPathPolicy,
        ledger: () -> HelperLedger?,
        exclusively: TrashMover.ExclusiveRename = TrashMover.renameExclusively
    ) -> String? {
        let requests = [Request(trashPath, to: destination)]
        return run(requests, for: user, policy: policy, ledger: ledger, exclusively: exclusively)[0]
    }
}

extension HelperLedger {
    func origin(of item: OpenItem, movedBy user: uid_t) throws(Unreadable) -> String? {
        try snapshot().origin(of: item, movedBy: user)
    }
}
