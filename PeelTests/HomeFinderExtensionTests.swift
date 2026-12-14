import Dispatch
import Foundation
import Observation
@testable import Peel
import Synchronization
import Testing

@MainActor
struct HomeFinderExtensionTests {
    @Test func theQuestionWaitsOnAThreadOfItsOwnAndNeverOnSwiftsPool() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let asked = Mutex<(queue: String, isMain: Bool)?>(nil)
        let home = HomeModel(
            helper: .notAsking(), defaults: madeUp.defaults, readsFinderExtension: (
                isEnabled: {
                    asked.withLock { $0 = (String(cString: __dispatch_queue_get_label(nil)), Thread.isMainThread) }
                    return true
                },
                runsFromAnotherCopy: { false }
            ), readsModelName: { nil }
        )

        await home.refresh()

        #expect(home.state(of: .finderExtension) == .on)
        #expect(asked.withLock { $0 }?.queue.hasSuffix(".cooperative") == false)
        #expect(asked.withLock { $0 }?.isMain == false)
    }

    @Test func homeEndsItsReadingWhileMacOSDoesNotAnswerAndShowsTheAnswerOnceItComes() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let answers = DispatchSemaphore(value: 0)
        let home = HomeModel(
            helper: .notAsking(), defaults: madeUp.defaults, readsFinderExtension: (
                isEnabled: {
                    answers.wait()
                    return true
                },
                runsFromAnotherCopy: { false }
            ), readsModelName: { nil }
        )

        await home.refresh()

        #expect(home.hasChecked)
        #expect(home.state(of: .finderExtension) == .checking)
        #expect(home.status(of: .finderExtension) == "Checking…")
        #expect(home.action(for: .finderExtension) == nil)

        answers.signal()
        for await state in Observations({ home.state(of: .finderExtension) }) where state != .checking {
            #expect(state == .on)
            break
        }
    }
}
