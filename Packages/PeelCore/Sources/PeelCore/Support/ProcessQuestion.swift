import Darwin
import Foundation
import Synchronization

/// A question to the kernel about something a process holds. About a file, the kernel asks the file's disk
/// (`vn_stat`, in `proc_info.c`), so on a disk that does not answer the question never comes back.
struct ProcessQuestion: Hashable {
    enum Subject: Hashable {
        case program
        /// The files named to a program: those on one disk, or, with nil, those named from the folder it works in.
        case named(on: String?)
        case file(Int32)
        case socket(Int32)
        /// An address can be taken by another mapping while a question about it waits: the kernel holds only its file.
        case region(UInt64, object: UInt32)
    }

    let pid: pid_t
    let subject: Subject

    /// For a test: no test can make a disk that never answers.
    @TaskLocal static var waits: @Sendable (ProcessQuestion) -> Void = { _ in }
    @TaskLocal static var limit = FileSize.budget

    /// The answers in the order of `questions`, nil for one given up: one about a disk that does not answer.
    static func answers<Answer: Sendable>(
        to questions: [ProcessQuestion], _ ask: @escaping @Sendable (ProcessQuestion) -> Answer
    ) -> [Answer?] {
        let left = questions.indices.filter { index in !givenUp.withLock { $0.contains(questions[index]) } }
        var answers = [Answer?](repeating: nil, count: questions.count)
        let round = Round(left.map { questions[$0] }) { [waits] in
            waits($0)
            return ask($0)
        }
        for (index, answer) in zip(left, round.run()) { answers[index] = answer }
        return answers
    }

    /// Those that still wait in the kernel, which the next round passes over.
    private static let givenUp = Mutex<Set<ProcessQuestion>>([])

    /// Asks on a thread that can be left behind: while a question waits, another thread goes on with the next.
    private final class Round<Answer: Sendable>: Sendable {
        private struct State {
            var next = 0
            var left: Int
            var answers: [Answer?]
            var waiting: [Int: ContinuousClock.Instant] = [:]
            var isOver = false
        }

        private static var patience: TimeInterval { 0.05 }
        private static var late: TimeInterval { 1 }

        private let questions: [ProcessQuestion]
        private let ask: @Sendable (ProcessQuestion) -> Answer
        private let state: Mutex<State>
        private let ended = DispatchSemaphore(value: 0)

        init(_ questions: [ProcessQuestion], _ ask: @escaping @Sendable (ProcessQuestion) -> Answer) {
            self.questions = questions
            self.ask = ask
            state = Mutex(State(left: questions.count, answers: Array(repeating: nil, count: questions.count)))
        }

        func run() -> [Answer?] {
            guard !questions.isEmpty else { return [] }
            goOn()
            var disks: SlowRead.DisksAsked?
            var asksTheDisks = ContinuousClock.now + .seconds(Self.late)
            while ended.wait(timeout: .now() + Self.patience) == .timedOut {
                if haveAllWaited(for: Self.patience, whileSomeAreLeft: true) { goOn() }
                if disks == nil, .now >= asksTheDisks { disks = SlowRead.DisksAsked(MountTable.now()) }
                guard let isAnySilent = disks?.isAnySilent else { continue }
                // With no silent disk a late answer means a busy Mac, and the file may be in use, so it is waited for.
                guard isAnySilent else {
                    disks = nil
                    asksTheDisks = .now + .seconds(Self.late)
                    continue
                }
                if haveAllWaited(for: ProcessQuestion.limit, whileSomeAreLeft: false) { break }
            }
            return state.withLock { state in
                state.isOver = true
                givenUp.withLock { $0.formUnion(state.waiting.keys.map { questions[$0] }) }
                return state.answers
            }
        }

        private func haveAllWaited(for time: TimeInterval, whileSomeAreLeft someAreLeft: Bool) -> Bool {
            state.withLock { state in
                let now = ContinuousClock.now
                return (state.next < questions.count) == someAreLeft
                    && state.waiting.values.allSatisfy { now - $0 >= .seconds(time) }
            }
        }

        private func goOn() {
            let thread = Thread { [self] in
                var index = next()
                while let asked = index { index = next(after: asked, ask(questions[asked])) }
            }
            thread.stackSize = 512 * 1_024
            thread.qualityOfService = .userInitiated
            thread.start()
        }

        private func next(after asked: Int, _ answer: Answer) -> Int? {
            let isOver = state.withLock { state in
                guard !state.isOver else {
                    givenUp.withLock { _ = $0.remove(questions[asked]) }
                    return true
                }
                state.answers[asked] = answer
                state.waiting[asked] = nil
                state.left -= 1
                return state.left == 0
            }
            guard !isOver else {
                ended.signal()
                return nil
            }
            return next()
        }

        private func next() -> Int? {
            state.withLock { state in
                guard !state.isOver, state.next < questions.count else { return nil }
                defer { state.next += 1 }
                state.waiting[state.next] = .now
                return state.next
            }
        }
    }
}
