import Foundation

public struct ThemeBookMotion: Sendable, Equatable {
    public let target: Double
    let offset: Double
    let speed: Double
    let start: Double
    let stiffness: Double

    static let glide = 0.3
    static let farthestThrow = 6.0
    static let throwing = 2.0
    static let gentlest = 5.0
    static let firmest = 40.0

    public static func still(at position: Double) -> ThemeBookMotion {
        ThemeBookMotion(target: position, offset: 0, speed: 0, start: 0, stiffness: 0)
    }

    public static func response(across distance: Double) -> Double {
        0.36 + 0.07 * log2(max(1, distance))
    }

    public var isStill: Bool {
        stiffness == 0
    }

    public func position(at time: Double) -> Double {
        guard stiffness > 0 else { return target + offset }
        let elapsed = max(0, time - start)
        return target + (offset + (speed + stiffness * offset) * elapsed) * exp(-stiffness * elapsed)
    }

    public func velocity(at time: Double) -> Double {
        guard stiffness > 0 else { return 0 }
        let elapsed = max(0, time - start)
        let pull = speed + stiffness * offset
        return (pull - stiffness * (offset + pull * elapsed)) * exp(-stiffness * elapsed)
    }

    public func isSettled(at time: Double) -> Bool {
        abs(position(at: time) - target) < 0.0005 && abs(velocity(at: time)) < 0.005
    }

    public func heading(to target: Double, at time: Double) -> ThemeBookMotion {
        let now = position(at: time)
        return ThemeBookMotion(
            target: target, offset: now - target, speed: velocity(at: time), start: time,
            stiffness: 2 * .pi / Self.response(across: abs(target - now))
        )
    }

    public static func thrown(from position: Double, velocity: Double, at time: Double, count: Int) -> ThemeBookMotion {
        let last = Double(max(count - 1, 0))
        let reach = position + max(-farthestThrow, min(farthestThrow, velocity * glide))
        let target = min(max(reach.rounded(), 0), last)
        let distance = target - position
        let stiffness = abs(velocity) >= throwing && distance * velocity > 0
            ? min(max(2 * abs(velocity / distance), gentlest), firmest)
            : 2 * .pi / response(across: abs(distance))
        return ThemeBookMotion(target: target, offset: -distance, speed: velocity, start: time, stiffness: stiffness)
    }
}
