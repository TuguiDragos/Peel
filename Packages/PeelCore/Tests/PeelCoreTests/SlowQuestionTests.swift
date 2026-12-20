import Dispatch
import Foundation
import PeelCore
import Synchronization
import Testing

struct SlowQuestionTests {
    @Test func asksOnAThreadOfItsOwnAndNeverOnSwiftsPool() async {
        let question = SlowQuestion {
            (queue: String(cString: __dispatch_queue_get_label(nil)), isMain: Thread.isMainThread)
        }

        let asked = await question.answer(within: 60)

        #expect(asked?.queue.hasSuffix(".cooperative") == false)
        #expect(asked?.isMain == false)
    }

    @Test func asksOnceWhileTheAnswerIsOnTheWayAndHandsALateOneToTheNextAsking() async {
        let asked = Mutex(0)
        let answers = DispatchSemaphore(value: 0)
        let question = SlowQuestion(keepingALateAnswerFor: .seconds(3_600)) {
            let asking = asked.withLock { asked in
                asked += 1
                return asked
            }
            answers.wait()
            return asking
        }

        #expect(await question.answer(within: 0.1) == nil)
        #expect(await question.answer(within: 0.1) == nil)
        #expect(asked.withLock { $0 } == 1)

        answers.signal()
        await question.whenAnswered()
        #expect(await question.answer(within: 60) == 1)
        #expect(asked.withLock { $0 } == 1)

        answers.signal()
        #expect(await question.answer(within: 60) == 2)
        await question.whenAnswered()
    }

    @Test func anAskingAfterOneLeftWithoutTheAnswerIsNotKeptWaitingAgain() async {
        let never = DispatchSemaphore(value: 0)
        defer { never.signal() }
        let question = SlowQuestion {
            _ = never.wait(timeout: .now() + 3_600)
            return 1
        }
        #expect(await question.answer(within: 0.1) == nil)

        let asked = ContinuousClock.now
        #expect(await question.answer(within: 120) == nil)
        #expect(asked.duration(to: .now) < .seconds(60))
    }

    @Test func aLateAnswerOlderThanItsAgeIsAskedAgain() async {
        let asked = Mutex(0)
        let answers = DispatchSemaphore(value: 0)
        let question = SlowQuestion(keepingALateAnswerFor: .zero) {
            let asking = asked.withLock { asked in
                asked += 1
                return asked
            }
            if asking == 1 { answers.wait() }
            return asking
        }

        #expect(await question.answer(within: 0.1) == nil)
        answers.signal()
        await question.whenAnswered()

        #expect(await question.answer(within: 60) == 2)
    }

    @Test func aCanceledTaskIsAnsweredLikeAnyOther() async {
        let asked = Mutex(0)
        let question = SlowQuestion {
            asked.withLock { asked in
                asked += 1
                return asked
            }
        }

        let asking = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await question.answer(within: 60)
        }

        #expect(await asking.value == 1)
        #expect(asked.withLock { $0 } == 1)
    }
}
