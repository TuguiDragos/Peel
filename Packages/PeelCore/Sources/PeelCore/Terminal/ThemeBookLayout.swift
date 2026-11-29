import Foundation

public struct ThemeBookLayout: Sendable, Equatable {
    public struct Placement: Sendable, Equatable {
        public let x: Double
        public let angle: Double
        public let scale: Double
        public let shadow: Double
        public let shade: Double
        public let order: Double
    }

    public let page: Double

    public init(page: Double) {
        self.page = page
    }

    public var step: Double {
        page * 0.62
    }

    public var depth: Double {
        page * 2.2
    }

    public static let reach = 2.0
    static let turn = 52.0
    static let give = 0.6

    public func placement(at distance: Double) -> Placement {
        let far = abs(distance)
        let side: Double = distance < 0 ? -1 : 1
        let turned = Self.eased(min(far * 2, 1))
        return Placement(
            x: side * min(far, 1) * step,
            angle: -side * turned * Self.turn,
            scale: 1 - turned * 0.16,
            shadow: max(0, min(1, Self.reach - far)),
            shade: turned * 0.18,
            order: -far
        )
    }

    static func eased(_ progress: Double) -> Double {
        progress * progress * (3 - 2 * progress)
    }

    public static func rubberBanded(_ position: Double, count: Int) -> Double {
        let last = Double(max(count - 1, 0))
        func eased(_ beyond: Double) -> Double {
            give * (1 - 1 / (beyond * 0.55 / give + 1))
        }
        if position < 0 { return -eased(-position) }
        if position > last { return last + eased(position - last) }
        return position
    }

    public static func unbanded(_ position: Double, count: Int) -> Double {
        let last = Double(max(count - 1, 0))
        func undone(_ beyond: Double) -> Double {
            give / 0.55 * (1 / (1 - min(beyond, give * 0.999) / give) - 1)
        }
        if position < 0 { return -undone(-position) }
        if position > last { return last + undone(position - last) }
        return position
    }
}
