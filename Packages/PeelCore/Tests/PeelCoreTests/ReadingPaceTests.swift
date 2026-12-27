import PeelCore
import Testing

struct ReadingPaceTests {
    /// The times, in seconds from the first change, of the readings of a folder that changes without a pause.
    private func readings(_ count: Int, findingAChangeAt found: Set<Int> = []) -> [Int64] {
        let start = ContinuousClock.now
        var pace = ReadingPace(), change = start, times: [Int64] = []
        for index in 0..<count {
            let reading = pace.reading(after: change)
            pace.hasRead(at: reading, foundAChange: found.contains(index))
            times.append((reading - start).components.seconds)
            change = reading
        }
        return times
    }

    @Test func readingsThatFindNothingComeFurtherApartUpToAMinute() {
        #expect(readings(9) == [1, 3, 7, 15, 31, 63, 123, 183, 243])
    }

    @Test func aReadingThatFindsAChangeBringsTheNextASecondAfterIt() {
        #expect(readings(6, findingAChangeAt: [3]) == [1, 3, 7, 15, 16, 18])
    }

    @Test func aChangeAfterAQuietWhileIsReadAtOnce() {
        let start = ContinuousClock.now
        var pace = ReadingPace()
        for _ in 0..<8 { pace.hasRead(at: start, foundAChange: false) }

        #expect(pace.reading(after: start + .seconds(300)) == start + .seconds(301))
        #expect(pace.reading(after: start + .seconds(10)) == start + .seconds(60))
    }
}
