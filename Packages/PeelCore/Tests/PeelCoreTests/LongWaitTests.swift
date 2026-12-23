import PeelCore
import Testing

@MainActor
struct LongWaitTests {
    @Test func aWaitIsNotSaidInItsFirstHalfSecond() async throws {
        let wait = LongWait()
        let began = ContinuousClock.now

        wait.begins()
        #expect(!wait.isSaid)

        try await until("the wait is said") { wait.isSaid }
        #expect(ContinuousClock.now - began >= .milliseconds(500))
    }

    @Test func aWaitThatWasSaidIsRememberedOnceItEnds() async throws {
        let wait = LongWait(unsaid: .zero)
        wait.begins()
        try await until("the wait is said") { wait.isSaid }
        #expect(!wait.wasSaid)

        wait.ends()

        #expect(!wait.isSaid)
        #expect(wait.wasSaid)
    }

    @Test func aWaitThatEndsQuicklyIsNeverSaid() async throws {
        let wait = LongWait(unsaid: .milliseconds(20))
        wait.begins()
        wait.ends()

        try await Task.sleep(for: .milliseconds(100))

        #expect(!wait.isSaid)
        #expect(!wait.wasSaid)
    }

    @Test func aWaitThatGoesOnIsNotBegunAnew() async throws {
        let wait = LongWait(unsaid: .zero)
        wait.begins()
        try await until("the wait is said") { wait.isSaid }

        wait.begins()

        #expect(wait.isSaid)
    }

    @Test func aNewWaitForgetsTheOneBefore() async throws {
        let wait = LongWait(unsaid: .zero)
        wait.begins()
        try await until("the wait is said") { wait.isSaid }
        wait.ends()

        wait.begins()

        #expect(!wait.isSaid)
        #expect(!wait.wasSaid)
    }
}
