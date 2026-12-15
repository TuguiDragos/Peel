import Foundation
@testable import PeelCore

/// A stand-in for the moves through the helper whose every request the helper answers, with what `body` gives.
func answered(_ body: @escaping @Sendable ([URL]) async -> TrashResult) -> TrashService.MoveThroughHelper {
    { PrivilegedHelper.Moved(result: await body($0), request: .answered) }
}
