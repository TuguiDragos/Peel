import Dispatch
import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct SlowChangeTests {
    @Test(.timeLimit(.minutes(15))) func aChangeThatDoesNotEndInTimeIsNotKnown() async {
        let lane = SlowChange.Lane()
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }

        await #expect(throws: SlowChange.NotAnswered()) {
            try await lane.run(within: 0.1) { _ = never.wait(timeout: .now() + 3_600) }
        }
    }

    @Test(.timeLimit(.minutes(15))) func aChangeThatDoesNotCallBackInTimeIsNotKnown() async {
        let lane = SlowChange.Lane()
        await #expect(throws: SlowChange.NotAnswered()) {
            try await lane.run(within: 0.1, completing: { _ in })
        }
    }

    @Test func whatAChangeThrowsOrHandsBackIsThrown() async {
        let lane = SlowChange.Lane()
        let refused = NSError(domain: "org.example", code: 1)

        await #expect(throws: refused) { try await lane.run(within: 60) { throw refused } }
        await #expect(throws: refused) { try await lane.run(within: 60, completing: { $0(refused) }) }
        await #expect(throws: Never.self) { try await lane.run(within: 60, completing: { $0(nil) }) }
        #expect(!lane.isBusy)
    }

    @Test func aChangeGivenUpOnKeepsTheLaneBusyUntilMacOSAnswersIt() async throws {
        let lane = SlowChange.Lane()
        let held = Mutex<[@Sendable ((any Error)?) -> Void]>([])
        for _ in 1...2 {
            await #expect(throws: SlowChange.NotAnswered()) {
                try await lane.run(within: 0.05, completing: { done in held.withLock { $0.append(done) } })
            }
        }
        let callbacks = held.withLock { $0 }
        try #require(callbacks.count == 2)
        #expect(lane.isBusy)
        let freed = Mutex(false)
        Task {
            await lane.whenFree()
            freed.withLock { $0 = true }
        }

        callbacks[0](nil)
        #expect(lane.isBusy)
        callbacks[1](nil)

        let deadline = ContinuousClock.now + .seconds(60)
        while !freed.withLock({ $0 }), .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(freed.withLock { $0 })
        #expect(!lane.isBusy)
    }

    @Test func anAnswerComingAsTheWaitEndsLeavesTheLaneFree() async throws {
        let lane = SlowChange.Lane()
        for _ in 1...200 {
            try? await lane.run(within: 0, completing: { done in DispatchQueue.global().async { done(nil) } })
        }

        let deadline = ContinuousClock.now + .seconds(60)
        while lane.isBusy, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(!lane.isBusy)
    }
}
