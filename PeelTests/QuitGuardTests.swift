import AppKit
@testable import Peel
import Testing

struct QuitGuardTests {
    @Test func letsAQuitGoAheadWhileNothingIsUnderWay() {
        #expect(QuitGuard().replyToQuit() == .terminateNow)
    }

    @Test func refusesAQuitWhilePeelRemovesItself() async {
        let guardian = QuitGuard()
        var reply: NSApplication.TerminateReply?

        await guardian.runRefusingQuit { reply = guardian.replyToQuit() }

        #expect(reply == .terminateCancel)
        #expect(guardian.replyToQuit() == .terminateNow)
    }

    @Test func aRefusalOutranksWorkAQuitWouldWaitFor() async {
        let guardian = QuitGuard()
        var reply: NSApplication.TerminateReply?

        await guardian.runRefusingQuit {
            await guardian.run { reply = guardian.replyToQuit() }
        }

        #expect(reply == .terminateCancel)
    }

    @Test func aQuitDuringStoppableWorkStopsItOnlyOnThePersonsWord() async {
        final class Record {
            var asked = 0
            var stopped = 0
            var answers: [Bool] = []
        }
        let record = Record()
        var reply: NSApplication.TerminateReply?

        let keepingOpen = QuitGuard(
            asksToStop: { record.asked += 1; return false }, answer: { record.answers.append($0) }
        )
        await keepingOpen.run(stoppingWith: { record.stopped += 1 }) { reply = keepingOpen.replyToQuit() }
        #expect(reply == .terminateCancel)
        #expect(record.asked == 1 && record.stopped == 0 && record.answers.isEmpty)

        let stopping = QuitGuard(asksToStop: { true }, answer: { record.answers.append($0) })
        await stopping.run(stoppingWith: { record.stopped += 1 }) { reply = stopping.replyToQuit() }
        #expect(reply == .terminateLater)
        #expect(record.stopped == 1 && record.answers == [true])
    }

    /// An alert keeps the main run loop going, so what it asks about can end while it is up.
    @Test func aQuitWhoseWorkEndsWhileItAsksGoesAhead() async throws {
        var answers: [Bool] = []
        var endWork: (() -> Void)?
        var guardian: QuitGuard!
        guardian = QuitGuard(
            asksToStop: {
                endWork?()
                while guardian.hasWorkUnderWay { RunLoop.main.run(mode: .default, before: .distantFuture) }
                return true
            },
            answer: { answers.append($0) }
        )
        let work = Task {
            await guardian.run(stoppingWith: {}) {
                await withCheckedContinuation { continuation in endWork = { continuation.resume() } }
            }
        }
        try await until("the work is under way") { endWork != nil }

        let reply = await withCheckedContinuation { continuation in
            RunLoop.main.perform {
                MainActor.assumeIsolated { continuation.resume(returning: guardian.replyToQuit()) }
            }
        }
        await work.value

        #expect(reply == .terminateNow)
        #expect(answers.isEmpty && !guardian.isQuitWaiting)
    }

    @Test func aQuitEndsWhatLosesNothingByItWithoutAsking() async {
        var (asked, stopped, reply) = (0, 0, NSApplication.TerminateReply?.none)
        let guardian = QuitGuard(asksToStop: { asked += 1; return false }, answer: { _ in })

        await guardian.run(stoppingWith: { stopped += 1 }, asksFirst: false) {
            reply = guardian.replyToQuit()
            #expect(guardian.isQuitWaiting)
        }

        #expect(reply == .terminateLater)
        #expect(asked == 0 && stopped == 1)
        #expect(!guardian.isQuitWaiting)
    }

    @Test func aQuitDuringARemovalWaitsUntilTheLastOfItEnds() async {
        var answers: [Bool] = []
        let guardian = QuitGuard(asksToStop: { false }, answer: { answers.append($0) })
        var reply: NSApplication.TerminateReply?
        var answeredWhileOneStillRan = true

        await guardian.run {
            await guardian.run { reply = guardian.replyToQuit() }
            answeredWhileOneStillRan = !answers.isEmpty
        }

        #expect(reply == .terminateLater)
        #expect(!answeredWhileOneStillRan)
        #expect(answers == [true])
    }
}
