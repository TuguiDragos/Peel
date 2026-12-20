public import Foundation
import Synchronization

/// A question to macOS that may never be answered, asked on a thread of its own and one at a time. An asking waits for
/// the one on the way, not at all once that one left an asking unanswered, and a late answer is kept for `keptFor`.
public final class SlowQuestion<Value: Sendable>: Sendable {
    private struct State {
        var isOnTheWay = false
        var leftOneUnanswered = false
        var kept: (value: Value, at: ContinuousClock.Instant)?
        var askings: [Int: CheckedContinuation<Value?, Never>] = [:]
        var lastAsking = 0
        var watchers: [CheckedContinuation<Void, Never>] = []
    }

    private enum Begun {
        case answered(Value?)
        case waiting(Int, asks: Bool)
    }

    private let state = Mutex(State())
    private let keptFor: Duration
    private let question: @Sendable () -> Value

    /// A late answer says what was true when it came, so after `keptFor` it is asked again.
    public init(keepingALateAnswerFor keptFor: Duration = .seconds(2), _ question: @escaping @Sendable () -> Value) {
        self.keptFor = keptFor
        self.question = question
    }

    /// The answer, or nil when it does not come within `budget`. A canceled task is answered like any other, so nil
    /// only ever says that macOS did not answer in time.
    public func answer(within budget: TimeInterval) async -> Value? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
            let begun = state.withLock { state -> Begun in
                if let kept = state.kept {
                    state.kept = nil
                    if kept.at.duration(to: .now) <= keptFor { return .answered(kept.value) }
                }
                if state.isOnTheWay, state.leftOneUnanswered { return .answered(nil) }
                state.lastAsking += 1
                state.askings[state.lastAsking] = continuation
                defer { state.isOnTheWay = true }
                return .waiting(state.lastAsking, asks: !state.isOnTheWay)
            }
            switch begun {
            case .answered(let kept):
                continuation.resume(returning: kept)
            case .waiting(let asking, let asks):
                if asks { ask() }
                ReadBudget.end(after: budget, while: { false }, isWaiting: { self.isWaiting(asking) }) {
                    self.giveUp(asking)
                }
            }
        }
    }

    /// Returns once the answer on the way has come, or at once when none is, with no budget.
    public func whenAnswered() async {
        await withCheckedContinuation { continuation in
            let isOnTheWay = state.withLock { state in
                if state.isOnTheWay { state.watchers.append(continuation) }
                return state.isOnTheWay
            }
            if !isOnTheWay { continuation.resume() }
        }
    }

    private func ask() {
        let thread = Thread { [self] in
            let value = question()
            let (askings, watchers) = state.withLock { state in
                state.isOnTheWay = false
                state.leftOneUnanswered = false
                if state.askings.isEmpty { state.kept = (value, .now) }
                defer {
                    state.askings = [:]
                    state.watchers = []
                }
                return (Array(state.askings.values), state.watchers)
            }
            askings.forEach { $0.resume(returning: value) }
            watchers.forEach { $0.resume() }
        }
        thread.qualityOfService = .userInitiated
        thread.stackSize = 512 * 1_024
        thread.start()
    }

    private func isWaiting(_ asking: Int) -> Bool {
        state.withLock { $0.askings[asking] != nil }
    }

    private func giveUp(_ asking: Int) {
        state.withLock { state in
            let waiting = state.askings.removeValue(forKey: asking)
            if waiting != nil, state.isOnTheWay { state.leftOneUnanswered = true }
            return waiting
        }?.resume(returning: nil)
    }
}
