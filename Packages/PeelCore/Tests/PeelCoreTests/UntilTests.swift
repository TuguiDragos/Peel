import Synchronization
import Testing

struct UntilTests {
    @Test func aConditionThatNeverComesIsNotHeldOnceTheLimitHasPassed() async throws {
        #expect(try await !holds(within: .milliseconds(50)) { false })
        #expect(!holdsNow(within: .milliseconds(50)) { false })
    }

    @Test func aConditionThatComesEndsTheWait() async throws {
        let looks = Mutex(0)
        #expect(try await holds(within: waitLimit) { looks.withLock { $0 += 1; return $0 >= 3 } })
        #expect(looks.withLock { $0 } == 3)
        #expect(holdsNow(within: waitLimit) { true })
    }
}
