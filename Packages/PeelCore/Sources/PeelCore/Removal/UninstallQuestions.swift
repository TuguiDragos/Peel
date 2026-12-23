/// The questions Peel asks before an uninstall, each until the person turns it off in Settings > Applications.
public struct UninstallQuestions: Sendable, Equatable {
    public var beforeQuitting: Bool
    public var beforeMoving: Bool

    public init(beforeQuitting: Bool = true, beforeMoving: Bool = true) {
        self.beforeQuitting = beforeQuitting
        self.beforeMoving = beforeMoving
    }

    public enum Moving: Sendable {
        case asks
        /// Shows what the person has to know, with no option to choose: the move does what each one would.
        case onlyWarns
        case movesAtOnce
    }

    public func moving(warns: Bool) -> Moving {
        guard !beforeMoving else { return .asks }
        return warns ? .onlyWarns : .movesAtOnce
    }
}
