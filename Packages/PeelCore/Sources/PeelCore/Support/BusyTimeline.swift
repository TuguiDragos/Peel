/// What a page shows of work it is busy with, over time: nothing in the first moment, then that it is busy, for at
/// least a while once shown, then that going, over `fade`, as what the work found takes its place. Quick work never
/// says it is busy, and what it found can wait, hidden, for `settle`, then come in over `fade`. Times are counted
/// from any fixed moment.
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
        /// What says the page is busy going as what the work found comes in.
        case leaving
        /// The work ended before the page said it was busy: what it found waits, hidden.
        case settling
        /// What quick work found coming in.
        case arriving

        /// True while the page says it is busy.
        public var saysBusy: Bool { self == .shown || self == .holding }
    }

    /// How long work runs before the page says it is busy, the least time it says so, and how long that takes to go.
    public let wait: Duration
    public let least: Duration
    public let fade: Duration
    /// How long what quick work found waits, hidden, before it comes in: zero shows it at once.
    public let settle: Duration
    public private(set) var stage = Stage.idle
    /// How many times work ended and what it found showed.
    public private(set) var reveals = 0
    /// When the stage next changes on its own, if it does.
    public private(set) var nextChange: Duration?
    private var shownSince = Duration.zero

    public init(wait: Duration, least: Duration, fade: Duration, settle: Duration = .zero) {
        self.wait = wait
        self.least = least
        self.fade = fade
        self.settle = settle
    }

    /// The stage in the update where the page became busy or stopped being busy, before `busy(_:at:)` hears of it,
    /// so the change shows in that same update.
    public func stage(whileBusy isBusy: Bool) -> Stage {
        switch (stage, isBusy) {
        case (.idle, true), (.settling, true), (.arriving, true): .waiting
        case (.waiting, false): settle > .zero ? .settling : .idle
        case (.shown, false): .holding
        case (.holding, true), (.leaving, true): .shown
        default: stage
        }
    }

    /// `reveals` in that same update.
    public func reveals(whileBusy isBusy: Bool) -> Int {
        stage == .waiting && !isBusy && settle == .zero ? reveals + 1 : reveals
    }

    /// Follows the page becoming busy, or no longer busy, at `now`.
    public mutating func busy(_ isBusy: Bool, at now: Duration) {
        switch (stage, isBusy) {
        case (.idle, true), (.settling, true), (.arriving, true):
            stage = .waiting
            nextChange = now + wait
        case (.waiting, false) where settle > .zero:
            stage = .settling
            nextChange = now + settle
        case (.waiting, false):
            stage = .idle
            nextChange = nil
            reveals += 1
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
            case .settling:
                stage = .arriving
                nextChange = due + fade
            case .leaving, .arriving:
                stage = .idle
                nextChange = nil
                reveals += 1
            case .idle, .shown:
                nextChange = nil
            }
        }
    }
}
