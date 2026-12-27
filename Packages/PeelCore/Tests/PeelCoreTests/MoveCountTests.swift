import Foundation
@testable import PeelCore
import Testing

struct MoveCountTests {
    @Test func aRemovalSaysWhileItReadsWhatItWillMove() async {
        let count = MoveCount()

        let whileReading = await MoveCount.$current.withValue(count) {
            await MoveCount.reading { count.isReading }
        }

        #expect(whileReading == true)
        #expect(!count.isReading)
    }

    @Test func aStopEndsTheReadingUnderWayAndKeepsAnotherFromStarting() async {
        let count = MoveCount()
        let answers = await MoveCount.$current.withValue(count) {
            let first = await MoveCount.reading {
                count.stopReading()
                while !Task.isCancelled { await Task.yield() }
                return 1
            }
            return [first, await MoveCount.reading { 2 }]
        }

        #expect(answers == [nil, nil])
        #expect(!count.isReading)
    }
}
