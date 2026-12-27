/// When a folder that changed is read: once a burst of changes has settled, and further apart, up to a minute, while
/// readings find nothing new, as when a build keeps making folders beside the apps.
public struct ReadingPace {
    private var lastReading: ContinuousClock.Instant?
    private var apart: Duration = .zero

    public init() {}

    public func reading(after change: ContinuousClock.Instant) -> ContinuousClock.Instant {
        let settled = change + .seconds(1)
        return lastReading.map { max(settled, $0 + apart) } ?? settled
    }

    public mutating func hasRead(at time: ContinuousClock.Instant, foundAChange: Bool) {
        lastReading = time
        apart = foundAChange ? .zero : min(max(apart * 2, .seconds(2)), .seconds(60))
    }
}
