import Observation
import Testing

@Observable
private final class Changing {
    var value = 0
}

struct UntilTests {
    @Test func aValueThatNeverComesIsNotFoundOnceTheLimitHasPassed() async {
        let changing = Changing()
        #expect(await observed(within: .milliseconds(50), observing: { changing.value }) { $0 == 1 } == nil)
    }

    @Test func aValueThatComesEndsTheWaitWithIt() async {
        let changing = Changing()
        Task { changing.value = 2 }
        #expect(await observed(within: waitLimit, observing: { changing.value }) { $0 == 2 } == 2)
    }

    @Test func aConditionThatNeverComesIsNotHeldOnceTheLimitHasPassed() async throws {
        #expect(try await !holds(within: .milliseconds(50), yielding: true) { false })
    }
}
