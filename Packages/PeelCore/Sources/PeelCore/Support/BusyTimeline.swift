/// What a page shows of its busy work over time: nothing at first, so quick work is never said, then that it is busy,
/// for at least `least`, then that going, over `fade`. Times are counted from any fixed moment.
public struct BusyTimeline: Sendable, Equatable {
    public enum Stage: Sendable, Equatable {
        /// Not busy: the page shows what it has.
        case idle
        /// Busy too briefly to say so yet: the page still shows what it showed before.
        case waiting
        /// Busy, and saying so.
        case shown
        /// No longer busy, still saying so for the least time it is shown.
        case holding
        /// No longer busy, and what said so going.
        case leaving

        /// True while the page says it is busy.
        public var saysBusy: Bool { self == .shown || self == .holding }
    }

    /// How long work runs before the page says it is busy, the least time it says so, and how long that takes to go.
    public let wait: Duration
    public let least: Duration
    public let fade: Duration
    public private(set) var stage = Stage.idle
    /// When the stage next changes on its own, if it does.
    public private(set) var nextChange: Duration?
    private var shownSince = Duration.zero

    public init(wait: Duration, least: Duration, fade: Duration) {
        self.wait = wait
        self.least = least
        self.fade = fade
    }

    /// The stage in the update where the page became busy or stopped being busy, before `busy(_:at:)` hears of it,
    /// so the change shows in that same update.
    public func stage(whileBusy isBusy: Bool) -> Stage {
        switch (stage, isBusy) {
        case (.idle, true): .waiting
        case (.waiting, false): .idle
        case (.shown, false): .holding
        case (.holding, true), (.leaving, true): .shown
        default: stage
        }
    }

    /// Follows the page becoming busy, or no longer busy, at `now`.
    public mutating func busy(_ isBusy: Bool, at now: Duration) {
        switch (stage, isBusy) {
        case (.idle, true):
            stage = .waiting
            nextChange = now + wait
        case (.waiting, false):
            stage = .idle
            nextChange = nil
        case (.shown, false):
            stage = .holding
            nextChange = max(now, shownSince + least)
        case (.holding, true):
            stage = .shown
            nextChange = nil
        case (.leaving, true):
            stage = .shown
            nextChange = nil
            shownSince = now
        default:
            break
        }
        advance(to: now)
    }

    /// Moves through the stages due by `now`.
    public mutating func advance(to now: Duration) {
        while let due = nextChange, now >= due {
            switch stage {
            case .waiting:
                stage = .shown
                shownSince = due
                nextChange = nil
            case .holding:
                stage = .leaving
                nextChange = due + fade
            case .leaving:
                stage = .idle
                nextChange = nil
            case .idle, .shown:
                nextChange = nil
            }
        }
    }
}
