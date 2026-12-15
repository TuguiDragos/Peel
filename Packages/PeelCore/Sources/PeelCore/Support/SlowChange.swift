import Foundation
import Synchronization

/// A change asked of macOS that may never be answered, as `SMAppService` asks `smd`: run on a thread of its own and
/// given up on after its budget, when whether it happened is not known.
public enum SlowChange {
    /// macOS gave no answer within the budget: the change may have happened or not.
    public struct NotAnswered: Error, Equatable {
        public init() {}
    }

    /// The changes of one service. One given up on stays on its way until macOS answers it, and until then what macOS
    /// says of the service may still be what it was before, so a read of it waits for the lane to be free.
    public final class Lane: Sendable {
        private struct State {
            var givenUp = 0
            var waiters: [CheckedContinuation<Void, Never>] = []
        }

        private let state = Mutex(State())

        public init() {}

        /// Whether a change given up on has not been answered yet.
        public var isBusy: Bool {
            state.withLock { $0.givenUp > 0 }
        }

        /// Returns once every change given up on has been answered, at once when none is on its way, with no budget.
        public func whenFree() async {
            await withCheckedContinuation { continuation in
                let isFree = state.withLock { state in
                    if state.givenUp > 0 { state.waiters.append(continuation) }
                    return state.givenUp == 0
                }
                if isFree { continuation.resume() }
            }
        }

        /// Runs `change` on a thread of its own, and throws what it throws, or `NotAnswered` when it does not end in
        /// time.
        func run(within budget: TimeInterval, _ change: @escaping @Sendable () throws -> Void) async throws {
            let ended: Result<Void, any Error>? = await SlowRead.answer(
                within: budget, while: { false }, givingUp: { self.givenUp() }, discarding: { _ in self.answered() }
            ) { _ in Result { try change() } }
            guard let ended else { throw NotAnswered() }
            try ended.get()
        }

        /// Asks `change` and waits for its completion handler, and throws what it hands back, or `NotAnswered` when it
        /// does not call back in time.
        func run(
            within budget: TimeInterval, completing change: (@escaping @Sendable ((any Error)?) -> Void) -> Void
        ) async throws {
            let answer = SlowRead.Answer<Result<Void, any Error>>()
            change { error in
                if !answer.give(error.map { .failure($0) } ?? .success(())) { self.answered() }
            }
            guard let ended = await answer.wait(budget, while: { false }, givingUp: { self.givenUp() }) else {
                throw NotAnswered()
            }
            try ended.get()
        }

        private func givenUp() {
            state.withLock { $0.givenUp += 1 }
        }

        private func answered() {
            let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
                state.givenUp -= 1
                guard state.givenUp == 0 else { return [] }
                defer { state.waiters = [] }
                return state.waiters
            }
            waiters.forEach { $0.resume() }
        }
    }
}
